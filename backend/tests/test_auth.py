"""Tests for JWT authentication, PBKDF2 passwords, refresh rotation, and server-side RBAC."""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Generator

import jwt
import pytest
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

from app.core.config import settings
from app.core.security import hash_password
from app.db.session import Base, build_engine, get_db
from app.main import app
from app.models.user import RefreshToken, User, UserRole


@pytest.fixture()
def auth_client(tmp_path: Path) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    """Provides a TestClient backed by an isolated temporary SQLite database."""
    db_path = tmp_path / "auth_test.db"
    test_engine = build_engine(f"sqlite:///{db_path.as_posix()}")
    TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=test_engine)
    Base.metadata.create_all(bind=test_engine)

    def _override_get_db() -> Generator[Session, None, None]:
        db = TestingSessionLocal()
        try:
            yield db
        finally:
            db.close()

    app.dependency_overrides[get_db] = _override_get_db
    try:
        with TestClient(app) as client:
            yield client, TestingSessionLocal
    finally:
        app.dependency_overrides.clear()
        test_engine.dispose()


def test_register_roles_and_validation(auth_client: tuple[TestClient, sessionmaker]):
    client, session_factory = auth_client

    # Register household with email
    resp = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Aarav Sharma",
            "email": "Aarav@Example.com",
            "password": "KabadiPassphrase2026!",
            "role": "household",
            "city": "Pune",
            "area": "Kothrud",
        },
    )
    assert resp.status_code == 201
    data = resp.json()
    assert data["token_type"] == "bearer"
    assert data["access_token"]
    assert data["refresh_token"]
    assert data["user"]["email"] == "aarav@example.com"
    assert data["user"]["role"] == "household"
    assert "password_hash" not in data["user"]

    # Verify password stored as PBKDF2 hash (not plaintext)
    with session_factory() as db:
        user = db.query(User).filter(User.email == "aarav@example.com").one()
        assert user.password_hash.startswith("pbkdf2_sha256$310000$")

    # Duplicate email -> 409
    dup_resp = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Duplicate User",
            "email": "aarav@example.com",
            "password": "KabadiPassphrase2026!",
            "role": "household",
        },
    )
    assert dup_resp.status_code == 409

    # Register kabadiwala with phone only
    k_resp = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Raju Collector",
            "phone": "+91 98765 43210",
            "password": "KabadiPassphrase2026!",
            "role": "kabadiwala",
        },
    )
    assert k_resp.status_code == 201
    assert k_resp.json()["user"]["phone"] == "+919876543210"
    assert k_resp.json()["user"]["role"] == "kabadiwala"

    # Admin self-registration blocked
    admin_resp = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Fake Admin",
            "email": "admin@example.com",
            "password": "KabadiPassphrase2026!",
            "role": "admin",
        },
    )
    assert admin_resp.status_code == 422

    # Missing email and phone rejected
    no_contact_resp = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "No Contact",
            "password": "KabadiPassphrase2026!",
            "role": "recycler",
        },
    )
    assert no_contact_resp.status_code == 422


def test_login_me_and_profile_update(auth_client: tuple[TestClient, sessionmaker]):
    client, session_factory = auth_client

    client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Priya Patel",
            "email": "priya@example.com",
            "phone": "9811122233",
            "password": "KabadiStrongPassphrase99",
            "role": "recycler",
            "city": "Ahmedabad",
        },
    )

    # Wrong password -> 401
    bad_login = client.post(
        "/api/v1/auth/login",
        json={"identifier": "priya@example.com", "password": "wrong"},
    )
    assert bad_login.status_code == 401

    # Login by phone -> 200
    phone_login = client.post(
        "/api/v1/auth/login",
        json={"identifier": "9811122233", "password": "KabadiStrongPassphrase99"},
    )
    assert phone_login.status_code == 200
    access_token = phone_login.json()["access_token"]

    # Unauthenticated /me -> 401
    assert client.get("/api/v1/auth/me").status_code == 401

    # Authenticated /me -> 200
    me_resp = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {access_token}"},
    )
    assert me_resp.status_code == 200
    assert me_resp.json()["role"] == "recycler"

    # Update profile
    patch_resp = client.patch(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {access_token}"},
        json={"full_name": "Priya Green Industries", "area": "Navrangpura"},
    )
    assert patch_resp.status_code == 200
    assert patch_resp.json()["full_name"] == "Priya Green Industries"
    assert patch_resp.json()["area"] == "Navrangpura"

    # Deactivated account rejected
    with session_factory() as db:
        user = db.query(User).filter(User.email == "priya@example.com").one()
        user.is_active = False
        db.commit()

    deactivated_me = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {access_token}"},
    )
    assert deactivated_me.status_code == 403


