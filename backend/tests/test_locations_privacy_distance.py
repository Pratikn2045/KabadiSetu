"""Tests for V1.2 Saved Locations, Location Privacy Enforcement, and Real Haversine Distances."""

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
from app.services.geo_service import coarsen_coordinates, haversine_km


@pytest.fixture()
def loc_client(tmp_path: Path) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    rate_limiter.reset()
    db_path = tmp_path / "locations_test.db"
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


def _register(client: TestClient, *, email: str, role: str, name: str, city: str = "Pune") -> tuple[str, str]:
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
    assert resp.status_code == 201, resp.text
    data = resp.json()
    return data["access_token"], data["user"]["id"]


def _create_admin_token(client: TestClient, session_factory: sessionmaker, email: str = "admin@example.com") -> str:
    with session_factory() as db:
        admin = User(
            full_name="System Admin",
            email=email,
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
        json={"identifier": email, "password": "AdminLongPassphrase2026!"},
    )
    assert resp.status_code == 200, resp.text
    return resp.json()["access_token"]


def test_haversine_and_coarsen_math():
    # Pune (Shivajinagar -> Kothrud ~ 4.4 km)
    dist = haversine_km(18.5308, 73.8475, 18.5074, 73.8077)
    assert dist is not None
    assert 4.0 <= dist <= 5.5
    assert haversine_km(18.5308, 73.8475, None, 73.8077) is None

    c_lat, c_lng = coarsen_coordinates(18.523456, 73.856789)
    assert c_lat is not None and c_lng is not None
    assert (c_lat, c_lng) != (18.523456, 73.856789)


def test_saved_locations_crud_ownership_validation_and_roles(
    loc_client: tuple[TestClient, sessionmaker],
):
    client, session_factory = loc_client
    h1_token, _ = _register(client, email="h1@example.com", role="household", name="Household One")
    h2_token, _ = _register(client, email="h2@example.com", role="household", name="Household Two")
    c1_token, _ = _register(client, email="c1@example.com", role="kabadiwala", name="Collector One")
    r1_token, _ = _register(client, email="r1@example.com", role="recycler", name="Recycler One")
    admin_token = _create_admin_token(client, session_factory)

    # Admin blocked on public-role saved locations CRUD
    admin_resp = client.post(
        "/api/v1/locations",
        headers={"Authorization": f"Bearer {admin_token}"},
        json={"label": "HQ", "latitude": 18.52, "longitude": 73.85},
    )
    assert admin_resp.status_code == 403

    # Collector & Recycler can create saved locations
    assert client.post(
        "/api/v1/locations",
        headers={"Authorization": f"Bearer {c1_token}"},
        json={"label": "Hub", "latitude": 18.5204, "longitude": 73.8567, "is_default": True},
    ).status_code == 201
    assert client.post(
        "/api/v1/locations",
        headers={"Authorization": f"Bearer {r1_token}"},
        json={"label": "Plant", "latitude": 18.6100, "longitude": 73.7900, "is_default": True},
    ).status_code == 201

    # Invalid ranges rejected cleanly
    assert client.post(
        "/api/v1/locations",
        headers={"Authorization": f"Bearer {h1_token}"},
        json={"label": "Bad Lat", "latitude": 91.5, "longitude": 73.85},
    ).status_code == 422
    assert client.post(
        "/api/v1/locations",
        headers={"Authorization": f"Bearer {h1_token}"},
        json={"label": "Bad Lng", "latitude": 18.5, "longitude": -181.0},
    ).status_code == 422

    # Create two locations for H1 & verify atomic default switching
    h1_hdr = {"Authorization": f"Bearer {h1_token}"}
    l1 = client.post(
        "/api/v1/locations",
        headers=h1_hdr,
        json={
            "label": "Home",
            "address_line": "Flat 402, Lane 5",
            "area": "Kothrud",
            "city": "Pune",
            "latitude": 18.5074,
            "longitude": 73.8077,
            "is_default": True,
        },
    ).json()
    l2 = client.post(
        "/api/v1/locations",
        headers=h1_hdr,
        json={
            "label": "Shop",
            "address_line": "Shop 9",
            "area": "Baner",
            "city": "Pune",
            "latitude": 18.5590,
            "longitude": 73.7868,
            "is_default": False,
        },
    ).json()

    def_resp = client.post(f"/api/v1/locations/{l2['id']}/default", headers=h1_hdr)
    assert def_resp.status_code == 200
    assert def_resp.json()["is_default"] is True

    all_h1 = client.get("/api/v1/locations", headers=h1_hdr).json()
    by_id = {item["id"]: item for item in all_h1}
    assert len(all_h1) == 2
    assert by_id[l2["id"]]["is_default"] is True
    assert by_id[l1["id"]]["is_default"] is False

    # Cross-user ownership enforced
    h2_hdr = {"Authorization": f"Bearer {h2_token}"}
    assert client.get("/api/v1/locations", headers=h2_hdr).json() == []
    assert client.patch(f"/api/v1/locations/{l1['id']}", headers=h2_hdr, json={"label": "Hacked"}).status_code == 403
    assert client.post(f"/api/v1/locations/{l1['id']}/default", headers=h2_hdr).status_code == 403
    assert client.delete(f"/api/v1/locations/{l1['id']}", headers=h2_hdr).status_code == 403

    # Patch & delete own location
    upd = client.patch(f"/api/v1/locations/{l1['id']}", headers=h1_hdr, json={"label": "Main Home"})
    assert upd.status_code == 200
    assert upd.json()["label"] == "Main Home"
    assert client.delete(f"/api/v1/locations/{l1['id']}", headers=h1_hdr).status_code == 204


