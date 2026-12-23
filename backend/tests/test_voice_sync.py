"""Unit and integration tests for idempotent offline voice synchronization (Phase 4)."""

from __future__ import annotations

import sys
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from pathlib import Path
from typing import Generator

import pytest
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

BACKEND_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = BACKEND_DIR.parent
for p in (str(BACKEND_DIR), str(REPO_ROOT)):
    if p not in sys.path:
        sys.path.insert(0, p)

from app.core.rate_limit import rate_limiter  # noqa: E402
from app.db.session import Base, build_engine, get_db  # noqa: E402
from app.main import app  # noqa: E402


@pytest.fixture()
def voice_sync_client(tmp_path: Path) -> Generator[TestClient, None, None]:
    rate_limiter.reset()
    db_path = tmp_path / "voice_sync.db"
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
            yield client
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


def test_voice_sync_ordered_execution_idempotency_and_partial_failures(
    voice_sync_client: TestClient,
) -> None:
    col = _register(voice_sync_client, "voice.col@example.com", "kabadiwala", "Ganesh Collector")
    hh = _register(voice_sync_client, "voice.hh@example.com", "household", "Asha House")

    t0 = datetime(2026, 12, 20, 9, 0, tzinfo=timezone.utc)

    # Households cannot sync collector business operations (RBAC 403)
    forbidden = voice_sync_client.post(
        "/api/v1/collector/business/voice-sync",
        headers=_hdr(hh),
        json={
            "operations": [
                {
                    "client_operation_id": "op-hh-forbidden-1",
                    "operation_type": "expense",
                    "language": "en",
                    "client_created_at": t0.isoformat(),
                    "amount": "50.00",
                    "category": "transport",
                }
            ]
        },
    )
    assert forbidden.status_code == 403

    # Out-of-order timestamps in request body: sale at t0+10min, collection at t0, expense at t0+20min,
    # plus an invalid sale of 50 kg glass (only 0 kg glass in stock)
    batch = {
        "operations": [
            {
                "client_operation_id": "op-sale-paper-01",
                "operation_type": "sale",
                "language": "mr",
                "client_created_at": (t0 + timedelta(minutes=10)).isoformat(),
                "material_category": "plastic",
                "quantity": "4.000",
                "unit": "kg",
                "amount": "120.00",
                "payment_mode": "cash",
                "notes": "4 किलो प्लास्टिक १२० रुपये विकले",
            },
            {
                "client_operation_id": "op-collect-plastic-01",
                "operation_type": "collection",
                "language": "mr",
                "client_created_at": t0.isoformat(),
                "material_category": "plastic",
                "quantity": "10.000",
                "unit": "kg",
                "notes": "आज १० किलो प्लास्टिक जमा केले",
            },
            {
                "client_operation_id": "op-expense-transport-01",
                "operation_type": "expense",
                "language": "hi",
                "client_created_at": (t0 + timedelta(minutes=20)).isoformat(),
                "amount": "50.00",
                "category": "transport",
                "notes": "परिवहन खर्च 50 रुपये",
            },
            {
                "client_operation_id": "op-invalid-glass-sale",
                "operation_type": "sale",
                "language": "en",
                "client_created_at": (t0 + timedelta(minutes=25)).isoformat(),
                "material_category": "glass",
                "quantity": "50.000",
                "unit": "kg",
                "amount": "250.00",
            },
        ]
    }

    r1 = voice_sync_client.post(
        "/api/v1/collector/business/voice-sync",
        headers=_hdr(col),
        json=batch,
    )
    assert r1.status_code == 200, r1.text
    d1 = r1.json()
    assert d1["processed_count"] == 4
    assert d1["synced_count"] == 3
    assert d1["failed_count"] == 1
    assert d1["already_synced_count"] == 0

    by_id = {row["client_operation_id"]: row for row in d1["results"]}
    assert by_id["op-collect-plastic-01"]["status"] == "synced"
    assert by_id["op-sale-paper-01"]["status"] == "synced"
    assert by_id["op-expense-transport-01"]["status"] == "synced"
    assert by_id["op-invalid-glass-sale"]["status"] == "failed"

    # Dashboard reflects 10 collected - 4 sold = 6 kg plastic, Rs 120 revenue, Rs 50 expense
    dash = d1["dashboard"]
    assert Decimal(dash["collected_quantity_kg"]) == Decimal("10.000")
    assert Decimal(dash["sold_quantity_kg"]) == Decimal("4.000")
    assert Decimal(dash["available_inventory_kg"]) == Decimal("6.000")
    assert Decimal(dash["sales_revenue_inr"]) == Decimal("120.00")
    assert Decimal(dash["operating_expenses_inr"]) == Decimal("50.00")

    # Retry exact same batch -> zero duplicate records!
    retry = voice_sync_client.post(
        "/api/v1/collector/business/voice-sync",
        headers=_hdr(col),
        json={
            "operations": batch["operations"][:3],
        },
    )
    assert retry.status_code == 200
    d2 = retry.json()
    assert d2["synced_count"] == 0
    assert d2["already_synced_count"] == 3
    assert d2["failed_count"] == 0
    assert Decimal(d2["dashboard"]["available_inventory_kg"]) == Decimal("6.000")
    assert Decimal(d2["dashboard"]["sales_revenue_inr"]) == Decimal("120.00")
    assert Decimal(d2["dashboard"]["operating_expenses_inr"]) == Decimal("50.00")
