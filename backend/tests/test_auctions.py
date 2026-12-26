"""Unit and integration tests for Individual & Collective Scrap Auctions (Phase 3)."""

from __future__ import annotations

import sys
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from pathlib import Path
from typing import Generator

import pytest
from sqlalchemy import select
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

BACKEND_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = BACKEND_DIR.parent
for p in (str(BACKEND_DIR), str(REPO_ROOT)):
    if p not in sys.path:
        sys.path.insert(0, p)

from app.core.rate_limit import rate_limiter  # noqa: E402
from app.db.session import Base, build_engine, get_db  # noqa: E402
from app.main import app  # noqa: E402
from app.models.recycler import RecyclerBatch, RecyclerProfile  # noqa: E402
from app.models.user import User, UserRole  # noqa: E402


@pytest.fixture()
def auction_env(tmp_path: Path) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    rate_limiter.reset()
    db_path = tmp_path / "auctions_phase3.db"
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
        rate_limiter.reset()
        engine.dispose()


def _register(
    client: TestClient,
    email: str,
    role: str,
    name: str,
    city: str = "Pune",
    area: str = "Kothrud",
) -> dict:
    resp = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": name,
            "email": email,
            "password": "KabadiPassphrase2026!",
            "role": role,
            "city": city,
            "area": area,
        },
    )
    assert resp.status_code == 201, resp.text
    return resp.json()


def _hdr(auth_payload: dict) -> dict:
    return {"Authorization": f"Bearer {auth_payload['access_token']}"}


def _create_admin(session_factory: sessionmaker, email: str = "auc.admin@example.com") -> str:
    from app.core.security import hash_password

    with session_factory() as db:
        admin = User(
            full_name="Auction Admin",
            email=email,
            password_hash=hash_password("KabadiPassphrase2026!"),
            role=UserRole.admin.value,
            city="Pune",
            area="Kothrud",
            is_active=True,
        )
        db.add(admin)
        db.commit()
        return email


def _login(client: TestClient, email: str) -> dict:
    resp = client.post(
        "/api/v1/auth/login",
        json={"identifier": email, "password": "KabadiPassphrase2026!"},
    )
    assert resp.status_code == 200, resp.text
    return resp.json()


def _set_recycler_profile(
    session_factory: sessionmaker,
    user_id: str,
    facility_name: str,
    city: str = "Pune",
    categories_json: str = '["plastic", "paper"]',
    is_verified: bool = True,
) -> None:
    with session_factory() as db:
        profile = db.scalar(
            select(RecyclerProfile).where(RecyclerProfile.user_id == user_id)
        )
        if profile is None:
            profile = RecyclerProfile(
                user_id=user_id,
                facility_name=facility_name,
                city=city,
                area="Industrial Zone",
                accepted_categories_json=categories_json,
                doorstep_pickup=True,
                is_verified=is_verified,
            )
            db.add(profile)
        else:
            profile.facility_name = facility_name
            profile.city = city
            profile.accepted_categories_json = categories_json
            profile.is_verified = is_verified
        db.commit()


