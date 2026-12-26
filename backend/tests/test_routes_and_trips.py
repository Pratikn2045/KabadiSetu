"""Backend tests for Phase B: Collector Route Optimization, Active Trip GPS & Privacy."""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Generator

import pytest
from sqlalchemy import select
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

from app.core.config import settings
from app.core.rate_limit import rate_limiter
from app.core.security import hash_password
from app.db.session import Base, configure_engine, get_db
from app.main import app
from app.models.route_trip import TripLocationPoint
from app.models.user import AuditLog, User, UserRole
from app.services.route_optimization_service import (
    ESTIMATED_DISTANCE_LABEL,
    HaversineRouteOptimizer,
    StopNode,
)


@pytest.fixture()
def phase_b_env(tmp_path: Path) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    rate_limiter.reset()
    db_path = tmp_path / "phase_b_routes_trips.db"
    test_engine = configure_engine(f"sqlite:///{db_path.as_posix()}")
    TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=test_engine)
    Base.metadata.create_all(bind=test_engine)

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
        test_engine.dispose()


def _register(client: TestClient, *, email: str, role: str, name: str) -> tuple[str, str]:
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
    data = resp.json()
    return data["access_token"], data["user"]["id"]


def _create_admin_token(client: TestClient, session_factory: sessionmaker) -> str:
    with session_factory() as db:
        admin = User(
            full_name="Ops Admin",
            email="opsadmin@example.com",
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
        json={"identifier": "opsadmin@example.com", "password": "AdminLongPassphrase2026!"},
    )
    assert resp.status_code == 200
    return resp.json()["access_token"]


def _create_assigned_pickup(
    client: TestClient,
    *,
    hh_token: str,
    col_token: str,
    title: str,
    lat: float | None,
    lng: float | None,
) -> dict:
    body: dict = {
        "title": title,
        "category": "Plastic",
        "estimated_weight_kg": 10.0,
        "address_line": f"Secret House for {title}",
    }
    if lat is not None and lng is not None:
        body["latitude"] = lat
        body["longitude"] = lng
    listing = client.post(
        "/api/v1/listings",
        headers={"Authorization": f"Bearer {hh_token}"},
        json=body,
    ).json()
    offer = client.post(
        "/api/v1/offers",
        headers={"Authorization": f"Bearer {col_token}"},
        json={"listing_id": listing["id"], "offered_rate_per_kg": 18.0},
    ).json()
    acc = client.post(
        f"/api/v1/offers/{offer['id']}/accept",
        headers={"Authorization": f"Bearer {hh_token}"},
    ).json()
    return {"listing_id": listing["id"], "pickup_id": acc["pickup_id"]}


def test_haversine_optimizer_nearest_neighbor_2opt_locked_and_missing_coords():
    optimizer = HaversineRouteOptimizer()
    origin = (18.5000, 73.8000)
    # Delibrate zig-zag order: far -> close -> mid
    nodes = [
        StopNode("s_locked", current_sequence=1, locked=True, latitude=18.5020, longitude=73.8020),
        StopNode("s_far", current_sequence=2, locked=False, latitude=18.6000, longitude=73.9000),
        StopNode("s_mid", current_sequence=3, locked=False, latitude=18.5350, longitude=73.8350),
        StopNode("s_close", current_sequence=4, locked=False, latitude=18.5100, longitude=73.8100),
        StopNode("s_nocoord", current_sequence=5, locked=False, latitude=None, longitude=None),
    ]
    plan = optimizer.optimize(nodes, origin=origin)
    # Locked stop stays first, then close -> mid -> far, then missing coords last
    assert plan.ordered_stop_ids == ["s_locked", "s_close", "s_mid", "s_far", "s_nocoord"]
    assert plan.estimated_distance_km is not None and plan.estimated_distance_km > 0
    assert ESTIMATED_DISTANCE_LABEL in plan.distance_label
    assert plan.missing_coordinates_count == 1
    assert plan.optimization_mode == "incomplete_coordinates"

    # All-coordinates plan sets clean mode & label
    clean_plan = optimizer.optimize(nodes[:-1], origin=origin)
    assert clean_plan.optimization_mode == "nearest_neighbor_2opt"
    assert clean_plan.distance_label == ESTIMATED_DISTANCE_LABEL
    assert clean_plan.missing_coordinates_count == 0


