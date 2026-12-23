"""Phase 3 tests: listing drafts/unpublish, full pickup state machine, ScrapDNA security, intake linkage, and prod DB guard."""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Generator

import pytest
from pydantic import ValidationError
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

from app.core.config import Settings, normalize_database_url
from app.db.session import Base, build_engine, get_db
from app.main import app
from app.models.scrap_dna import ScrapDnaPassport


@pytest.fixture()
def phase3_client(tmp_path: Path) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    db_path = tmp_path / "phase3_test.db"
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


def _register(client: TestClient, *, email: str, role: str, name: str) -> dict:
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
    return resp.json()


def test_listing_draft_edit_publish_unpublish_and_active_pickup_guard(
    phase3_client: tuple[TestClient, sessionmaker],
):
    client, _ = phase3_client
    h_tok = _register(client, email="draft@example.com", role="household", name="Draft User")["access_token"]
    h_hdr = {"Authorization": f"Bearer {h_tok}"}

    # Save draft
    draft = client.post(
        "/api/v1/listings",
        headers=h_hdr,
        json={
            "title": "Draft Plastic",
            "category": "Plastic",
            "estimated_weight_kg": 3.0,
            "status": "draft",
        },
    )
    assert draft.status_code == 201
    lst_id = draft.json()["id"]
    assert draft.json()["status"] == "draft"

    # Edit draft & publish -> open
    pub = client.patch(
        f"/api/v1/listings/{lst_id}",
        headers=h_hdr,
        json={"title": "Edited PET Bottles", "estimated_weight_kg": 4.2, "status": "open"},
    )
    assert pub.status_code == 200
    assert pub.json()["status"] == "open"
    assert pub.json()["title"] == "Edited PET Bottles"

    # Unpublish open -> draft cleanly when no pickup exists
    unpub = client.patch(
        f"/api/v1/listings/{lst_id}",
        headers=h_hdr,
        json={"status": "draft"},
    )
    assert unpub.status_code == 200
    assert unpub.json()["status"] == "draft"

    # Re-publish and request pickup -> cannot unpublish once pickup active
    client.patch(f"/api/v1/listings/{lst_id}", headers=h_hdr, json={"status": "open"})
    p_resp = client.post("/api/v1/pickups", headers=h_hdr, json={"listing_id": lst_id})
    assert p_resp.status_code == 201

    assert (
        client.patch(
            f"/api/v1/listings/{lst_id}",
            headers=h_hdr,
            json={"status": "draft"},
        ).status_code
        == 409
    )


