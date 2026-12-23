"""Tests for Recycler Matching, Analytics Authorization + CO2e, Recycler /me, and Admin Governance."""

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
def phase2_client(tmp_path: Path) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    db_path = tmp_path / "phase2_integration.db"
    test_engine = build_engine(f"sqlite:///{db_path.as_posix()}")
    TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=test_engine)
    Base.metadata.create_all(bind=test_engine)

    with TestingSessionLocal() as db:
        db.add(Material(id="pet_plastic", name="PET Plastic", category_id="plastic"))
        db.add(
            User(
                email="admin@kabadisetu.in",
                full_name="Platform Admin",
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


def _register(client: TestClient, *, email: str, role: str, name: str, city: str = "Pune") -> dict:
    resp = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": name,
            "email": email,
            "password": "KabadiPassphrase2026!",
            "role": role,
            "city": city,
            "area": "Kothrud",
        },
    )
    assert resp.status_code == 201
    return resp.json()


def test_matching_eligibility_scoring_and_ownership(
    phase2_client: tuple[TestClient, sessionmaker],
):
    client, _ = phase2_client
    h1 = _register(client, email="h1@example.com", role="household", name="Household One")
    h2 = _register(client, email="h2@example.com", role="household", name="Household Two")
    r1 = _register(client, email="r1@example.com", role="recycler", name="Local Verified Hub")
    r2 = _register(client, email="r2@example.com", role="recycler", name="Remote Verified Hub", city="Mumbai")
    r3 = _register(client, email="r3@example.com", role="recycler", name="Unverified Hub")

    admin_token = client.post(
        "/api/v1/auth/login",
        json={"identifier": "admin@kabadisetu.in", "password": "KabadiAdminPassphrase123!"},
    ).json()["access_token"]

    h1_hdr = {"Authorization": f"Bearer {h1['access_token']}"}
    h2_hdr = {"Authorization": f"Bearer {h2['access_token']}"}
    r1_hdr = {"Authorization": f"Bearer {r1['access_token']}"}
    r2_hdr = {"Authorization": f"Bearer {r2['access_token']}"}
    r3_hdr = {"Authorization": f"Bearer {r3['access_token']}"}
    a_hdr = {"Authorization": f"Bearer {admin_token}"}

    # r1 GET /me returns 404 before setup
    assert client.get("/api/v1/recyclers/me", headers=r1_hdr).status_code == 404

    p1 = client.put(
        "/api/v1/recyclers/me",
        headers=r1_hdr,
        json={
            "facility_name": "Kothrud Plastic Recovery",
            "city": "Pune",
            "area": "Kothrud",
            "accepted_categories": ["Plastic", "Paper"],
            "doorstep_pickup": True,
        },
    ).json()
    p2 = client.put(
        "/api/v1/recyclers/me",
        headers=r2_hdr,
        json={
            "facility_name": "Mumbai Polymer Plant",
            "city": "Mumbai",
            "area": "Andheri",
            "accepted_categories": ["Plastic"],
            "doorstep_pickup": False,
        },
    ).json()
    client.put(
        "/api/v1/recyclers/me",
        headers=r3_hdr,
        json={
            "facility_name": "Unverified Facility",
            "city": "Pune",
            "accepted_categories": ["Plastic"],
        },
    )

    assert client.get("/api/v1/recyclers/me", headers=r1_hdr).status_code == 200

    # Admin verifies r1 and r2 only (r3 remains unverified)
    client.post(f"/api/v1/recyclers/{p1['id']}/verify", headers=a_hdr, json={"is_verified": True})
    client.post(f"/api/v1/recyclers/{p2['id']}/verify", headers=a_hdr, json={"is_verified": True})

    listing_id = client.post(
        "/api/v1/listings",
        headers=h1_hdr,
        json={
            "title": "Sorted PET Bottles",
            "category": "Plastic",
            "estimated_weight_kg": 12.0,
            "city": "Pune",
            "area": "Kothrud",
        },
    ).json()["id"]

    # Unrelated household cannot match someone else's listing
    assert (
        client.get(f"/api/v1/matching/listings/{listing_id}", headers=h2_hdr).status_code
        == 403
    )

    match_resp = client.get(f"/api/v1/matching/listings/{listing_id}", headers=h1_hdr)
    assert match_resp.status_code == 200
    body = match_resp.json()
    assert body["geolocation_available"] is False
    assert "distance-based ranking is unavailable" in body["distance_note"].lower()
    assert len(body["matches"]) == 2
    assert body["matches"][0]["facility_name"] == "Kothrud Plastic Recovery"
    assert body["matches"][0]["suitability_score"] == 100
    assert body["matches"][1]["facility_name"] == "Mumbai Polymer Plant"
    assert body["matches"][1]["suitability_score"] == 75


