"""Password hashing, JWT access/refresh token handling, and server-side RBAC."""

from __future__ import annotations

import base64
import hashlib
import hmac
import secrets
import struct
import time
import uuid
from datetime import datetime, timedelta, timezone
from typing import Callable, Tuple

import jwt
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from app.core.config import settings
from app.db.session import get_db
from app.models.user import User

PBKDF2_ITERATIONS = 310_000
MIN_PASSPHRASE_LENGTH = 15
MAX_PASSPHRASE_LENGTH = 128
_COMPROMISED_PASSWORD_BLOCKLIST = {
    "password",
    "password123",
    "password1234567",
    "password12345678",
    "123456789012345",
    "1234567890123456",
    "qwerty123456789",
    "qwertyuiop12345",
    "qwertyuiopasdfg",
    "letmein12345678",
    "welcome12345678",
    "admin1234567890",
    "kabadisetu12345",
    "kabadisetu123456",
    "correcthorsebatterystaple",
    "iloveyou12345678",
    "monkey1234567890",
    "football12345678",
}
_bearer_scheme = HTTPBearer(auto_error=False)


def validate_password_policy(password: str) -> str:
    """Enforces passphrase-friendly 15+ char length (up to 128) & weak/blocklisted checks."""
    if not password or len(password) < MIN_PASSPHRASE_LENGTH:
        raise ValueError(
            f"Password must be at least {MIN_PASSPHRASE_LENGTH} characters long. "
            "Multi-word passphrases are supported and recommended."
        )
    if len(password) > MAX_PASSPHRASE_LENGTH:
        raise ValueError(
            f"Password cannot exceed {MAX_PASSPHRASE_LENGTH} characters."
        )
    trimmed = password.strip()
    lowered = trimmed.lower()
    compact = lowered.replace(" ", "").replace("-", "").replace("_", "")
    if lowered in _COMPROMISED_PASSWORD_BLOCKLIST or compact in _COMPROMISED_PASSWORD_BLOCKLIST:
        raise ValueError("This password or passphrase is too common. Choose a more unique passphrase.")
    if len(set(compact)) <= 2:
        raise ValueError("Password cannot consist of repeated characters.")
    if compact in "01234567890123456789" or compact in "abcdefghijklmnopqrstuvwxyz":
        raise ValueError("Sequential character patterns are not permitted as a password.")
    return password


def hash_reset_token(raw_token: str) -> str:
    """Returns deterministic SHA-256 hex digest of an opaque reset token."""
    return hashlib.sha256(raw_token.encode("utf-8")).hexdigest()


def generate_totp_secret() -> str:
    """Generates a Base32-encoded 160-bit shared secret for Admin TOTP MFA."""
    return base64.b32encode(secrets.token_bytes(20)).decode("ascii").rstrip("=")


def _totp_code_at(secret: str, counter: int) -> str:
    padded = secret.strip().upper()
    padded += "=" * ((8 - len(padded) % 8) % 8)
    key = base64.b32decode(padded, casefold=True)
    msg = struct.pack(">Q", counter)
    digest = hmac.new(key, msg, hashlib.sha1).digest()
    offset = digest[-1] & 0x0F
    code_int = (struct.unpack(">I", digest[offset : offset + 4])[0] & 0x7FFFFFFF) % 1_000_000
    return f"{code_int:06d}"


def verify_totp_code(secret: str, code: str, *, window: int = 1, now_ts: int | None = None) -> bool:
    """Verifies a 6-digit RFC 6238 TOTP code against a Base32 secret."""
    cleaned = (code or "").strip().replace(" ", "")
    if len(cleaned) != 6 or not cleaned.isdigit():
        return False
    ts = int(now_ts if now_ts is not None else time.time())
    step = ts // 30
    try:
        for delta in range(-window, window + 1):
            if hmac.compare_digest(_totp_code_at(secret, step + delta), cleaned):
                return True
    except Exception:
        return False
    return False


