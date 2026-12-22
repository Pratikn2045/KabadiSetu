"""Secure CLI utility to bootstrap the first authorised Admin account.

Usage (from ``KabadiSetu/backend``):
    ..\\venv\\Scripts\\python.exe -m app.cli.bootstrap_admin

Safety properties:
- CLI-only; never exposed as an HTTP API route or public registration option.
- Zero hardcoded credentials, default passwords, or auto-generated secret defaults.
- Uses existing PBKDF2-HMAC-SHA256 hashing utility (``hash_password``).
- Displays safe target database name (without credentials) and requires explicit
  typed ``CONFIRM`` acknowledgement before writing inside a transaction.
- Refuses to overwrite existing users, duplicate emails, or create another Admin
  if an Admin already exists.
"""

from __future__ import annotations

import getpass
import sys
from pathlib import Path
from typing import Callable, Optional

from sqlalchemy.engine.url import make_url
from sqlalchemy.orm import Session

BACKEND_DIR = Path(__file__).resolve().parents[2]
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

from app.core.config import normalize_database_url, settings  # noqa: E402
from app.core.security import hash_password  # noqa: E402
from app.db.session import SessionLocal  # noqa: E402
from app.models.user import AuditLog, User, UserRole  # noqa: E402
from app.schemas.auth import normalize_email  # noqa: E402


class BootstrapAdminError(RuntimeError):
    """Raised when Admin bootstrap preconditions or validations fail."""


def describe_target_database(database_url: str | None = None) -> tuple[str, str]:
    """Return ``(dialect, database_name)`` without exposing user/password."""
    raw = normalize_database_url(database_url or settings.DATABASE_URL)
    parsed = make_url(raw)
    dialect = parsed.get_backend_name() or "unknown"
    db_name = parsed.database or raw
    return dialect, db_name


def validate_admin_inputs(full_name: str, email: str, password: str) -> tuple[str, str]:
    """Validate name, email, and password using existing auth schema constraints."""
    cleaned_name = (full_name or "").strip()
    if len(cleaned_name) < 2 or len(cleaned_name) > 120:
        raise BootstrapAdminError("Admin full name must be between 2 and 120 characters.")

    cleaned_email = normalize_email(email)
    if (
        not cleaned_email
        or len(cleaned_email) > 255
        or "@" not in cleaned_email
        or "." not in cleaned_email.split("@")[-1]
    ):
        raise BootstrapAdminError("Please enter a valid Admin email address.")

    if not password or len(password) < 8 or len(password) > 128:
        raise BootstrapAdminError("Admin password must be between 8 and 128 characters.")

    return cleaned_name, cleaned_email


def bootstrap_initial_admin(
    db: Session,
    *,
    full_name: str,
    email: str,
    password: str,
) -> User:
    """Create the initial Admin user inside a transaction if no Admin or conflicting email exists."""
    existing_admin = (
        db.query(User).filter(User.role == UserRole.admin.value).first()
    )
    if existing_admin is not None:
        raise BootstrapAdminError(
            "An Admin account already exists in this database. Refusing duplicate Admin bootstrap."
        )

    cleaned_name, cleaned_email = validate_admin_inputs(full_name, email, password)

    existing_user = db.query(User).filter(User.email == cleaned_email).first()
    if existing_user is not None:
        raise BootstrapAdminError(
            f"A user account with email '{cleaned_email}' already exists (role={existing_user.role}). Refusing to overwrite."
        )

    admin_user = User(
        full_name=cleaned_name,
        email=cleaned_email,
        phone=None,
        password_hash=hash_password(password),
        role=UserRole.admin.value,
        is_active=True,
        is_verified=True,
    )
    db.add(admin_user)
    db.flush()

    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="admin.bootstrapped",
            resource_type="user",
            resource_id=admin_user.id,
            detail="initial_cli_bootstrap",
        )
    )
    db.commit()
    db.refresh(admin_user)
    return admin_user


def run_interactive_bootstrap(
    *,
    db_factory: Callable[[], Session] = SessionLocal,
    database_url: Optional[str] = None,
    input_fn: Callable[[str], str] = input,
    secret_input_fn: Callable[[str], str] = getpass.getpass,
    output_fn: Callable[[str], None] = print,
) -> int:
    """Run interactive CLI Admin bootstrap with explicit confirmation."""
    dialect, db_name = describe_target_database(database_url)
    output_fn(f"KabadiSetu Initial Admin Bootstrap")
    output_fn(f"Target database: {db_name} (dialect: {dialect})")

    db = db_factory()
    try:
        existing_admin = (
            db.query(User).filter(User.role == UserRole.admin.value).first()
        )
        if existing_admin is not None:
            output_fn(
                f"ABORTED: An Admin account already exists ({existing_admin.email or existing_admin.id}). No changes made."
            )
            return 1

        full_name = input_fn("Admin full name: ")
        email = input_fn("Admin email: ")
        password = secret_input_fn("Admin password (min 8 chars, hidden): ")
        confirm_password = secret_input_fn("Confirm password (hidden): ")
        if password != confirm_password:
            output_fn("ABORTED: Passwords do not match. No changes made.")
            return 1

        cleaned_name, cleaned_email = validate_admin_inputs(full_name, email, password)
        existing_user = db.query(User).filter(User.email == cleaned_email).first()
        if existing_user is not None:
            output_fn(
                f"ABORTED: Email '{cleaned_email}' already belongs to an existing account. No changes made."
            )
            return 1

        output_fn("")
        output_fn("Review before writing:")
        output_fn(f"  Target Database : {db_name}")
        output_fn(f"  Full Name       : {cleaned_name}")
        output_fn(f"  Email           : {cleaned_email}")
        output_fn("  Role            : admin (is_active=true, is_verified=true)")
        ack = input_fn("Type CONFIRM to create this Admin account: ")
        if ack.strip() != "CONFIRM":
            output_fn("ABORTED: Confirmation not received. No changes made.")
            return 1

        admin_user = bootstrap_initial_admin(
            db,
            full_name=cleaned_name,
            email=cleaned_email,
            password=password,
        )
        output_fn(
            f"SUCCESS: Initial Admin created (id={admin_user.id}, email={admin_user.email}, role={admin_user.role})."
        )
        return 0
    except BootstrapAdminError as exc:
        db.rollback()
        output_fn(f"ABORTED: {exc}")
        return 1
    except Exception as exc:
        db.rollback()
        output_fn(f"FAILED: {exc}")
        return 1
    finally:
        db.close()


def main() -> int:
    return run_interactive_bootstrap()


if __name__ == "__main__":
    raise SystemExit(main())