def test_analytics_authorization_and_co2_calculation(
    phase2_client: tuple[TestClient, sessionmaker],
):
    client, _ = phase2_client
    h1 = _register(client, email="ana1@example.com", role="household", name="User One")
    h2 = _register(client, email="ana2@example.com", role="household", name="User Two")
    k1 = _register(client, email="anak@example.com", role="kabadiwala", name="Collector")

    h1_hdr = {"Authorization": f"Bearer {h1['access_token']}"}
    h2_hdr = {"Authorization": f"Bearer {h2['access_token']}"}
    k1_hdr = {"Authorization": f"Bearer {k1['access_token']}"}

    # Non-admin cannot request another user's private analytics
    assert (
        client.get(
            f"/api/v1/analytics/summary?user_id={h1['user']['id']}",
            headers=h2_hdr,
        ).status_code
        == 403
    )

    # Empty state returns 0.0 CO2 saved and empty activities
    empty_ana = client.get("/api/v1/analytics/summary", headers=h1_hdr).json()
    assert empty_ana["total_verified_weight_kg"] == 0.0
    assert empty_ana["estimated_co2_saved_kg"] == 0.0
    assert empty_ana["recent_activities"] == []

    # Complete a real pickup for H1 -> 10 kg -> 6.5 kg CO2e saved
    lst_id = client.post(
        "/api/v1/listings",
        headers=h1_hdr,
        json={"title": "Cardboard Boxes", "category": "Paper", "estimated_weight_kg": 10.0},
    ).json()["id"]
    p_id = client.post(
        "/api/v1/pickups",
        headers=h1_hdr,
        json={"listing_id": lst_id},
    ).json()["id"]
    client.post(f"/api/v1/pickups/{p_id}/accept", headers=k1_hdr)
    client.post(
        f"/api/v1/pickups/{p_id}/complete",
        headers=k1_hdr,
        json={"actual_weight_kg": 10.0, "rate_per_kg": 12.0},
    )

    h1_ana = client.get("/api/v1/analytics/summary", headers=h1_hdr).json()
    assert h1_ana["total_verified_weight_kg"] == 10.0
    assert h1_ana["estimated_co2_saved_kg"] == 6.5
    assert len(h1_ana["recent_activities"]) >= 2

    # H2 remains completely isolated at 0.0
    h2_ana = client.get("/api/v1/analytics/summary", headers=h2_hdr).json()
    assert h2_ana["total_verified_weight_kg"] == 0.0
    assert h2_ana["recent_activities"] == []


def test_admin_governance_materials_rates_and_moderation(
    phase2_client: tuple[TestClient, sessionmaker],
):
    client, _ = phase2_client
    h1 = _register(client, email="govh@example.com", role="household", name="Gov Household")
    admin_login = client.post(
        "/api/v1/auth/login",
        json={"identifier": "admin@kabadisetu.in", "password": "KabadiAdminPassphrase123!"},
    ).json()

    h_hdr = {"Authorization": f"Bearer {h1['access_token']}"}
    a_hdr = {"Authorization": f"Bearer {admin_login['access_token']}"}
    admin_id = admin_login["user"]["id"]

    # Non-admin denied on all admin mutations
    assert client.post("/api/v1/admin/materials", headers=h_hdr, json={"id": "ldpe", "name": "LDPE", "category_id": "plastic"}).status_code == 403
    assert client.patch(f"/api/v1/admin/users/{h1['user']['id']}/role", headers=h_hdr, json={"role": "admin"}).status_code == 403

    # Admin creates material and publishes rate
    mat = client.post(
        "/api/v1/admin/materials",
        headers=a_hdr,
        json={"id": "ldpe_film", "name": "LDPE Film", "category_id": "plastic"},
    )
    assert mat.status_code == 201
    rate = client.put(
        "/api/v1/valuation/rates/ldpe_film",
        headers=a_hdr,
        json={"rate_per_kg": 18.0, "pricing_source": "Admin Verified Dec 2026"},
    )
    assert rate.status_code == 200
    assert rate.json()["rate_per_kg"] == 18.0

    # Admin search + role update + self-deactivation protection
    users = client.get("/api/v1/admin/users?q=Gov", headers=a_hdr).json()
    assert len(users) == 1
    assert (
        client.patch(
            f"/api/v1/admin/users/{admin_id}/status",
            headers=a_hdr,
            json={"is_active": False},
        ).status_code
        == 409
    )

    # Admin moderates/cancels listing
    lst_id = client.post(
        "/api/v1/listings",
        headers=h_hdr,
        json={"title": "Spam Test Item", "category": "Plastic", "estimated_weight_kg": 1.0},
    ).json()["id"]
    all_lst = client.get("/api/v1/admin/listings?q=Spam", headers=a_hdr).json()
    assert len(all_lst) == 1
    mod = client.post(
        f"/api/v1/admin/listings/{lst_id}/moderate",
        headers=a_hdr,
        json={"status": "cancelled", "reason": "Policy violation"},
    )
    assert mod.status_code == 200
    assert mod.json()["status"] == "cancelled"
