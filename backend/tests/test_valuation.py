"""Tests for Phase 3 DB-backed Material Pricing and Valuation API."""

from __future__ import annotations

from pathlib import Path
from typing import Generator

import pytest
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

from app.core.security import hash_password
from app.db.session import Base, build_engine, get_db
from app.main import app
from app.models.pricing import Material
from app.models.user import User, UserRole


@pytest.fixture()
def valuation_client(
    tmp_path: Path,
) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    db_path = tmp_path / "valuation_test.db"
    test_engine = build_engine(f"sqlite:///{db_path.as_posix()}")
    TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=test_engine)
    Base.metadata.create_all(bind=test_engine)

    with TestingSessionLocal() as db:
        db.add_all(
            [
                Material(id="pet_plastic", name="PET Plastic", category_id="plastic"),
                Material(id="copper", name="Copper", category_id="metal"),
            ]
        )
        db.add(
            User(
                email="admin@kabadisetu.in",
                full_name="Pricing Admin",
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


def test_unconfigured_rates_return_null_and_503_calculate(
    valuation_client: tuple[TestClient, sessionmaker],
):
    client, _ = valuation_client

    rates = client.get("/api/v1/valuation/rates")
    assert rates.status_code == 200
    body = rates.json()
    assert body["has_pricing_configured"] is False
    assert len(body["materials"]) == 2
    assert all(m["rate_per_kg"] is None for m in body["materials"])

    calc = client.post(
        "/api/v1/valuation/calculate",
        json={"material_id": "pet_plastic", "quantity_kg": 3.0},
    )
    assert calc.status_code == 503


def test_admin_publishes_rate_and_calculates_with_city_and_quality(
    valuation_client: tuple[TestClient, sessionmaker],
):
    client, _ = valuation_client

    # Non-admin user blocked from publishing rates
    h_token = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Household Member",
            "email": "user@example.com",
            "password": "KabadiPassphrase2026!",
            "role": "household",
        },
    ).json()["access_token"]

    forbidden = client.put(
        "/api/v1/valuation/rates/pet_plastic",
        headers={"Authorization": f"Bearer {h_token}"},
        json={"rate_per_kg": 22.0, "pricing_source": "Unauthorized attempt"},
    )
    assert forbidden.status_code == 403

    admin_token = client.post(
        "/api/v1/auth/login",
        json={"identifier": "admin@kabadisetu.in", "password": "KabadiAdminPassphrase123!"},
    ).json()["access_token"]

    # Admin publishes default rate + quality multipliers
    pub = client.put(
        "/api/v1/valuation/rates/pet_plastic",
        headers={"Authorization": f"Bearer {admin_token}"},
        json={
            "rate_per_kg": 24.0,
            "currency": "INR",
            "pricing_source": "Pune Scrap Benchmark Dec 2026",
            "quality_multipliers": [
                {"id": "clean", "label": "Clean Sorted", "multiplier": 1.15},
                {"id": "mixed", "label": "Mixed", "multiplier": 0.9},
            ],
        },
    )
    assert pub.status_code == 200
    assert pub.json()["rate_per_kg"] == 24.0

    # Admin publishes city-specific override for Pune
    city_pub = client.put(
        "/api/v1/valuation/rates/pet_plastic",
        headers={"Authorization": f"Bearer {admin_token}"},
        json={
            "rate_per_kg": 26.0,
            "currency": "INR",
            "city": "Pune",
            "pricing_source": "Pune Cooperative Rate Sheet",
            "quality_multipliers": [
                {"id": "clean", "label": "Clean Sorted", "multiplier": 1.15},
            ],
        },
    )
    assert city_pub.status_code == 200

    # Rates endpoint reflects configured rates
    rates = client.get("/api/v1/valuation/rates?city=Pune").json()
    assert rates["has_pricing_configured"] is True
    pet = next(m for m in rates["materials"] if m["id"] == "pet_plastic")
    assert pet["rate_per_kg"] == 26.0
    copper = next(m for m in rates["materials"] if m["id"] == "copper")
    assert copper["rate_per_kg"] is None

    # Calculate valuation: 5 kg * 26 * 1.15 = 149.5
    calc = client.post(
        "/api/v1/valuation/calculate",
        json={
            "material_id": "pet_plastic",
            "quantity_kg": 5.0,
            "quality_id": "clean",
            "city": "Pune",
        },
    )
    assert calc.status_code == 200
    est = calc.json()
    assert est["estimated_total"] == 149.5
    assert est["pricing_source"] == "Pune Cooperative Rate Sheet"
    assert est["quality_label"] == "Clean Sorted"
