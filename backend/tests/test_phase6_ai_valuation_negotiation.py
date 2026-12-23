"""Targeted tests for Phase 6: AI Recognition Confirmation, Decimal Valuation, Negotiation & Net Return."""

from __future__ import annotations

import io
import sys
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from pathlib import Path
from types import SimpleNamespace
from typing import Generator

import pytest
from PIL import Image
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

BACKEND_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = BACKEND_DIR.parent
for p in (str(BACKEND_DIR), str(REPO_ROOT)):
    if p not in sys.path:
        sys.path.insert(0, p)

from ai_vision.src.detector import WasteDetectorConfig, WasteYoloDetector  # noqa: E402
from app.core.rate_limit import rate_limiter  # noqa: E402
from app.core.security import hash_password  # noqa: E402
from app.db.session import Base, build_engine, get_db  # noqa: E402
from app.main import app  # noqa: E402
from app.models.pricing import MarketPrice, Material  # noqa: E402
from app.models.recycler import RecyclerProfile  # noqa: E402
from app.models.user import User, UserRole  # noqa: E402
from app.services.vision_service import VisionService, get_vision_service  # noqa: E402


class _FakeBoxes:
    def __init__(self, xyxy, conf, cls):
        self.xyxy = xyxy
        self.conf = conf
        self.cls = cls


class _FakeModel:
    def __init__(self, boxes_data):
        self._boxes_data = boxes_data
        self.names = {0: "plastic", 1: "paper", 2: "glass", 3: "metal", 4: "ewaste", 5: "organic"}

    def predict(self, source, conf=0.5, verbose=False):
        if not self._boxes_data:
            return [SimpleNamespace(boxes=_FakeBoxes([], [], []), names=self.names)]
        return [
            SimpleNamespace(
                boxes=_FakeBoxes(
                    [d["xyxy"] for d in self._boxes_data],
                    [d["conf"] for d in self._boxes_data],
                    [d["cls"] for d in self._boxes_data],
                ),
                names=self.names,
            )
        ]


def _png_bytes() -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (64, 64), color=(20, 120, 60)).save(buf, format="PNG")
    return buf.getvalue()


@pytest.fixture()
def phase6_env(tmp_path: Path) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    rate_limiter.reset()
    db_path = tmp_path / "phase6.db"
    engine = build_engine(f"sqlite:///{db_path.as_posix()}")
    TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
    Base.metadata.create_all(bind=engine)

    with TestingSessionLocal() as db:
        db.add_all(
            [
                Material(id="plastic", name="Plastic", category_id="plastic", recyclable=True, unit="kg"),
                Material(id="paper", name="Paper", category_id="paper", recyclable=True, unit="kg"),
            ]
        )
        db.add(
            User(
                full_name="Phase6 Admin",
                email="p6.admin@example.com",
                password_hash=hash_password("KabadiPassphrase2026!"),
                role=UserRole.admin.value,
                city="Pune",
                is_active=True,
            )
        )
        db.commit()

    weights = tmp_path / "best.pt"
    weights.write_bytes(b"stub")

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


def _hdr(auth: dict) -> dict:
    return {"Authorization": f"Bearer {auth['access_token']}"}


def test_real_yolo_checkpoint_classes_match_documented_6_classes() -> None:
    best_path = REPO_ROOT / "ai_vision" / "models" / "best.pt"
    if not best_path.is_file():
        pytest.skip("best.pt weights not present")
    detector = WasteYoloDetector(
        config=WasteDetectorConfig(model_path="ai_vision/models/best.pt")
    )
    status_info = detector.get_status()
    assert status_info["weights_present"] is True
    assert set(status_info["expected_classes"]) == {
        "plastic",
        "paper",
        "glass",
        "metal",
        "ewaste",
        "organic",
    }


