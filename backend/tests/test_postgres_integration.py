"""PostgreSQL integration tests: Alembic migrations, pooling, health checks, and E2E persistence.

Runs against an actual PostgreSQL database when POSTGRES_TEST_DATABASE_URL (or
TEST_DATABASE_URL starting with postgresql) is configured in the environment.
"""

from __future__ import annotations

import io
import os
import sys
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from pathlib import Path
from typing import Generator

import pytest
from alembic import command
from alembic.config import Config
from PIL import Image
from sqlalchemy import inspect, text
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

BACKEND_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = BACKEND_DIR.parent
for p in (str(BACKEND_DIR), str(REPO_ROOT)):
    if p not in sys.path:
        sys.path.insert(0, p)

from ai_vision.src.detector import WasteDetectorConfig, WasteYoloDetector  # noqa: E402
from app.core.config import normalize_database_url, settings  # noqa: E402
from app.core.rate_limit import rate_limiter  # noqa: E402
from app.core.security import hash_password  # noqa: E402
from app.db import session as db_session  # noqa: E402
from app.db.session import build_engine, configure_engine, get_db  # noqa: E402
from app.main import app  # noqa: E402
from app.models.pricing import Material  # noqa: E402
from app.models.user import User, UserRole  # noqa: E402
from app.services.vision_service import VisionService, get_vision_service  # noqa: E402


def _get_postgres_test_url() -> str | None:
    raw = (
        os.getenv("POSTGRES_TEST_DATABASE_URL", "").strip()
        or os.getenv("TEST_DATABASE_URL", "").strip()
    )
    if not raw:
        return None
    normalized = normalize_database_url(raw)
    if normalized.lower().startswith("postgresql"):
        return normalized
    return None


PG_TEST_URL = _get_postgres_test_url()

pytestmark = pytest.mark.skipif(
    PG_TEST_URL is None,
    reason="Set POSTGRES_TEST_DATABASE_URL to run real PostgreSQL integration tests.",
)


def _alembic_config(pg_url: str) -> Config:
    cfg = Config(str(BACKEND_DIR / "alembic.ini"))
    cfg.set_main_option("script_location", str(BACKEND_DIR / "alembic"))
    cfg.set_main_option("sqlalchemy.url", pg_url)
    return cfg


def _reset_public_schema(pg_url: str) -> None:
    eng = build_engine(pg_url)
    try:
        with eng.begin() as conn:
            conn.execute(text("DROP SCHEMA IF EXISTS public CASCADE"))
            conn.execute(text("CREATE SCHEMA public"))
    finally:
        eng.dispose()


def _png_bytes() -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (64, 64), color=(15, 110, 50)).save(buf, format="PNG")
    return buf.getvalue()


@pytest.fixture()
def migrated_pg_url(monkeypatch) -> Generator[str, None, None]:
    assert PG_TEST_URL is not None
    _reset_public_schema(PG_TEST_URL)
    monkeypatch.setenv("DATABASE_URL", PG_TEST_URL)
    monkeypatch.setattr(settings, "DATABASE_URL", PG_TEST_URL)

    cfg = _alembic_config(PG_TEST_URL)
    command.upgrade(cfg, "head")
    prev_url = settings.DATABASE_URL
    configure_engine(PG_TEST_URL)
    try:
        yield PG_TEST_URL
    finally:
        app.dependency_overrides.clear()
        rate_limiter.reset()
        configure_engine(prev_url)


