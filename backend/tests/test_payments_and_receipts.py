"""Comprehensive backend tests for Phase C: Direct Payments, Settlement, Webhooks & Digital Receipts."""

from __future__ import annotations

import json
import uuid
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from pathlib import Path
from typing import Generator

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.orm import Session, sessionmaker

from app.core.rate_limit import rate_limiter
from app.core.security import hash_password
from app.db.session import Base, configure_engine, get_db
from app.main import app
from app.models.auction import (
    AuctionAward,
    AuctionBid,
    AuctionContributorPayout,
    ScrapAuction,
)
from app.models.collector_business import CollectorLedgerEntry
from app.models.collector_pooling import CollectorGroup, ScrapPool
from app.models.listing import WasteListing
from app.models.notification import UserNotification
from app.models.payment import DigitalReceipt
from app.models.pricing import MarketPrice
from app.models.pickup import PickupRequest, TransactionRecord
from app.models.recycler import RecyclerProfile
from app.models.user import AuditLog, User, UserRole
from app.services.payment_gateway_provider import (
    compute_sandbox_checkout_signature,
    compute_sandbox_webhook_signature,
)


@pytest.fixture()
def phase_c_env(tmp_path: Path) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    rate_limiter.reset()
    db_path = tmp_path / "phase_c_payments_receipts.db"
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
        test_engine.dispose()
        rate_limiter.reset()