def test_route_crud_ownership_optimization_reorder_lock_and_duplicate_protection(
    phase_b_env: tuple[TestClient, sessionmaker],
):
    client, _ = phase_b_env
    h1_token, _ = _register(client, email="h1@example.com", role="household", name="H1")
    c1_token, _ = _register(client, email="c1@example.com", role="kabadiwala", name="C1")
    c2_token, _ = _register(client, email="c2@example.com", role="kabadiwala", name="C2")
    r1_token, _ = _register(client, email="r1@example.com", role="recycler", name="R1")

    c1_hdr = {"Authorization": f"Bearer {c1_token}"}
    c2_hdr = {"Authorization": f"Bearer {c2_token}"}
    r1_hdr = {"Authorization": f"Bearer {r1_token}"}

    # Recyclers & Households blocked from collector route APIs
    assert client.get("/api/v1/routes", headers=r1_hdr).status_code == 403
    assert client.get("/api/v1/routes/eligible-pickups", headers=r1_hdr).status_code == 403
    assert client.get("/api/v1/routes", headers={"Authorization": f"Bearer {h1_token}"}).status_code == 403

    p_far = _create_assigned_pickup(client, hh_token=h1_token, col_token=c1_token, title="Far", lat=18.6000, lng=73.9000)
    p_near = _create_assigned_pickup(client, hh_token=h1_token, col_token=c1_token, title="Near", lat=18.5100, lng=73.8100)
    p_c2 = _create_assigned_pickup(client, hh_token=h1_token, col_token=c2_token, title="Other Collector Pickup", lat=18.52, lng=73.82)

    # Eligible pickups shows assigned stops for C1 with authorized coords
    elig = client.get("/api/v1/routes/eligible-pickups", headers=c1_hdr).json()
    assert len(elig) == 2

    # Cannot add another collector's pickup
    assert client.post(
        "/api/v1/routes",
        headers=c1_hdr,
        json={"title": "Invalid Mix", "pickup_ids": [p_c2["pickup_id"]]},
    ).status_code == 403

    # Create route with intentional sub-optimal order [Far, Near]
    route_resp = client.post(
        "/api/v1/routes",
        headers=c1_hdr,
        json={
            "title": "Morning Route",
            "pickup_ids": [p_far["pickup_id"], p_near["pickup_id"]],
            "origin_latitude": 18.5000,
            "origin_longitude": 73.8000,
        },
    )
    assert route_resp.status_code == 201, route_resp.text
    route = route_resp.json()
    route_id = route["id"]
    assert len(route["stops"]) == 2
    assert route["distance_label"] == ESTIMATED_DISTANCE_LABEL

    # Duplicate active route assignment rejected
    dup_resp = client.post(
        "/api/v1/routes",
        headers=c1_hdr,
        json={"title": "Duplicate Route", "pickup_ids": [p_near["pickup_id"]]},
    )
    assert dup_resp.status_code == 409

    # Ownership: C2 cannot view or optimize C1's route
    assert client.get(f"/api/v1/routes/{route_id}", headers=c2_hdr).status_code == 403
    assert client.post(f"/api/v1/routes/{route_id}/optimize", headers=c2_hdr).status_code == 403

    # Optimize puts Near stop first
    opt_resp = client.post(f"/api/v1/routes/{route_id}/optimize", headers=c1_hdr)
    assert opt_resp.status_code == 200
    opt_stops = opt_resp.json()["stops"]
    assert opt_stops[0]["pickup_id"] == p_near["pickup_id"]
    assert opt_stops[1]["pickup_id"] == p_far["pickup_id"]

    # Manual reorder swaps them back & recalculate succeeds
    rev_ids = [opt_stops[1]["id"], opt_stops[0]["id"]]
    reord = client.patch(
        f"/api/v1/routes/{route_id}/reorder",
        headers=c1_hdr,
        json={"stop_ids": rev_ids},
    )
    assert reord.status_code == 200
    assert reord.json()["stops"][0]["id"] == rev_ids[0]
    assert client.post(f"/api/v1/routes/{route_id}/recalculate", headers=c1_hdr).status_code == 200

    # Complete stop 1 -> locks stop 1 against reordering
    first_stop_id = reord.json()["stops"][0]["id"]
    second_stop_id = reord.json()["stops"][1]["id"]
    assert client.post(f"/api/v1/routes/{route_id}/stops/{first_stop_id}/arrive", headers=c1_hdr).status_code == 200
    comp_stop = client.post(f"/api/v1/routes/{route_id}/stops/{first_stop_id}/complete", headers=c1_hdr)
    assert comp_stop.status_code == 200
    assert comp_stop.json()["stops"][0]["status"] == "completed"

    # Attempt to move completed stop to position 2 -> 409 Conflict
    assert (
        client.patch(
            f"/api/v1/routes/{route_id}/reorder",
            headers=c1_hdr,
            json={"stop_ids": [second_stop_id, first_stop_id]},
        ).status_code
        == 409
    )


