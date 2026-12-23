"""Production readiness, rate limiting, YOLO dataset validator, LLM provider abstraction, Postgres DDL, and E2E tests."""

from __future__ import annotations

import io
import json
import sys
from pathlib import Path
from typing import Generator

import pytest
from PIL import Image
from pydantic import ValidationError
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

PROJECT_ROOT = Path(__file__).resolve().parents[2]
if str(PROJECT_ROOT) not in sys.path:
    sys.path.insert(0, str(PROJECT_ROOT))

from ai_vision.src.detector import WasteDetectorConfig, WasteYoloDetector  # noqa: E402
from ai_vision.src.train import validate_yolo_dataset  # noqa: E402
from app.core.config import settings  # noqa: E402
from app.core.rate_limit import rate_limiter  # noqa: E402
from app.core.security import hash_password  # noqa: E402
from app.db.session import Base, build_engine, get_db  # noqa: E402
from app.main import app  # noqa: E402
from app.models.user import User, UserRole  # noqa: E402
from app.services.vision_service import VisionService, get_vision_service  # noqa: E402
from kabadi_ai.src.assistant import KabadiAiService  # noqa: E402


@pytest.fixture()
def prod_client(tmp_path: Path) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    rate_limiter.reset()
    db_path = tmp_path / "prod_e2e.db"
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
        rate_limiter.reset()
        test_engine.dispose()


def _png_bytes() -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (64, 64), color=(10, 120, 40)).save(buf, format="PNG")
    return buf.getvalue()


def test_rate_limiter_enforces_429(
    prod_client: tuple[TestClient, sessionmaker],
    monkeypatch,
):
    client, _ = prod_client
    monkeypatch.setattr(settings, "RATE_LIMIT_ENABLED", True)
    monkeypatch.setattr(settings, "RATE_LIMIT_PER_MINUTE", 2)

    r1 = client.post("/api/v1/kabadi-ai/ask", json={"question": "plastic bottles", "language": "en"})
    r2 = client.post("/api/v1/kabadi-ai/ask", json={"question": "paper cardboard", "language": "en"})
    r3 = client.post("/api/v1/kabadi-ai/ask", json={"question": "glass bottles", "language": "en"})

    assert r1.status_code == 200
    assert r2.status_code == 200
    assert r3.status_code == 429
    assert "Retry-After" in r3.headers


def test_kabadi_ai_gemini_provider_abstraction(monkeypatch):
    monkeypatch.delenv("OPENAI_API_KEY", raising=False)
    monkeypatch.setenv("KABADI_AI_PROVIDER", "gemini")
    monkeypatch.setenv("GEMINI_API_KEY", "test-gemini-key")

    class _FakeResp:
        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def read(self) -> bytes:
            return json.dumps(
                {
                    "candidates": [
                        {"content": {"parts": [{"text": "Rinse PET bottles cleanly."}]}}
                    ]
                }
            ).encode("utf-8")

    monkeypatch.setattr("urllib.request.urlopen", lambda *a, **kw: _FakeResp())
    svc = KabadiAiService()
    status_info = svc.get_status()
    assert status_info["active_provider"] == "gemini"
    assert status_info["llm_configured"] is True

    reply = svc.ask("How to prepare PET bottles?", language="en")
    assert reply["llm_configured"] is True
    assert reply["mode"] == "live_llm_rag"
    assert "Rinse PET bottles cleanly." in reply["answer"]


def test_yolo_dataset_validator_accepts_valid_and_rejects_invalid(tmp_path: Path):
    ds = tmp_path / "dataset"
    for split in ("train", "val"):
        (ds / "images" / split).mkdir(parents=True)
        (ds / "labels" / split).mkdir(parents=True)
        Image.new("RGB", (32, 32)).save(ds / "images" / split / "sample.jpg")
        (ds / "labels" / split / "sample.txt").write_text("0 0.5 0.5 0.4 0.4\n", encoding="utf-8")
    (ds / "data.yaml").write_text("nc: 6\n", encoding="utf-8")

    ok = validate_yolo_dataset(ds)
    assert ok.valid is True
    assert ok.train_images == 1
    assert ok.val_images == 1
    assert ok.total_annotations == 2

    # Corrupt label class_id outside 0..5
    (ds / "labels" / "val" / "sample.txt").write_text("9 0.5 0.5 0.4 0.4\n", encoding="utf-8")
    bad = validate_yolo_dataset(ds)
    assert bad.valid is False
    assert any("outside 0..5" in err for err in bad.errors)