def test_vision_confidence_gates_manual_correction_and_protected_image_access(
    phase6_env: tuple[TestClient, sessionmaker],
    tmp_path: Path,
) -> None:
    client, _ = phase6_env
    hh = _register(client, "p6.hh@example.com", "household", "Asha House")
    outsider = _register(client, "p6.out@example.com", "household", "Other User")

    weights = tmp_path / "best.pt"
    # Low-confidence ambiguous detection (0.52 vs 0.45 runner-up)
    detector = WasteYoloDetector(
        config=WasteDetectorConfig(model_path=str(weights), confidence_threshold=0.40),
        model_loader=lambda _p: _FakeModel(
            [
                {"xyxy": [2.0, 2.0, 30.0, 30.0], "conf": 0.52, "cls": 0},
                {"xyxy": [5.0, 5.0, 40.0, 40.0], "conf": 0.45, "cls": 1},
            ]
        ),
    )
    app.dependency_overrides[get_vision_service] = lambda: VisionService(detector=detector)

    # Corrupted image rejected cleanly
    bad = client.post(
        "/api/v1/vision/detect",
        headers=_hdr(hh),
        files={"file": ("bad.png", b"not-a-real-image", "image/png")},
    )
    assert bad.status_code == 400

    res = client.post(
        "/api/v1/vision/detect",
        headers=_hdr(hh),
        files={"file": ("mix.png", _png_bytes(), "image/png")},
    )
    assert res.status_code == 200, res.text
    data = res.json()
    assert data["confidence_tier"] == "medium"
    assert data["recognition_status"] == "manual_confirmation_required"
    assert data["requires_manual_confirmation"] is True
    assert "Multiple material categories" in data["quality_observation"]
    scan_id = data["scan_id"]

    # Protected scan image accessible by owner, blocked (403) for unrelated user
    assert client.get(f"/api/v1/vision/scans/{scan_id}/image", headers=_hdr(hh)).status_code == 200
    assert client.get(f"/api/v1/vision/scans/{scan_id}/image", headers=_hdr(outsider)).status_code == 403

    # Manual correction preserves original AI primary_category while saving confirmed_category
    assert (
        client.post(
            f"/api/v1/vision/scans/{scan_id}/confirm",
            headers=_hdr(outsider),
            json={"confirmed_category": "paper"},
        ).status_code
        == 403
    )
    conf = client.post(
        f"/api/v1/vision/scans/{scan_id}/confirm",
        headers=_hdr(hh),
        json={
            "confirmed_category": "paper",
            "material_grade": "OCC",
            "declared_quality": "clean",
            "declared_weight_kg": "12.500",
            "weight_verified": True,
            "correction_notes": "Corrected plastic suggestion to cardboard paper",
        },
    )
    assert conf.status_code == 200, conf.text
    c_data = conf.json()
    assert c_data["primary_category"] == "plastic"
    assert c_data["confirmed_category"] == "paper"
    assert c_data["is_manually_corrected"] is True
    assert c_data["recognition_status"] == "manually_corrected"
    assert Decimal(str(c_data["declared_weight_kg"])) == Decimal("12.500")
    assert c_data["weight_verified"] is True


def test_decimal_valuation_expired_rate_rejection_and_manual_indicative_fallback(
    phase6_env: tuple[TestClient, sessionmaker],
) -> None:
    client, session_factory = phase6_env

    # Insert an EXPIRED market rate for plastic -> must NOT be served as active!
    with session_factory() as db:
        db.add(
            MarketPrice(
                material_id="plastic",
                city="Pune",
                rate_per_kg=35.0,
                currency="INR",
                pricing_source="Old Rate",
                rate_type="admin_verified",
                expires_at=datetime.now(timezone.utc) - timedelta(days=1),
                is_active=True,
            )
        )
        db.commit()

    rates = client.get("/api/v1/valuation/rates?city=Pune").json()
    plastic_rate = next(m for m in rates["materials"] if m["id"] == "plastic")
    assert plastic_rate["rate_per_kg"] is None
    assert plastic_rate["expired_rate_hidden"] is True

    # Calculating without manual fallback returns 503 for expired rate
    assert (
        client.post(
            "/api/v1/valuation/calculate",
            json={"material_id": "plastic", "quantity_kg": 10.0, "city": "Pune"},
        ).status_code
        == 503
    )

    # Manual rate fallback works with explicit indicative disclaimer & Decimal deductions
    est = client.post(
        "/api/v1/valuation/calculate",
        json={
            "material_id": "plastic",
            "quantity_kg": 10.0,
            "city": "Pune",
            "quality_id": "clean",
            "manual_rate_per_kg": "30.00",
            "contamination_deduction_pct": "10.00",
            "transport_cost": "40.00",
            "labor_cost": "20.00",
        },
    )
    assert est.status_code == 200, est.text
    d = est.json()
    # 10 * 30 = 300 gross; 10% contamination = 30; expenses = 60 -> net 210.00 (21.00/kg)
    assert d["is_indicative_manual"] is True
    assert Decimal(str(d["gross_material_value"])) == Decimal("300.00")
    assert Decimal(str(d["contamination_deduction"])) == Decimal("30.00")
    assert Decimal(str(d["total_expenses"])) == Decimal("60.00")
    assert Decimal(str(d["estimated_net_return"])) == Decimal("210.00")
    assert Decimal(str(d["net_return_per_kg"])) == Decimal("21.00")
    assert Decimal(str(d["break_even_selling_price"])) == Decimal("90.00")
    assert "unverified manual rate" in d["disclaimer"]


