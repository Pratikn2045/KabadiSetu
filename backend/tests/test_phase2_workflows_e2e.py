"""Phase 2 end-to-end real business workflow tests in an isolated SQLite DB."""

from __future__ import annotations

import io
from pathlib import Path
from typing import Generator

import pytest
from PIL import Image
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

from app.api.v1.endpoints import listings as listings_ep
from app.core.rate_limit import rate_limiter
from app.core.security import hash_password
from app.db.session import Base, build_engine, get_db
from app.main import app
from app.models.user import User, UserRole


@pytest.fixture()
def phase2_e2e_client(
    tmp_path: Path,
    monkeypatch,
) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    rate_limiter.reset()
    db_path = tmp_path / "phase2_e2e_isolated.db"
    upload_dir = tmp_path / "uploads" / "listings"
    monkeypatch.setattr(listings_ep, "LISTING_UPLOAD_DIR", upload_dir)
    monkeypatch.setattr(listings_ep, "BACKEND_ROOT", tmp_path)

    test_engine = build_engine(f"sqlite:///{db_path.as_posix()}")
    TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=test_engine)
    Base.metadata.create_all(bind=test_engine)

    with TestingSessionLocal() as db:
        db.add(
            User(
                email="admin.p2@kabadisetu.in",
                full_name="Phase2 Admin",
                password_hash=hash_password("KabadiAdminPassphrase123!"),
                role=UserRole.admin.value,
                is_active=True,
                is_verified=True,
            )
        )
        db.commit()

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


def _valid_png() -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (32, 32), color=(34, 139, 34)).save(buf, format="PNG")
    return buf.getvalue()


def _register(client: TestClient, *, email: str, role: str, name: str) -> dict:
    resp = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": name,
            "email": email,
            "password": "KabadiPassphrase2026!",
            "role": role,
            "city": "Pune",
            "area": "Kothrud",
        },
    )
    assert resp.status_code == 201, resp.text
    return resp.json()


def test_listing_image_upload_validation_and_privacy(
    phase2_e2e_client: tuple[TestClient, sessionmaker],
):
    client, _ = phase2_e2e_client
    hh = _register(client, email="img.hh@example.com", role="household", name="Photo Owner")
    other = _register(client, email="img.other@example.com", role="kabadiwala", name="Collector")

    h_hdr = {"Authorization": f"Bearer {hh['access_token']}"}
    o_hdr = {"Authorization": f"Bearer {other['access_token']}"}

    # Create draft listing
    draft = client.post(
        "/api/v1/listings",
        headers=h_hdr,
        json={
            "title": "Carton Bundle",
            "category": "Paper & Cardboard",
            "estimated_weight_kg": 8.0,
            "status": "draft",
        },
    )
    assert draft.status_code == 201
    lst_id = draft.json()["id"]

    # Reject non-owner upload & corrupt image bytes
    assert (
        client.post(
            f"/api/v1/listings/{lst_id}/image",
            headers=o_hdr,
            files={"file": ("photo.png", _valid_png(), "image/png")},
        ).status_code
        == 403
    )
    assert (
        client.post(
            f"/api/v1/listings/{lst_id}/image",
            headers=h_hdr,
            files={"file": ("bad.png", b"not-an-image", "image/png")},
        ).status_code
        == 400
    )

    # Valid upload on draft succeeds
    up = client.post(
        f"/api/v1/listings/{lst_id}/image",
        headers=h_hdr,
        files={"file": ("scrap.png", _valid_png(), "image/png")},
    )
    assert up.status_code == 200
    assert up.json()["image_url"] == f"/api/v1/listings/{lst_id}/image"

    # Draft photo private to owner (unauthenticated / stranger -> 403)
    assert client.get(f"/api/v1/listings/{lst_id}/image").status_code == 403
    assert client.get(f"/api/v1/listings/{lst_id}/image", headers=o_hdr).status_code == 403
    assert client.get(f"/api/v1/listings/{lst_id}/image", headers=h_hdr).status_code == 200

    # Publish listing -> photo becomes viewable
    pub = client.patch(f"/api/v1/listings/{lst_id}", headers=h_hdr, json={"status": "open"})
    assert pub.status_code == 200
    img_resp = client.get(f"/api/v1/listings/{lst_id}/image")
    assert img_resp.status_code == 200
    assert img_resp.headers["content-type"].startswith("image/png")


