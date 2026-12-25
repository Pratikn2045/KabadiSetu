"""Tests for V1.2 Smart Notification Centre, deduplication, ownership, and lifecycle hooks."""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from decimal import Decimal
from pathlib import Path
from typing import Generator

import pytest
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

from app.core.rate_limit import rate_limiter
from app.core.security import hash_password
from app.db.session import Base, configure_engine, get_db
from app.main import app
from app.models.collector_business import CollectorInventoryItem
from app.models.user import User, UserRole
from app.services.notification_service import notify_user


@pytest.fixture()
def notif_client(tmp_path: Path) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    rate_limiter.reset()
    db_path = tmp_path / "notifications_test.db"
    test_engine = configure_engine(f"sqlite:///{db_path.as_posix()}")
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
        rate_limiter.reset()
        test_engine.dispose()


def _register(client: TestClient, *, email: str, role: str, name: str) -> tuple[str, str]:
    resp = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": name,
            "email": email,
            "password": "KabadiPassphrase2026!",
            "role": role,
            "city": "Pune",
        },
    )
    assert resp.status_code == 201, resp.text
    data = resp.json()
    return data["access_token"], data["user"]["id"]


def _create_admin_token(client: TestClient, session_factory: sessionmaker) -> str:
    with session_factory() as db:
        admin = User(
            full_name="Admin User",
            email="admin@example.com",
            password_hash=hash_password("AdminLongPassphrase2026!"),
            role=UserRole.admin.value,
            is_active=True,
            is_verified=True,
            city="Pune",
        )
        db.add(admin)
        db.commit()
    resp = client.post(
        "/api/v1/auth/login",
        json={"identifier": "admin@example.com", "password": "AdminLongPassphrase2026!"},
    )
    assert resp.status_code == 200
    return resp.json()["access_token"]


def test_notification_ownership_read_states_and_deduplication(
    notif_client: tuple[TestClient, sessionmaker],
):
    client, session_factory = notif_client
    h1_token, h1_id = _register(client, email="h1@example.com", role="household", name="H1")
    h2_token, h2_id = _register(client, email="h2@example.com", role="household", name="H2")

    with session_factory() as db:
        h1_user = db.get(User, h1_id)
        assert h1_user is not None
        h1_user.notifications_enabled = False
        # Deduplication within session and across commits
        n1 = notify_user(
            db,
            user_id=h1_id,
            event_type="pickup.assigned",
            title="Collector assigned",
            body="Your pickup has been assigned.",
            category="pickup",
            resource_id="p1",
            dedup_key="dedup-pickup-1",
        )
        n2 = notify_user(
            db,
            user_id=h1_id,
            event_type="pickup.assigned",
            title="Collector assigned",
            body="Duplicate should not insert.",
            category="pickup",
            resource_id="p1",
            dedup_key="dedup-pickup-1",
        )
        assert n1 is n2
        notify_user(
            db,
            user_id=h1_id,
            event_type="offer.submitted",
            title="Offer received",
            body="New offer received.",
            category="offer",
            resource_id="o1",
            dedup_key="dedup-offer-1",
        )
        db.commit()

    # Cross-commit dedup
    with session_factory() as db:
        notify_user(
            db,
            user_id=h1_id,
            event_type="pickup.assigned",
            title="Collector assigned",
            body="Repeat after commit.",
            category="pickup",
            dedup_key="dedup-pickup-1",
        )
        db.commit()

    h1_hdr = {"Authorization": f"Bearer {h1_token}"}
    h2_hdr = {"Authorization": f"Bearer {h2_token}"}

    res = client.get("/api/v1/notifications", headers=h1_hdr).json()
    assert res["total"] == 2
    assert res["unread_count"] == 2
    assert client.get("/api/v1/notifications/unread-count", headers=h1_hdr).json()["unread_count"] == 2

    # User H2 sees none of H1's notifications and gets 403 marking H1's notification read
    assert client.get("/api/v1/notifications", headers=h2_hdr).json()["total"] == 0
    first_id = res["items"][0]["id"]
    assert client.patch(f"/api/v1/notifications/{first_id}/read", headers=h2_hdr).status_code == 403

    # Mark single read
    read_one = client.patch(f"/api/v1/notifications/{first_id}/read", headers=h1_hdr)
    assert read_one.status_code == 200
    assert read_one.json()["is_read"] is True
    assert read_one.json()["read_at"] is not None
    assert client.get("/api/v1/notifications/unread-count", headers=h1_hdr).json()["unread_count"] == 1

    # Filter unread only
    unread_only = client.get("/api/v1/notifications?unread_only=true", headers=h1_hdr).json()
    assert len(unread_only["items"]) == 1

    # Mark all read
    mark_all = client.post("/api/v1/notifications/read-all", headers=h1_hdr).json()
    assert mark_all["marked_count"] == 1
    assert mark_all["unread_count"] == 0


