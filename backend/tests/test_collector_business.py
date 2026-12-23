"""Unit and integration tests for Collector Livelihood & Business Management (Phase 1)."""

from __future__ import annotations

import sys
from datetime import date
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
from app.services.collector_business_service import quantize_money, quantize_qty  # noqa: E402


@pytest.fixture()
def collector_client(tmp_path: Path) -> Generator[TestClient, None, None]:
    rate_limiter.reset()
    db_path = tmp_path / "collector_biz.db"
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
        },
    )
    assert resp.status_code == 201, resp.text
    return resp.json()


def test_decimal_quantization_helpers():
    assert quantize_money(Decimal("3.333") * Decimal("27.55")) == Decimal("91.82")
    assert quantize_qty("12.3456") == Decimal("12.346")


def test_rbac_and_ownership_isolation(collector_client: TestClient):
    hh = _register(collector_client, "hh.cb@example.com", "household", "House User")
    rec = _register(collector_client, "rec.cb@example.com", "recycler", "Rec User")
    kab1 = _register(collector_client, "kab1.cb@example.com", "kabadiwala", "Kabadi One")
    kab2 = _register(collector_client, "kab2.cb@example.com", "kabadiwala", "Kabadi Two")

    # Non-collectors forbidden
    for tok in (hh["access_token"], rec["access_token"]):
        r = collector_client.get(
            "/api/v1/collector/business/dashboard",
            headers={"Authorization": f"Bearer {tok}"},
        )
        assert r.status_code == 403

    k1_hdr = {"Authorization": f"Bearer {kab1['access_token']}"}
    k2_hdr = {"Authorization": f"Bearer {kab2['access_token']}"}

    c1 = collector_client.post(
        "/api/v1/collector/business/contacts",
        headers=k1_hdr,
        json={"name": "Ramesh Scrap Buyer", "contact_type": "buyer", "phone": "+919800001111"},
    )
    assert c1.status_code == 201
    c1_id = c1.json()["id"]

    # Kabadi Two cannot read or update Kabadi One's contact
    assert collector_client.get(f"/api/v1/collector/business/contacts/{c1_id}/transactions", headers=k2_hdr).status_code == 404
    assert collector_client.patch(
        f"/api/v1/collector/business/contacts/{c1_id}",
        headers=k2_hdr,
        json={"name": "Hijack"},
    ).status_code == 404
    assert collector_client.get("/api/v1/collector/business/contacts", headers=k2_hdr).json() == []


