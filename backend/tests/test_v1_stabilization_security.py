"""Security, Collector-mediation, and Recycler verification regression tests for V1 Stabilization."""

from __future__ import annotations

import io
import sys
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Generator

import pytest
from PIL import Image
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

BACKEND_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = BACKEND_DIR.parent
for p in (str(BACKEND_DIR), str(REPO_ROOT)):
    if p not in sys.path:
        sys.path.insert(0, p)

from app.core.rate_limit import rate_limiter  # noqa: E402
from app.core.security import _totp_code_at, hash_password, hash_reset_token  # noqa: E402
from app.db.session import Base, build_engine, get_db  # noqa: E402
from app.main import app  # noqa: E402
from app.models.auction import ScrapAuction  # noqa: E402
from app.models.user import AuditLog, PasswordResetToken, User, UserRole  # noqa: E402


def _png_bytes() -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (64, 64), color=(34, 139, 34)).save(buf, format="PNG")
    return buf.getvalue()


@pytest.fixture()
def sec_env(tmp_path: Path) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    rate_limiter.reset()
    db_path = tmp_path / "v1_sec.db"
    engine = build_engine(f"sqlite:///{db_path.as_posix()}")
    TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
    Base.metadata.create_all(bind=engine)

    def _override_db() -> Generator[Session, None, None]:
        db = TestingSessionLocal()
        try:
            yield db
        finally:
            db.close()

    app.dependency_overrides[get_db] = _override_db
    try:
        with TestClient(app) as client:
            yield client, TestingSessionLocal
    finally:
        app.dependency_overrides.clear()
        engine.dispose()


def _register(
    client: TestClient,
    *,
    email: str,
    role: str,
    full_name: str,
    password: str = "solar paper brick river",
    collector_subtype: str | None = None,
) -> dict:
    payload: dict = {
        "full_name": full_name,
        "email": email,
        "password": password,
        "role": role,
        "city": "Pune",
        "area": "Kothrud",
    }
    if collector_subtype:
        payload["collector_subtype"] = collector_subtype
    resp = client.post("/api/v1/auth/register", json=payload)
    assert resp.status_code == 201, resp.text
    return resp.json()