def test_full_pickup_state_machine_handover_duplicate_guard_and_intake_linkage(
    phase3_client: tuple[TestClient, sessionmaker],
):
    client, _ = phase3_client
    hh = _register(client, email="p3h@example.com", role="household", name="Household")
    k1 = _register(client, email="p3k1@example.com", role="kabadiwala", name="Collector 1")
    k2 = _register(client, email="p3k2@example.com", role="kabadiwala", name="Collector 2")
    rec = _register(client, email="p3r@example.com", role="recycler", name="Recycler Hub")

    h_hdr = {"Authorization": f"Bearer {hh['access_token']}"}
    k1_hdr = {"Authorization": f"Bearer {k1['access_token']}"}
    k2_hdr = {"Authorization": f"Bearer {k2['access_token']}"}
    r_hdr = {"Authorization": f"Bearer {rec['access_token']}"}

    lst_id = client.post(
        "/api/v1/listings",
        headers=h_hdr,
        json={"title": "Copper Scrap", "category": "Metal", "estimated_weight_kg": 5.0},
    ).json()["id"]

    # requested -> assigned -> rejected re-opens listing
    p_id = client.post("/api/v1/pickups", headers=h_hdr, json={"listing_id": lst_id}).json()["id"]
    assert (
        client.post(
            f"/api/v1/pickups/{p_id}/assign",
            headers=h_hdr,
            json={"kabadiwala_id": k1["user"]["id"]},
        ).json()["status"]
        == "assigned"
    )
    rej = client.post(
        f"/api/v1/pickups/{p_id}/reject",
        headers=k1_hdr,
        json={"reason": "Vehicle unavailable"},
    )
    assert rej.status_code == 200
    assert rej.json()["status"] == "rejected"
    assert client.get(f"/api/v1/listings/{lst_id}", headers=h_hdr).json()["status"] == "open"

    # Full chain: requested -> assigned -> accepted -> scheduled -> in_progress -> collected -> completed
    p2_id = client.post("/api/v1/pickups", headers=h_hdr, json={"listing_id": lst_id}).json()["id"]
    assert client.post(
        f"/api/v1/pickups/{p2_id}/assign",
        headers=h_hdr,
        json={"kabadiwala_id": k2["user"]["id"]},
    ).status_code == 200
    assert client.post(f"/api/v1/pickups/{p2_id}/accept", headers=k2_hdr).json()["status"] == "accepted"
    assert (
        client.post(
            f"/api/v1/pickups/{p2_id}/schedule",
            headers=k2_hdr,
            json={"scheduled_for": "2026-12-07 10:00 AM"},
        ).json()["status"]
        == "scheduled"
    )
    assert client.post(f"/api/v1/pickups/{p2_id}/start", headers=k2_hdr).json()["status"] == "in_progress"

    # Cancel blocked once in_progress for non-admin household
    assert client.post(f"/api/v1/pickups/{p2_id}/cancel", headers=h_hdr).status_code == 409

    # Collect (weigh & create transaction)
    collected = client.post(
        f"/api/v1/pickups/{p2_id}/collect",
        headers=k2_hdr,
        json={"actual_weight_kg": 4.8, "rate_per_kg": 400.0},
    )
    assert collected.status_code == 200
    assert collected.json()["status"] == "collected"
    tx_id = collected.json()["transaction"]["id"]

    # Duplicate completion blocked -> 409
    assert (
        client.post(
            f"/api/v1/pickups/{p2_id}/complete",
            headers=k2_hdr,
            json={"actual_weight_kg": 4.8, "rate_per_kg": 400.0},
        ).status_code
        == 409
    )

    # Household handover confirmation -> completed
    confirmed = client.post(
        f"/api/v1/pickups/{p2_id}/confirm-handover",
        headers=h_hdr,
        json={"notes": "Cash received"},
    )
    assert confirmed.status_code == 200
    c_data = confirmed.json()
    assert c_data["status"] == "completed"
    assert c_data["household_handover_confirmed"] is True
    assert c_data["collector_handover_confirmed"] is True
    assert len(c_data["status_history"]) == 7

    # Duplicate handover confirmation blocked -> 409
    assert client.post(f"/api/v1/pickups/{p2_id}/confirm-handover", headers=h_hdr).status_code == 409

    # Recycler intake rejects fabricated excess weight > 4.8 kg -> 400
    assert (
        client.post(
            "/api/v1/recyclers/batches",
            headers=r_hdr,
            json={
                "material_category": "Metal",
                "intake_weight_kg": 10.0,
                "pickup_id": p2_id,
            },
        ).status_code
        == 400
    )

    # Valid batch links transaction_id and blocks duplicate pickup batch -> 409
    batch = client.post(
        "/api/v1/recyclers/batches",
        headers=r_hdr,
        json={
            "material_category": "Metal",
            "intake_weight_kg": 4.8,
            "pickup_id": p2_id,
        },
    )
    assert batch.status_code == 201
    assert batch.json()["transaction_id"] == tx_id

    assert (
        client.post(
            "/api/v1/recyclers/batches",
            headers=r_hdr,
            json={
                "material_category": "Metal",
                "intake_weight_kg": 4.8,
                "pickup_id": p2_id,
            },
        ).status_code
        == 409
    )


