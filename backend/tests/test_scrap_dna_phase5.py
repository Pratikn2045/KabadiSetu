"""Unit and integration tests for Phase 5 Advanced ScrapDNA Material Passports."""

from __future__ import annotations

import io
import sys
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from pathlib import Path
from typing import Generator

import pytest
from PIL import Image
from sqlalchemy import select
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

BACKEND_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = BACKEND_DIR.parent
for p in (str(BACKEND_DIR), str(REPO_ROOT)):
    if p not in sys.path:
        sys.path.insert(0, p)

from app.core.rate_limit import rate_limiter  # noqa: E402
from app.core.security import hash_password  # noqa: E402
from app.db.session import Base, build_engine, get_db  # noqa: E402
from app.main import app  # noqa: E402
from app.models.recycler import RecyclerProfile  # noqa: E402
from app.models.scrap_dna import ScrapDnaEvent  # noqa: E402
from app.models.user import User, UserRole  # noqa: E402


@pytest.fixture()
def dna_env(tmp_path: Path) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    rate_limiter.reset()
    db_path = tmp_path / "scrap_dna_phase5.db"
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


def _register(client: TestClient, email: str, role: str, name: str) -> dict:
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


def _hdr(auth_payload: dict) -> dict:
    return {"Authorization": f"Bearer {auth_payload['access_token']}"}


def _png_bytes() -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (16, 16), color=(30, 140, 60)).save(buf, format="PNG")
    return buf.getvalue()