def test_offer_pickup_and_recycler_verification_notifications(
    notif_client: tuple[TestClient, sessionmaker],
):
    client, session_factory = notif_client
    admin_token = _create_admin_token(client, session_factory)
    h_token, _ = _register(client, email="h@example.com", role="household", name="Asha")
    c1_token, _ = _register(client, email="c1@example.com", role="kabadiwala", name="Raju")
    c2_token, _ = _register(client, email="c2@example.com", role="kabadiwala", name="Vikram")
    r_token, _ = _register(client, email="r@example.com", role="recycler", name="Eco Recycler")

    h_hdr = {"Authorization": f"Bearer {h_token}"}
    c1_hdr = {"Authorization": f"Bearer {c1_token}"}
    c2_hdr = {"Authorization": f"Bearer {c2_token}"}
    r_hdr = {"Authorization": f"Bearer {r_token}"}
    admin_hdr = {"Authorization": f"Bearer {admin_token}"}

    # Listing with sensitive address must never leak into notifications
    secret_addr = "Secret Bungalow 99"
    listing = client.post(
        "/api/v1/listings",
        headers=h_hdr,
        json={
            "title": "Old Newspapers",
            "category": "Paper & Cardboard",
            "estimated_weight_kg": 10.0,
            "address_line": secret_addr,
            "latitude": 18.512345,
            "longitude": 73.812345,
        },
    ).json()

    # Offer submit -> household notified
    o1 = client.post(
        "/api/v1/offers",
        headers=c1_hdr,
        json={"listing_id": listing["id"], "offered_rate_per_kg": 14.0},
    ).json()
    o2 = client.post(
        "/api/v1/offers",
        headers=c2_hdr,
        json={"listing_id": listing["id"], "offered_rate_per_kg": 12.0},
    ).json()

    h_notes = client.get("/api/v1/notifications", headers=h_hdr).json()["items"]
    assert sum(1 for n in h_notes if n["event_type"] == "offer.submitted") == 2

    # Accept o1 (auto-rejecting o2) -> collectors notified without address PII
    accept_o1 = client.post(f"/api/v1/offers/{o1['id']}/accept", headers=h_hdr)
    assert accept_o1.status_code == 200
    pickup_id = accept_o1.json()["pickup_id"]
    assert pickup_id is not None
    c1_notes = client.get("/api/v1/notifications", headers=c1_hdr).json()["items"]
    c2_notes = client.get("/api/v1/notifications", headers=c2_hdr).json()["items"]
    assert any(n["event_type"] == "offer.accepted" for n in c1_notes)
    assert any(n["event_type"] == "offer.rejected" for n in c2_notes)
    assert all(secret_addr not in n["body"] for n in c1_notes + c2_notes)

    # Pickup start -> collect -> confirm-handover notifications
    assert client.post(f"/api/v1/pickups/{pickup_id}/start", headers=c1_hdr).status_code == 200
    assert (
        client.post(
            f"/api/v1/pickups/{pickup_id}/collect",
            headers=c1_hdr,
            json={"actual_weight_kg": 9.5, "rate_per_kg": 14.0},
        ).status_code
        == 200
    )
    assert (
        client.post(
            f"/api/v1/pickups/{pickup_id}/confirm-handover",
            headers=h_hdr,
            json={},
        ).status_code
        == 200
    )
    h_events = {n["event_type"] for n in client.get("/api/v1/notifications", headers=h_hdr).json()["items"]}
    c1_events = {n["event_type"] for n in client.get("/api/v1/notifications", headers=c1_hdr).json()["items"]}
    assert {"pickup.started", "pickup.collected", "pickup.completed"}.issubset(h_events)
    assert "pickup.completed" in c1_events

    # Recycler verification notification (rejected & verified)
    prof = client.put(
        "/api/v1/recyclers/me",
        headers=r_hdr,
        json={"facility_name": "Eco Recycling Works", "accepted_categories": ["Plastic"]},
    ).json()
    assert (
        client.post(
            f"/api/v1/recyclers/{prof['id']}/verify",
            headers=admin_hdr,
            json={"verification_status": "rejected", "admin_remarks": "Upload clearer license"},
        ).status_code
        == 200
    )
    assert (
        client.post(
            f"/api/v1/recyclers/{prof['id']}/verify",
            headers=admin_hdr,
            json={"verification_status": "verified"},
        ).status_code
        == 200
    )
    r_events = {n["event_type"] for n in client.get("/api/v1/notifications", headers=r_hdr).json()["items"]}
    assert {"recycler.verification_rejected", "recycler.verification_verified"}.issubset(r_events)