def test_scrap_dna_public_privacy_hmac_expiry_and_transfer_guards(
    phase3_client: tuple[TestClient, sessionmaker],
):
    client, session_factory = phase3_client
    h1 = _register(client, email="dna1@example.com", role="household", name="Issuer")
    h2 = _register(client, email="dna2@example.com", role="household", name="Stranger")
    rec = _register(client, email="dnar@example.com", role="recycler", name="Recycler")

    h1_hdr = {"Authorization": f"Bearer {h1['access_token']}"}
    h2_hdr = {"Authorization": f"Bearer {h2['access_token']}"}

    created = client.post(
        "/api/v1/scrap-dna",
        headers=h1_hdr,
        json={"material_category": "Plastic", "weight_kg": 6.0},
    )
    assert created.status_code == 201
    code = created.json()["passport_code"]
    assert created.json()["signature_valid"] is True

    # Privacy-safe public endpoint strips actor/user IDs
    pub = client.get(f"/api/v1/scrap-dna/public/{code}")
    assert pub.status_code == 200
    pub_json = pub.json()
    assert "created_by_user_id" not in pub_json
    assert "current_custodian_id" not in pub_json
    assert pub_json["signature_valid"] is True

    # Invalid passport -> 404
    assert client.get("/api/v1/scrap-dna/public/SDNA-NONEXISTENT").status_code == 404

    # Stranger household cannot transfer custody -> 403
    assert (
        client.post(
            f"/api/v1/scrap-dna/{code}/transfer",
            headers=h2_hdr,
            json={"to_custodian_id": rec["user"]["id"]},
        ).status_code
        == 403
    )

    # Holder transfers custody cleanly
    xfer = client.post(
        f"/api/v1/scrap-dna/{code}/transfer",
        headers=h1_hdr,
        json={"to_custodian_id": rec["user"]["id"], "stage": "received_by_recycler"},
    )
    assert xfer.status_code == 200
    assert xfer.json()["current_custodian_id"] == rec["user"]["id"]
    assert xfer.json()["current_stage"] == "received_by_recycler"

    # Expired passport blocks custody transfer -> 410 Gone
    with session_factory() as db:
        row = db.query(ScrapDnaPassport).filter(ScrapDnaPassport.passport_code == code).one()
        row.expires_at = datetime.now(timezone.utc) - timedelta(days=1)
        db.commit()

    assert (
        client.post(
            f"/api/v1/scrap-dna/{code}/transfer",
            headers={"Authorization": f"Bearer {rec['access_token']}"},
            json={"to_custodian_id": h1["user"]["id"]},
        ).status_code
        == 410
    )


def test_production_mode_rejects_sqlite_fallback():
    with pytest.raises(ValidationError):
        Settings(
            _env_file=None,
            ENVIRONMENT="production",
            DATABASE_URL="sqlite:///local.db",
            SECRET_KEY="test-production-secret-key-at-least-32-bytes",
            BACKEND_CORS_ORIGINS=["https://app.kabadisetu.in"],
        )


def test_production_mode_rejects_default_or_short_secret_key():
    with pytest.raises(ValidationError):
        Settings(
            _env_file=None,
            ENVIRONMENT="production",
            DATABASE_URL="postgresql+psycopg2://user:pass@localhost:5432/kabadisetu",
            BACKEND_CORS_ORIGINS=["https://app.kabadisetu.in"],
        )
    with pytest.raises(ValidationError):
        Settings(
            _env_file=None,
            ENVIRONMENT="production",
            DATABASE_URL="postgresql+psycopg2://user:pass@localhost:5432/kabadisetu",
            SECRET_KEY="too-short",
            BACKEND_CORS_ORIGINS=["https://app.kabadisetu.in"],
        )


def test_production_mode_rejects_wildcard_cors():
    with pytest.raises(ValidationError):
        Settings(
            _env_file=None,
            ENVIRONMENT="production",
            DATABASE_URL="postgresql+psycopg2://user:pass@localhost:5432/kabadisetu",
            SECRET_KEY="test-production-secret-key-at-least-32-bytes",
            BACKEND_CORS_ORIGINS=["*"],
        )


def test_production_mode_rejects_placeholder_password_and_normalizes_postgres_scheme():
    assert normalize_database_url("postgres://u:p@host:5432/db") == "postgresql+psycopg2://u:p@host:5432/db"
    assert normalize_database_url("postgresql://u:p@host:5432/db") == "postgresql+psycopg2://u:p@host:5432/db"

    with pytest.raises(ValidationError):
        Settings(
            _env_file=None,
            ENVIRONMENT="production",
            DATABASE_URL="postgresql+psycopg2://user:your_password@localhost:5432/kabadisetu",
            SECRET_KEY="test-production-secret-key-at-least-32-bytes",
            BACKEND_CORS_ORIGINS=["https://app.kabadisetu.in"],
        )

    with pytest.raises(ValidationError):
        Settings(
            _env_file=None,
            ENVIRONMENT="production",
            DATABASE_URL="postgresql+psycopg2://user:strongpass@localhost:5432/kabadisetu",
            SECRET_KEY="change-this-to-a-super-secret-key-in-production",
            BACKEND_CORS_ORIGINS=["https://app.kabadisetu.in"],
        )