def test_individual_auction_sealed_bidding_privacy_ties_and_lock(
    auction_env: tuple[TestClient, sessionmaker],
) -> None:
    client, session_factory = auction_env

    hh = _register(client, "hh.auc@example.com", "household", "Asha Seller")
    col = _register(client, "col.auc@example.com", "kabadiwala", "Ravi Collector")
    r_unverified = _register(client, "rec.unver@example.com", "recycler", "Unverified Plant")
    r1 = _register(client, "rec1.auc@example.com", "recycler", "GreenCycle Pune", city="Pune")
    r2 = _register(client, "rec2.auc@example.com", "recycler", "EcoSort Pune", city="Pune")
    r_wrong_city = _register(client, "rec3.auc@example.com", "recycler", "Mumbai Mill", city="Mumbai")
    admin_email = _create_admin(session_factory)
    admin = _login(client, admin_email)

    _set_recycler_profile(session_factory, r_unverified["user"]["id"], "Pending Recycler", is_verified=False)
    _set_recycler_profile(session_factory, r1["user"]["id"], "GreenCycle Plant", city="Pune", categories_json='["plastic"]', is_verified=True)
    _set_recycler_profile(session_factory, r2["user"]["id"], "EcoSort Plant", city="Pune", categories_json='["plastic", "paper"]', is_verified=True)
    _set_recycler_profile(session_factory, r_wrong_city["user"]["id"], "Mumbai Mill", city="Mumbai", categories_json='["plastic"]', is_verified=True)

    # Household creates an open waste listing (must transact via Collectors, NOT direct Recycler auctions)
    listing = client.post(
        "/api/v1/listings",
        headers=_hdr(hh),
        json={
            "title": "Clean PET Bottles Lot",
            "category": "plastic",
            "estimated_weight_kg": 40.0,
            "condition": "clean",
            "city": "Pune",
            "area": "Kothrud",
        },
    )
    assert listing.status_code == 201
    listing_id = listing.json()["id"]

    # Two-lane marketplace:
    # 1) Household auctions their open listing ONLY to eligible Collectors (Recyclers blocked)
    sources = client.get("/api/v1/auctions/eligible-sources", headers=_hdr(hh))
    assert sources.status_code == 200
    assert any(item["id"] == listing_id for item in sources.json()["listings"])
    assert client.get("/api/v1/listings", headers=_hdr(r1)).status_code == 403

    closes_at = (datetime.now(timezone.utc) + timedelta(hours=4)).isoformat()
    hh_auc_resp = client.post(
        "/api/v1/auctions",
        headers=_hdr(hh),
        json={
            "auction_kind": "individual",
            "waste_listing_id": listing_id,
            "reserve_price_total": "800.00",
            "allowed_cities": ["Pune"],
            "closes_at": closes_at,
            "open_immediately": True,
        },
    )
    assert hh_auc_resp.status_code == 201, hh_auc_resp.text
    hh_auc_id = hh_auc_resp.json()["id"]

    # Recyclers must NEVER list, inspect, or bid on Household-origin auctions
    assert all(a["id"] != hh_auc_id for a in client.get("/api/v1/auctions", headers=_hdr(r1)).json())
    assert client.get(f"/api/v1/auctions/{hh_auc_id}", headers=_hdr(r1)).status_code == 403
    assert client.post(f"/api/v1/auctions/{hh_auc_id}/bids", headers=_hdr(r1), json={"bid_amount_total": "900.00"}).status_code == 403
    assert client.post(f"/api/v1/auctions/{hh_auc_id}/bids", headers=_hdr(hh), json={"bid_amount_total": "900.00"}).status_code == 403

    # Collector sees Household auction, submits sealed bid, Household closes & awards to Collector
    assert any(a["id"] == hh_auc_id for a in client.get("/api/v1/auctions", headers=_hdr(col)).json())
    col_bid = client.post(f"/api/v1/auctions/{hh_auc_id}/bids", headers=_hdr(col), json={"bid_amount_total": "920.00"})
    assert col_bid.status_code == 200, col_bid.text
    assert col_bid.json()["recycler_profile_id"] is None
    assert client.post(f"/api/v1/auctions/{hh_auc_id}/close", headers=_hdr(hh)).status_code == 200
    hh_award = client.post(
        f"/api/v1/auctions/{hh_auc_id}/award",
        headers=_hdr(hh),
        json={"winning_bid_id": col_bid.json()["id"], "selection_note": "Awarded to collector"},
    )
    assert hh_award.status_code == 200, hh_award.text
    assert hh_award.json()["award"]["recycler_user_id"] == col["user"]["id"]
    # Household-origin payment direction is Collector -> Household
    hh_pay_init = client.post(
        "/api/v1/payments/orders",
        headers=_hdr(col),
        json={
            "settlement_type": "auction_award",
            "auction_award_id": hh_award.json()["award"]["id"],
            "payment_method": "cash",
        },
    )
    assert hh_pay_init.status_code == 201, hh_pay_init.text
    assert hh_pay_init.json()["payer_role"] == "kabadiwala"
    assert hh_pay_init.json()["payee_role"] == "household"

    # 2) Collector logs collected material lot and launches a Collector-to-Recycler auction
    lot_resp = client.post(
        "/api/v1/collector/business/inventory",
        headers=_hdr(col),
        json={
            "material_category": "plastic",
            "quantity": "40.000",
            "unit": "kg",
            "acquisition_source": "direct_purchase",
        },
    )
    assert lot_resp.status_code == 201, lot_resp.text
    lot_id = lot_resp.json()["id"]

    col_sources = client.get("/api/v1/auctions/eligible-sources", headers=_hdr(col))
    assert col_sources.status_code == 200
    assert any(item["id"] == lot_id for item in col_sources.json()["inventory_items"])

    create_resp = client.post(
        "/api/v1/auctions",
        headers=_hdr(col),
        json={
            "auction_kind": "individual",
            "collector_inventory_item_id": lot_id,
            "reserve_price_total": "1000.00",
            "allowed_cities": ["Pune"],
            "city": "Pune",
            "area": "Kothrud",
            "closes_at": closes_at,
            "open_immediately": True,
        },
    )
    assert create_resp.status_code == 201, create_resp.text
    auc = create_resp.json()
    auc_id = auc["id"]
    assert auc["status"] == "open"
    assert auc["lot_locked"] is True
    assert auc["sealed_bids_hidden"] is True
    assert auc["quantity"] == "40.000"
    assert auc["reserve_price_per_unit"] == "25.00"

    # Unverified recycler, household, wrong-city recycler, and collector self-bid rejected
    assert client.get("/api/v1/auctions", headers=_hdr(r_unverified)).json() == []
    assert client.get(f"/api/v1/auctions/{auc_id}", headers=_hdr(r_unverified)).status_code == 403
    assert client.get(f"/api/v1/auctions/{auc_id}", headers=_hdr(hh)).status_code == 403
    assert client.post(f"/api/v1/auctions/{auc_id}/bids", headers=_hdr(hh), json={"bid_amount_total": "1200.00"}).status_code == 403

    # Double auctioning the same locked inventory lot must fail (available_quantity is 0.000)
    dup_resp = client.post(
        "/api/v1/auctions",
        headers=_hdr(col),
        json={
            "auction_kind": "individual",
            "collector_inventory_item_id": lot_id,
            "quantity": "40.000",
            "reserve_price_total": "1000.00",
            "closes_at": closes_at,
        },
    )
    assert dup_resp.status_code == 409

    # Unverified recycler, non-recycler, wrong-city recycler, and below-reserve bids rejected
    assert client.post(f"/api/v1/auctions/{auc_id}/bids", headers=_hdr(r_unverified), json={"bid_amount_total": "1200.00"}).status_code == 403
    assert client.post(f"/api/v1/auctions/{auc_id}/bids", headers=_hdr(col), json={"bid_amount_total": "1200.00"}).status_code == 403
    assert client.post(f"/api/v1/auctions/{auc_id}/bids", headers=_hdr(r_wrong_city), json={"bid_amount_total": "1200.00"}).status_code == 403
    assert client.post(f"/api/v1/auctions/{auc_id}/bids", headers=_hdr(r1), json={"bid_amount_total": "900.00"}).status_code == 400

    # R1 and R2 submit sealed bids (creating a tie at 1250.00)
    b1 = client.post(
        f"/api/v1/auctions/{auc_id}/bids",
        headers=_hdr(r1),
        json={"bid_amount_total": "1150.00", "pickup_window": "Morning 9-12"},
    )
    assert b1.status_code == 200
    assert b1.json()["revision_number"] == 1

    # R1 revises bid to 1250.00
    b1_rev = client.post(
        f"/api/v1/auctions/{auc_id}/bids",
        headers=_hdr(r1),
        json={"bid_amount_total": "1250.00", "conditions_note": "On-site weighing"},
    )
    assert b1_rev.status_code == 200
    assert b1_rev.json()["revision_number"] == 2

    b2 = client.post(
        f"/api/v1/auctions/{auc_id}/bids",
        headers=_hdr(r2),
        json={"bid_amount_total": "1250.00", "conditions_note": "Instant UPI"},
    )
    assert b2.status_code == 200

    # Sealed-bid confidentiality before closure: neither seller, admin, nor rival recycler sees competitor bids
    col_detail_open = client.get(f"/api/v1/auctions/{auc_id}", headers=_hdr(col)).json()
    assert col_detail_open["sealed_bids_hidden"] is True
    assert col_detail_open["bid_count"] == 2
    assert col_detail_open["bids"] == []

    admin_detail_open = client.get(f"/api/v1/auctions/{auc_id}", headers=_hdr(admin)).json()
    assert admin_detail_open["bids"] == []

    assert client.get(f"/api/v1/auctions/{auc_id}/offers", headers=_hdr(col)).status_code == 409

    r1_detail_open = client.get(f"/api/v1/auctions/{auc_id}", headers=_hdr(r1)).json()
    assert r1_detail_open["bids"] == []
    assert r1_detail_open["my_bid"]["bid_amount_total"] == "1250.00"
    assert len(r1_detail_open["my_bid_history"]) == 2

    # Close auction and reveal offer comparison with deterministic tie indicator
    closed = client.post(f"/api/v1/auctions/{auc_id}/close", headers=_hdr(col), json={"note": "Ready to compare"})
    assert closed.status_code == 200
    closed_data = closed.json()
    assert closed_data["status"] == "closed"
    assert closed_data["sealed_bids_hidden"] is False
    assert closed_data["has_top_tie"] is True
    assert len(closed_data["bids"]) == 2
    assert closed_data["bids"][0]["is_tied_top"] is True
    assert closed_data["bids"][1]["is_tied_top"] is True

    # Rival recycler still cannot inspect competitor bids even after closure
    r2_detail_closed = client.get(f"/api/v1/auctions/{auc_id}", headers=_hdr(r2)).json()
    assert r2_detail_closed["bids"] == []

    # Bids cannot be submitted or withdrawn once closed
    assert client.post(f"/api/v1/auctions/{auc_id}/bids", headers=_hdr(r1), json={"bid_amount_total": "1400.00"}).status_code == 409
    assert client.post(f"/api/v1/auctions/{auc_id}/bids/withdraw", headers=_hdr(r1)).status_code == 409

    # Seller explicitly picks R2 (tied at 1250 due to Instant UPI condition) rather than silent auto-pick
    chosen_bid_id = b2.json()["id"]
    awarded = client.post(
        f"/api/v1/auctions/{auc_id}/award",
        headers=_hdr(col),
        json={"winning_bid_id": chosen_bid_id, "selection_note": "Instant UPI preferred"},
    )
    assert awarded.status_code == 200, awarded.text
    award_data = awarded.json()["award"]
    assert award_data["recycler_user_id"] == r2["user"]["id"]
    assert award_data["agreed_amount_total"] == "1250.00"
    assert award_data["payment_status"] == "unpaid"

    # Recycler weighs & receives (creates linked RecyclerBatch)
    fulfill = client.post(
        f"/api/v1/auctions/{auc_id}/fulfillment",
        headers=_hdr(r2),
        json={"fulfillment_status": "weighed_and_received", "measured_weight_kg": "39.800"},
    )
    assert fulfill.status_code == 200
    assert fulfill.json()["recycler_batch_id"] is not None

    with session_factory() as db:
        batch = db.get(RecyclerBatch, fulfill.json()["recycler_batch_id"])
        assert batch is not None
        assert batch.material_category == "plastic"

    # Partial then final settlement payment
    p1 = client.post(
        f"/api/v1/auctions/{auc_id}/payments",
        headers=_hdr(col),
        json={"amount": "500.00", "payment_channel": "manual_cash", "notes": "Advance paid"},
    )
    assert p1.status_code == 200
    assert p1.json()["payment_status"] == "partial"
    assert p1.json()["outstanding_amount"] == "750.00"

    # Overpayment blocked
    assert (
        client.post(
            f"/api/v1/auctions/{auc_id}/payments",
            headers=_hdr(col),
            json={"amount": "800.00", "payment_channel": "manual_upi"},
        ).status_code
        == 400
    )

    p2 = client.post(
        f"/api/v1/auctions/{auc_id}/payments",
        headers=_hdr(col),
        json={"amount": "750.00", "payment_channel": "manual_upi", "reference_code": "UPI-998811"},
    )
    assert p2.status_code == 200
    assert p2.json()["payment_status"] == "paid"
    assert p2.json()["outstanding_amount"] == "0.00"


