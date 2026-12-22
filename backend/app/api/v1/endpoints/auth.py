"""Authentication, token rotation, and user profile API endpoints."""

from __future__ import annotations

from datetime import datetime, timezone
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import or_
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.rate_limit import rate_limit_dependency
from app.core.security import (
    create_access_token,
    create_refresh_token,
    decode_token,
    get_current_user,
    hash_password,
    verify_password,
)
from app.db.session import get_db
from app.models.user import AuditLog, RefreshToken, User
from app.schemas.auth import (
    AuthTokenResponse,
    LoginRequest,
    LogoutRequest,
    MessageResponse,
    ProfileUpdateRequest,
    RefreshRequest,
    RegisterRequest,
    UserOut,
    normalize_email,
    normalize_phone,
)

router = APIRouter()


def _issue_session_tokens(db: Session, user: User) -> AuthTokenResponse:
    """Creates access & refresh JWTs and persists the refresh token record."""
    access_token, _ = create_access_token(user)
    refresh_token, jti, refresh_exp = create_refresh_token(user)

    db.add(
        RefreshToken(
            user_id=user.id,
            token_jti=jti,
            expires_at=refresh_exp,
            revoked=False,
        )
    )
    return AuthTokenResponse(
        access_token=access_token,
        refresh_token=refresh_token,
        token_type="bearer",
        expires_in=settings.ACCESS_TOKEN_EXPIRE_MINUTES * 60,
        user=UserOut.model_validate(user),
    )


def _record_audit(
    db: Session,
    *,
    actor_user_id: str | None,
    action: str,
    resource_type: str,
    resource_id: str | None,
    detail: str | None = None,
) -> None:
    db.add(
        AuditLog(
            actor_user_id=actor_user_id,
            action=action,
            resource_type=resource_type,
            resource_id=resource_id,
            detail=detail,
        )
    )


@router.post(
    "/register",
    response_model=AuthTokenResponse,
    status_code=status.HTTP_201_CREATED,
    dependencies=[Depends(rate_limit_dependency("auth_register", lambda: settings.AUTH_RATE_LIMIT_PER_MINUTE))],
)
def register(payload: RegisterRequest, db: Session = Depends(get_db)) -> AuthTokenResponse:
    """Registers a new account with PBKDF2 password hashing and issues JWT tokens."""
    if payload.email:
        existing_email = db.query(User).filter(User.email == payload.email).first()
        if existing_email is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="An account with this email already exists.",
            )

    if payload.phone:
        existing_phone = db.query(User).filter(User.phone == payload.phone).first()
        if existing_phone is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="An account with this phone number already exists.",
            )

    user = User(
        email=payload.email,
        phone=payload.phone,
        full_name=payload.full_name,
        password_hash=hash_password(payload.password),
        role=payload.role,
        city=payload.city,
        area=payload.area,
        is_active=True,
        is_verified=False,
    )
    db.add(user)
    db.flush()

    _record_audit(
        db,
        actor_user_id=user.id,
        action="user.registered",
        resource_type="user",
        resource_id=user.id,
        detail=f"role={user.role}",
    )
    tokens = _issue_session_tokens(db, user)
    db.commit()
    db.refresh(user)
    tokens.user = UserOut.model_validate(user)
    return tokens


@router.post(
    "/login",
    response_model=AuthTokenResponse,
    dependencies=[Depends(rate_limit_dependency("auth_login", lambda: settings.AUTH_RATE_LIMIT_PER_MINUTE))],
)
def login(payload: LoginRequest, db: Session = Depends(get_db)) -> AuthTokenResponse:
    """Authenticates a user by email or phone and password."""
    ident = payload.identifier
    if "@" in ident:
        normalized_email = normalize_email(ident)
        user = db.query(User).filter(User.email == normalized_email).first()
    else:
        normalized_phone = normalize_phone(ident)
        filters = [User.email == ident.lower()]
        if normalized_phone:
            filters.append(User.phone == normalized_phone)
        user = db.query(User).filter(or_(*filters)).first()

    if user is None or not verify_password(payload.password, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid credentials.",
        )

    if not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="User account is deactivated.",
        )

    _record_audit(
        db,
        actor_user_id=user.id,
        action="user.login",
        resource_type="user",
        resource_id=user.id,
    )
    tokens = _issue_session_tokens(db, user)
    db.commit()
    return tokens