def test_passphrase_policy_reset_tokens_and_admin_security(
    sec_env: tuple[TestClient, sessionmaker],
) -> None:
    client, session_factory = sec_env

    # Short (< 15 chars) & compromised blocklisted passwords rejected
    assert client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Short Pass",
            "email": "short@example.com",
            "password": "Password123!",
            "role": "household",
        },
    ).status_code == 422
    assert client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Blocked Pass",
            "email": "blocked@example.com",
            "password": "password12345678",
            "role": "household",
        },
    ).status_code == 422

    # Memorable multi-word lowercase passphrase >= 15 chars allowed without arbitrary symbol rules
    hh = _register(
        client,
        email="passphrase.hh@example.com",
        role="household",
        full_name="Meera Passphrase",
        password="solar paper brick river",
    )
    assert hh["user"]["role"] == "household"
    hh_hdr = {"Authorization": f"Bearer {hh['access_token']}"}

    # Collector subtype stored separately while keeping primary role='kabadiwala'
    col = _register(
        client,
        email="subtype.col@example.com",
        role="kabadiwala",
        full_name="Ramesh Aggregator",
        collector_subtype="scrap_aggregator",
    )
    assert col["user"]["role"] == "kabadiwala"
    assert col["user"]["collector_subtype"] == "scrap_aggregator"

    # Change password validates old password & enforces new 15+ char rule
    assert client.post(
        "/api/v1/auth/change-password",
        headers=hh_hdr,
        json={"current_password": "wrong passphrase here", "new_password": "green cycle bamboo tree"},
    ).status_code == 401
    assert client.post(
        "/api/v1/auth/change-password",
        headers=hh_hdr,
        json={"current_password": "solar paper brick river", "new_password": "green cycle bamboo tree"},
    ).status_code == 200
    assert client.post(
        "/api/v1/auth/login",
        json={"identifier": "passphrase.hh@example.com", "password": "green cycle bamboo tree"},
    ).status_code == 200

    # Password reset token lifecycle (single-use, invalidates old sessions)
    assert client.post(
        "/api/v1/auth/password-reset/request",
        json={"identifier": "passphrase.hh@example.com"},
    ).status_code == 200

    raw_reset = "manual_test_reset_token_secret_12345"
    with session_factory() as db:
        u = db.query(User).filter(User.email == "passphrase.hh@example.com").one()
        db.add(
            PasswordResetToken(
                user_id=u.id,
                token_hash=hash_reset_token(raw_reset),
                expires_at=datetime.now(timezone.utc) + timedelta(minutes=15),
            )
        )
        db.commit()

    assert client.post(
        "/api/v1/auth/password-reset/confirm",
        json={"token": raw_reset, "new_password": "forest cardboard bottle glass"},
    ).status_code == 200
    # Reusing same reset token must fail
    assert client.post(
        "/api/v1/auth/password-reset/confirm",
        json={"token": raw_reset, "new_password": "another passphrase value here"},
    ).status_code == 400
    assert client.post(
        "/api/v1/auth/login",
        json={"identifier": "passphrase.hh@example.com", "password": "forest cardboard bottle glass"},
    ).status_code == 200

    # Seed Admin -> cannot escalate another user to 'admin' & cannot demote self
    with session_factory() as db:
        admin_user = User(
            full_name="Security Admin",
            email="sec.admin@kabadisetu.in",
            password_hash=hash_password("copper wire aluminum tray"),
            role=UserRole.admin.value,
            is_active=True,
            is_verified=True,
        )
        db.add(admin_user)
        db.commit()
        admin_id = admin_user.id

    admin_login = client.post(
        "/api/v1/auth/login",
        json={"identifier": "sec.admin@kabadisetu.in", "password": "copper wire aluminum tray"},
    )
    assert admin_login.status_code == 200
    a_hdr = {"Authorization": f"Bearer {admin_login.json()['access_token']}"}

    # Privilege escalation to admin blocked (403)
    assert client.patch(
        f"/api/v1/admin/users/{col['user']['id']}/role",
        headers=a_hdr,
        json={"role": "admin", "reason": "Unauthorized escalation"},
    ).status_code == 403

    # Self role change blocked (409)
    assert client.patch(
        f"/api/v1/admin/users/{admin_id}/role",
        headers=a_hdr,
        json={"role": "household", "reason": "Self change"},
    ).status_code in (403, 409)

    # Valid role correction logs audit detail with reason
    corr = client.patch(
        f"/api/v1/admin/users/{hh['user']['id']}/role",
        headers=a_hdr,
        json={"role": "kabadiwala", "reason": "Verified collector onboarding"},
    )
    assert corr.status_code == 200
    with session_factory() as db:
        logs = db.query(AuditLog).filter(AuditLog.action == "admin.user_role_updated").all()
        assert any("Verified collector onboarding" in (l.detail or "") for l in logs)

    # Admin TOTP MFA setup + verify + enforcement at login
    mfa_setup = client.post("/api/v1/auth/admin/mfa/setup", headers=a_hdr)
    assert mfa_setup.status_code == 200
    secret = mfa_setup.json()["secret"]
    code = _totp_code_at(secret, int(time.time()) // 30)
    assert client.post(
        "/api/v1/auth/admin/mfa/verify",
        headers=a_hdr,
        json={"code": code},
    ).json()["mfa_enabled"] is True

    # Without mfa_code -> 401; with valid mfa_code -> 200
    assert client.post(
        "/api/v1/auth/login",
        json={"identifier": "sec.admin@kabadisetu.in", "password": "copper wire aluminum tray"},
    ).status_code == 401
    assert client.post(
        "/api/v1/auth/login",
        json={
            "identifier": "sec.admin@kabadisetu.in",
            "password": "copper wire aluminum tray",
            "mfa_code": code,
        },
    ).status_code == 200


def test_collector_mediated_marketplace_and_recycler_verification_lifecycle(
    sec_env: tuple[TestClient, sessionmaker],
) -> None:
    client, session_factory = sec_env

    hh = _register(client, email="med.hh@example.com", role="household", full_name="Sunita Home")
    col = _register(client, email="med.col@example.com", role="kabadiwala", full_name="Vikram Collector")
    col2 = _register(client, email="med.col2@example.com", role="kabadiwala", full_name="Suresh Collector")
    rec = _register(client, email="med.rec@example.com", role="recycler", full_name="Deccan Recycling Plant")
    with session_factory() as db:
        db.add(
            User(
                full_name="Gov Admin",
                email="gov.admin@kabadisetu.in",
                password_hash=hash_password("steel bottle metal recovery"),
                role=UserRole.admin.value,
                is_active=True,
                is_verified=True,
            )
        )
        db.commit()
    a_hdr = {
        "Authorization": f"Bearer {client.post('/api/v1/auth/login', json={'identifier': 'gov.admin@kabadisetu.in', 'password': 'steel bottle metal recovery'}).json()['access_token']}"
    }
    hh_hdr = {"Authorization": f"Bearer {hh['access_token']}"}
    col_hdr = {"Authorization": f"Bearer {col['access_token']}"}
    col2_hdr = {"Authorization": f"Bearer {col2['access_token']}"}
    rec_hdr = {"Authorization": f"Bearer {rec['access_token']}"}

    # 1. Household creates listing with exact street address
    lst = client.post(
        "/api/v1/listings",
        headers=hh_hdr,
        json={
            "title": "Household Mixed Newspapers",
            "category": "paper",
            "estimated_weight_kg": 18.0,
            "condition": "clean",
            "city": "Pune",
            "area": "Kothrud",
            "address_line": "Flat 402, Secret Street 99",
        },
    )
    assert lst.status_code == 201
    lst_id = lst.json()["id"]

    # Recyclers NEVER browse raw Household listings or images
    assert client.get("/api/v1/listings", headers=rec_hdr).status_code == 403
    assert client.get(f"/api/v1/listings/{lst_id}", headers=rec_hdr).status_code == 403
    assert client.get(f"/api/v1/listings/{lst_id}/image", headers=rec_hdr).status_code == 403

    # Unassigned collector sees city/area without exact street address; Household sees own address
    col_open = client.get("/api/v1/listings", headers=col_hdr).json()
    assert col_open[0]["address_line"] is None
    assert client.get(f"/api/v1/listings/{lst_id}", headers=hh_hdr).json()["address_line"] == "Flat 402, Secret Street 99"

    # Household creates Household->Collector auction; Collector can inspect/bid, Recycler NEVER accesses or bids
    closes_at = (datetime.now(timezone.utc) + timedelta(hours=6)).isoformat()
    hh_auc = client.post(
        "/api/v1/auctions",
        headers=hh_hdr,
        json={
            "auction_kind": "individual",
            "waste_listing_id": lst_id,
            "reserve_price_total": "400.00",
            "closes_at": closes_at,
            "open_immediately": True,
        },
    )
    assert hh_auc.status_code == 201, hh_auc.text
    hh_auc_id = hh_auc.json()["id"]

    assert client.get("/api/v1/auctions", headers=rec_hdr).json() == []
    assert client.get(f"/api/v1/auctions/{hh_auc_id}", headers=rec_hdr).status_code == 403
    assert client.post(
        f"/api/v1/auctions/{hh_auc_id}/bids",
        headers=rec_hdr,
        json={"bid_amount_total": "450.00"},
    ).status_code == 403
    assert any(a["id"] == hh_auc_id for a in client.get("/api/v1/auctions", headers=col_hdr).json())
    assert client.post(
        f"/api/v1/auctions/{hh_auc_id}/bids",
        headers=col_hdr,
        json={"bid_amount_total": "450.00"},
    ).status_code == 200

    # 2. Recycler verification lifecycle: submitted -> evidence -> rejected -> resubmitted -> verified
    prof_resp = client.put(
        "/api/v1/recyclers/me",
        headers=rec_hdr,
        json={
            "facility_name": "Deccan Recycling Facility",
            "city": "Pune",
            "area": "Bhosari MIDC",
            "accepted_categories": ["paper", "plastic"],
            "license_number": "MPCB-PUNE-7788",
        },
    )
    assert prof_resp.status_code == 200
    profile_id = prof_resp.json()["id"]
    assert prof_resp.json()["verification_status"] == "submitted"
    assert prof_resp.json()["is_verified"] is False

    ev_resp = client.post(
        "/api/v1/recyclers/me/evidence",
        headers=rec_hdr,
        files={"file": ("license.png", _png_bytes(), "image/png")},
    )
    assert ev_resp.status_code == 200
    assert ev_resp.json()["has_evidence"] is True

    # Evidence document is private: other collectors/households get 403; owner and admin get 200
    assert client.get(f"/api/v1/recyclers/{profile_id}/evidence", headers=col2_hdr).status_code == 403
    assert client.get(f"/api/v1/recyclers/{profile_id}/evidence", headers=rec_hdr).status_code == 200
    assert client.get(f"/api/v1/recyclers/{profile_id}/evidence", headers=a_hdr).status_code == 200

    # Admin rejection requires remarks & preserves status
    assert client.post(
        f"/api/v1/recyclers/{profile_id}/verify",
        headers=a_hdr,
        json={"verification_status": "rejected"},
    ).status_code == 422

    rej = client.post(
        f"/api/v1/recyclers/{profile_id}/verify",
        headers=a_hdr,
        json={"verification_status": "rejected", "admin_remarks": "Upload clearer MPCB seal."},
    )
    assert rej.status_code == 200
    assert rej.json()["verification_status"] == "rejected"
    assert rej.json()["admin_remarks"] == "Upload clearer MPCB seal."

    # Recycler updates facility -> automatically resubmitted
    resub = client.put(
        "/api/v1/recyclers/me",
        headers=rec_hdr,
        json={
            "facility_name": "Deccan Recycling Facility",
            "city": "Pune",
            "area": "Bhosari MIDC",
            "accepted_categories": ["paper", "plastic"],
            "license_number": "MPCB-PUNE-7788-REV",
        },
    )
    assert resub.status_code == 200
    assert resub.json()["verification_status"] == "resubmitted"

    # Admin approves -> verified; recycler can bid on Collector auction
    ver = client.post(
        f"/api/v1/recyclers/{profile_id}/verify",
        headers=a_hdr,
        json={"verification_status": "verified", "admin_remarks": "License verified."},
    )
    assert ver.status_code == 200
    assert ver.json()["verification_status"] == "verified"
    assert ver.json()["is_verified"] is True

    # Collector auctions collector inventory lot -> verified recycler sees and bids successfully
    inv_resp = client.post(
        "/api/v1/collector/business/inventory",
        headers=col_hdr,
        json={"material_category": "paper", "quantity": "25.000", "unit": "kg", "acquisition_source": "direct_purchase"},
    )
    assert inv_resp.status_code == 201, inv_resp.text
    inv = inv_resp.json()
    col_auc = client.post(
        "/api/v1/auctions",
        headers=col_hdr,
        json={
            "auction_kind": "individual",
            "collector_inventory_item_id": inv["id"],
            "reserve_price_total": "300.00",
            "city": "Pune",
            "closes_at": closes_at,
            "open_immediately": True,
        },
    )
    assert col_auc.status_code == 201
    auc_id = col_auc.json()["id"]
    assert client.post(
        f"/api/v1/auctions/{auc_id}/bids",
        headers=rec_hdr,
        json={"bid_amount_total": "350.00"},
    ).status_code == 200

    # One-time verification persists across a second auction without repeated Admin approval or doc re-upload
    col_auc2 = client.post(
        "/api/v1/auctions",
        headers=col_hdr,
        json={
            "auction_kind": "individual",
            "title": "Second Paper Lot",
            "material_category": "paper",
            "quality": "clean",
            "quantity": "15.000",
            "unit": "kg",
            "reserve_price_total": "200.00",
            "city": "Pune",
            "closes_at": closes_at,
            "open_immediately": True,
        },
    )
    assert col_auc2.status_code == 201
    auc2_id = col_auc2.json()["id"]
    assert client.post(
        f"/api/v1/auctions/{auc2_id}/bids",
        headers=rec_hdr,
        json={"bid_amount_total": "225.00"},
    ).status_code == 200

    # Admin can suspend verification later -> blocks subsequent new auction inspection and bids
    susp = client.post(
        f"/api/v1/recyclers/{profile_id}/verify",
        headers=a_hdr,
        json={"verification_status": "suspended", "admin_remarks": "Audit hold"},
    )
    assert susp.status_code == 200
    assert susp.json()["is_verified"] is False
    assert susp.json()["verification_status"] == "suspended"

    col_auc3 = client.post(
        "/api/v1/auctions",
        headers=col_hdr,
        json={
            "auction_kind": "individual",
            "title": "Third Paper Lot",
            "material_category": "paper",
            "quality": "clean",
            "quantity": "10.000",
            "unit": "kg",
            "reserve_price_total": "150.00",
            "city": "Pune",
            "closes_at": closes_at,
            "open_immediately": True,
        },
    )
    assert col_auc3.status_code == 201
    auc3_id = col_auc3.json()["id"]
    assert client.get(f"/api/v1/auctions/{auc3_id}", headers=rec_hdr).status_code == 403
    assert client.post(
        f"/api/v1/auctions/{auc3_id}/bids",
        headers=rec_hdr,
        json={"bid_amount_total": "175.00"},
    ).status_code == 403