def test_complete_end_to_end_ecosystem_workflow(
    prod_client: tuple[TestClient, sessionmaker],
    tmp_path: Path,
):
    client, _ = prod_client

    # Fake ultralytics runtime to test real post-inference DB persistence + listing link
    class _FakeBox:
        def __init__(self):
            self.cls = 0
            self.conf = 0.91
            self.xyxy = [[4.0, 6.0, 50.0, 58.0]]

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

    # 1. Register household, kabadiwala, recycler + login admin
    hh = client.post(
        "/api/v1/auth/register",
        json={"full_name": "Asha Home", "email": "asha.e2e@example.com", "password": "KabadiPassphrase2026!", "role": "household", "city": "Pune"},
    ).json()
    kab = client.post(
        "/api/v1/auth/register",
        json={"full_name": "Raju Kabadi", "email": "raju.e2e@example.com", "password": "KabadiPassphrase2026!", "role": "kabadiwala", "city": "Pune"},
    ).json()
    rec = client.post(
        "/api/v1/auth/register",
        json={"full_name": "GreenCycle Facility", "email": "rec.e2e@example.com", "password": "KabadiPassphrase2026!", "role": "recycler", "city": "Pune"},
    ).json()
    admin = client.post(
        "/api/v1/auth/login",
        json={"identifier": "admin@kabadisetu.in", "password": "KabadiAdminPassphrase123!"},
    ).json()

    h_hdr = {"Authorization": f"Bearer {hh['access_token']}"}
    k_hdr = {"Authorization": f"Bearer {kab['access_token']}"}
    r_hdr = {"Authorization": f"Bearer {rec['access_token']}"}
    a_hdr = {"Authorization": f"Bearer {admin['access_token']}"}

    # 2. Admin publishes material & rate, verifies recycler facility
    client.post(
        "/api/v1/admin/materials",
        headers=a_hdr,
        json={"id": "pet_e2e", "name": "PET Plastic", "category_id": "plastic", "recyclable": True},
    )
    client.put(
        "/api/v1/valuation/rates/pet_e2e",
        headers=a_hdr,
        json={"rate_per_kg": 25.0, "currency": "INR", "pricing_source": "Pune Mandi Index"},
    )
    rec_profile = client.put(
        "/api/v1/recyclers/me",
        headers=r_hdr,
        json={"facility_name": "Pune Eco PET", "city": "Pune", "area": "Kothrud", "accepted_categories": ["Plastic"]},
    ).json()
    assert client.post(f"/api/v1/recyclers/{rec_profile['id']}/verify", headers=a_hdr, json={"is_verified": True}).status_code == 200

    # 3. Household calculates DB-backed valuation
    val_resp = client.post(
        "/api/v1/valuation/calculate",
        json={"material_id": "pet_e2e", "quantity_kg": 4.0},
    )
    assert val_resp.status_code == 200
    assert val_resp.json()["estimated_total"] == 100.0

    # 4. Authenticated YOLO vision scan persisted + linked into waste listing
    scan_resp = client.post(
        "/api/v1/vision/detect",
        headers=h_hdr,
        files={"file": ("bottles.png", _png_bytes(), "image/png")},
    )
    assert scan_resp.status_code == 200
    scan_id = scan_resp.json()["scan_id"]
    assert scan_id is not None

    listing = client.post(
        "/api/v1/listings",
        headers=h_hdr,
        json={
            "title": "Sorted PET Bottles",
            "category": "Plastic",
            "estimated_weight_kg": 4.0,
            "city": "Pune",
            "ai_scan_id": scan_id,
            "status": "open",
        },
    ).json()

    # 5. Household sees explainable recycler match
    matches = client.get(f"/api/v1/matching/listings/{listing['id']}", headers=h_hdr).json()
    assert len(matches["matches"]) == 1
    assert matches["matches"][0]["facility_name"] == "Pune Eco PET"

    # 6. Kabadiwala submits offer -> Household accepts -> full pickup & dual handover
    offer = client.post(
        "/api/v1/offers",
        headers=k_hdr,
        json={"listing_id": listing["id"], "offered_rate_per_kg": 26.0},
    ).json()
    accepted = client.post(f"/api/v1/offers/{offer['id']}/accept", headers=h_hdr).json()
    pickup_id = accepted["pickup_id"]

    assert client.post(f"/api/v1/pickups/{pickup_id}/accept", headers=k_hdr).status_code == 200
    assert client.post(f"/api/v1/pickups/{pickup_id}/schedule", headers=k_hdr, json={"scheduled_for": "Today 5 PM"}).status_code == 200
    assert client.post(f"/api/v1/pickups/{pickup_id}/start", headers=k_hdr).status_code == 200
    assert client.post(f"/api/v1/pickups/{pickup_id}/collect", headers=k_hdr, json={"actual_weight_kg": 4.5, "rate_per_kg": 26.0}).status_code == 200
    done = client.post(f"/api/v1/pickups/{pickup_id}/confirm-handover", headers=h_hdr).json()
    assert done["status"] == "completed"
    assert done["transaction"]["total_amount_inr"] == 117.0

    # 7. ScrapDNA issued, publicly verified without leaking PII, transferred to recycler
    dna = client.post(
        "/api/v1/scrap-dna",
        headers=h_hdr,
        json={"material_category": "Plastic", "weight_kg": 4.5, "listing_id": listing["id"], "pickup_id": pickup_id},
    ).json()
    pub = client.get(f"/api/v1/scrap-dna/public/{dna['passport_code']}").json()
    assert pub["signature_valid"] is True
    assert "created_by_user_id" not in pub
    assert client.post(
        f"/api/v1/scrap-dna/{dna['passport_code']}/transfer",
        headers=h_hdr,
        json={"to_custodian_id": rec["user"]["id"], "stage": "received_by_recycler"},
    ).status_code == 200

    # 8. Recycler records intake batch linked to pickup & transaction + Admin checks audit logs
    batch = client.post(
        "/api/v1/recyclers/batches",
        headers=r_hdr,
        json={"material_category": "Plastic", "intake_weight_kg": 4.5, "pickup_id": pickup_id},
    )
    assert batch.status_code == 201
    assert batch.json()["transaction_id"] == done["transaction"]["id"]

    logs = client.get("/api/v1/admin/audit-logs", headers=a_hdr).json()
    assert any(entry["action"] == "recycler.batch_created" for entry in logs)
