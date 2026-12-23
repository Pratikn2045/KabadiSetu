"""End-to-end tests for Kabadiwala Listing Discovery, Offers, Assignment, and Completion."""

from __future__ import annotations

from pathlib import Path
from typing import Generator

import pytest
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

from app.db.session import Base, build_engine, get_db
from app.main import app


@pytest.fixture()
def offers_client(tmp_path: Path) -> Generator[TestClient, None, None]:
    db_path = tmp_path / "offers_test.db"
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
            yield client
    finally:
        app.dependency_overrides.clear()
        test_engine.dispose()


def _register(client: TestClient, *, email: str, role: str, name: str) -> str:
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
    assert resp.status_code == 201
    return resp.json()["access_token"]


def test_kabadiwala_discovery_offers_accept_and_pickup_completion(
    offers_client: TestClient,
):
    client = offers_client
    h1_token = _register(client, email="h1@example.com", role="household", name="Asha Home")
    h2_token = _register(client, email="h2@example.com", role="household", name="Other Home")
    k1_token = _register(client, email="k1@example.com", role="kabadiwala", name="Raju Collector")
    k2_token = _register(client, email="k2@example.com", role="kabadiwala", name="Vikram Collector")

    h1_hdr = {"Authorization": f"Bearer {h1_token}"}
    h2_hdr = {"Authorization": f"Bearer {h2_token}"}
    k1_hdr = {"Authorization": f"Bearer {k1_token}"}
    k2_hdr = {"Authorization": f"Bearer {k2_token}"}

    # 1. Household posts open listing
    listing = client.post(
        "/api/v1/listings",
        headers=h1_hdr,
        json={
            "title": "Newspaper & Cardboard Stack",
            "category": "Paper & Cardboard",
            "estimated_weight_kg": 10.0,
            "condition": "clean",
            "preferred_time_slot": "Morning 9-12",
        },
    ).json()
    listing_id = listing["id"]

    # 2. Kabadiwala discovers open listing
    open_listings = client.get("/api/v1/listings?status=open", headers=k1_hdr).json()
    assert len(open_listings) == 1
    assert open_listings[0]["id"] == listing_id

    # Household cannot submit a kabadiwala offer (403)
    assert (
        client.post(
            "/api/v1/offers",
            headers=h1_hdr,
            json={"listing_id": listing_id, "offered_rate_per_kg": 15.0},
        ).status_code
        == 403
    )

    # 3. Kabadiwala 1 & 2 submit competing offers
    o1 = client.post(
        "/api/v1/offers",
        headers=k1_hdr,
        json={
            "listing_id": listing_id,
            "offered_rate_per_kg": 14.0,
            "message": "Can pick up at 10 AM",
        },
    )
    assert o1.status_code == 201
    o1_data = o1.json()
    assert o1_data["estimated_total_inr"] == 140.0
    assert o1_data["kabadiwala_name"] == "Raju Collector"

    # Duplicate pending offer from Kabadiwala 1 blocked -> 409
    assert (
        client.post(
            "/api/v1/offers",
            headers=k1_hdr,
            json={"listing_id": listing_id, "offered_rate_per_kg": 15.0},
        ).status_code
        == 409
    )

    o2 = client.post(
        "/api/v1/offers",
        headers=k2_hdr,
        json={
            "listing_id": listing_id,
            "offered_rate_per_kg": 16.5,
            "proposed_pickup_window": "Morning 10-11",
        },
    )
    assert o2.status_code == 201
    o2_id = o2.json()["id"]

    # 4. Another household cannot accept/reject offers on H1's listing
    assert (
        client.post(f"/api/v1/offers/{o2_id}/accept", headers=h2_hdr).status_code
        == 403
    )

    # 5. Listing owner sees both offers and accepts offer #2
    h1_offers = client.get(
        f"/api/v1/offers?listing_id={listing_id}",
        headers=h1_hdr,
    ).json()
    assert len(h1_offers) == 2

    acc = client.post(f"/api/v1/offers/{o2_id}/accept", headers=h1_hdr)
    assert acc.status_code == 200
    acc_data = acc.json()
    assert acc_data["status"] == "accepted"
    assert acc_data["pickup_id"] is not None

    # Offer #1 was automatically rejected, and listing became 'assigned'
    k1_offers = client.get("/api/v1/offers", headers=k1_hdr).json()
    assert k1_offers[0]["status"] == "rejected"

    updated_listing = client.get(
        f"/api/v1/listings/{listing_id}", headers=h1_hdr
    ).json()
    assert updated_listing["status"] == "assigned"

    # 6. Assigned Kabadiwala completes pickup created from offer -> Transaction recorded
    pickup_id = acc_data["pickup_id"]
    completed = client.post(
        f"/api/v1/pickups/{pickup_id}/complete",
        headers=k2_hdr,
        json={"actual_weight_kg": 10.5, "rate_per_kg": 16.5},
    )
    assert completed.status_code == 200
    assert completed.json()["total_payout_inr"] == 173.25
    assert completed.json()["transaction"]["total_amount_inr"] == 173.25


def test_offer_withdraw_and_reject_authorization(offers_client: TestClient):
    client = offers_client
    h_token = _register(client, email="hw@example.com", role="household", name="H Owner")
    k1_token = _register(client, email="kw1@example.com", role="kabadiwala", name="K1")
    k2_token = _register(client, email="kw2@example.com", role="kabadiwala", name="K2")

    h_hdr = {"Authorization": f"Bearer {h_token}"}
    k1_hdr = {"Authorization": f"Bearer {k1_token}"}
    k2_hdr = {"Authorization": f"Bearer {k2_token}"}

    listing_id = client.post(
        "/api/v1/listings",
        headers=h_hdr,
        json={"title": "Iron Rods", "category": "Metal", "estimated_weight_kg": 8.0},
    ).json()["id"]

    offer_id = client.post(
        "/api/v1/offers",
        headers=k1_hdr,
        json={"listing_id": listing_id, "offered_rate_per_kg": 28.0},
    ).json()["id"]

    # Other Kabadiwala cannot withdraw K1's offer
    assert (
        client.post(f"/api/v1/offers/{offer_id}/withdraw", headers=k2_hdr).status_code
        == 403
    )

    # K1 withdraws offer cleanly
    w_resp = client.post(f"/api/v1/offers/{offer_id}/withdraw", headers=k1_hdr)
    assert w_resp.status_code == 200
    assert w_resp.json()["status"] == "withdrawn"

    # K2 submits offer and Household rejects it
    o2_id = client.post(
        "/api/v1/offers",
        headers=k2_hdr,
        json={"listing_id": listing_id, "offered_rate_per_kg": 25.0},
    ).json()["id"]
    rej_resp = client.post(f"/api/v1/offers/{o2_id}/reject", headers=h_hdr)
    assert rej_resp.status_code == 200
    assert rej_resp.json()["status"] == "rejected"