def test_auction_notifications_without_preclose_sealed_bid_leaks(
    notif_client: tuple[TestClient, sessionmaker],
):
    client, session_factory = notif_client
    admin_token = _create_admin_token(client, session_factory)
    c1_token, c1_id = _register(client, email="c1@example.com", role="kabadiwala", name="Collector One")
    r1_token, _ = _register(client, email="r1@example.com", role="recycler", name="Recycler One")

    c1_hdr = {"Authorization": f"Bearer {c1_token}"}
    r1_hdr = {"Authorization": f"Bearer {r1_token}"}
    admin_hdr = {"Authorization": f"Bearer {admin_token}"}

    # Verify recycler & add collector inventory
    prof = client.put(
        "/api/v1/recyclers/me",
        headers=r1_hdr,
        json={"facility_name": "Verified Plant", "accepted_categories": ["Plastic"]},
    ).json()
    assert (
        client.post(
            f"/api/v1/recyclers/{prof['id']}/verify",
            headers=admin_hdr,
            json={"verification_status": "verified"},
        ).status_code
        == 200
    )
    with session_factory() as db:
        inv = CollectorInventoryItem(
            collector_user_id=c1_id,
            material_category="Plastic",
            initial_quantity=Decimal("100.000"),
            available_quantity=Decimal("100.000"),
            unit="kg",
        )
        db.add(inv)
        db.commit()
        db.refresh(inv)
        inv_id = inv.id

    now = datetime.now(timezone.utc)
    auction_resp = client.post(
        "/api/v1/auctions",
        headers=c1_hdr,
        json={
            "auction_kind": "individual",
            "title": "Baled PET Lot",
            "material_category": "Plastic",
            "quantity": "50.000",
            "unit": "kg",
            "reserve_price_total": "1000.00",
            "allowed_cities": ["Pune"],
            "city": "Pune",
            "collector_inventory_item_id": inv_id,
            "starts_at": (now - timedelta(minutes=5)).isoformat(),
            "closes_at": (now + timedelta(hours=2)).isoformat(),
            "open_immediately": True,
        },
    )
    assert auction_resp.status_code == 201, auction_resp.text
    auction = auction_resp.json()

    # Sealed bid placed while open -> must NOT emit any notification leaking bid amount
    bid = client.post(
        f"/api/v1/auctions/{auction['id']}/bids",
        headers=r1_hdr,
        json={"bid_amount_total": "1500.00", "notes": "Sealed offer"},
    )
    assert bid.status_code in (200, 201), bid.text
    assert client.get("/api/v1/notifications", headers=c1_hdr).json()["total"] == 0

    # Close & award -> recycler notified
    assert client.post(f"/api/v1/auctions/{auction['id']}/close", headers=c1_hdr, json={}).status_code == 200
    award_resp = client.post(
        f"/api/v1/auctions/{auction['id']}/award",
        headers=c1_hdr,
        json={"winning_bid_id": bid.json()["id"]},
    )
    assert award_resp.status_code == 200, award_resp.text
    r1_events = {n["event_type"] for n in client.get("/api/v1/notifications", headers=r1_hdr).json()["items"]}
    assert "auction.awarded" in r1_events

    # Settlement payment recorded -> seller and recycler notified
    pay_resp = client.post(
        f"/api/v1/auctions/{auction['id']}/payments",
        headers=c1_hdr,
        json={"amount": "1500.00", "payment_channel": "manual_upi", "reference_code": "UTR9988"},
    )
    assert pay_resp.status_code in (200, 201), pay_resp.text
    c1_events = {n["event_type"] for n in client.get("/api/v1/notifications", headers=c1_hdr).json()["items"]}
    r1_events_after = {n["event_type"] for n in client.get("/api/v1/notifications", headers=r1_hdr).json()["items"]}
    assert "auction.settlement_updated" in c1_events
    assert "auction.settlement_updated" in r1_events_after
