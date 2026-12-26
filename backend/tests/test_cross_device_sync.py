"""Phase 8 Cross-Device Synchronization & End-to-End Two-Client Persistence Tests.

Exercises all 10 required cross-device synchronization flows across separate QA
accounts (Household, Collector, Recycler, Admin) using distinct HTTP client
sessions simulating Android mobile and Desktop Chrome sharing one backend & DB.
"""

from __future__ import annotations

import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Generator

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.orm import Session, sessionmaker

BACKEND_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = BACKEND_DIR.parent
for p in (str(BACKEND_DIR), str(REPO_ROOT)):
    if p not in sys.path:
        sys.path.insert(0, p)

from app.core.rate_limit import rate_limiter  # noqa: E402
from app.core.security import hash_password  # noqa: E402
from app.db.session import Base, configure_engine, get_db  # noqa: E402
from app.main import app  # noqa: E402
from app.models.user import User, UserRole  # noqa: E402


@pytest.fixture()
def sync_env(
    tmp_path: Path,
) -> Generator[tuple[str, sessionmaker], None, None]:
    rate_limiter.reset()
    db_path = tmp_path / "cross_device_sync.db"
    db_url = f"sqlite:///{db_path.as_posix()}"
    test_engine = configure_engine(db_url)
    TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=test_engine)
    Base.metadata.create_all(bind=test_engine)

    def _override_db() -> Generator[Session, None, None]:
        db = TestingSessionLocal()
        try:
            yield db
        finally:
            db.close()

    app.dependency_overrides[get_db] = _override_db
    try:
        yield db_url, TestingSessionLocal
    finally:
        app.dependency_overrides.clear()
        rate_limiter.reset()
        test_engine.dispose()