def test_postgres_migrations_constraints_indexes_and_rollback(migrated_pg_url: str):
    eng = build_engine(migrated_pg_url)
    try:
        insp = inspect(eng)
        tables = set(insp.get_table_names())
        expected_tables = {
            "alembic_version",
            "users",
            "refresh_tokens",
            "audit_logs",
            "vision_scans",
            "waste_listings",
            "materials",
            "market_prices",
            "pickup_requests",
            "pickup_status_history",
            "transactions",
            "recycler_profiles",
            "recycler_batches",
            "scrap_dna_passports",
            "scrap_dna_events",
            "pickup_offers",
            "collector_contacts",
            "collector_inventory_items",
            "collector_ledger_entries",
            "collector_cashbook_entries",
            "collector_groups",
            "collector_group_members",
            "scrap_pools",
            "pool_contributions",
            "pool_lifecycle_events",
            "scrap_auctions",
            "auction_bids",
            "auction_bid_history",
            "auction_awards",
            "auction_settlement_payments",
            "auction_contributor_payouts",
            "auction_audit_events",
            "collector_voice_sync_ops",
            "scrap_dna_provenance_links",
            "scrap_dna_evidences",
            "worker_profiles",
            "training_courses",
            "training_lessons",
            "training_enrollments",
            "training_certificates",
            "safety_guides",
            "safety_checklists",
            "safety_incidents",
            "welfare_schemes",
            "saved_worker_schemes",
            "worker_support_requests",
            "group_worker_initiatives",
            "group_initiative_attendance",
        }
        assert expected_tables.issubset(tables)

        with eng.connect() as conn:
            rev = conn.execute(text("SELECT version_num FROM alembic_version")).scalar()
            assert rev == "0016_worker_training_safety_welfare"
            mat_count = conn.execute(text("SELECT COUNT(*) FROM materials")).scalar()
            assert mat_count == 8

        # Verify key PostgreSQL indexes, FKs, unique & check constraints
        recycler_indexes = {idx["name"] for idx in insp.get_indexes("recycler_profiles")}
        assert "ix_recycler_profiles_verified_city" in recycler_indexes

        batch_uniques = {uc["name"] for uc in insp.get_unique_constraints("recycler_batches")}
        assert "uq_recycler_batches_pickup_id" in batch_uniques

        tx_fks = insp.get_foreign_keys("transactions")
        assert {fk["referred_table"] for fk in tx_fks} >= {"pickup_requests", "waste_listings", "users"}

        pickup_checks = {ck["name"] for ck in insp.get_check_constraints("pickup_requests")}
        assert "ck_pickup_requests_valid_status" in pickup_checks
    finally:
        eng.dispose()

    # Verify safe downgrade to 0007 and re-upgrade back to head on PostgreSQL
    cfg = _alembic_config(migrated_pg_url)
    command.downgrade(cfg, "0007_matching_composite_indexes")
    eng2 = build_engine(migrated_pg_url)
    try:
        with eng2.connect() as conn:
            rev_mid = conn.execute(text("SELECT version_num FROM alembic_version")).scalar()
            assert rev_mid == "0007_matching_composite_indexes"
        assert "pickup_status_history" not in set(inspect(eng2).get_table_names())
    finally:
        eng2.dispose()

    command.upgrade(cfg, "head")
    eng3 = build_engine(migrated_pg_url)
    try:
        with eng3.connect() as conn:
            rev_head = conn.execute(text("SELECT version_num FROM alembic_version")).scalar()
            assert rev_head == "0016_worker_training_safety_welfare"
        assert "pickup_status_history" in set(inspect(eng3).get_table_names())
        assert "collector_ledger_entries" in set(inspect(eng3).get_table_names())
        assert "scrap_pools" in set(inspect(eng3).get_table_names())
        assert "scrap_auctions" in set(inspect(eng3).get_table_names())
        assert "collector_voice_sync_ops" in set(inspect(eng3).get_table_names())
        assert "scrap_dna_provenance_links" in set(inspect(eng3).get_table_names())
        assert "worker_profiles" in set(inspect(eng3).get_table_names())
        assert "training_certificates" in set(inspect(eng3).get_table_names())
        assert "welfare_schemes" in set(inspect(eng3).get_table_names())
        assert "worker_support_requests" in set(inspect(eng3).get_table_names())
    finally:
        eng3.dispose()