def hash_password(password: str) -> str:
    """Hashes a plaintext password with PBKDF2-HMAC-SHA256 and random 16-byte salt."""
    salt = secrets.token_hex(16)
    digest = hashlib.pbkdf2_hmac(
        "sha256",
        password.encode("utf-8"),
        salt.encode("utf-8"),
        PBKDF2_ITERATIONS,
    ).hex()
    return f"pbkdf2_sha256${PBKDF2_ITERATIONS}${salt}${digest}"


def verify_password(password: str, stored_hash: str) -> bool:
    """Verifies a plaintext password against stored PBKDF2-SHA256 hash."""
    try:
        scheme, iter_str, salt, expected_digest = stored_hash.split("$", 3)
        if scheme != "pbkdf2_sha256":
            return False
        iterations = int(iter_str)
    except ValueError:
        return False

    actual_digest = hashlib.pbkdf2_hmac(
        "sha256",
        password.encode("utf-8"),
        salt.encode("utf-8"),
        iterations,
    ).hex()
    return hmac.compare_digest(actual_digest, expected_digest)


def create_access_token(user: User) -> Tuple[str, datetime]:
    """Creates a signed short-lived JWT access token."""
    now = datetime.now(timezone.utc)
    expires_at = now + timedelta(minutes=settings.ACCESS_TOKEN_EXPIRE_MINUTES)
    payload = {
        "sub": user.id,
        "role": user.role,
        "type": "access",
        "jti": str(uuid.uuid4()),
        "iat": int(now.timestamp()),
        "exp": int(expires_at.timestamp()),
    }
    token = jwt.encode(payload, settings.SECRET_KEY, algorithm=settings.JWT_ALGORITHM)
    return token, expires_at


def create_refresh_token(user: User) -> Tuple[str, str, datetime]:
    """Creates a signed JWT refresh token and returns (token, jti, expires_at)."""
    now = datetime.now(timezone.utc)
    expires_at = now + timedelta(days=settings.REFRESH_TOKEN_EXPIRE_DAYS)
    jti = str(uuid.uuid4())
    payload = {
        "sub": user.id,
        "role": user.role,
        "type": "refresh",
        "jti": jti,
        "iat": int(now.timestamp()),
        "exp": int(expires_at.timestamp()),
    }
    token = jwt.encode(payload, settings.SECRET_KEY, algorithm=settings.JWT_ALGORITHM)
    return token, jti, expires_at


def decode_token(token: str, expected_type: str) -> dict:
    """Decodes and validates a JWT token's signature, expiry, and token type."""
    try:
        payload = jwt.decode(
            token,
            settings.SECRET_KEY,
            algorithms=[settings.JWT_ALGORITHM],
        )
    except jwt.ExpiredSignatureError as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentication token has expired.",
        ) from exc
    except jwt.InvalidTokenError as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid authentication token.",
        ) from exc

    if payload.get("type") != expected_type or not payload.get("sub"):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid authentication token type.",
        )
    return payload


def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer_scheme),
    db: Session = Depends(get_db),
) -> User:
    """FastAPI dependency returning the authenticated active User from Bearer JWT."""
    if credentials is None or not credentials.credentials:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentication required.",
        )

    payload = decode_token(credentials.credentials, expected_type="access")
    user = db.query(User).filter(User.id == payload["sub"]).first()
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="User account not found.",
        )
    if not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="User account is deactivated.",
        )
    return user


def get_optional_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer_scheme),
    db: Session = Depends(get_db),
) -> User | None:
    """Returns the authenticated active User if valid Bearer JWT is sent, else None."""
    if credentials is None or not credentials.credentials:
        return None
    payload = decode_token(credentials.credentials, expected_type="access")
    user = db.query(User).filter(User.id == payload["sub"]).first()
    if user is None or not user.is_active:
        return None
    return user


def require_roles(*allowed_roles: str) -> Callable[[User], User]:
    """Server-side RBAC dependency restricting access to specified roles."""

    def _dependency(current_user: User = Depends(get_current_user)) -> User:
        if current_user.role not in allowed_roles:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=(
                    f"Access denied for role '{current_user.role}'. "
                    f"Required roles: {', '.join(allowed_roles)}."
                ),
            )
        return current_user

    return _dependency
