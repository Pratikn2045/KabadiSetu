"""End-to-end integration tests for Pickups, Transactions, Recyclers, ScrapDNA, Analytics, and Kabadi AI."""

from __future__ import annotations

from pathlib import Path
from typing import Generator

import pytest
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

from app.core.security import hash_password
from app.db.session import Base, build_engine, get_db
from app.main import app
from app.models.user import User, UserRole


@pytest.fixture()
def eco_client(tmp_path: Path) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    db_path = tmp_path / "ecosystem_test.db"
    test_engine = build_engine(f"sqlite:///{db_path.as_posix()}")
    TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=test_engine)
    Base.metadata.create_all(bind=test_engine)

    with TestingSessionLocal() as db:
        db.add(
            User(
                email="admin@kabadisetu.in",
                full_name="Ecosystem Admin",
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
        test_engine.dispose()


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
    assert resp.status_code == 201
    return resp.json()


def test_full_pickup_transaction_recycler_scrapdna_and_analytics_flow(
    eco_client: tuple[TestClient, sessionmaker],
):
    client, _ = eco_client

    household = _register(client, email="home@example.com", role="household", name="Meera Nair")
    kabadi = _register(client, email="kabadi@example.com", role="kabadiwala", name="Vikram Collector")
    recycler = _register(client, email="recycler@example.com", role="recycler", name="GreenCycle Hub")
    admin_token = client.post(
        "/api/v1/auth/login",
        json={"identifier": "admin@kabadisetu.in", "password": "KabadiAdminPassphrase123!"},
    ).json()["access_token"]

    h_hdr = {"Authorization": f"Bearer {household['access_token']}"}
    k_hdr = {"Authorization": f"Bearer {kabadi['access_token']}"}
    r_hdr = {"Authorization": f"Bearer {recycler['access_token']}"}
    a_hdr = {"Authorization": f"Bearer {admin_token}"}

    # 1. Household posts listing
    listing = client.post(
        "/api/v1/listings",
        headers=h_hdr,
        json={
            "title": "Copper & Aluminium Bundle",
            "category": "Metal",
            "estimated_weight_kg": 4.0,
            "condition": "clean",
        },
    ).json()

    # 2. Issue ScrapDNA QR Passport
    passport_resp = client.post(
        "/api/v1/scrap-dna",
        headers=h_hdr,
        json={
            "material_category": "Metal",
            "weight_kg": 4.0,
            "listing_id": listing["id"],
            "notes": "Sorted at household source",
        },
    )
    assert passport_resp.status_code == 201
    passport_code = passport_resp.json()["passport_code"]
    assert passport_resp.json()["qr_payload"] == f"kabadisetu://scrapdna/{passport_code}"

    # 3. Household requests pickup
    pickup = client.post(
        "/api/v1/pickups",
        headers=h_hdr,
        json={"listing_id": listing["id"], "scheduled_window": "Today 4-6 PM"},
    )
    assert pickup.status_code == 201
    pickup_id = pickup.json()["id"]

    # Kabadiwala accepts -> starts -> completes pickup with verified weight & payout
    assert client.post(f"/api/v1/pickups/{pickup_id}/accept", headers=k_hdr).status_code == 200
    assert client.post(f"/api/v1/pickups/{pickup_id}/start", headers=k_hdr).status_code == 200
    completed = client.post(
        f"/api/v1/pickups/{pickup_id}/complete",
        headers=k_hdr,
        json={"actual_weight_kg": 4.5, "rate_per_kg": 110.0},
    )
    assert completed.status_code == 200
    comp_data = completed.json()
    assert comp_data["status"] == "collected"
    assert comp_data["total_payout_inr"] == 495.0
    assert comp_data["transaction"]["verified_weight_kg"] == 4.5
    assert comp_data["transaction"]["total_amount_inr"] == 495.0

    # Household can see real transaction
    tx_list = client.get("/api/v1/pickups/transactions", headers=h_hdr).json()
    assert len(tx_list) == 1
    assert tx_list[0]["total_amount_inr"] == 495.0

    # 4. Recycler profile registration & admin verification + batch intake
    r_prof = client.put(
        "/api/v1/recyclers/me",
        headers=r_hdr,
        json={
            "facility_name": "GreenCycle Material Recovery",
            "city": "Pune",
            "area": "Bhosari MIDC",
            "accepted_categories": ["Metal", "Plastic"],
            "operating_hours": "9 AM - 6 PM",
            "doorstep_pickup": True,
            "license_number": "MPCB-2026-0091",
        },
    )
    assert r_prof.status_code == 200
    assert r_prof.json()["is_verified"] is False

    # Non-admin cannot verify
    assert (
        client.post(
            f"/api/v1/recyclers/{r_prof.json()['id']}/verify",
            headers=r_hdr,
            json={"is_verified": True},
        ).status_code
        == 403
    )

    verified = client.post(
        f"/api/v1/recyclers/{r_prof.json()['id']}/verify",
        headers=a_hdr,
        json={"is_verified": True},
    )
    assert verified.status_code == 200
    assert verified.json()["is_verified"] is True

    # Public/directory query returns only DB recycler
    rec_dir = client.get("/api/v1/recyclers?verified_only=true").json()
    assert len(rec_dir) == 1
    assert rec_dir[0]["facility_name"] == "GreenCycle Material Recovery"

    # Recycler records batch intake & updates processing stage
    batch = client.post(
        "/api/v1/recyclers/batches",
        headers=r_hdr,
        json={
            "material_category": "Metal",
            "intake_weight_kg": 4.5,
            "pickup_id": pickup_id,
        },
    )
    assert batch.status_code == 201
    batch_id = batch.json()["id"]
    assert (
        client.patch(
            f"/api/v1/recyclers/batches/{batch_id}",
            headers=r_hdr,
            json={"processing_stage": "processed"},
        ).json()["processing_stage"]
        == "processed"
    )

    # 5. Chain of custody updates on ScrapDNA passport
    dna_scan = client.post(
        f"/api/v1/scrap-dna/{passport_code}/events",
        headers=k_hdr,
        json={"stage": "collected", "location": "Kothrud Gate"},
    )
    assert dna_scan.status_code == 200
    dna_recv = client.post(
        f"/api/v1/scrap-dna/{passport_code}/events",
        headers=r_hdr,
        json={"stage": "received_by_recycler", "location": "Bhosari MIDC"},
    )
    assert dna_recv.status_code == 200
    assert len(dna_recv.json()["events"]) == 3

    lookup = client.get(f"/api/v1/scrap-dna/{passport_code}")
    assert lookup.status_code == 200
    assert lookup.json()["current_stage"] == "received_by_recycler"

    # 6. Analytics returns real SQL aggregations
    h_analytics = client.get("/api/v1/analytics/summary", headers=h_hdr).json()
    assert h_analytics["total_listings"] == 1
    assert h_analytics["completed_pickups"] == 1
    assert h_analytics["total_verified_weight_kg"] == 4.5
    assert h_analytics["total_transaction_amount_inr"] == 495.0

    admin_analytics = client.get("/api/v1/analytics/summary", headers=a_hdr).json()
    assert admin_analytics["scope"] == "ecosystem"
    assert admin_analytics["verified_recyclers_count"] == 1
    assert admin_analytics["total_recycler_batches"] == 1
    assert admin_analytics["total_scrap_dna_passports"] == 1


def test_kabadi_ai_retrieval_and_honest_key_status(
    eco_client: tuple[TestClient, sessionmaker],
    monkeypatch,
):
    client, _ = eco_client

    from app.core.config import settings

    monkeypatch.setattr(settings, "OPENAI_API_KEY", "")
    monkeypatch.setattr(settings, "GEMINI_API_KEY", "")

    status_resp = client.get("/api/v1/kabadi-ai/status")
    assert status_resp.status_code == 200
    s_data = status_resp.json()
    assert s_data["llm_configured"] is False
    assert s_data["mode"] == "retrieval_only"
    assert s_data["retrieval_indexed_chunks"] >= 5

    ask_resp = client.post(
        "/api/v1/kabadi-ai/ask",
        json={"question": "How should I rinse plastic bottles before selling?"},
    )
    assert ask_resp.status_code == 200
    a_data = ask_resp.json()
    assert a_data["llm_configured"] is False
    assert a_data["mode"] == "retrieval_only"
    assert len(a_data["citations"]) >= 1
    assert "PET" in a_data["answer"]

    hi_resp = client.post(
        "/api/v1/kabadi-ai/ask",
        json={"question": "प्लास्टिक बोतल कैसे तैयार करें?", "language": "hi"},
    )
    assert hi_resp.status_code == 200
    hi_data = hi_resp.json()
    assert hi_data["language"] == "hi"
    assert hi_data["llm_configured"] is False
    assert hi_data["citations"][0]["source"].startswith("kabadisetu/guide/hi/plastic")

    mr_resp = client.post(
        "/api/v1/kabadi-ai/ask",
        json={"question": "ई-कचरा आणि बॅटरी कशा हाताळाव्यात?", "language": "mr"},
    )
    assert mr_resp.status_code == 200
    mr_data = mr_resp.json()
    assert mr_data["language"] == "mr"
    assert mr_data["llm_configured"] is False
    assert mr_data["citations"][0]["source"].startswith("kabadisetu/guide/mr/ewaste")