def test_negotiation_engine_sealed_bid_guard_and_net_return_channel_tradeoff(
    phase6_env: tuple[TestClient, sessionmaker],
) -> None:
    client, session_factory = phase6_env

    col = _register(client, "p6.col@example.com", "kabadiwala", "Mohan Collector")
    r1 = _register(client, "p6.rec@example.com", "recycler", "Pune Green Mill")
    admin = client.post(
        "/api/v1/auth/login",
        json={"identifier": "p6.admin@example.com", "password": "KabadiPassphrase2026!"},
    ).json()

    with session_factory() as db:
        db.add(
            RecyclerProfile(
                user_id=r1["user"]["id"],
                facility_name="Pune Green Mill",
                city="Pune",
                accepted_categories_json='["plastic"]',
                doorstep_pickup=True,
                is_verified=True,
            )
        )
        db.commit()

    # Admin publishes active DB rate ₹32/kg for plastic
    assert (
        client.put(
            "/api/v1/valuation/rates/plastic",
            headers=_hdr(admin),
            json={
                "rate_per_kg": 32.0,
                "pricing_source": "Pune Mandi Board",
                "city": "Pune",
                "rate_type": "admin_verified",
            },
        ).status_code
        == 200
    )

    # Create open individual auction with sealed bid -> must block pre-closure negotiation inspection!
    lot = client.post(
        "/api/v1/collector/business/inventory",
        headers=_hdr(col),
        json={"material_category": "plastic", "quantity": "20.000", "unit": "kg", "acquisition_source": "opening_stock"},
    ).json()
    closes_at = (datetime.now(timezone.utc) + timedelta(hours=2)).isoformat()
    auc = client.post(
        "/api/v1/auctions",
        headers=_hdr(col),
        json={"auction_kind": "individual", "collector_inventory_item_id": lot["id"], "reserve_price_total": "600.00", "closes_at": closes_at},
    ).json()
    client.post(f"/api/v1/auctions/{auc['id']}/bids", headers=_hdr(r1), json={"bid_amount_total": "700.00"})

    pre_close_neg = client.post(
        "/api/v1/negotiation/recommend",
        headers=_hdr(col),
        json={"material_category": "plastic", "quantity": "20.000", "auction_id": auc["id"], "city": "Pune"},
    )
    assert pre_close_neg.status_code == 409

    # Test pooling vs individual tradeoff when pooling incurs heavy hub transport + handling costs:
    # Individual rate ₹32/kg * 20 = 640 gross - 0 transport (doorstep) = 640 net.
    # Pooling (+₹1/kg bonus = ₹33/kg * 20 = 660 gross) MINUS ₹150 extra pooling transport/handling = ₹510 net -> Individual wins!
    tradeoff = client.post(
        "/api/v1/negotiation/recommend",
        headers=_hdr(col),
        json={
            "material_category": "plastic",
            "quantity": "20.000",
            "quality": "clean",
            "city": "Pune",
            "seller_context": "collector_inventory",
            "transport_cost": "40.00",
            "pool_transport_cost": "100.00",
            "pool_handling_cost": "50.00",
            "expected_pool_rate_bonus_per_kg": "1.00",
            "custom_offers": [
                {"buyer_name": "Local Buyer", "offered_rate_per_kg": "29.00", "doorstep_pickup": False}
            ],
        },
    )
    assert tradeoff.status_code == 200, tradeoff.text
    t_data = tradeoff.json()
    assert t_data["advisory_only"] is True
    by_ch = {c["channel"]: c for c in t_data["channel_comparisons"]}
    assert by_ch["sell_individually"]["is_recommended"] is True
    assert Decimal(by_ch["collective_pooling"]["estimated_net_return"]) < Decimal(by_ch["sell_individually"]["estimated_net_return"])
    assert Decimal(t_data["negotiation"]["recommended_target_per_kg"]) >= Decimal("32.00")