def test_location_privacy_for_listings_collectors_and_recyclers(
    loc_client: tuple[TestClient, sessionmaker],
):
    client, _ = loc_client
    h1_token, _ = _register(client, email="home@example.com", role="household", name="Asha Home")
    c1_token, _ = _register(client, email="c1@example.com", role="kabadiwala", name="Raju Collector")
    c2_token, _ = _register(client, email="c2@example.com", role="kabadiwala", name="Other Collector")
    r1_token, _ = _register(client, email="r1@example.com", role="recycler", name="Green Plant")

    h1_hdr = {"Authorization": f"Bearer {h1_token}"}
    c1_hdr = {"Authorization": f"Bearer {c1_token}"}
    c2_hdr = {"Authorization": f"Bearer {c2_token}"}
    r1_hdr = {"Authorization": f"Bearer {r1_token}"}

    # Save household location + collector base location
    h_loc = client.post(
        "/api/v1/locations",
        headers=h1_hdr,
        json={
            "label": "Private Apartment",
            "address_line": "Flat 7B, Secret Heights",
            "area": "Kothrud",
            "city": "Pune",
            "latitude": 18.507412,
            "longitude": 73.807734,
            "is_default": True,
        },
    ).json()
    c_loc = client.post(
        "/api/v1/locations",
        headers=c1_hdr,
        json={
            "label": "Collector Residential Base",
            "address_line": "Private House 12",
            "area": "Shivajinagar",
            "city": "Pune",
            "latitude": 18.5308,
            "longitude": 73.8475,
            "is_default": True,
        },
    ).json()

    # Partial coordinate rejected
    assert client.post(
        "/api/v1/listings",
        headers=h1_hdr,
        json={
            "title": "Partial Coords",
            "category": "Plastic",
            "estimated_weight_kg": 5.0,
            "latitude": 18.5,
        },
    ).status_code == 422

    # Collector cannot use household's saved location ID
    # Create listing using H1's saved location
    listing_resp = client.post(
        "/api/v1/listings",
        headers=h1_hdr,
        json={
            "title": "Clean PET Bottles",
            "category": "Plastic",
            "estimated_weight_kg": 12.0,
            "saved_location_id": h_loc["id"],
        },
    )
    assert listing_resp.status_code == 201, listing_resp.text
    listing = listing_resp.json()
    assert listing["latitude"] == pytest.approx(18.507412)
    assert listing["longitude"] == pytest.approx(73.807734)
    assert listing["address_line"] == "Flat 7B, Secret Heights"
    assert listing["location_precision"] == "exact"

    # Unassigned collector sees ONLY coarse coordinates + NO address_line + NO exact lat/lng
    c1_browse = client.get("/api/v1/listings", headers=c1_hdr).json()
    assert len(c1_browse) == 1
    assert c1_browse[0]["address_line"] is None
    assert c1_browse[0]["latitude"] is None
    assert c1_browse[0]["longitude"] is None
    assert c1_browse[0]["approx_latitude"] is not None
    assert c1_browse[0]["approx_longitude"] is not None
    assert c1_browse[0]["approx_latitude"] != 18.507412
    assert c1_browse[0]["location_precision"] == "approximate_area"
    assert c1_browse[0]["distance_km"] is not None and 4.0 <= c1_browse[0]["distance_km"] <= 5.5

    # Recycler blocked from household listings completely (403)
    assert client.get("/api/v1/listings", headers=r1_hdr).status_code == 403
    assert client.get(f"/api/v1/listings/{listing['id']}", headers=r1_hdr).status_code == 403

    # Household cannot access collector's residential saved location
    assert client.patch(f"/api/v1/locations/{c_loc['id']}", headers=h1_hdr, json={"label": "Peek"}).status_code == 403

    # Collector c1 submits offer & household accepts -> c1 is now assigned collector
    offer = client.post(
        "/api/v1/offers",
        headers=c1_hdr,
        json={"listing_id": listing["id"], "offered_rate_per_kg": 18.0},
    ).json()
    assert client.post(f"/api/v1/offers/{offer['id']}/accept", headers=h1_hdr).status_code == 200

    # Assigned collector c1 now sees exact pickup coordinates and address
    c1_detail = client.get(f"/api/v1/listings/{listing['id']}", headers=c1_hdr).json()
    assert c1_detail["location_precision"] == "exact"
    assert c1_detail["latitude"] == pytest.approx(18.507412)
    assert c1_detail["longitude"] == pytest.approx(73.807734)
    assert c1_detail["address_line"] == "Flat 7B, Secret Heights"

    # Unrelated collector c2 must NEVER see exact coordinates or address
    c2_detail_resp = client.get(f"/api/v1/listings/{listing['id']}", headers=c2_hdr)
    assert c2_detail_resp.status_code == 200
    c2_detail = c2_detail_resp.json()
    assert c2_detail["latitude"] is None
    assert c2_detail["longitude"] is None
    assert c2_detail["address_line"] is None
    assert c2_detail["location_precision"] == "approximate_area"