def test_refresh_rotation_reuse_detection_and_logout(
    auth_client: tuple[TestClient, sessionmaker],
):
    client, _ = auth_client

    reg = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Token Tester",
            "email": "tokens@example.com",
            "password": "KabadiPassphrase2026!",
            "role": "household",
        },
    ).json()
    refresh_1 = reg["refresh_token"]

    # Passing refresh token as Bearer to /me must fail
    wrong_type = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {refresh_1}"},
    )
    assert wrong_type.status_code == 401

    # Expired access token must fail
    expired_token = jwt.encode(
        {
            "sub": reg["user"]["id"],
            "role": "household",
            "type": "access",
            "exp": int((datetime.now(timezone.utc) - timedelta(minutes=5)).timestamp()),
        },
        settings.SECRET_KEY,
        algorithm=settings.JWT_ALGORITHM,
    )
    assert (
        client.get(
            "/api/v1/auth/me",
            headers={"Authorization": f"Bearer {expired_token}"},
        ).status_code
        == 401
    )

    # Rotate refresh_1 -> refresh_2
    rot = client.post("/api/v1/auth/refresh", json={"refresh_token": refresh_1})
    assert rot.status_code == 200
    refresh_2 = rot.json()["refresh_token"]
    assert refresh_2 != refresh_1

    # Reusing revoked refresh_1 fails AND revokes active refresh_2 (reuse detection)
    reuse = client.post("/api/v1/auth/refresh", json={"refresh_token": refresh_1})
    assert reuse.status_code == 401

    after_reuse = client.post("/api/v1/auth/refresh", json={"refresh_token": refresh_2})
    assert after_reuse.status_code == 401

    # Fresh login + logout revokes token
    login_data = client.post(
        "/api/v1/auth/login",
        json={"identifier": "tokens@example.com", "password": "KabadiPassphrase2026!"},
    ).json()
    refresh_3 = login_data["refresh_token"]

    out_resp = client.post("/api/v1/auth/logout", json={"refresh_token": refresh_3})
    assert out_resp.status_code == 200

    after_logout = client.post("/api/v1/auth/refresh", json={"refresh_token": refresh_3})
    assert after_logout.status_code == 401


def test_server_side_rbac_enforcement(auth_client: tuple[TestClient, sessionmaker]):
    client, session_factory = auth_client

    household_data = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Household User",
            "email": "house@example.com",
            "password": "KabadiPassphrase2026!",
            "role": "household",
        },
    ).json()

    # Non-admin role gets 403 on admin endpoints
    forbidden = client.get(
        "/api/v1/admin/users",
        headers={"Authorization": f"Bearer {household_data['access_token']}"},
    )
    assert forbidden.status_code == 403

    # Seed an admin account directly in DB (cannot self-register)
    with session_factory() as db:
        admin_user = User(
            email="sysadmin@kabadisetu.in",
            full_name="System Admin",
            password_hash=hash_password("AdminSecret123!"),
            role=UserRole.admin.value,
            is_active=True,
            is_verified=True,
        )
        db.add(admin_user)
        db.commit()

    admin_login = client.post(
        "/api/v1/auth/login",
        json={"identifier": "sysadmin@kabadisetu.in", "password": "AdminSecret123!"},
    )
    assert admin_login.status_code == 200
    admin_token = admin_login.json()["access_token"]

    users_resp = client.get(
        "/api/v1/admin/users",
        headers={"Authorization": f"Bearer {admin_token}"},
    )
    assert users_resp.status_code == 200
    users = users_resp.json()
    assert len(users) == 2
    assert all("password_hash" not in u for u in users)

    logs_resp = client.get(
        "/api/v1/admin/audit-logs",
        headers={"Authorization": f"Bearer {admin_token}"},
    )
    assert logs_resp.status_code == 200
    assert any(log["action"] == "user.registered" for log in logs_resp.json())