def test_collective_provenance_auction_intake_evidence_processing_and_tamper_detection(
    dna_env: tuple[TestClient, sessionmaker],
) -> None:
    client, session_factory = dna_env

    c1 = _register(client, "dna.c1@example.com", "kabadiwala", "Lead Collector")
    c2 = _register(client, "dna.c2@example.com", "kabadiwala", "Partner Collector")
    r1 = _register(client, "dna.rec@example.com", "recycler", "EcoMill Plant")
    outsider = _register(client, "dna.out@example.com", "household", "Random Outsider")

    with session_factory() as db:
        db.add(
            User(
                full_name="DNA Admin",
                email="dna.admin@example.com",
                password_hash=hash_password("KabadiPassphrase2026!"),
                role=UserRole.admin.value,
                city="Pune",
                is_active=True,
            )
        )
        db.add(
            RecyclerProfile(
                user_id=r1["user"]["id"],
                facility_name="EcoMill Recycling Plant",
                city="Pune",
                accepted_categories_json='["plastic"]',
                is_verified=True,
            )
        )
        db.commit()

    admin = client.post(
        "/api/v1/auth/login",
        json={"identifier": "dna.admin@example.com", "password": "KabadiPassphrase2026!"},
    ).json()

    # Build group + 2 collector inventory lots (20kg & 10kg), issue parent passport on c1's lot
    grp = client.post(
        "/api/v1/collector/pooling/groups",
        headers=_hdr(c1),
        json={"name": "Pune DNA Collective", "city": "Pune", "primary_material": "plastic"},
    ).json()
    client.post(f"/api/v1/collector/pooling/groups/{grp['id']}/invite", headers=_hdr(c1), json={"collector_user_id": c2["user"]["id"]})
    client.post(f"/api/v1/collector/pooling/groups/{grp['id']}/join", headers=_hdr(c2))

    l1 = client.post("/api/v1/collector/business/inventory", headers=_hdr(c1), json={"material_category": "plastic", "quantity": "20.000", "unit": "kg", "acquisition_source": "opening_stock"}).json()
    l2 = client.post("/api/v1/collector/business/inventory", headers=_hdr(c2), json={"material_category": "plastic", "quantity": "10.000", "unit": "kg", "acquisition_source": "opening_stock"}).json()

    # Parent inventory passport for lot 1
    parent_pp = client.post(
        "/api/v1/scrap-dna/from-source",
        headers=_hdr(c1),
        json={"source_type": "inventory_lot", "source_id": l1["id"]},
    )
    assert parent_pp.status_code == 201, parent_pp.text
    parent_id = parent_pp.json()["id"]

    # Repeating from-source returns same passport idempotently (no duplicate)
    parent_dup = client.post(
        "/api/v1/scrap-dna/from-source",
        headers=_hdr(c1),
        json={"source_type": "inventory_lot", "source_id": l1["id"]},
    )
    assert parent_dup.json()["id"] == parent_id

    pool = client.post(
        "/api/v1/collector/pooling/pools",
        headers=_hdr(c1),
        json={"group_id": grp["id"], "title": "HDPE DNA Batch", "material_category": "plastic", "material_grade": "HDPE", "accepted_quality": "clean", "unit": "kg", "target_quantity": "30.000", "min_threshold_quantity": "20.000"},
    ).json()
    client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/open", headers=_hdr(c1))
    p1 = client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/contributions", headers=_hdr(c1), json={"inventory_item_id": l1["id"], "material_category": "plastic", "material_grade": "HDPE", "quality": "clean", "quantity": "20.000", "unit": "kg", "source_type": "inventory_lot", "consent_confirmed": True}).json()
    client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/contributions/{p1['contributions'][0]['id']}/accept", headers=_hdr(c1))
    p2 = client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/contributions", headers=_hdr(c2), json={"inventory_item_id": l2["id"], "material_category": "plastic", "material_grade": "HDPE", "quality": "clean", "quantity": "10.000", "unit": "kg", "source_type": "inventory_lot", "consent_confirmed": True}).json()
    c2_cid = next(x["id"] for x in p2["contributions"] if x["collector_user_id"] == c2["user"]["id"])
    client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/contributions/{c2_cid}/accept", headers=_hdr(c1))
    client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/ready", headers=_hdr(c1))
    client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/approve-commit", headers=_hdr(c1))
    client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/approve-commit", headers=_hdr(c2))
    client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/complete", headers=_hdr(c1), json={})

    # Issue collective ScrapDNA passport -> preserves both contributors + links parent passport!
    col_pp = client.post(
        "/api/v1/scrap-dna/from-source",
        headers=_hdr(c1),
        json={"source_type": "collective_pool", "source_id": pool["id"]},
    )
    assert col_pp.status_code == 201, col_pp.text
    col_data = col_pp.json()
    col_code = col_data["passport_code"]
    assert len(col_data["provenance_links"]) == 2
    c1_link = next(l for l in col_data["provenance_links"] if l["contributor_user_id"] == c1["user"]["id"])
    assert c1_link["parent_passport_id"] == parent_id
    assert Decimal(c1_link["share_percentage"]) == Decimal("66.67")
    assert col_data["event_chain_valid"] is True

    # Collective Auction -> Bid -> Close -> Award -> Weigh & Receive (29.4 kg)
    closes_at = (datetime.now(timezone.utc) + timedelta(hours=3)).isoformat()
    auc = client.post("/api/v1/auctions", headers=_hdr(c1), json={"auction_kind": "collective", "scrap_pool_id": pool["id"], "reserve_price_total": "900.00", "authorization_confirmed": True, "closes_at": closes_at}).json()
    bid = client.post(f"/api/v1/auctions/{auc['id']}/bids", headers=_hdr(r1), json={"bid_amount_total": "1050.00"}).json()
    client.post(f"/api/v1/auctions/{auc['id']}/close", headers=_hdr(c1), json={})
    client.post(f"/api/v1/auctions/{auc['id']}/award", headers=_hdr(c1), json={"winning_bid_id": bid["id"]})
    client.post(f"/api/v1/auctions/{auc['id']}/fulfillment", headers=_hdr(r1), json={"fulfillment_status": "weighed_and_received", "measured_weight_kg": "29.400"})

    # Reload passport -> auto-synced with auction award + intake batch, honest weight diff (-0.600), and payment still 'unpaid'!
    synced_pp = client.get(f"/api/v1/scrap-dna/{col_code}", headers=_hdr(r1)).json()
    assert synced_pp["auction_id"] == auc["id"]
    assert synced_pp["batch_id"] is not None
    assert synced_pp["auction_payment_status"] == "unpaid"
    assert Decimal(synced_pp["declared_vs_received_diff_kg"]) == Decimal("-0.600")
    assert synced_pp["processing_status"] == "received"

    # Recycler cannot falsely self-certify as independently_certified
    bad_cert = client.post(
        f"/api/v1/scrap-dna/{col_code}/processing",
        headers=_hdr(r1),
        json={"processing_status": "recycled_recovered", "claim_level": "independently_certified"},
    )
    assert bad_cert.status_code == 403

    # Recycler declares recovery cleanly
    proc_resp = client.post(
        f"/api/v1/scrap-dna/{col_code}/processing",
        headers=_hdr(r1),
        json={"processing_status": "recycled_recovered", "claim_level": "declared_by_recycler", "client_event_id": "proc-rec-1"},
    )
    assert proc_resp.status_code == 200
    assert proc_resp.json()["processing_status"] == "recycled_recovered"
    assert proc_resp.json()["processing_claim_level"] == "declared_by_recycler"

    # Upload real PNG evidence + verify private access control & public QR redaction
    bad_ev = client.post(
        f"/api/v1/scrap-dna/{col_code}/evidence",
        headers=_hdr(r1),
        data={"evidence_type": "weighment_record", "title": "Fake File"},
        files={"file": ("fake.png", b"not-an-image", "image/png")},
    )
    assert bad_ev.status_code == 400

    good_ev = client.post(
        f"/api/v1/scrap-dna/{col_code}/evidence",
        headers=_hdr(r1),
        data={"evidence_type": "weighment_record", "title": "Weighbridge Slip"},
        files={"file": ("slip.png", _png_bytes(), "image/png")},
    )
    assert good_ev.status_code == 200, good_ev.text
    ev_id = good_ev.json()["evidences"][0]["id"]

    # Contributor c2 & recycler r1 can fetch private evidence; unrelated outsider gets 403
    assert client.get(f"/api/v1/scrap-dna/{col_code}/evidence/{ev_id}/file", headers=_hdr(c2)).status_code == 200
    assert client.get(f"/api/v1/scrap-dna/{col_code}/evidence/{ev_id}/file", headers=_hdr(outsider)).status_code == 403

    # Public QR check exposes count + verification validity without private files or PII
    pub = client.get(f"/api/v1/scrap-dna/public/{col_code}").json()
    assert pub["evidence_count"] == 1
    assert pub["contributor_count"] == 2
    assert pub["signature_valid"] is True
    assert pub["event_chain_valid"] is True
    assert "provenance_links" not in pub
    assert "evidences" not in pub

    # Admin certifies independently
    audit_resp = client.post(
        f"/api/v1/scrap-dna/{col_code}/admin-audit",
        headers=_hdr(admin),
        json={"verification_status": "independently_audited", "processing_claim_level": "independently_certified", "notes": "Verified weighbridge slip and intake batch."},
    )
    assert audit_resp.status_code == 200
    assert audit_resp.json()["verification_status"] == "independently_audited"
    assert audit_resp.json()["processing_claim_level"] == "independently_certified"

    # Tamper detection: alter an event stage in DB directly -> event_chain_valid drops to False!
    with session_factory() as db:
        ev_row = db.scalar(select(ScrapDnaEvent).where(ScrapDnaEvent.passport_id == col_data["id"]).order_by(ScrapDnaEvent.sequence_no.asc()))
        ev_row.stage = "tampered_stage"
        db.commit()

    tampered = client.get(f"/api/v1/scrap-dna/public/{col_code}").json()
    assert tampered["event_chain_valid"] is False
