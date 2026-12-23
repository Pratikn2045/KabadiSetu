"""Tests for Phase 2 Household Waste Listings CRUD, RBAC, and VisionScan history."""

from __future__ import annotations

import io
from pathlib import Path
from typing import Generator

import pytest
from PIL import Image
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

from app.db.session import Base, build_engine, get_db
from app.main import app
from app.schemas.vision import BoundingBoxSchema, DetectionSchema, VisionDetectResponse
from app.services.vision_service import get_vision_service


@pytest.fixture()
def listings_client(tmp_path: Path) -> Generator[TestClient, None, None]:
    db_path = tmp_path / "listings_test.db"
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
            yield client
    finally:
        app.dependency_overrides.clear()
        test_engine.dispose()


def _register_user(client: TestClient, *, email: str, role: str, name: str) -> str:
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
    return resp.json()["access_token"]


def _make_png_bytes() -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (64, 64), color=(12, 140, 80)).save(buf, format="PNG")
    return buf.getvalue()


def test_household_listing_crud_and_ownership_rbac(listings_client: TestClient):
    client = listings_client
    h1_token = _register_user(
        client, email="h1@example.com", role="household", name="Household One"
    )
    h2_token = _register_user(
        client, email="h2@example.com", role="household", name="Household Two"
    )
    k_token = _register_user(
        client, email="k1@example.com", role="kabadiwala", name="Kabadiwala One"
    )

    # Unauthenticated create blocked
    assert (
        client.post(
            "/api/v1/listings",
            json={
                "title": "PET Bottles Bundle",
                "category": "Plastic",
                "estimated_weight_kg": 4.5,
            },
        ).status_code
        == 401
    )

    # Kabadiwala cannot create a household waste listing
    assert (
        client.post(
            "/api/v1/listings",
            headers={"Authorization": f"Bearer {k_token}"},
            json={
                "title": "Invalid Collector Listing",
                "category": "Plastic",
                "estimated_weight_kg": 2.0,
            },
        ).status_code
        == 403
    )

    # Household One creates listing
    create_resp = client.post(
        "/api/v1/listings",
        headers={"Authorization": f"Bearer {h1_token}"},
        json={
            "title": "Sorted PET & HDPE Bottles",
            "category": "Plastic",
            "estimated_weight_kg": 6.5,
            "condition": "clean",
            "preferred_time_slot": "Morning 9-12",
        },
    )
    assert create_resp.status_code == 201
    created = create_resp.json()
    listing_id = created["id"]
    assert created["status"] == "open"
    assert created["city"] == "Pune"

    # Household One sees own listing; Household Two does NOT
    assert len(client.get("/api/v1/listings", headers={"Authorization": f"Bearer {h1_token}"}).json()) == 1
    assert len(client.get("/api/v1/listings", headers={"Authorization": f"Bearer {h2_token}"}).json()) == 0

    # Kabadiwala sees open listings
    k_list = client.get("/api/v1/listings", headers={"Authorization": f"Bearer {k_token}"}).json()
    assert len(k_list) == 1
    assert k_list[0]["id"] == listing_id

    # Household Two cannot update or cancel Household One's listing
    assert (
        client.patch(
            f"/api/v1/listings/{listing_id}",
            headers={"Authorization": f"Bearer {h2_token}"},
            json={"estimated_weight_kg": 99.0},
        ).status_code
        == 403
    )

    # Owner updates weight and cancels listing
    upd = client.patch(
        f"/api/v1/listings/{listing_id}",
        headers={"Authorization": f"Bearer {h1_token}"},
        json={"estimated_weight_kg": 7.25},
    )
    assert upd.status_code == 200
    assert upd.json()["estimated_weight_kg"] == 7.25

    cancel = client.delete(
        f"/api/v1/listings/{listing_id}",
        headers={"Authorization": f"Bearer {h1_token}"},
    )
    assert cancel.status_code == 200
    assert cancel.json()["status"] == "cancelled"

    # Updating a cancelled listing returns 409 Conflict
    assert (
        client.patch(
            f"/api/v1/listings/{listing_id}",
            headers={"Authorization": f"Bearer {h1_token}"},
            json={"title": "Edited After Cancel"},
        ).status_code
        == 409
    )


def test_authenticated_vision_scan_persists_and_links_to_listing(
    listings_client: TestClient,
):
    client = listings_client
    h_token = _register_user(
        client, email="scanner@example.com", role="household", name="Scanner User"
    )

    class _StubVisionService:
        async def detect_waste(self, _image_bytes: bytes) -> VisionDetectResponse:
            return VisionDetectResponse(
                success=True,
                model="yolov8-test.pt",
                detections=[
                    DetectionSchema(
                        class_id=0,
                        class_name="plastic",
                        confidence=0.91,
                        bbox=BoundingBoxSchema(x1=5, y1=6, x2=40, y2=50),
                    )
                ],
                detection_count=1,
                image_width=64,
                image_height=64,
            )

    app.dependency_overrides[get_vision_service] = lambda: _StubVisionService()

    detect_resp = client.post(
        "/api/v1/vision/detect",
        headers={"Authorization": f"Bearer {h_token}"},
        files={"file": ("bottle.png", _make_png_bytes(), "image/png")},
    )
    assert detect_resp.status_code == 200
    scan_id = detect_resp.json()["scan_id"]
    assert scan_id

    scans_resp = client.get(
        "/api/v1/vision/scans",
        headers={"Authorization": f"Bearer {h_token}"},
    )
    assert scans_resp.status_code == 200
    scans = scans_resp.json()
    assert len(scans) == 1
    assert scans[0]["id"] == scan_id
    assert scans[0]["primary_category"] == "plastic"

    # Link scan to a listing
    listing_resp = client.post(
        "/api/v1/listings",
        headers={"Authorization": f"Bearer {h_token}"},
        json={
            "title": "AI Scanned Plastic Bottles",
            "category": "Plastic",
            "estimated_weight_kg": 2.0,
            "ai_scan_id": scan_id,
        },
    )
    assert listing_resp.status_code == 201
    assert listing_resp.json()["ai_scan_id"] == scan_id