def _auth_header(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def _register_and_login(
    client: TestClient,
    *,
    email: str,
    role: str,
    full_name: str,
    worker_type: str | None = None,
) -> tuple[str, str]:
    payload = {
        "full_name": full_name,
        "email": email,
        "password": "StrongPassword!123",
        "role": role,
        "city": "Pune",
        "area": "Kothrud",
    }
    if worker_type:
        payload["worker_type"] = worker_type
    reg = client.post("/api/v1/auth/register", json=payload)
    assert reg.status_code in (200, 201), reg.text
    login = client.post(
        "/api/v1/auth/login",
        json={"identifier": email, "password": "StrongPassword!123"},
    )
    assert login.status_code == 200, login.text
    data = login.json()
    return data["user"]["id"], data["access_token"]


def _create_admin_and_login(
    client: TestClient, session_factory: sessionmaker, email: str
) -> tuple[str, str]:
    db = session_factory()
    try:
        uid = str(uuid.uuid4())
        db.add(
            User(
                id=uid,
                full_name="Phase C Admin",
                email=email,
                password_hash=hash_password("AdminStrong!123"),
                role=UserRole.admin.value,
                city="Pune",
                area="HQ",
                is_active=True,
                is_verified=True,
            )
        )
        db.commit()
    finally:
        db.close()

    login = client.post(
        "/api/v1/auth/login",
        json={"identifier": email, "password": "AdminStrong!123"},
    )
    assert login.status_code == 200, login.text
    return login.json()["user"]["id"], login.json()["access_token"]


def _seed_collected_pickup(
    session_factory: sessionmaker,
    household_id: str,
    collector_id: str,
    *,
    weight_kg: float = 12.5,
    rate_per_kg: float = 24.0,
) -> tuple[str, str]:
    db = session_factory()
    try:
        lid = str(uuid.uuid4())
        pid = str(uuid.uuid4())
        tid = str(uuid.uuid4())
        total = round(weight_kg * rate_per_kg, 2)
        db.add(
            WasteListing(
                id=lid,
                household_id=household_id,
                title="HDPE Plastic Drums",
                category="plastic",
                estimated_weight_kg=weight_kg,
                city="Pune",
                area="Kothrud",
                status="picked_up",
            )
        )
        db.add(
            PickupRequest(
                id=pid,
                listing_id=lid,
                household_id=household_id,
                kabadiwala_id=collector_id,
                status="collected",
                actual_weight_kg=weight_kg,
                agreed_rate_per_kg=rate_per_kg,
                total_payout_inr=total,
                collector_handover_confirmed=True,
                household_handover_confirmed=False,
                collected_at=datetime.now(timezone.utc),
            )
        )
        db.add(
            TransactionRecord(
                id=tid,
                pickup_id=pid,
                listing_id=lid,
                payer_user_id=collector_id,
                payee_user_id=household_id,
                material_category="plastic",
                verified_weight_kg=weight_kg,
                rate_per_kg=rate_per_kg,
                total_amount_inr=total,
                payment_status="recorded",
                reference_code=f"KS-TX-{uuid.uuid4().hex[:8].upper()}",
            )
        )
        db.commit()
        return pid, tid
    finally:
        db.close()


def _seed_awarded_auction(
    session_factory: sessionmaker,
    collector_id: str,
    recycler_id: str,
    *,
    total_inr: Decimal = Decimal("1000.00"),
    collective: bool = False,
) -> tuple[str, str]:
    db = session_factory()
    try:
        auc_id = str(uuid.uuid4())
        bid_id = str(uuid.uuid4())
        award_id = str(uuid.uuid4())
        now = datetime.now(timezone.utc)
        pool_id = None
        if collective:
            gid = str(uuid.uuid4())
            pool_id = str(uuid.uuid4())
            db.add(
                CollectorGroup(
                    id=gid,
                    name="Pune Green Collective",
                    leader_user_id=collector_id,
                    city="Pune",
                )
            )
            db.flush()
            db.add(
                ScrapPool(
                    id=pool_id,
                    group_id=gid,
                    title="Pooled PET Bales",
                    material_category="plastic",
                    unit="kg",
                    target_quantity=Decimal("100.000"),
                    min_threshold_quantity=Decimal("50.000"),
                    status="completed",
                    created_by_user_id=collector_id,
                )
            )
            db.flush()

        db.add(
            ScrapAuction(
                id=auc_id,
                auction_code=f"AUC-{uuid.uuid4().hex[:6].upper()}",
                auction_kind="collective" if collective else "individual",
                seller_user_id=collector_id,
                scrap_pool_id=pool_id,
                title="Sorted PET Lot",
                material_category="plastic",
                quantity=Decimal("50.000"),
                unit="kg",
                reserve_price_total=Decimal("800.00"),
                reserve_price_per_unit=Decimal("16.00"),
                starts_at=now - timedelta(hours=2),
                closes_at=now - timedelta(minutes=5),
                status="awarded",
            )
        )
        db.add(
            RecyclerProfile(
                id=f"rp-{recycler_id[:16]}",
                user_id=recycler_id,
                facility_name="Bharat Recyclers Plant",
                city="Pune",
                is_verified=True,
                verification_status="verified",
            )
        )
        db.flush()
        db.add(
            AuctionBid(
                id=bid_id,
                auction_id=auc_id,
                recycler_user_id=recycler_id,
                recycler_profile_id=f"rp-{recycler_id[:16]}",
                bid_amount_total=total_inr,
                bid_rate_per_unit=(total_inr / Decimal("50")).quantize(Decimal("0.01")),
                status="accepted",
            )
        )
        db.flush()
        db.add(
            AuctionAward(
                id=award_id,
                auction_id=auc_id,
                winning_bid_id=bid_id,
                seller_user_id=collector_id,
                recycler_user_id=recycler_id,
                awarded_by_user_id=collector_id,
                agreed_amount_total=total_inr,
                agreed_rate_per_unit=(total_inr / Decimal("50")).quantize(Decimal("0.01")),
                awarded_quantity=Decimal("50.000"),
                unit="kg",
                payment_status="unpaid",
                total_paid_amount=Decimal("0.00"),
            )
        )
        if collective and pool_id:
            db.add(
                AuctionContributorPayout(
                    id=str(uuid.uuid4()),
                    award_id=award_id,
                    auction_id=auc_id,
                    scrap_pool_id=pool_id,
                    collector_user_id=collector_id,
                    contributed_quantity=Decimal("50.000"),
                    share_percentage=Decimal("100.00"),
                    gross_allocated_amount=total_inr,
                    payout_status="pending_settlement",
                )
            )
        db.commit()
        return auc_id, award_id
    finally:
        db.close()


def test_pickup_payment_direction_security_signature_and_retry(phase_c_env):
    client, session_factory = phase_c_env
    if True:
        hh_id, hh_tok = _register_and_login(
            client,
            email=f"hh-{uuid.uuid4().hex[:6]}@example.com",
            role="household",
            full_name="Asha Household",
        )
        col_id, col_tok = _register_and_login(
            client,
            email=f"col-{uuid.uuid4().hex[:6]}@example.com",
            role="kabadiwala",
            full_name="Ramesh Collector",
            worker_type="kabadiwala",
        )
        rec_id, rec_tok = _register_and_login(
            client,
            email=f"rec-{uuid.uuid4().hex[:6]}@example.com",
            role="recycler",
            full_name="EcoRecycler Ltd",
        )
        _, tx_id = _seed_collected_pickup(session_factory, hh_id, col_id, weight_kg=10.0, rate_per_kg=30.0)

        # Capabilities must never leak secrets
        caps = client.get("/api/v1/payments/capabilities", headers=_auth_header(col_tok))
        assert caps.status_code == 200
        assert caps.json()["wallet_or_escrow_used"] is False
        assert "key_secret" not in caps.json()
        assert "secret" not in str(caps.json().get("provider_mode", "")).lower()

        # Direction enforcement: Household & Recycler cannot initiate Collector->Household pickup payment
        r_hh = client.post(
            "/api/v1/payments/orders",
            headers=_auth_header(hh_tok),
            json={
                "settlement_type": "pickup_transaction",
                "transaction_id": tx_id,
                "payment_method": "digital_gateway",
            },
        )
        assert r_hh.status_code == 403
        r_rec = client.post(
            "/api/v1/payments/orders",
            headers=_auth_header(rec_tok),
            json={
                "settlement_type": "pickup_transaction",
                "transaction_id": tx_id,
                "payment_method": "digital_gateway",
            },
        )
        assert r_rec.status_code == 403

        # Wrong amount rejected
        r_wrong_amt = client.post(
            "/api/v1/payments/orders",
            headers=_auth_header(col_tok),
            json={
                "settlement_type": "pickup_transaction",
                "transaction_id": tx_id,
                "payment_method": "digital_gateway",
                "amount_inr": 100.00,
            },
        )
        assert r_wrong_amt.status_code == 400

        # Collector creates valid digital gateway order
        create_resp = client.post(
            "/api/v1/payments/orders",
            headers=_auth_header(col_tok),
            json={
                "settlement_type": "pickup_transaction",
                "transaction_id": tx_id,
                "payment_method": "digital_gateway",
            },
        )
        assert create_resp.status_code == 201, create_resp.text
        order1 = create_resp.json()
        assert order1["payer_user_id"] == col_id
        assert order1["payee_user_id"] == hh_id
        assert order1["payer_role"] == "kabadiwala"
        assert order1["payee_role"] == "household"
        assert order1["amount_inr"] == 300.0

        # Duplicate active checkout prevented
        dup_order = client.post(
            "/api/v1/payments/orders",
            headers=_auth_header(col_tok),
            json={
                "settlement_type": "pickup_transaction",
                "transaction_id": tx_id,
                "payment_method": "digital_gateway",
            },
        )
        assert dup_order.status_code == 409

        # Invalid signature MUST fail with 400 and mark order failed
        bad_verify = client.post(
            f"/api/v1/payments/orders/{order1['id']}/verify",
            headers=_auth_header(col_tok),
            json={
                "provider_order_id": order1["provider_order_id"],
                "provider_payment_id": "pay_forged_12345",
                "provider_signature": "forged_bad_signature_value",
                "paid_amount_inr": 300.0,
                "currency": "INR",
            },
        )
        assert bad_verify.status_code == 400

        # Retry with a fresh order and real HMAC signature verification
        create_retry = client.post(
            "/api/v1/payments/orders",
            headers=_auth_header(col_tok),
            json={
                "settlement_type": "pickup_transaction",
                "transaction_id": tx_id,
                "payment_method": "digital_gateway",
            },
        )
        assert create_retry.status_code == 201
        order2 = create_retry.json()
        sig = compute_sandbox_checkout_signature(
            order2["provider_order_id"], "pay_sbx_valid_001"
        )
        good_verify = client.post(
            f"/api/v1/payments/orders/{order2['id']}/verify",
            headers=_auth_header(col_tok),
            json={
                "provider_order_id": order2["provider_order_id"],
                "provider_payment_id": "pay_sbx_valid_001",
                "provider_signature": sig,
                "paid_amount_inr": 300.0,
                "currency": "INR",
            },
        )
        assert good_verify.status_code == 200, good_verify.text
        verified_data = good_verify.json()
        assert verified_data["payment_status"] == "verified"
        assert verified_data["signature_verification_status"] == "verified"

        # Double verify / double settlement prevented
        re_verify = client.post(
            f"/api/v1/payments/orders/{order2['id']}/verify",
            headers=_auth_header(col_tok),
            json={
                "provider_order_id": order2["provider_order_id"],
                "provider_payment_id": "pay_sbx_valid_001",
                "provider_signature": sig,
            },
        )
        assert re_verify.status_code == 409

        # TransactionRecord updated & payment receipt issued
        db = session_factory()
        try:
            tx = db.get(TransactionRecord, tx_id)
            assert tx is not None
            assert tx.payment_status == "confirmed"
            assert tx.payment_mode == "digital_gateway"
            assert tx.gateway_order_reference == order2["order_reference"]
            notifs = (
                db.query(UserNotification)
                .filter(UserNotification.user_id == hh_id)
                .all()
            )
            assert any(n.event_type == "payment.verified" for n in notifs)
        finally:
            db.close()


def test_webhook_idempotency_partial_auction_settlement_and_ledger(phase_c_env):
    client, session_factory = phase_c_env
    if True:
        col_id, col_tok = _register_and_login(
            client,
            email=f"col-auc-{uuid.uuid4().hex[:6]}@example.com",
            role="kabadiwala",
            full_name="Suresh Seller",
            worker_type="kabadiwala",
        )
        rec_id, rec_tok = _register_and_login(
            client,
            email=f"rec-auc-{uuid.uuid4().hex[:6]}@example.com",
            role="recycler",
            full_name="Bharat Recyclers",
        )
        other_rec_id, other_rec_tok = _register_and_login(
            client,
            email=f"rec-other-{uuid.uuid4().hex[:6]}@example.com",
            role="recycler",
            full_name="Unrelated Recycler",
        )
        auc_id, award_id = _seed_awarded_auction(
            session_factory, col_id, rec_id, total_inr=Decimal("1000.00"), collective=True
        )

        # Seller/Collector cannot initiate Recycler->Collector order (direction lock)
        r_rev = client.post(
            "/api/v1/payments/orders",
            headers=_auth_header(col_tok),
            json={
                "settlement_type": "auction_award",
                "auction_award_id": award_id,
                "payment_method": "digital_gateway",
            },
        )
        assert r_rev.status_code == 403

        # Unrelated recycler cannot pay another recycler's award
        r_unrel = client.post(
            "/api/v1/payments/orders",
            headers=_auth_header(other_rec_tok),
            json={
                "settlement_type": "auction_award",
                "auction_award_id": award_id,
                "payment_method": "digital_gateway",
            },
        )
        assert r_unrel.status_code == 403

        # Installment 1 (INR 400.00 partial)
        o1_resp = client.post(
            "/api/v1/payments/orders",
            headers=_auth_header(rec_tok),
            json={
                "settlement_type": "auction_award",
                "auction_award_id": award_id,
                "payment_method": "digital_gateway",
                "amount_inr": 400.00,
            },
        )
        assert o1_resp.status_code == 201, o1_resp.text
        o1 = o1_resp.json()
        assert o1["is_partial"] is True
        assert o1["payer_user_id"] == rec_id
        assert o1["payee_user_id"] == col_id

        # Tampered webhook signature rejected
        bad_wh_body = json.dumps(
            {
                "event_id": f"evt_bad_{uuid.uuid4().hex[:6]}",
                "event": "payment.captured",
                "provider_order_id": o1["provider_order_id"],
                "provider_payment_id": "pay_wh_1",
                "amount_inr": 400.0,
                "currency": "INR",
            }
        ).encode("utf-8")
        wh_bad = client.post(
            "/api/v1/payments/webhooks/sandbox_gateway",
            content=bad_wh_body,
            headers={
                "Content-Type": "application/json",
                "X-Kabadi-Signature": "wrong-sig",
            },
        )
        assert wh_bad.status_code == 400

        # Valid webhook settles Installment 1
        evt_id = f"evt_ok_{uuid.uuid4().hex[:8]}"
        ok_wh_body = json.dumps(
            {
                "event_id": evt_id,
                "event": "payment.captured",
                "provider_order_id": o1["provider_order_id"],
                "provider_payment_id": "pay_wh_part1",
                "amount_inr": 400.0,
                "currency": "INR",
            }
        ).encode("utf-8")
        wh_sig = compute_sandbox_webhook_signature(ok_wh_body)
        wh1 = client.post(
            "/api/v1/payments/webhooks/sandbox_gateway",
            content=ok_wh_body,
            headers={
                "Content-Type": "application/json",
                "X-Kabadi-Signature": wh_sig,
            },
        )
        assert wh1.status_code == 200, wh1.text
        assert wh1.json()["status"] == "processed"
        assert wh1.json()["payment_status"] == "verified"

        # Duplicate webhook event id is idempotently ignored without double settlement
        wh1_dup = client.post(
            "/api/v1/payments/webhooks/sandbox_gateway",
            content=ok_wh_body,
            headers={
                "Content-Type": "application/json",
                "X-Kabadi-Signature": wh_sig,
            },
        )
        assert wh1_dup.status_code == 200
        assert wh1_dup.json()["status"] == "duplicate_ignored"

        # Verify partial state on AuctionAward and collective payout readiness
        db = session_factory()
        try:
            award = db.get(AuctionAward, award_id)
            assert award is not None
            assert award.payment_status == "partial"
            assert award.total_paid_amount == Decimal("400.00")
            payout = (
                db.query(AuctionContributorPayout)
                .filter(AuctionContributorPayout.award_id == award_id)
                .first()
            )
            assert payout is not None
            assert payout.payout_status == "ready_for_distribution"
        finally:
            db.close()

        # Overpayment (> remaining 600) rejected
        overpay = client.post(
            "/api/v1/payments/orders",
            headers=_auth_header(rec_tok),
            json={
                "settlement_type": "auction_award",
                "auction_award_id": award_id,
                "payment_method": "digital_gateway",
                "amount_inr": 700.00,
            },
        )
        assert overpay.status_code == 400

        # Remaining INR 600 settled via Direct UPI + seller manual confirmation
        o2_resp = client.post(
            "/api/v1/payments/orders",
            headers=_auth_header(rec_tok),
            json={
                "settlement_type": "auction_award",
                "auction_award_id": award_id,
                "payment_method": "direct_upi",
                "amount_inr": 600.00,
                "external_reference": "UTR409812345678",
            },
        )
        assert o2_resp.status_code == 201, o2_resp.text
        o2 = o2_resp.json()
        assert o2["payment_status"] == "manually_reported"
        assert o2["signature_verification_status"] == "not_applicable"

        # Payer (Recycler) CANNOT confirm their own manual UPI report
        self_conf = client.post(
            f"/api/v1/payments/orders/{o2['id']}/confirm-manual",
            headers=_auth_header(rec_tok),
            json={},
        )
        assert self_conf.status_code == 403

        # Payee (Collector/Seller) confirms receipt -> Award becomes fully 'paid'
        seller_conf = client.post(
            f"/api/v1/payments/orders/{o2['id']}/confirm-manual",
            headers=_auth_header(col_tok),
            json={"notes": "Received remaining INR 600 via UPI."},
        )
        assert seller_conf.status_code == 200, seller_conf.text
        assert seller_conf.json()["payment_status"] == "counterparty_confirmed"

        db = session_factory()
        try:
            award = db.get(AuctionAward, award_id)
            assert award is not None
            assert award.payment_status == "paid"
            assert award.total_paid_amount == Decimal("1000.00")
        finally:
            db.close()


def test_receipts_types_immutability_tamper_detection_and_admin_views(phase_c_env):
    client, session_factory = phase_c_env
    if True:
        hh_id, hh_tok = _register_and_login(
            client,
            email=f"hh-rcp-{uuid.uuid4().hex[:6]}@example.com",
            role="household",
            full_name="Original Household Name",
        )
        col_id, col_tok = _register_and_login(
            client,
            email=f"col-rcp-{uuid.uuid4().hex[:6]}@example.com",
            role="kabadiwala",
            full_name="Collector Partner",
            worker_type="kabadiwala",
        )
        _, str_tok = _register_and_login(
            client,
            email=f"str-rcp-{uuid.uuid4().hex[:6]}@example.com",
            role="household",
            full_name="Unrelated User",
        )
        _, admin_tok = _create_admin_and_login(
            client, session_factory, email=f"adm-rcp-{uuid.uuid4().hex[:6]}@example.com"
        )
        pickup_id, tx_id = _seed_collected_pickup(session_factory, hh_id, col_id, weight_kg=15.0, rate_per_kg=20.0)

        # 1. Pickup & Weighment receipts
        pkp_rcp = client.post(
            f"/api/v1/receipts/pickup/{pickup_id}",
            headers=_auth_header(hh_tok),
        )
        assert pkp_rcp.status_code == 201
        wgh_rcp = client.post(
            f"/api/v1/receipts/weighment/{pickup_id}",
            headers=_auth_header(col_tok),
        )
        assert wgh_rcp.status_code == 201
        wgh_code = wgh_rcp.json()["receipt_code"]
        assert wgh_rcp.json()["weight_kg"] == 15.0
        assert wgh_rcp.json()["amount_inr"] == 300.0
        assert wgh_rcp.json()["integrity_valid"] is True

        # 2. Valuation estimate receipt (explicit ESTIMATE ONLY)
        est_rcp = client.post(
            "/api/v1/receipts/valuation-estimate",
            headers=_auth_header(hh_tok),
            json={
                "material_name": "Clean PET Bottles",
                "weight_kg": 10.0,
                "indicative_rate_inr": 25.0,
                "estimated_amount_inr": 250.0,
                "city": "Pune",
            },
        )
        assert est_rcp.status_code == 201
        est_data = est_rcp.json()
        assert est_data["estimate_only"] is True
        assert "ESTIMATE ONLY" in (est_data["disclaimer"] or "")

        html_resp = client.get(
            f"/api/v1/receipts/{est_data['receipt_code']}/html",
            headers=_auth_header(hh_tok),
        )
        assert html_resp.status_code == 200
        assert "ESTIMATE ONLY" in html_resp.text

        # 3. Cash payment + confirmation + payment receipt + Admin refund audit
        cash_order = client.post(
            "/api/v1/payments/orders",
            headers=_auth_header(col_tok),
            json={
                "settlement_type": "pickup_transaction",
                "transaction_id": tx_id,
                "payment_method": "cash",
            },
        )
        assert cash_order.status_code == 201
        order_id = cash_order.json()["id"]
        assert cash_order.json()["payment_status"] == "manually_reported"

        conf = client.post(
            f"/api/v1/payments/orders/{order_id}/confirm-manual",
            headers=_auth_header(hh_tok),
            json={"notes": "Cash verified."},
        )
        assert conf.status_code == 200

        # Unauthorized stranger cannot view household receipt
        unauth = client.get(
            f"/api/v1/receipts/{wgh_code}",
            headers=_auth_header(str_tok),
        )
        assert unauth.status_code == 403

        # Immutability check: changing user full_name does not rewrite snapshot
        db = session_factory()
        try:
            hh_user = db.get(User, hh_id)
            assert hh_user is not None
            hh_user.full_name = "Changed Profile Name"
            db.commit()
        finally:
            db.close()

        after_rename = client.get(
            f"/api/v1/receipts/{wgh_code}",
            headers=_auth_header(hh_tok),
        )
        assert after_rename.status_code == 200
        assert after_rename.json()["counterparty_name"] == "Original Household Name"
        assert after_rename.json()["integrity_valid"] is True

        # Tamper detection: direct DB mutation invalidates HMAC check
        db = session_factory()
        try:
            rec_row = (
                db.query(DigitalReceipt)
                .filter(DigitalReceipt.receipt_code == wgh_code)
                .first()
            )
            assert rec_row is not None
            rec_row.amount_inr = Decimal("9999.00")
            db.commit()
        finally:
            db.close()

        tampered = client.get(
            f"/api/v1/receipts/{wgh_code}",
            headers=_auth_header(hh_tok),
        )
        assert tampered.status_code == 200
        assert tampered.json()["integrity_valid"] is False

        # Admin operational search & audited refund
        adm_overview = client.get(
            "/api/v1/payments/admin/overview",
            headers=_auth_header(admin_tok),
        )
        assert adm_overview.status_code == 200
        assert adm_overview.json()["total_orders"] >= 1

        refund = client.post(
            f"/api/v1/payments/orders/{order_id}/refund",
            headers=_auth_header(admin_tok),
            json={"reason": "Test dispute refund"},
        )
        assert refund.status_code == 200
        assert refund.json()["payment_status"] == "refunded"