def test_complete_phase2_business_workflow_all_roles_and_history(
    phase2_e2e_client: tuple[TestClient, sessionmaker],
):
    client, _ = phase2_e2e_client

    hh = _register(client, email="p2.hh@example.com", role="household", name="Priya Household")
    kab = _register(client, email="p2.kab@example.com", role="kabadiwala", name="Suresh Collector")
    rec = _register(client, email="p2.rec@example.com", role="recycler", name="Sahyadri Plastics")
    admin_tok = client.post(
        "/api/v1/auth/login",
        json={"identifier": "admin.p2@kabadisetu.in", "password": "KabadiAdminPassphrase123!"},
    ).json()["access_token"]

    h_hdr = {"Authorization": f"Bearer {hh['access_token']}"}
    k_hdr = {"Authorization": f"Bearer {kab['access_token']}"}
    r_hdr = {"Authorization": f"Bearer {rec['access_token']}"}
    a_hdr = {"Authorization": f"Bearer {admin_tok}"}

    # Household saves draft -> edits -> attaches photo -> publishes
    lst = client.post(
        "/api/v1/listings",
        headers=h_hdr,
        json={
            "title": "Mixed Kitchen Plastics",
            "category": "Plastic",
            "estimated_weight_kg": 5.0,
            "condition": "clean",
            "status": "draft",
        },
    ).json()
    lst_id = lst["id"]
    client.post(
        f"/api/v1/listings/{lst_id}/image",
        headers=h_hdr,
        files={"file": ("pet.png", _valid_png(), "image/png")},
    )
    edited = client.patch(
        f"/api/v1/listings/{lst_id}",
        headers=h_hdr,
        json={"title": "Clean PET & HDPE Bottles", "estimated_weight_kg": 6.0, "status": "open"},
    )
    assert edited.status_code == 200
    assert edited.json()["status"] == "open"
    assert edited.json()["image_url"] == f"/api/v1/listings/{lst_id}/image"

    # Kabadiwala updates service-area profile -> discovers listing -> submits offer -> duplicate blocked -> withdraws -> re-submits
    prof = client.patch(
        "/api/v1/auth/me",
        headers=k_hdr,
        json={"city": "Pune", "area": "Narhe"},
    )
    assert prof.status_code == 200
    assert prof.json()["area"] == "Narhe"

    discovered = client.get(
        "/api/v1/listings",
        headers=k_hdr,
        params={"status": "open", "category": "Plastic", "city": "Pune"},
    ).json()
    assert any(item["id"] == lst_id for item in discovered)

    offer1 = client.post(
        "/api/v1/offers",
        headers=k_hdr,
        json={"listing_id": lst_id, "offered_rate_per_kg": 20.0},
    )
    assert offer1.status_code == 201
    assert (
        client.post(
            "/api/v1/offers",
            headers=k_hdr,
            json={"listing_id": lst_id, "offered_rate_per_kg": 22.0},
        ).status_code
        == 409
    )
    assert client.post(f"/api/v1/offers/{offer1.json()['id']}/withdraw", headers=k_hdr).status_code == 200

    offer2 = client.post(
        "/api/v1/offers",
        headers=k_hdr,
        json={"listing_id": lst_id, "offered_rate_per_kg": 24.0, "proposed_pickup_window": "4 PM - 6 PM"},
    ).json()

    # Household views offers and accepts -> pickup created & assigned
    hh_offers = client.get("/api/v1/offers", headers=h_hdr, params={"listing_id": lst_id}).json()
    assert len(hh_offers) == 2
    accepted = client.post(f"/api/v1/offers/{offer2['id']}/accept", headers=h_hdr).json()
    pickup_id = accepted["pickup_id"]
    assert pickup_id is not None

    # Kabadiwala accepts assignment -> schedules -> starts -> weighs & collects -> duplicate completion blocked
    assert client.post(f"/api/v1/pickups/{pickup_id}/accept", headers=k_hdr).status_code == 200
    assert client.post(f"/api/v1/pickups/{pickup_id}/schedule", headers=k_hdr, json={"scheduled_for": "Tomorrow 5 PM"}).status_code == 200
    assert client.post(f"/api/v1/pickups/{pickup_id}/start", headers=k_hdr).status_code == 200
    collected = client.post(
        f"/api/v1/pickups/{pickup_id}/collect",
        headers=k_hdr,
        json={"actual_weight_kg": 6.0, "rate_per_kg": 24.0},
    )
    assert collected.status_code == 200
    assert collected.json()["collector_handover_confirmed"] is True
    assert (
        client.post(
            f"/api/v1/pickups/{pickup_id}/collect",
            headers=k_hdr,
            json={"actual_weight_kg": 6.0, "rate_per_kg": 24.0},
        ).status_code
        == 409
    )

    # Household confirms handover -> completed & transaction confirmed
    done = client.post(f"/api/v1/pickups/{pickup_id}/confirm-handover", headers=h_hdr).json()
    assert done["status"] == "completed"
    assert done["household_handover_confirmed"] is True
    tx_id = done["transaction"]["id"]
    assert done["transaction"]["total_amount_inr"] == 144.0
    assert done["transaction"]["payment_status"] == "confirmed"

    # Recycler configures facility -> Admin verifies -> Recycler views eligible listings, pickups, records intake batch & views linked transaction
    rp = client.put(
        "/api/v1/recyclers/me",
        headers=r_hdr,
        json={
            "facility_name": "Sahyadri Polymers Recovery",
            "city": "Pune",
            "area": "Bhosari MIDC",
            "accepted_categories": ["Plastic"],
            "doorstep_pickup": True,
        },
    ).json()
    assert client.post(f"/api/v1/recyclers/{rp['id']}/verify", headers=a_hdr, json={"is_verified": True}).status_code == 200

    # Unlinked raw household pickups are hidden from recyclers before Collector intake batch linkage
    rec_pickups_before = client.get("/api/v1/pickups", headers=r_hdr).json()
    assert rec_pickups_before == []

    batch = client.post(
        "/api/v1/recyclers/batches",
        headers=r_hdr,
        json={"material_category": "Plastic", "intake_weight_kg": 6.0, "pickup_id": pickup_id},
    )
    assert batch.status_code == 201
    assert batch.json()["transaction_id"] == tx_id

    rec_pickups_after = client.get("/api/v1/pickups", headers=r_hdr).json()
    assert any(p["id"] == pickup_id for p in rec_pickups_after)

    # Household, Kabadiwala AND Recycler all see real persisted transaction & updated history
    for hdr in (h_hdr, k_hdr, r_hdr):
        txs = client.get("/api/v1/pickups/transactions", headers=hdr).json()
        assert any(t["id"] == tx_id and t["total_amount_inr"] == 144.0 for t in txs)

    h_summary = client.get("/api/v1/analytics/summary", headers=h_hdr).json()
    k_summary = client.get("/api/v1/analytics/summary", headers=k_hdr).json()
    assert h_summary["completed_pickups"] == 1
    assert h_summary["total_verified_weight_kg"] == 6.0
    assert k_summary["completed_pickups"] == 1
    assert k_summary["total_transaction_amount_inr"] == 144.0