def test_real_distance_matching_recyclers_pooling_and_missing_coords_fallback(
    loc_client: tuple[TestClient, sessionmaker],
):
    client, session_factory = loc_client
    admin_token = _create_admin_token(client, session_factory)
    admin_hdr = {"Authorization": f"Bearer {admin_token}"}

    h_token, _ = _register(client, email="h@example.com", role="household", name="Household")
    r_near_token, _ = _register(client, email="rn@example.com", role="recycler", name="Near Plant")
    r_far_token, _ = _register(client, email="rf@example.com", role="recycler", name="Far Plant")
    r_nocoord_token, _ = _register(client, email="r0@example.com", role="recycler", name="NoCoord Plant")
    c1_token, c1_id = _register(client, email="c1@example.com", role="kabadiwala", name="Collector One")
    c2_token, c2_id = _register(client, email="c2@example.com", role="kabadiwala", name="Collector Two")

    # Configure and verify 3 recycler facilities (2 with coords, 1 without)
    for tok, name, lat, lng in (
        (r_near_token, "Near Recyclers", 18.5150, 73.8150),  # ~1.1 km from Kothrud
        (r_far_token, "Far Recyclers", 18.6298, 73.7997),    # ~13.6 km Pimpri
        (r_nocoord_token, "NoCoord Recyclers", None, None),
    ):
        body = {
            "facility_name": name,
            "city": "Pune",
            "area": "Kothrud",
            "accepted_categories": ["Plastic"],
        }
        if lat is not None and lng is not None:
            body["latitude"] = lat
            body["longitude"] = lng
        prof = client.put("/api/v1/recyclers/me", headers={"Authorization": f"Bearer {tok}"}, json=body)
        assert prof.status_code == 200
        pid = prof.json()["id"]
        assert client.post(
            f"/api/v1/recyclers/{pid}/verify",
            headers=admin_hdr,
            json={"verification_status": "verified"},
        ).status_code == 200

    # Recycler directory radius + distance sort
    assert client.get("/api/v1/recyclers?max_distance_km=5").status_code == 422
    near_list = client.get(
        "/api/v1/recyclers?verified_only=true&sort_by=distance&max_distance_km=5&origin_lat=18.5074&origin_lng=73.8077"
    ).json()
    assert len(near_list) == 1
    assert near_list[0]["facility_name"] == "Near Recyclers"
    assert near_list[0]["distance_km"] is not None and near_list[0]["distance_km"] < 2.0

    # Listing WITH coords -> Matching computes real Haversine distances
    h_hdr = {"Authorization": f"Bearer {h_token}"}
    l_coords = client.post(
        "/api/v1/listings",
        headers=h_hdr,
        json={
            "title": "Plastic Crates",
            "category": "Plastic",
            "estimated_weight_kg": 15.0,
            "latitude": 18.5074,
            "longitude": 73.8077,
        },
    ).json()
    match_with_coords = client.get(f"/api/v1/matching/listings/{l_coords['id']}", headers=h_hdr).json()
    assert match_with_coords["geolocation_available"] is True
    dists = {m["facility_name"]: m["distance_km"] for m in match_with_coords["matches"]}
    assert dists["Near Recyclers"] is not None and dists["Near Recyclers"] < 2.0
    assert dists["Far Recyclers"] is not None and dists["Far Recyclers"] > 10.0
    assert dists["NoCoord Recyclers"] is None

    # Listing WITHOUT coords -> Honest fallback, never fabricated distances
    l_nocoord = client.post(
        "/api/v1/listings",
        headers=h_hdr,
        json={"title": "Unmapped Plastic", "category": "Plastic", "estimated_weight_kg": 8.0},
    ).json()
    match_no_coords = client.get(f"/api/v1/matching/listings/{l_nocoord['id']}", headers=h_hdr).json()
    assert match_no_coords["geolocation_available"] is False
    assert all(m["distance_km"] is None for m in match_no_coords["matches"])

    # Pooling smart matches with real default coordinates vs missing coords
    c1_hdr = {"Authorization": f"Bearer {c1_token}"}
    c2_hdr = {"Authorization": f"Bearer {c2_token}"}
    with session_factory() as db:
        db.add(
            CollectorInventoryItem(
                collector_user_id=c2_id,
                material_category="Plastic",
                initial_quantity=Decimal("20.000"),
                available_quantity=Decimal("20.000"),
                unit="kg",
            )
        )
        db.commit()

    grp = client.post(
        "/api/v1/collector/pooling/groups",
        headers=c1_hdr,
        json={"name": "Pune Green Co-op", "city": "Pune", "area": "Kothrud"},
    ).json()
    pool_resp = client.post(
        "/api/v1/collector/pooling/pools",
        headers=c1_hdr,
        json={
            "group_id": grp["id"],
            "title": "Plastic Pool",
            "material_category": "Plastic",
            "target_quantity": "50.000",
            "min_threshold_quantity": "20.000",
            "unit": "kg",
            "city": "Pune",
            "area": "Kothrud",
            "open_immediately": True,
        },
    )
    assert pool_resp.status_code == 201, pool_resp.text
    pool = pool_resp.json()

    # Without saved coords -> geolocation_available False & distance_km None
    pool_match_no_coords = client.get(
        f"/api/v1/collector/pooling/pools/{pool['id']}/recommendations", headers=c1_hdr
    ).json()
    assert pool_match_no_coords["geolocation_available"] is False
    assert all(r["distance_km"] is None for r in pool_match_no_coords["recommendations"])

    # Set saved default coords for c1 & c2 -> Haversine computed, raw collector coords NOT exposed
    assert client.post(
        "/api/v1/locations",
        headers=c1_hdr,
        json={"label": "C1 Hub", "latitude": 18.5074, "longitude": 73.8077, "is_default": True},
    ).status_code == 201
    assert client.post(
        "/api/v1/locations",
        headers=c2_hdr,
        json={"label": "C2 Hub", "latitude": 18.5308, "longitude": 73.8475, "is_default": True},
    ).status_code == 201

    pool_match_coords = client.get(
        f"/api/v1/collector/pooling/pools/{pool['id']}/recommendations", headers=c1_hdr
    ).json()
    assert pool_match_coords["geolocation_available"] is True
    c2_rec = next(r for r in pool_match_coords["recommendations"] if r["collector_user_id"] == c2_id)
    assert c2_rec["distance_km"] is not None and 4.0 <= c2_rec["distance_km"] <= 5.5
    assert "latitude" not in c2_rec and "longitude" not in c2_rec

    my_matches_resp = client.get("/api/v1/collector/pooling/matches/pools", headers=c2_hdr)
    assert my_matches_resp.status_code == 200, my_matches_resp.text
    my_matches = my_matches_resp.json()
    assert my_matches["geolocation_available"] is True
    assert my_matches["recommendations"][0]["distance_km"] is not None