def _hdr(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def test_cross_device_ten_point_synchronization_and_restart_persistence(
    sync_env: tuple[str, sessionmaker],
) -> None:
    _, session_factory = sync_env

    # Create distinct QA accounts (never client role-switching)
    with session_factory() as db:
        admin = User(
            full_name="QA Sync Admin",
            email="qa.sync.admin@example.com",
            password_hash=hash_password("KabadiPassword2026!"),
            role=UserRole.admin.value,
            city="Pune",
            is_active=True,
            is_verified=True,
        )
        db.add(admin)
        db.commit()

    with TestClient(app) as mobile_client, TestClient(app) as desktop_client:
        hh = mobile_client.post(
            "/api/v1/auth/register",
            json={
                "full_name": "QA Sync Household",
                "email": "qa.sync.hh@example.com",
                "password": "KabadiPassword2026!",
                "role": "household",
                "city": "Pune",
                "area": "Kothrud",
            },
        )
        assert hh.status_code == 201, hh.text
        hh_tok = hh.json()["access_token"]

        col = desktop_client.post(
            "/api/v1/auth/register",
            json={
                "full_name": "QA Sync Collector",
                "phone": "+919876500112",
                "password": "KabadiPassword2026!",
                "role": "kabadiwala",
                "collector_subtype": "door_to_door",
                "city": "Pune",
                "area": "Kothrud",
            },
        )
        assert col.status_code == 201, col.text
        col_tok = col.json()["access_token"]

        rec = desktop_client.post(
            "/api/v1/auth/register",
            json={
                "full_name": "QA Sync Recycler",
                "email": "qa.sync.rec@example.com",
                "password": "KabadiPassword2026!",
                "role": "recycler",
                "city": "Pune",
                "area": "Bhosari",
            },
        )
        assert rec.status_code == 201, rec.text
        rec_tok = rec.json()["access_token"]

        adm = desktop_client.post(
            "/api/v1/auth/login",
            json={"identifier": "qa.sync.admin@example.com", "password": "KabadiPassword2026!"},
        )
        assert adm.status_code == 200, adm.text
        adm_tok = adm.json()["access_token"]

        # 1. Household publishes listing on mobile; Collector sees it on desktop
        lst = mobile_client.post(
            "/api/v1/listings",
            headers=_hdr(hh_tok),
            json={
                "title": "Clean PET Bottles Lot",
                "category": "plastic",
                "estimated_weight_kg": 12.5,
                "condition": "clean",
                "city": "Pune",
                "area": "Kothrud",
                "address_line": "Flat 7, Paud Road",
                "latitude": 18.5074,
                "longitude": 73.8077,
                "status": "open",
            },
        )
        assert lst.status_code == 201, lst.text
        lst_id = lst.json()["id"]

        col_listings = desktop_client.get("/api/v1/listings", headers=_hdr(col_tok))
        assert col_listings.status_code == 200
        assert any(item["id"] == lst_id for item in col_listings.json())
        assert desktop_client.get("/api/v1/listings", headers=_hdr(rec_tok)).status_code == 403

        # 2. Collector submits offer on desktop; Household sees it on mobile
        off = desktop_client.post(
            "/api/v1/offers",
            headers=_hdr(col_tok),
            json={
                "listing_id": lst_id,
                "offered_rate_per_kg": 22.0,
                "proposed_pickup_window": "10:00 AM - 12:00 PM",
                "message": "Can pick up today",
            },
        )
        assert off.status_code == 201, off.text
        off_id = off.json()["id"]

        hh_offers = mobile_client.get("/api/v1/offers", headers=_hdr(hh_tok))
        assert hh_offers.status_code == 200
        assert any(o["id"] == off_id for o in hh_offers.json())

        # 3. Household accepts offer; Collector sees assigned pickup
        acc = mobile_client.post(f"/api/v1/offers/{off_id}/accept", headers=_hdr(hh_tok))
        assert acc.status_code == 200, acc.text
        col_pickups = desktop_client.get("/api/v1/pickups", headers=_hdr(col_tok))
        assert col_pickups.status_code == 200
        pickup_id = col_pickups.json()[0]["id"]

        # 4. Pickup and final weighment updates are visible on both devices
        col_comp = desktop_client.post(
            f"/api/v1/pickups/{pickup_id}/complete",
            headers=_hdr(col_tok),
            json={"actual_weight_kg": 13.0, "rate_per_kg": 22.0},
        )
        assert col_comp.status_code == 200, col_comp.text
        col_pickup = col_comp.json()
        assert col_pickup["status"] == "collected"
        tx_id = col_pickup["transaction"]["id"]

        hh_pickups = mobile_client.get("/api/v1/pickups", headers=_hdr(hh_tok)).json()
        assert any(p["id"] == pickup_id and p["status"] == "collected" for p in hh_pickups)

        # 5. Payment & receipt status reflected for both counterparties
        pay = desktop_client.post(
            "/api/v1/payments/orders",
            headers=_hdr(col_tok),
            json={
                "settlement_type": "pickup_transaction",
                "transaction_id": tx_id,
                "payment_method": "direct_upi",
                "external_reference": "UTR-QA-998877",
            },
        )
        assert pay.status_code == 201, pay.text
        ord_id = pay.json()["id"]
        assert pay.json()["payer_role"] == "kabadiwala"
        assert pay.json()["payee_role"] == "household"

        conf = mobile_client.post(
            f"/api/v1/payments/orders/{ord_id}/confirm-manual",
            headers=_hdr(hh_tok),
            json={"confirmed_reference": "UTR-QA-998877"},
        )
        assert conf.status_code == 200, conf.text
        assert conf.json()["payment_status"] == "counterparty_confirmed"

        hh_handover = mobile_client.post(
            f"/api/v1/pickups/{pickup_id}/confirm-handover",
            headers=_hdr(hh_tok),
            json={},
        )
        assert hh_handover.status_code == 200, hh_handover.text
        assert hh_handover.json()["status"] == "completed"

        hh_receipt = mobile_client.post(
            f"/api/v1/receipts/payment/transaction/{tx_id}",
            headers=_hdr(hh_tok),
        )
        assert hh_receipt.status_code == 201, hh_receipt.text
        col_receipts = desktop_client.get("/api/v1/receipts", headers=_hdr(col_tok)).json()
        assert any(r["receipt_code"] == hh_receipt.json()["receipt_code"] for r in col_receipts)

        # 6-8. Collector creates Recycler auction; Admin verification unlocks Recycler access & bid
        prof = desktop_client.put(
            "/api/v1/recyclers/me",
            headers=_hdr(rec_tok),
            json={
                "facility_name": "QA Pune Mill",
                "city": "Pune",
                "accepted_categories": ["plastic"],
                "license_number": "MPCB-QA-01",
            },
        )
        assert prof.status_code == 200
        prof_id = prof.json()["id"]

        inv = desktop_client.post(
            "/api/v1/collector/business/inventory",
            headers=_hdr(col_tok),
            json={
                "material_category": "plastic",
                "quantity": "30.000",
                "unit": "kg",
                "acquisition_source": "opening_stock",
            },
        )
        assert inv.status_code == 201
        closes_at = (datetime.now(timezone.utc) + timedelta(hours=6)).isoformat()
        col_auc = desktop_client.post(
            "/api/v1/auctions",
            headers=_hdr(col_tok),
            json={
                "auction_kind": "individual",
                "collector_inventory_item_id": inv.json()["id"],
                "reserve_price_total": "600.00",
                "city": "Pune",
                "closes_at": closes_at,
                "open_immediately": True,
            },
        )
        assert col_auc.status_code == 201
        col_auc_id = col_auc.json()["id"]

        # Unverified recycler cannot see or bid yet
        assert desktop_client.get("/api/v1/auctions", headers=_hdr(rec_tok)).json() == []
        assert desktop_client.post(
            f"/api/v1/auctions/{col_auc_id}/bids",
            headers=_hdr(rec_tok),
            json={"bid_amount_total": "750.00"},
        ).status_code == 403

        # Admin verifies Recycler -> immediately reflected in Recycler access & bid
        assert desktop_client.post(
            f"/api/v1/recyclers/{prof_id}/verify",
            headers=_hdr(adm_tok),
            json={"verification_status": "verified", "admin_remarks": "QA Verified"},
        ).status_code == 200

        rec_market = desktop_client.get("/api/v1/auctions", headers=_hdr(rec_tok)).json()
        assert any(a["id"] == col_auc_id for a in rec_market)
        bid = desktop_client.post(
            f"/api/v1/auctions/{col_auc_id}/bids",
            headers=_hdr(rec_tok),
            json={"bid_amount_total": "750.00"},
        )
        assert bid.status_code == 200
        col_view = desktop_client.get(f"/api/v1/auctions/{col_auc_id}", headers=_hdr(col_tok)).json()
        assert col_view["bid_count"] == 1

        # 9. Notifications appear for appropriate users
        rec_notifs = desktop_client.get("/api/v1/notifications", headers=_hdr(rec_tok)).json()
        assert any(n["event_type"] == "recycler.verification_verified" for n in rec_notifs["items"])
        hh_notifs = mobile_client.get("/api/v1/notifications", headers=_hdr(hh_tok)).json()
        assert len(hh_notifs["items"]) >= 1

    # 10. Reopening clients / fresh login sessions preserves all persisted records
    with TestClient(app) as reopened_client:
        col_login = reopened_client.post(
            "/api/v1/auth/login",
            json={"identifier": "+919876500112", "password": "KabadiPassword2026!"},
        )
        assert col_login.status_code == 200
        fresh_col_tok = col_login.json()["access_token"]
        persisted_auctions = reopened_client.get(
            "/api/v1/auctions",
            headers=_hdr(fresh_col_tok),
            params={"mine_only": True},
        ).json()
        assert any(a["id"] == col_auc_id and a["bid_count"] == 1 for a in persisted_auctions)