def test_collector_inventory_auction_and_no_award_restores_stock_then_settled_syncs_ledger(
    auction_env: tuple[TestClient, sessionmaker],
) -> None:
    client, session_factory = auction_env

    col = _register(client, "col.inv@example.com", "kabadiwala", "Suresh Dealer")
    r1 = _register(client, "rec.inv@example.com", "recycler", "Paper Mill")
    _set_recycler_profile(session_factory, r1["user"]["id"], "Paper Mill Co", categories_json='["paper"]', is_verified=True)

    lot = client.post(
        "/api/v1/collector/business/inventory",
        headers=_hdr(col),
        json={"material_category": "paper", "quantity": "25.000", "unit": "kg", "acquisition_source": "opening_stock"},
    )
    assert lot.status_code == 201
    lot_id = lot.json()["id"]

    closes_at = (datetime.now(timezone.utc) + timedelta(hours=2)).isoformat()
    a1 = client.post(
        "/api/v1/auctions",
        headers=_hdr(col),
        json={
            "auction_kind": "individual",
            "collector_inventory_item_id": lot_id,
            "quantity": "15.000",
            "reserve_price_total": "300.00",
            "closes_at": closes_at,
        },
    ).json()

    # Available quantity deducted from 25 -> 10
    inv_mid = client.get("/api/v1/collector/business/inventory", headers=_hdr(col)).json()
    assert Decimal(inv_mid[0]["available_quantity"]) == Decimal("10.000")

    # Close and declare no_award -> stock restored back to 25.000
    client.post(f"/api/v1/auctions/{a1['id']}/close", headers=_hdr(col), json={})
    na = client.post(f"/api/v1/auctions/{a1['id']}/no-award", headers=_hdr(col), json={"note": "No bids received"})
    assert na.status_code == 200
    assert na.json()["status"] == "no_award"
    assert na.json()["lot_locked"] is False

    inv_restored = client.get("/api/v1/collector/business/inventory", headers=_hdr(col)).json()
    assert Decimal(inv_restored[0]["available_quantity"]) == Decimal("25.000")

    # Second auction succeeds, wins bid, settles in full -> syncs single CollectorLedgerEntry sale
    a2 = client.post(
        "/api/v1/auctions",
        headers=_hdr(col),
        json={
            "auction_kind": "individual",
            "collector_inventory_item_id": lot_id,
            "quantity": "20.000",
            "reserve_price_total": "400.00",
            "closes_at": closes_at,
        },
    ).json()
    bid = client.post(f"/api/v1/auctions/{a2['id']}/bids", headers=_hdr(r1), json={"bid_amount_total": "460.00"}).json()
    client.post(f"/api/v1/auctions/{a2['id']}/close", headers=_hdr(col), json={})
    client.post(f"/api/v1/auctions/{a2['id']}/award", headers=_hdr(col), json={"winning_bid_id": bid["id"]})
    settled = client.post(
        f"/api/v1/auctions/{a2['id']}/payments",
        headers=_hdr(col),
        json={"amount": "460.00", "payment_channel": "manual_bank_transfer", "reference_code": "NEFT-123"},
    )
    assert settled.status_code == 200
    assert settled.json()["ledger_synced"] is True

    ledger = client.get("/api/v1/collector/business/ledger", headers=_hdr(col)).json()
    assert len(ledger) == 1
    assert Decimal(ledger[0]["total_amount"]) == Decimal("460.00")
    assert ledger[0]["entry_type"] == "sale"