def test_postgres_pooling_health_and_end_to_end_persistence_across_restart(
    migrated_pg_url: str,
    tmp_path: Path,
):
    rate_limiter.reset()

    # Seed an admin in PostgreSQL
    with db_session.SessionLocal() as db:
        db.add(
            User(
                email="pg.admin@kabadisetu.in",
                full_name="PG Admin",
                password_hash=hash_password("KabadiAdminPassphrase123!"),
                role=UserRole.admin.value,
                is_active=True,
                is_verified=True,
            )
        )
        db.commit()

    class _FakeBox:
        cls = 0
        conf = 0.92
        xyxy = [[5.0, 5.0, 48.0, 52.0]]

    class _FakeModel:
        names = {0: "plastic"}

        def predict(self, source, conf, verbose=False):
            class _Res:
                names = {0: "plastic"}
                boxes = [_FakeBox()]

            return [_Res()]

    weights = tmp_path / "best.pt"
    weights.write_bytes(b"pt-stub")
    fake_detector = WasteYoloDetector(
        config=WasteDetectorConfig(model_path=str(weights), confidence_threshold=0.5),
        model_loader=lambda _p: _FakeModel(),
    )
    app.dependency_overrides[get_vision_service] = lambda: VisionService(detector=fake_detector)

    with TestClient(app) as client:
        # 1. Health & pooling check
        health = client.get("/health")
        assert health.status_code == 200
        h_data = health.json()
        assert h_data["database"]["connected"] is True
        assert h_data["database"]["dialect"] == "postgresql"
        assert h_data["database"]["migration_revision"] == "0016_worker_training_safety_welfare"
        assert h_data["database"]["pool"]["pool_class"] == "QueuePool"

        v1_health = client.get("/api/v1/health")
        assert v1_health.status_code == 200
        assert v1_health.json()["database"]["dialect"] == "postgresql"

        # 2. Register Household, Kabadiwala, Recycler + Login Admin + Refresh Token
        hh = client.post(
            "/api/v1/auth/register",
            json={"full_name": "PG Household", "email": "pg.hh@example.com", "password": "KabadiPassphrase2026!", "role": "household", "city": "Pune"},
        ).json()
        kab = client.post(
            "/api/v1/auth/register",
            json={"full_name": "PG Kabadi", "email": "pg.kab@example.com", "password": "KabadiPassphrase2026!", "role": "kabadiwala", "city": "Pune"},
        ).json()
        rec = client.post(
            "/api/v1/auth/register",
            json={"full_name": "PG Recycler", "email": "pg.rec@example.com", "password": "KabadiPassphrase2026!", "role": "recycler", "city": "Pune"},
        ).json()
        admin = client.post(
            "/api/v1/auth/login",
            json={"identifier": "pg.admin@kabadisetu.in", "password": "KabadiAdminPassphrase123!"},
        ).json()
        refreshed = client.post(
            "/api/v1/auth/refresh",
            json={"refresh_token": hh["refresh_token"]},
        )
        assert refreshed.status_code == 200
        h_hdr = {"Authorization": f"Bearer {refreshed.json()['access_token']}"}
        k_hdr = {"Authorization": f"Bearer {kab['access_token']}"}
        r_hdr = {"Authorization": f"Bearer {rec['access_token']}"}
        a_hdr = {"Authorization": f"Bearer {admin['access_token']}"}

        # 3. Admin material rate & recycler verification
        assert client.post(
            "/api/v1/admin/materials",
            headers=a_hdr,
            json={"id": "pet_pg", "name": "PET Bottles", "category_id": "plastic", "recyclable": True},
        ).status_code in (200, 201)
        assert client.put(
            "/api/v1/valuation/rates/pet_pg",
            headers=a_hdr,
            json={"rate_per_kg": 28.0, "currency": "INR", "pricing_source": "PG Mandi Index"},
        ).status_code in (200, 201)
        rec_profile = client.put(
            "/api/v1/recyclers/me",
            headers=r_hdr,
            json={"facility_name": "PG Eco Facility", "city": "Pune", "area": "Aundh", "accepted_categories": ["Plastic"]},
        ).json()
        assert client.post(
            f"/api/v1/recyclers/{rec_profile['id']}/verify",
            headers=a_hdr,
            json={"is_verified": True},
        ).status_code == 200

        # 4. Vision scan + Household listing
        scan = client.post(
            "/api/v1/vision/detect",
            headers=h_hdr,
            files={"file": ("pet.png", _png_bytes(), "image/png")},
        )
        assert scan.status_code == 200
        scan_id = scan.json()["scan_id"]
        assert scan_id is not None

        listing = client.post(
            "/api/v1/listings",
            headers=h_hdr,
            json={"title": "PG PET Lot", "category": "Plastic", "estimated_weight_kg": 5.0, "city": "Pune", "ai_scan_id": scan_id, "status": "open"},
        ).json()

        # 5. Kabadiwala offer -> Household accept -> Full pickup lifecycle & dual confirmation
        offer = client.post(
            "/api/v1/offers",
            headers=k_hdr,
            json={"listing_id": listing["id"], "offered_rate_per_kg": 29.0},
        ).json()
        accepted = client.post(f"/api/v1/offers/{offer['id']}/accept", headers=h_hdr).json()
        pickup_id = accepted["pickup_id"]

        assert client.post(f"/api/v1/pickups/{pickup_id}/accept", headers=k_hdr).status_code == 200
        assert client.post(f"/api/v1/pickups/{pickup_id}/schedule", headers=k_hdr, json={"scheduled_for": "Tomorrow 10 AM"}).status_code == 200
        assert client.post(f"/api/v1/pickups/{pickup_id}/start", headers=k_hdr).status_code == 200
        col = client.post(f"/api/v1/pickups/{pickup_id}/collect", headers=k_hdr, json={"actual_weight_kg": 5.5, "rate_per_kg": 29.0})
        assert col.status_code == 200
        done = client.post(f"/api/v1/pickups/{pickup_id}/confirm-handover", headers=h_hdr)
        assert done.status_code == 200
        tx_id = done.json()["transaction"]["id"]
        assert done.json()["status"] == "completed"
        assert done.json()["transaction"]["total_amount_inr"] == 159.5

        # 6. ScrapDNA passport + custody event + transfer
        dna = client.post(
            "/api/v1/scrap-dna",
            headers=h_hdr,
            json={"material_category": "Plastic", "weight_kg": 5.5, "listing_id": listing["id"], "pickup_id": pickup_id},
        ).json()
        code = dna["passport_code"]
        assert client.post(
            f"/api/v1/scrap-dna/{code}/transfer",
            headers=h_hdr,
            json={"to_custodian_id": rec["user"]["id"], "stage": "received_by_recycler"},
        ).status_code == 200

        # 7. Recycler intake batch + duplicate pickup_id rejection
        batch = client.post(
            "/api/v1/recyclers/batches",
            headers=r_hdr,
            json={"material_category": "Plastic", "intake_weight_kg": 5.5, "pickup_id": pickup_id},
        )
        assert batch.status_code == 201
        assert batch.json()["transaction_id"] == tx_id

        dup_batch = client.post(
            "/api/v1/recyclers/batches",
            headers=r_hdr,
            json={"material_category": "Plastic", "intake_weight_kg": 5.5, "pickup_id": pickup_id},
        )
        assert dup_batch.status_code == 409

    # 8. Simulate full application restart: dispose engine pool, rebind, and query all records
    configure_engine(migrated_pg_url)
    with TestClient(app) as restarted_client:
        login_after = restarted_client.post(
            "/api/v1/auth/login",
            json={"identifier": "pg.hh@example.com", "password": "KabadiPassphrase2026!"},
        )
        assert login_after.status_code == 200
        hh_tok = {"Authorization": f"Bearer {login_after.json()['access_token']}"}

        assert restarted_client.get(f"/api/v1/listings/{listing['id']}", headers=hh_tok).json()["status"] == "completed"
        pickups_after = restarted_client.get("/api/v1/pickups", headers=hh_tok).json()
        matched_pickup = next(p for p in pickups_after if p["id"] == pickup_id)
        assert matched_pickup["status"] == "completed"
        assert matched_pickup["transaction"]["id"] == tx_id
        assert len(matched_pickup["status_history"]) >= 6
        assert len(restarted_client.get("/api/v1/pickups/transactions", headers=hh_tok).json()) == 1
        assert len(restarted_client.get("/api/v1/vision/scans", headers=hh_tok).json()) == 1
        pub_dna = restarted_client.get(f"/api/v1/scrap-dna/public/{code}").json()
        assert pub_dna["current_stage"] == "received_by_recycler"
        assert pub_dna["signature_valid"] is True
        assert len(pub_dna["events"]) == 2
        assert len(restarted_client.get("/api/v1/recyclers/batches", headers=r_hdr).json()) == 1
        rates = restarted_client.get("/api/v1/valuation/rates").json()
        assert any(m["id"] == "pet_pg" and m["rate_per_kg"] == 28.0 for m in rates["materials"])
        logs = restarted_client.get("/api/v1/admin/audit-logs", headers=a_hdr).json()
        assert any(entry["action"] == "recycler.batch_created" for entry in logs)

    # 9. Verify Phase 1 Collector Business Management persistence on PostgreSQL across restart
    with TestClient(app) as cb_client:
        buyer = cb_client.post(
            "/api/v1/collector/business/contacts",
            headers=k_hdr,
            json={"name": "PG Mandi Buyer", "contact_type": "buyer", "phone": "+919876543210"},
        ).json()
        cb_dash = cb_client.get("/api/v1/collector/business/dashboard", headers=k_hdr).json()
        assert float(cb_dash["collected_quantity_kg"]) == 5.5
        assert float(cb_dash["purchase_cost_inr"]) == 159.5

        sale = cb_client.post(
            "/api/v1/collector/business/ledger",
            headers=k_hdr,
            json={
                "entry_type": "sale",
                "material_category": "Plastic",
                "quantity": "2.500",
                "rate_per_unit": "35.00",
                "amount_paid": "50.00",
                "payment_mode": "upi",
                "contact_id": buyer["id"],
            },
        )
        assert sale.status_code == 201
        assert cb_client.post(
            "/api/v1/collector/business/cashbook",
            headers=k_hdr,
            json={"kind": "expense", "category": "transport", "amount": "20.00", "description": "Fuel"},
        ).status_code == 201

    configure_engine(migrated_pg_url)
    with TestClient(app) as cb_restarted:
        dash_after = cb_restarted.get("/api/v1/collector/business/dashboard", headers=k_hdr).json()
        assert dash_after["sales_revenue_inr"] == "87.50"
        assert dash_after["available_inventory_kg"] == "3.000"
        assert dash_after["receivable_balance_inr"] == "37.50"
        assert dash_after["operating_expenses_inr"] == "20.00"

    # 10. Verify Phase 2 Collective Scrap Pooling persistence on PostgreSQL across restart
    with TestClient(app) as pool_client:
        pg_c2 = pool_client.post(
            "/api/v1/auth/register",
            json={"full_name": "PG Peer Collector", "email": "pg.kab2@example.com", "password": "KabadiPassphrase2026!", "role": "kabadiwala", "city": "Pune"},
        ).json()
        k2_hdr = {"Authorization": f"Bearer {pg_c2['access_token']}"}
        lot_c2 = pool_client.post(
            "/api/v1/collector/business/inventory",
            headers=k2_hdr,
            json={"material_category": "Plastic", "quantity": "4.000", "unit": "kg", "acquisition_source": "direct_purchase"},
        ).json()
        pg_group = pool_client.post(
            "/api/v1/collector/pooling/groups",
            headers=k_hdr,
            json={"name": "PG Pune Plastic Collective", "primary_material": "plastic"},
        ).json()
        assert pool_client.post(
            f"/api/v1/collector/pooling/groups/{pg_group['id']}/join",
            headers=k2_hdr,
        ).status_code == 200
        pg_pool = pool_client.post(
            "/api/v1/collector/pooling/pools",
            headers=k_hdr,
            json={
                "group_id": pg_group["id"],
                "title": "PG Collective PET Pool",
                "material_category": "plastic",
                "unit": "kg",
                "target_quantity": "10.000",
                "min_threshold_quantity": "5.000",
                "open_immediately": True,
            },
        ).json()
        inv_c1 = pool_client.get("/api/v1/collector/business/inventory", headers=k_hdr).json()
        lot_c1_id = next(x["id"] for x in inv_c1 if x["material_category"].lower() == "plastic")
        prop1 = pool_client.post(
            f"/api/v1/collector/pooling/pools/{pg_pool['id']}/contributions",
            headers=k_hdr,
            json={"inventory_item_id": lot_c1_id, "material_category": "plastic", "quality": "clean", "quantity": "3.000", "unit": "kg", "source_type": "inventory_lot", "consent_confirmed": True},
        ).json()
        c1_cid = prop1["contributions"][0]["id"]
        pool_client.post(f"/api/v1/collector/pooling/pools/{pg_pool['id']}/contributions/{c1_cid}/accept", headers=k_hdr)
        prop2 = pool_client.post(
            f"/api/v1/collector/pooling/pools/{pg_pool['id']}/contributions",
            headers=k2_hdr,
            json={"inventory_item_id": lot_c2["id"], "material_category": "plastic", "quality": "clean", "quantity": "3.000", "unit": "kg", "source_type": "inventory_lot", "consent_confirmed": True},
        ).json()
        c2_cid = next(c["id"] for c in prop2["contributions"] if c["collector_user_id"] == pg_c2["user"]["id"])
        pool_client.post(f"/api/v1/collector/pooling/pools/{pg_pool['id']}/contributions/{c2_cid}/accept", headers=k_hdr)
        pool_client.post(f"/api/v1/collector/pooling/pools/{pg_pool['id']}/ready", headers=k_hdr)
        pool_client.post(f"/api/v1/collector/pooling/pools/{pg_pool['id']}/approve-commit", headers=k_hdr)
        pool_client.post(f"/api/v1/collector/pooling/pools/{pg_pool['id']}/approve-commit", headers=k2_hdr)
        done = pool_client.post(
            f"/api/v1/collector/pooling/pools/{pg_pool['id']}/complete",
            headers=k_hdr,
            json={"completed_reference": "PG-POOL-01"},
        )
        assert done.status_code == 200

    configure_engine(migrated_pg_url)
    with TestClient(app) as pool_restarted:
        reloaded_pool = pool_restarted.get(
            f"/api/v1/collector/pooling/pools/{pg_pool['id']}", headers=k_hdr
        ).json()
        assert reloaded_pool["status"] == "completed"
        assert reloaded_pool["completed_quantity"] == "6.000"
        assert reloaded_pool["reserved_quantity"] == "0.000"
        assert reloaded_pool["contributor_count"] == 2
        assert reloaded_pool["completed_reference"] == "PG-POOL-01"
        assert reloaded_pool["all_contributors_approved_for_commit"] is True
        assert (
            reloaded_pool["inventory_breakdown"][
                "all_contributors_approved_for_commit"
            ]
            is True
        )
        for row in reloaded_pool["inventory_breakdown"]["contributor_attribution"]:
            assert row["active_quantity"] == "0.000"
            assert row["completed_quantity"] == "3.000"
            assert row["all_active_approved_for_commit"] is True
            assert row["latest_approved_at"] is not None
        for contrib in reloaded_pool["contributions"]:
            assert contrib["member_approved_for_commit"] is True
            assert contrib["approved_at"] is not None

        # 6. Phase 3 Collective Scrap Auction persistence across PostgreSQL restart
        pg_closes = (datetime.now(timezone.utc) + timedelta(hours=3)).isoformat()
        pg_auc_resp = pool_restarted.post(
            "/api/v1/auctions",
            headers=k_hdr,
            json={
                "auction_kind": "collective",
                "scrap_pool_id": pg_pool["id"],
                "reserve_price_total": "600.00",
                "authorization_confirmed": True,
                "closes_at": pg_closes,
            },
        )
        assert pg_auc_resp.status_code == 201, pg_auc_resp.text
        pg_auc = pg_auc_resp.json()
        assert pg_auc["quantity"] == "6.000"

        pg_bid = pool_restarted.post(
            f"/api/v1/auctions/{pg_auc['id']}/bids",
            headers=r_hdr,
            json={"bid_amount_total": "720.00", "pickup_window": "Tomorrow 10 AM"},
        )
        assert pg_bid.status_code == 200, pg_bid.text

        assert (
            pool_restarted.post(
                f"/api/v1/auctions/{pg_auc['id']}/close", headers=k_hdr, json={}
            ).status_code
            == 200
        )
        pg_awarded = pool_restarted.post(
            f"/api/v1/auctions/{pg_auc['id']}/award",
            headers=k_hdr,
            json={"winning_bid_id": pg_bid.json()["id"]},
        )
        assert pg_awarded.status_code == 200, pg_awarded.text
        pg_pay = pool_restarted.post(
            f"/api/v1/auctions/{pg_auc['id']}/payments",
            headers=k_hdr,
            json={"amount": "720.00", "payment_channel": "manual_bank_transfer", "reference_code": "PG-AUC-01"},
        )
        assert pg_pay.status_code == 200, pg_pay.text

    configure_engine(migrated_pg_url)
    with TestClient(app) as auc_restarted:
        reloaded_auc = auc_restarted.get(
            f"/api/v1/auctions/{pg_auc['id']}", headers=k_hdr
        ).json()
        assert reloaded_auc["status"] == "settled"
        assert reloaded_auc["award"]["payment_status"] == "paid"
        assert len(reloaded_auc["award"]["contributor_payouts"]) == 2
        assert sum(
            Decimal(p["gross_allocated_amount"])
            for p in reloaded_auc["award"]["contributor_payouts"]
        ) == Decimal("720.00")

        # 7. Phase 4 Offline Voice Sync Idempotency persistence across PostgreSQL restart
        vs_t0 = datetime.now(timezone.utc).isoformat()
        vs_resp = auc_restarted.post(
            "/api/v1/collector/business/voice-sync",
            headers=k_hdr,
            json={
                "operations": [
                    {
                        "client_operation_id": "pg-voice-op-1",
                        "operation_type": "expense",
                        "language": "mr",
                        "client_created_at": vs_t0,
                        "amount": "55.00",
                        "category": "transport",
                        "notes": "वाहतूक खर्च ५५ रुपये",
                    }
                ]
            },
        )
        assert vs_resp.status_code == 200, vs_resp.text
        assert vs_resp.json()["synced_count"] == 1

    configure_engine(migrated_pg_url)
    with TestClient(app) as voice_restarted:
        retry_pg = voice_restarted.post(
            "/api/v1/collector/business/voice-sync",
            headers=k_hdr,
            json={
                "operations": [
                    {
                        "client_operation_id": "pg-voice-op-1",
                        "operation_type": "expense",
                        "language": "mr",
                        "client_created_at": vs_t0,
                        "amount": "55.00",
                        "category": "transport",
                        "notes": "वाहतूक खर्च ५५ रुपये",
                    }
                ]
            },
        )
        assert retry_pg.status_code == 200, retry_pg.text
        assert retry_pg.json()["already_synced_count"] == 1
        assert retry_pg.json()["synced_count"] == 0

        # 8. Phase 5 Advanced ScrapDNA Collective Provenance + Hash Chain persistence on PostgreSQL
        dna_pg = voice_restarted.post(
            "/api/v1/scrap-dna/from-source",
            headers=k_hdr,
            json={"source_type": "collective_pool", "source_id": pg_pool["id"]},
        )
        assert dna_pg.status_code == 201, dna_pg.text
        dna_code = dna_pg.json()["passport_code"]
        assert len(dna_pg.json()["provenance_links"]) == 2
        assert dna_pg.json()["event_chain_valid"] is True

    configure_engine(migrated_pg_url)
    with TestClient(app) as dna_restarted:
        reloaded_dna = dna_restarted.get(
            f"/api/v1/scrap-dna/public/{dna_code}"
        ).json()
        assert reloaded_dna["contributor_count"] == 2
        assert reloaded_dna["signature_valid"] is True
        assert reloaded_dna["event_chain_valid"] is True
