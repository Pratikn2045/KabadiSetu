"""Automated tests for secure initial Admin CLI bootstrap and role boundaries."""

from __future__ import annotations

import os
import sys
from pathlib import Path
from typing import Generator

import pytest
from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

BACKEND_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = BACKEND_DIR.parent
for p in (str(BACKEND_DIR), str(REPO_ROOT)):
    if p not in sys.path:
        sys.path.insert(0, p)

os.environ.setdefault("DATABASE_URL", "sqlite:///./test_bootstrap_placeholder.db")
os.environ.setdefault("ALLOW_SQLITE_DEV", "true")

from app.cli.bootstrap_admin import (  # noqa: E402
    BootstrapAdminError,
    bootstrap_initial_admin,
    describe_target_database,
    run_interactive_bootstrap,
)
from app.core.rate_limit import rate_limiter  # noqa: E402
from app.core.security import hash_password, verify_password  # noqa: E402
from app.db.session import Base, get_db  # noqa: E402
from app.main import app  # noqa: E402
from app.models.user import AuditLog, User, UserRole  # noqa: E402


@pytest.fixture()
def test_db_and_client(
    tmp_path: Path,
) -> Generator[tuple[sessionmaker, TestClient, str], None, None]:
    rate_limiter.reset()
    db_file = tmp_path / "admin_bootstrap.db"
    db_url = f"sqlite:///{db_file}"
    engine = create_engine(db_url, connect_args={"check_same_thread": False})
    SessionFactory = sessionmaker(bind=engine, autocommit=False, autoflush=False)
    Base.metadata.create_all(bind=engine)

    def _override_db() -> Generator[Session, None, None]:
        db = SessionFactory()
        try:
            yield db
        finally:
            db.close()

    app.dependency_overrides[get_db] = _override_db
    with TestClient(app) as client:
        yield SessionFactory, client, db_url
    app.dependency_overrides.clear()
    engine.dispose()


def test_describe_target_database_never_exposes_credentials():
    dialect, db_name = describe_target_database(
        "postgresql+psycopg2://kabadisetu_user:SuperSecretPass@localhost:5432/kabadisetu_app"
    )
    assert dialect == "postgresql"
    assert db_name == "kabadisetu_app"
    assert "SuperSecretPass" not in db_name


def test_successful_first_admin_bootstrap_hashing_and_login(test_db_and_client):
    SessionFactory, client, db_url = test_db_and_client

    prompts = iter(["Primary Admin", "admin.ops@kabadisetu.in", "CONFIRM"])
    secrets_iter = iter(["StrongAdminPass!99", "StrongAdminPass!99"])
    outputs: list[str] = []

    exit_code = run_interactive_bootstrap(
        db_factory=SessionFactory,
        database_url=db_url,
        input_fn=lambda _: next(prompts),
        secret_input_fn=lambda _: next(secrets_iter),
        output_fn=outputs.append,
    )
    assert exit_code == 0
    combined = "\n".join(outputs)
    assert "Target database:" in combined
    assert "StrongAdminPass!99" not in combined

    with SessionFactory() as db:
        admin = db.query(User).filter(User.email == "admin.ops@kabadisetu.in").first()
        assert admin is not None
        assert admin.role == UserRole.admin.value
        assert admin.is_active is True
        assert admin.is_verified is True
        assert admin.password_hash != "StrongAdminPass!99"
        assert admin.password_hash.startswith("pbkdf2_sha256$")
        assert verify_password("StrongAdminPass!99", admin.password_hash) is True
        audit = db.query(AuditLog).filter(AuditLog.action == "admin.bootstrapped").first()
        assert audit is not None

    # Verify Admin can authenticate via production login API & receives role=admin
    login_resp = client.post(
        "/api/v1/auth/login",
        json={"identifier": "admin.ops@kabadisetu.in", "password": "StrongAdminPass!99"},
    )
    assert login_resp.status_code == 200
    data = login_resp.json()
    assert data["user"]["role"] == "admin"
    assert data["user"]["email"] == "admin.ops@kabadisetu.in"

    # Repeated bootstrap refuses without modifying the existing Admin
    outputs_repeat: list[str] = []
    repeat_code = run_interactive_bootstrap(
        db_factory=SessionFactory,
        database_url=db_url,
        input_fn=lambda _: "should-not-prompt",
        secret_input_fn=lambda _: "should-not-prompt",
        output_fn=outputs_repeat.append,
    )
    assert repeat_code == 1
    assert any("already exists" in line for line in outputs_repeat)


def test_bootstrap_protects_existing_users_and_blocks_public_promotion(test_db_and_client):
    SessionFactory, client, db_url = test_db_and_client

    with SessionFactory() as db:
        existing_household = User(
            full_name="Existing User",
            email="user@kabadisetu.in",
            password_hash=hash_password("HouseholdPass1!"),
            role=UserRole.household.value,
            is_active=True,
            is_verified=False,
        )
        db.add(existing_household)
        db.commit()

        # Refuses overwriting existing user with same email
        with pytest.raises(BootstrapAdminError, match="already exists"):
            bootstrap_initial_admin(
                db,
                full_name="Attempt Admin",
                email="user@kabadisetu.in",
                password="KabadiAdminPassphrase123!",
            )
        db.rollback()
        kept = db.query(User).filter(User.email == "user@kabadisetu.in").first()
        assert kept is not None
        assert kept.role == UserRole.household.value

    # Confirmation refusal writes nothing
    prompts = iter(["Cancel Admin", "cancel@kabadisetu.in", "NO"])
    secrets_iter = iter(["KabadiValidPassphrase2026!", "KabadiValidPassphrase2026!"])
    abort_code = run_interactive_bootstrap(
        db_factory=SessionFactory,
        database_url=db_url,
        input_fn=lambda _: next(prompts),
        secret_input_fn=lambda _: next(secrets_iter),
        output_fn=lambda _: None,
    )
    assert abort_code == 1
    with SessionFactory() as db:
        assert db.query(User).filter(User.role == UserRole.admin.value).count() == 0

    # Public /register must reject admin role; ordinary users cannot promote themselves via /me
    reg_admin = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Rogue Admin",
            "email": "rogue@kabadisetu.in",
            "password": "KabadiPassphrase2026!",
            "role": "admin",
        },
    )
    assert reg_admin.status_code == 422

    hh_login = client.post(
        "/api/v1/auth/login",
        json={"identifier": "user@kabadisetu.in", "password": "HouseholdPass1!"},
    )
    hh_token = hh_login.json()["access_token"]
    patch_me = client.patch(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {hh_token}"},
        json={"full_name": "Updated Citizen", "role": "admin"},
    )
    assert patch_me.status_code == 200
    assert patch_me.json()["role"] == "household"