def test_collective_pool_auction_and_decimal_payout_settlement_gate(
    auction_env: tuple[TestClient, sessionmaker],
) -> None:
    client, session_factory = auction_env

    c1 = _register(client, "c1.pool@example.com", "kabadiwala", "Lead Collector")
    c2 = _register(client, "c2.pool@example.com", "kabadiwala", "Partner Collector")
    r1 = _register(client, "rec.pool@example.com", "recycler", "Mega Polymer")
    _set_recycler_profile(session_factory, r1["user"]["id"], "Mega Polymer Plant", categories_json='["plastic"]', is_verified=True)

    # Create group + invite/join c2 + create lots (20kg and 10kg => 66.67% / 33.33%)
    grp = client.post(
        "/api/v1/collector/pooling/groups",
        headers=_hdr(c1),
        json={"name": "Kothrud Green Collective", "city": "Pune", "area": "Kothrud", "primary_material": "plastic"},
    ).json()
    client.post(f"/api/v1/collector/pooling/groups/{grp['id']}/invite", headers=_hdr(c1), json={"collector_user_id": c2["user"]["id"]})
    client.post(f"/api/v1/collector/pooling/groups/{grp['id']}/join", headers=_hdr(c2))

    l1 = client.post("/api/v1/collector/business/inventory", headers=_hdr(c1), json={"material_category": "plastic", "quantity": "20.000", "unit": "kg", "acquisition_source": "opening_stock"}).json()
    l2 = client.post("/api/v1/collector/business/inventory", headers=_hdr(c2), json={"material_category": "plastic", "quantity": "10.000", "unit": "kg", "acquisition_source": "opening_stock"}).json()

    pool = client.post(
        "/api/v1/collector/pooling/pools",
        headers=_hdr(c1),
        json={
            "group_id": grp["id"],
            "title": "High-Grade HDPE Collective",
            "material_category": "plastic",
            "material_grade": "HDPE",
            "accepted_quality": "clean",
            "unit": "kg",
            "target_quantity": "30.000",
            "min_threshold_quantity": "20.000",
        },
    ).json()
    client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/open", headers=_hdr(c1))

    p1 = client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/contributions",
        headers=_hdr(c1),
        json={"inventory_item_id": l1["id"], "material_category": "plastic", "material_grade": "HDPE", "quality": "clean", "quantity": "20.000", "unit": "kg", "source_type": "inventory_lot", "consent_confirmed": True},
    ).json()
    client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/contributions/{p1['contributions'][0]['id']}/accept", headers=_hdr(c1))

    p2 = client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/contributions",
        headers=_hdr(c2),
        json={"inventory_item_id": l2["id"], "material_category": "plastic", "material_grade": "HDPE", "quality": "clean", "quantity": "10.000", "unit": "kg", "source_type": "inventory_lot", "consent_confirmed": True},
    ).json()
    c2_cid = next(x["id"] for x in p2["contributions"] if x["collector_user_id"] == c2["user"]["id"])
    client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/contributions/{c2_cid}/accept", headers=_hdr(c1))

    client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/ready", headers=_hdr(c1))
    client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/approve-commit", headers=_hdr(c1))
    client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/approve-commit", headers=_hdr(c2))
    client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/complete", headers=_hdr(c1), json={"completed_reference": None})

    # Verify eligible completed pool surfaces in auction eligible-sources
    elig = client.get("/api/v1/auctions/eligible-sources", headers=_hdr(c1)).json()
    assert any(p["id"] == pool["id"] for p in elig["completed_pools"])

    closes_at = (datetime.now(timezone.utc) + timedelta(hours=3)).isoformat()
    col_auc = client.post(
        "/api/v1/auctions",
        headers=_hdr(c1),
        json={
            "auction_kind": "collective",
            "scrap_pool_id": pool["id"],
            "reserve_price_total": "900.00",
            "authorization_confirmed": True,
            "closes_at": closes_at,
        },
    )
    assert col_auc.status_code == 201, col_auc.text
    auc_id = col_auc.json()["id"]
    assert col_auc.json()["quantity"] == "30.000"

    # Double auctioning the same pool is blocked
    assert (
        client.post(
            "/api/v1/auctions",
            headers=_hdr(c1),
            json={"auction_kind": "collective", "scrap_pool_id": pool["id"], "reserve_price_total": "900.00", "authorization_confirmed": True, "closes_at": closes_at},
        ).status_code
        == 409
    )

    bid = client.post(f"/api/v1/auctions/{auc_id}/bids", headers=_hdr(r1), json={"bid_amount_total": "1000.00"}).json()
    client.post(f"/api/v1/auctions/{auc_id}/close", headers=_hdr(c1), json={})
    awarded = client.post(f"/api/v1/auctions/{auc_id}/award", headers=_hdr(c1), json={"winning_bid_id": bid["id"]}).json()

    payouts = awarded["award"]["contributor_payouts"]
    assert len(payouts) == 2
    assert sum(Decimal(p["gross_allocated_amount"]) for p in payouts) == Decimal("1000.00")
    assert all(p["payout_status"] == "pending_settlement" for p in payouts)

    # Cannot distribute contributor payout before settlement payment arrives
    c1_payout = next(p for p in payouts if p["collector_user_id"] == c1["user"]["id"])
    c2_payout = next(p for p in payouts if p["collector_user_id"] == c2["user"]["id"])
    assert (
        client.post(
            f"/api/v1/auctions/{auc_id}/payouts/{c1_payout['id']}/confirm",
            headers=_hdr(c1),
            json={"amount": c1_payout["gross_allocated_amount"], "payment_channel": "manual_cash"},
        ).status_code
        == 409
    )

    # Record partial settlement of 400.00 -> payouts become ready_for_distribution, but cannot distribute > 400.00
    part_pay = client.post(
        f"/api/v1/auctions/{auc_id}/payments",
        headers=_hdr(c1),
        json={"amount": "400.00", "payment_channel": "verified_gateway_reference", "reference_code": "GW-881", "is_verified_gateway": True},
    )
    assert part_pay.status_code == 200
    assert all(p["payout_status"] == "ready_for_distribution" for p in part_pay.json()["contributor_payouts"])

    # Exceeding received 400.00 blocked
    assert (
        client.post(
            f"/api/v1/auctions/{auc_id}/payouts/{c1_payout['id']}/confirm",
            headers=_hdr(c1),
            json={"amount": "500.00", "payment_channel": "manual_upi"},
        ).status_code
        == 409
    )

    # Pay remaining 600.00 settlement -> now distribute full amounts to both contributors
    client.post(
        f"/api/v1/auctions/{auc_id}/payments",
        headers=_hdr(c1),
        json={"amount": "600.00", "payment_channel": "manual_bank_transfer", "reference_code": "NEFT-77"},
    )
    d1 = client.post(
        f"/api/v1/auctions/{auc_id}/payouts/{c1_payout['id']}/confirm",
        headers=_hdr(c1),
        json={"amount": c1_payout["gross_allocated_amount"], "payment_channel": "manual_upi", "payout_reference": "PAY-C1"},
    )
    d2 = client.post(
        f"/api/v1/auctions/{auc_id}/payouts/{c2_payout['id']}/confirm",
        headers=_hdr(c1),
        json={"amount": c2_payout["gross_allocated_amount"], "payment_channel": "manual_cash", "payout_reference": "PAY-C2"},
    )
    assert d1.status_code == 200
    assert d2.status_code == 200
    assert d1.json()["payout_status"] == "paid"
    assert d2.json()["payout_status"] == "paid"

    # C2 sees their own contributor payout statement via /my-awards
    c2_awards = client.get("/api/v1/auctions/my-awards", headers=_hdr(c2)).json()
    assert len(c2_awards["contributor_payouts"]) == 1
    assert c2_awards["contributor_payouts"][0]["payout_status"] == "paid"