def test_active_trip_gps_lifecycle_privacy_retention_admin_audit_and_notifications(
    phase_b_env: tuple[TestClient, sessionmaker],
    monkeypatch,
):
    client, session_factory = phase_b_env
    monkeypatch.setattr(settings, "TRIP_GPS_MAX_POINTS_PER_TRIP", 3)

    admin_token = _create_admin_token(client, session_factory)
    h1_token, _ = _register(client, email="h1@example.com", role="household", name="Household One")
    h2_token, _ = _register(client, email="h2@example.com", role="household", name="Household Two")
    c1_token, _ = _register(client, email="c1@example.com", role="kabadiwala", name="Collector One")
    c2_token, _ = _register(client, email="c2@example.com", role="kabadiwala", name="Collector Two")
    r1_token, _ = _register(client, email="r1@example.com", role="recycler", name="Recycler One")

    admin_hdr = {"Authorization": f"Bearer {admin_token}"}
    h1_hdr = {"Authorization": f"Bearer {h1_token}"}
    h2_hdr = {"Authorization": f"Bearer {h2_token}"}
    c1_hdr = {"Authorization": f"Bearer {c1_token}"}
    c2_hdr = {"Authorization": f"Bearer {c2_token}"}
    r1_hdr = {"Authorization": f"Bearer {r1_token}"}

    # Assign pickup at exact coords (18.507412, 73.807734)
    p1 = _create_assigned_pickup(
        client,
        hh_token=h1_token,
        col_token=c1_token,
        title="Newspaper Lot",
        lat=18.507412,
        lng=73.807734,
    )
    route = client.post(
        "/api/v1/routes",
        headers=c1_hdr,
        json={"title": "Trip Route", "pickup_ids": [p1["pickup_id"]]},
    ).json()

    # Recycler blocked from ALL tracking endpoints (403)
    assert client.post("/api/v1/trips/start", headers=r1_hdr, json={}).status_code == 403
    assert client.get("/api/v1/trips/current", headers=r1_hdr).status_code == 403
    assert client.get(f"/api/v1/trips/pickups/{p1['pickup_id']}/status", headers=r1_hdr).status_code == 403
    assert client.get("/api/v1/trips/admin/overview", headers=r1_hdr).status_code == 403

    # Start trip -> duplicate start blocked -> household notified trip.started
    start_resp = client.post("/api/v1/trips/start", headers=c1_hdr, json={"route_id": route["id"]})
    assert start_resp.status_code == 201, start_resp.text
    trip_id = start_resp.json()["trip"]["id"]
    assert client.post("/api/v1/trips/start", headers=c1_hdr, json={}).status_code == 409

    # C2 cannot ping or pause C1's trip (403)
    assert (
        client.post(
            f"/api/v1/trips/{trip_id}/ping",
            headers=c2_hdr,
            json={"latitude": 18.50, "longitude": 73.80, "accuracy_m": 10.0},
        ).status_code
        == 403
    )
    assert client.post(f"/api/v1/trips/{trip_id}/pause", headers=c2_hdr).status_code == 403

    # Invalid coordinates / future timestamp rejected
    assert (
        client.post(
            f"/api/v1/trips/{trip_id}/ping",
            headers=c1_hdr,
            json={"latitude": 99.0, "longitude": 73.80, "accuracy_m": 10.0},
        ).status_code
        == 422
    )
    assert (
        client.post(
            f"/api/v1/trips/{trip_id}/ping",
            headers=c1_hdr,
            json={
                "latitude": 18.50,
                "longitude": 73.80,
                "accuracy_m": 10.0,
                "recorded_at": (datetime.now(timezone.utc) + timedelta(hours=1)).isoformat(),
            },
        ).status_code
        == 422
    )

    # Submit 4 valid pings (approaching p1 on ping 4) -> retention caps points at 3
    exact_col_lat, exact_col_lng = 18.508111, 73.808222
    for idx, (lat, lng) in enumerate(
        [
            (18.550000, 73.850000),
            (18.540000, 73.840000),
            (18.530000, 73.830000),
            (exact_col_lat, exact_col_lng),
        ]
    ):
        ping_r = client.post(
            f"/api/v1/trips/{trip_id}/ping",
            headers=c1_hdr,
            json={
                "latitude": lat,
                "longitude": lng,
                "accuracy_m": 12.0,
                "recorded_at": (datetime.now(timezone.utc) - timedelta(seconds=30 - idx * 5)).isoformat(),
            },
        )
        assert ping_r.status_code == 200, ping_r.text

    with session_factory() as db:
        retained = db.scalars(
            select(TripLocationPoint).where(TripLocationPoint.trip_id == trip_id)
        ).all()
        assert len(retained) == 3

    # Household H1 sees approaching + coarse approx coordinates ONLY (never exact collector coords!)
    hh_status = client.get(f"/api/v1/trips/pickups/{p1['pickup_id']}/status", headers=h1_hdr)
    assert hh_status.status_code == 200, hh_status.text
    hh_data = hh_status.json()
    assert hh_data["tracking_active"] is True
    assert hh_data["tracking_status"] == "approaching"
    assert hh_data["location_precision"] == "approximate_area"
    assert hh_data["approx_latitude"] != exact_col_lat
    assert hh_data["approx_longitude"] != exact_col_lng
    assert "last_latitude" not in hh_data and "location_points" not in hh_data

    # Household H2 receives 403 for H1's pickup
    assert client.get(f"/api/v1/trips/pickups/{p1['pickup_id']}/status", headers=h2_hdr).status_code == 403

    # Admin operational overview succeeds and creates an AuditLog entry; non-admins get 403
    assert client.get("/api/v1/trips/admin/overview", headers=h1_hdr).status_code == 403
    assert client.get("/api/v1/trips/admin/overview", headers=c1_hdr).status_code == 403
    adm_overview = client.get("/api/v1/trips/admin/overview", headers=admin_hdr)
    assert adm_overview.status_code == 200
    assert adm_overview.json()["active_trip_count"] == 1
    assert adm_overview.json()["trips"][0]["trip_id"] == trip_id
    with session_factory() as db:
        audits = db.scalars(
            select(AuditLog).where(AuditLog.action == "admin.active_trips_overview")
        ).all()
        assert len(audits) == 1

    # Pause blocks GPS pings (409); resume re-allows pings
    assert client.post(f"/api/v1/trips/{trip_id}/pause", headers=c1_hdr).status_code == 200
    assert (
        client.post(
            f"/api/v1/trips/{trip_id}/ping",
            headers=c1_hdr,
            json={"latitude": 18.51, "longitude": 73.81, "accuracy_m": 10.0},
        ).status_code
        == 409
    )
    assert client.post(f"/api/v1/trips/{trip_id}/resume", headers=c1_hdr).status_code == 200

    # Stop trip -> rejects subsequent pings & stops live coordinate exposure immediately
    stop_r = client.post(f"/api/v1/trips/{trip_id}/stop", headers=c1_hdr)
    assert stop_r.status_code == 200
    assert stop_r.json()["last_latitude"] is None
    assert (
        client.post(
            f"/api/v1/trips/{trip_id}/ping",
            headers=c1_hdr,
            json={"latitude": 18.51, "longitude": 73.81, "accuracy_m": 10.0},
        ).status_code
        == 409
    )

    hh_after_stop = client.get(
        f"/api/v1/trips/pickups/{p1['pickup_id']}/status", headers=h1_hdr
    ).json()
    assert hh_after_stop["tracking_active"] is False
    assert hh_after_stop["approx_latitude"] is None
    assert hh_after_stop["approx_longitude"] is None

    # Notifications created for collector and household (no secret address leaked)
    h1_notes = client.get("/api/v1/notifications", headers=h1_hdr).json()["items"]
    h1_events = {n["event_type"] for n in h1_notes}
    assert {"trip.started", "trip.approaching", "trip.cancelled"}.issubset(h1_events)
    assert all("Secret House" not in n["body"] for n in h1_notes)

    c1_notes = client.get("/api/v1/notifications", headers=c1_hdr).json()["items"]
    assert any(n["event_type"] == "route.created" for n in c1_notes)