def test_collector_business_end_to_end_decimal_accounting_and_no_double_counting(
    collector_client: TestClient,
):
    hh = _register(collector_client, "hh.e2e@example.com", "household", "Sita Household")
    kab = _register(collector_client, "kab.e2e@example.com", "kabadiwala", "Mohan Collector")
    h_hdr = {"Authorization": f"Bearer {hh['access_token']}"}
    k_hdr = {"Authorization": f"Bearer {kab['access_token']}"}

    # 1. Honest zeroed dashboard initially
    init_dash = collector_client.get("/api/v1/collector/business/dashboard", headers=k_hdr).json()
    assert Decimal(str(init_dash["collected_quantity_kg"])) == Decimal("0.000")
    assert Decimal(str(init_dash["sales_revenue_inr"])) == Decimal("0.00")
    assert Decimal(str(init_dash["receivable_balance_inr"])) == Decimal("0.00")

    # 2. Household listing -> Pickup -> Collect -> Confirm Handover (10.0 kg @ 20.00 = 200.00 INR purchase)
    listing = collector_client.post(
        "/api/v1/listings",
        headers=h_hdr,
        json={"title": "PET Bottles", "category": "Plastic", "estimated_weight_kg": 10.0, "city": "Pune", "status": "open"},
    ).json()
    pickup = collector_client.post(
        "/api/v1/pickups",
        headers=h_hdr,
        json={"listing_id": listing["id"]},
    ).json()
    assert collector_client.post(f"/api/v1/pickups/{pickup['id']}/accept", headers=k_hdr).status_code == 200
    assert collector_client.post(
        f"/api/v1/pickups/{pickup['id']}/collect",
        headers=k_hdr,
        json={"actual_weight_kg": 10.0, "rate_per_kg": 20.0},
    ).status_code == 200

    # Before household confirmation, sync records purchase as unpaid (payable=200.00)
    mid_sync = collector_client.post("/api/v1/collector/business/sync-pickups", headers=k_hdr).json()
    assert mid_sync["inventory_lots_created"] == 1
    assert mid_sync["ledger_entries_created"] == 1
    mid_dash = collector_client.get("/api/v1/collector/business/dashboard?auto_sync=false", headers=k_hdr).json()
    assert Decimal(str(mid_dash["payable_balance_inr"])) == Decimal("200.00")
    assert Decimal(str(mid_dash["sales_revenue_inr"])) == Decimal("0.00")  # Pickup is purchase, NOT revenue!

    # Household confirms handover -> re-sync settles payable to 0.00 without duplicating stock or purchase!
    assert collector_client.post(f"/api/v1/pickups/{pickup['id']}/confirm-handover", headers=h_hdr).status_code == 200
    repeat_sync = collector_client.post("/api/v1/collector/business/sync-pickups", headers=k_hdr).json()
    assert repeat_sync["inventory_lots_created"] == 0
    assert repeat_sync["ledger_entries_created"] == 0
    assert repeat_sync["ledger_entries_updated"] == 1

    # 3. Add a buyer & a direct supplier, plus opening stock and direct purchase
    buyer = collector_client.post(
        "/api/v1/collector/business/contacts",
        headers=k_hdr,
        json={"name": "Pune Polymer Mandi", "contact_type": "buyer", "phone": "+919911223344", "city": "Pune"},
    ).json()
    shop = collector_client.post(
        "/api/v1/collector/business/contacts",
        headers=k_hdr,
        json={"name": "Ganesh Kirana", "contact_type": "supplier", "phone": "+919922334455"},
    ).json()

    # Direct purchase: 3.333 kg Paper @ 12.55 INR = 41.83 INR (11.83 paid, 30.00 payable)
    p_entry = collector_client.post(
        "/api/v1/collector/business/ledger",
        headers=k_hdr,
        json={
            "entry_type": "purchase",
            "material_category": "Paper",
            "quantity": "3.333",
            "unit": "kg",
            "rate_per_unit": "12.55",
            "amount_paid": "11.83",
            "payment_mode": "cash",
            "contact_id": shop["id"],
            "entry_date": "2026-12-20",
        },
    )
    assert p_entry.status_code == 201, p_entry.text
    assert Decimal(str(p_entry.json()["total_amount"])) == Decimal("41.83")
    assert Decimal(str(p_entry.json()["balance_due"])) == Decimal("30.00")

    # 4. Overselling blocked (trying to sell 12 kg Plastic when only 10 kg in stock)
    oversell = collector_client.post(
        "/api/v1/collector/business/ledger",
        headers=k_hdr,
        json={
            "entry_type": "sale",
            "material_category": "Plastic",
            "quantity": "12.000",
            "rate_per_unit": "32.00",
            "contact_id": buyer["id"],
        },
    )
    assert oversell.status_code == 409

    # Valid partial-credit sale: 6.500 kg Plastic @ 32.00 = 208.00 INR (108.00 paid, 100.00 receivable)
    sale = collector_client.post(
        "/api/v1/collector/business/ledger",
        headers=k_hdr,
        json={
            "entry_type": "sale",
            "material_category": "Plastic",
            "quantity": "6.500",
            "rate_per_unit": "32.00",
            "amount_paid": "108.00",
            "payment_mode": "upi",
            "contact_id": buyer["id"],
            "entry_date": "2026-12-20",
        },
    )
    assert sale.status_code == 201, sale.text
    sale_id = sale.json()["id"]
    assert Decimal(str(sale.json()["total_amount"])) == Decimal("208.00")
    assert Decimal(str(sale.json()["balance_due"])) == Decimal("100.00")

    # 5. Cashbook expense (50.00 transport) + reject 'scrap_sale' income double-counting
    assert collector_client.post(
        "/api/v1/collector/business/cashbook",
        headers=k_hdr,
        json={"kind": "income", "category": "scrap_sale", "amount": "208.00"},
    ).status_code == 400
    assert collector_client.post(
        "/api/v1/collector/business/cashbook",
        headers=k_hdr,
        json={"kind": "expense", "category": "transport", "amount": "50.00", "entry_date": "2026-12-20", "description": "Tempo fuel"},
    ).status_code == 201
    assert collector_client.post(
        "/api/v1/collector/business/cashbook",
        headers=k_hdr,
        json={"kind": "income", "category": "sorting_fee", "amount": "25.00", "entry_date": "2026-12-20", "description": "Clean bundle bonus"},
    ).status_code == 201

    # 6. Verify dashboard totals
    dash = collector_client.get("/api/v1/collector/business/dashboard", headers=k_hdr).json()
    assert Decimal(str(dash["collected_quantity_kg"])) == Decimal("13.333")
    assert Decimal(str(dash["sold_quantity_kg"])) == Decimal("6.500")
    assert Decimal(str(dash["available_inventory_kg"])) == Decimal("6.833")
    assert Decimal(str(dash["sales_revenue_inr"])) == Decimal("208.00")
    assert Decimal(str(dash["other_income_inr"])) == Decimal("25.00")
    assert Decimal(str(dash["total_revenue_inr"])) == Decimal("233.00")
    assert Decimal(str(dash["purchase_cost_inr"])) == Decimal("241.83")
    assert Decimal(str(dash["operating_expenses_inr"])) == Decimal("50.00")
    assert Decimal(str(dash["net_profit_inr"])) == Decimal("-58.83")
    assert Decimal(str(dash["receivable_balance_inr"])) == Decimal("100.00")
    assert Decimal(str(dash["payable_balance_inr"])) == Decimal("30.00")

    # 7. Settle partial payment (60.00 of 100.00 due) -> receivable drops to 40.00
    assert collector_client.post(
        f"/api/v1/collector/business/ledger/{sale_id}/payments",
        headers=k_hdr,
        json={"amount": "120.00"},
    ).status_code == 400
    settled = collector_client.post(
        f"/api/v1/collector/business/ledger/{sale_id}/payments",
        headers=k_hdr,
        json={"amount": "60.00", "payment_mode": "cash"},
    )
    assert settled.status_code == 200
    assert Decimal(str(settled.json()["balance_due"])) == Decimal("40.00")

    buyer_detail = collector_client.get(
        f"/api/v1/collector/business/contacts/{buyer['id']}/transactions",
        headers=k_hdr,
    ).json()
    assert Decimal(str(buyer_detail["contact"]["receivable_balance"])) == Decimal("40.00")
    assert len(buyer_detail["transactions"]) == 1

    # 8. Filterable transaction history (date, material, customer)
    today_str = date.today().isoformat()
    filtered_mat = collector_client.get(
        "/api/v1/collector/business/transactions?material=Plastic",
        headers=k_hdr,
    ).json()
    assert all(item["material_category"] == "Plastic" for item in filtered_mat)
    filtered_buyer = collector_client.get(
        f"/api/v1/collector/business/transactions?contact_id={buyer['id']}&start_date=2026-12-20&end_date=2026-12-20",
        headers=k_hdr,
    ).json()
    assert len(filtered_buyer) == 1
    assert filtered_buyer[0]["id"] == sale_id
    assert today_str  # keep lint clean
