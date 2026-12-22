"""Backend verification tests for Household data isolation and guest access boundaries."""

from __future__ import annotations

import os
import sys
from pathlib import Path
from typing import Generator

import pytest
from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

BACKEND_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = BACKEND_DIR.parent
for p in (str(BACKEND_DIR), str(REPO_ROOT)):
    if p not in sys.path:
        sys.path.insert(0, p)

os.environ.setdefault("DATABASE_URL", "sqlite:///./test_hh_iso_placeholder.db")
os.environ.setdefault("ALLOW_SQLITE_DEV", "true")

from app.core.rate_limit import rate_limiter  # noqa: E402
from app.core.security import create_access_token, hash_password  # noqa: E402
from app.db.session import Base, get_db  # noqa: E402
from app.main import app  # noqa: E402
from app.models.listing import ListingStatus, WasteListing  # noqa: E402
from app.models.offer import OfferStatus, PickupOffer  # noqa: E402
from app.models.pickup import PickupRequest, PickupStatus, TransactionRecord  # noqa: E402
from app.models.recycler import RecyclerBatch, RecyclerProfile  # noqa: E402
from app.models.user import User, UserRole  # noqa: E402


@pytest.fixture()
def client_and_db(tmp_path: Path) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    rate_limiter.reset()
    db_file = tmp_path / "household_iso.db"
    engine = create_engine(f"sqlite:///{db_file}", connect_args={"check_same_thread": False})
    TestingSessionLocal = sessionmaker(bind=engine, autocommit=False, autoflush=False)
    Base.metadata.create_all(bind=engine)

    def _override_db() -> Generator[Session, None, None]:
        db = TestingSessionLocal()
        try:
            yield db
        finally:
            db.close()

    app.dependency_overrides[get_db] = _override_db
    with TestClient(app) as client:
        yield client, TestingSessionLocal
    app.dependency_overrides.clear()
    engine.dispose()


def _mk_user(db: Session, *, email: str, name: str, role: str) -> tuple[User, dict[str, str]]:
    u = User(
        email=email,
        full_name=name,
        password_hash=hash_password("Pass1234!"),
        role=role,
        city="Pune",
        is_active=True,
        is_verified=True,
    )
    db.add(u)
    db.commit()
    db.refresh(u)
    tok, _ = create_access_token(u)
    return u, {"Authorization": f"Bearer {tok}"}


def test_household_isolation_across_analytics_listings_offers_pickups_and_guest(client_and_db):
    client, SessionLocal = client_and_db

    with SessionLocal() as db:
        hh1, hh1_h = _mk_user(db, email="hh1@t.in", name="HH One", role=UserRole.household.value)
        hh2, _ = _mk_user(db, email="hh2@t.in", name="HH Two", role=UserRole.household.value)
        col, _ = _mk_user(db, email="col@t.in", name="Col One", role=UserRole.kabadiwala.value)
        rec, _ = _mk_user(db, email="rec@t.in", name="Rec One", role=UserRole.recycler.value)

        l1 = WasteListing(
            household_id=hh1.id,
            title="HH1 Paper",
            category="paper",
            estimated_weight_kg=5.0,
            status=ListingStatus.open.value,
        )
        l2 = WasteListing(
            household_id=hh2.id,
            title="HH2 Secret Copper",
            category="metal",
            estimated_weight_kg=12.0,
            status=ListingStatus.completed.value,
        )
        db.add_all([l1, l2])
        db.flush()

        p2 = PickupRequest(
            listing_id=l2.id,
            household_id=hh2.id,
            kabadiwala_id=col.id,
            status=PickupStatus.completed.value,
            actual_weight_kg=12.0,
            agreed_rate_per_kg=50.0,
            total_payout_inr=600.0,
        )
        db.add(p2)
        db.flush()
        tx2 = TransactionRecord(
            pickup_id=p2.id,
            listing_id=l2.id,
            payer_user_id=col.id,
            payee_user_id=hh2.id,
            material_category="metal",
            verified_weight_kg=12.0,
            rate_per_kg=50.0,
            total_amount_inr=600.0,
            payment_status="recorded",
        )
        db.add(tx2)
        db.add(
            PickupOffer(
                listing_id=l2.id,
                kabadiwala_id=col.id,
                offered_rate_per_kg=50.0,
                estimated_total_inr=600.0,
                status=OfferStatus.pending.value,
            )
        )
        db.add(RecyclerProfile(user_id=rec.id, facility_name="EcoHub", is_verified=True))
        db.add(
            RecyclerBatch(
                recycler_user_id=rec.id,
                material_category="metal",
                intake_weight_kg=12.0,
                processing_stage="received",
            )
        )
        db.commit()
        hh2_id = hh2.id

    # 1. Guest (unauthenticated) must receive 401 on all private household endpoints
    for endpoint in (
        "/api/v1/analytics/summary",
        "/api/v1/listings?mine=true",
        "/api/v1/offers",
        "/api/v1/pickups",
        "/api/v1/pickups/transactions",
        "/api/v1/scrap-dna",
    ):
        assert client.get(endpoint).status_code == 401

    # Public verified recycler directory and categories work for discovery without private user data
    assert client.get("/api/v1/recyclers").status_code == 200
    assert client.get("/api/v1/waste/categories").status_code == 200

    # 2. HH1 only sees HH1 data; zero leakage of HH2 metrics or ecosystem RecyclerBatch counts
    an = client.get("/api/v1/analytics/summary", headers=hh1_h)
    assert an.status_code == 200
    an_data = an.json()
    assert an_data["scope"] == "user:household"
    assert an_data["total_listings"] == 1
    assert an_data["open_listings"] == 1
    assert an_data["completed_pickups"] == 0
    assert an_data["total_verified_weight_kg"] == 0.0
    assert an_data["total_transaction_amount_inr"] == 0.0
    assert an_data["total_recycler_batches"] == 0
    assert all("HH2 Secret Copper" not in a["title"] for a in an_data["recent_activities"])

    # HH1 cannot request another user's summary
    assert client.get(f"/api/v1/analytics/summary?user_id={hh2_id}", headers=hh1_h).status_code == 403

    # HH1 listings/offers/pickups contain ONLY HH1 items
    assert [x["title"] for x in client.get("/api/v1/listings?mine=true", headers=hh1_h).json()] == ["HH1 Paper"]
    assert client.get("/api/v1/offers", headers=hh1_h).json() == []
    assert client.get("/api/v1/pickups", headers=hh1_h).json() == []

    # HH1 is blocked from Collector, Recycler & Admin modules
    for restricted in (
        "/api/v1/collector/business/dashboard",
        "/api/v1/collector/pooling/pools",
        "/api/v1/worker-welfare/profile",
        "/api/v1/recyclers/batches",
        "/api/v1/admin/users",
    ):
        assert client.get(restricted, headers=hh1_h).status_code == 403