@router.post("/refresh", response_model=AuthTokenResponse)
def refresh_tokens(
    payload: RefreshRequest, db: Session = Depends(get_db)
) -> AuthTokenResponse:
    """Rotates a valid refresh token into a fresh access + refresh token pair."""
    claims = decode_token(payload.refresh_token, expected_type="refresh")
    jti = claims.get("jti")
    user_id = claims.get("sub")
    if not jti or not user_id:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid refresh token payload.",
        )

    stored = db.query(RefreshToken).filter(RefreshToken.token_jti == jti).first()
    if stored is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Refresh token not recognized.",
        )

    if stored.revoked:
        # Refresh token reuse detected: revoke all active sessions for this user.
        db.query(RefreshToken).filter(
            RefreshToken.user_id == stored.user_id,
            RefreshToken.revoked.is_(False),
        ).update({"revoked": True})
        _record_audit(
            db,
            actor_user_id=stored.user_id,
            action="auth.refresh_reuse_detected",
            resource_type="refresh_token",
            resource_id=stored.id,
        )
        db.commit()
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Refresh token has already been revoked.",
        )

    expires_at = stored.expires_at
    if expires_at.tzinfo is None:
        expires_at = expires_at.replace(tzinfo=timezone.utc)
    if expires_at <= datetime.now(timezone.utc):
        stored.revoked = True
        db.commit()
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Refresh token has expired.",
        )

    user = db.query(User).filter(User.id == user_id).first()
    if user is None or not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="User account unavailable.",
        )

    stored.revoked = True
    tokens = _issue_session_tokens(db, user)
    db.commit()
    return tokens


@router.post("/logout", response_model=MessageResponse)
def logout(
    payload: LogoutRequest,
    db: Session = Depends(get_db),
) -> MessageResponse:
    """Revokes the supplied refresh token if present."""
    if payload.refresh_token:
        try:
            claims = decode_token(payload.refresh_token, expected_type="refresh")
            jti = claims.get("jti")
            if jti:
                stored = (
                    db.query(RefreshToken)
                    .filter(RefreshToken.token_jti == jti)
                    .first()
                )
                if stored is not None and not stored.revoked:
                    stored.revoked = True
                    _record_audit(
                        db,
                        actor_user_id=stored.user_id,
                        action="user.logout",
                        resource_type="refresh_token",
                        resource_id=stored.id,
                    )
                    db.commit()
        except HTTPException:
            # Idempotent logout even if token is already invalid/expired.
            pass

    return MessageResponse(message="Logged out successfully.")


@router.get("/me", response_model=UserOut)
def get_me(current_user: User = Depends(get_current_user)) -> UserOut:
    """Returns the currently authenticated user's profile."""
    return UserOut.model_validate(current_user)


@router.patch("/me", response_model=UserOut)
def update_me(
    payload: ProfileUpdateRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> UserOut:
    """Updates the authenticated user's editable profile fields."""
    if payload.phone is not None and payload.phone != current_user.phone:
        conflict = (
            db.query(User)
            .filter(User.phone == payload.phone, User.id != current_user.id)
            .first()
        )
        if conflict is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Phone number is already registered to another account.",
            )
        current_user.phone = payload.phone

    if payload.full_name is not None:
        current_user.full_name = payload.full_name
    if payload.city is not None:
        current_user.city = payload.city
    if payload.area is not None:
        current_user.area = payload.area

    _record_audit(
        db,
        actor_user_id=current_user.id,
        action="user.profile_updated",
        resource_type="user",
        resource_id=current_user.id,
    )
    db.commit()
    db.refresh(current_user)
    return UserOut.model_validate(current_user)
