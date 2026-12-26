"""Backend tests for Phase D: Complaint & Dispute Centre + Persistent Role-Specific Onboarding."""

from __future__ import annotations

import io
import uuid
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from pathlib import Path
from typing import Generator

import pytest
from fastapi.testclient import TestClient
from PIL import Image
from sqlalchemy.orm import Session, sessionmaker

from app.core.rate_limit import rate_limiter
from app.core.security import hash_password
from app.db.session import Base, configure_engine, get_db
from app.main import app
from app.models.auction import AuctionAward, AuctionBid, ScrapAuction
from app.models.listing import WasteListing
from app.models.notification import UserNotification
from app.models.payment import PaymentGatewayOrder
from app.models.pickup import PickupRequest, TransactionRecord
from app.models.recycler import RecyclerBatch, RecyclerProfile
from app.models.user import AuditLog, User, UserRole


@pytest.fixture()
def phase_d_env(
    tmp_path: Path, monkeypatch
) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    rate_limiter.reset()
    db_path = tmp_path / "phase_d_disputes_onboarding.db"
    test_engine = configure_engine(f"sqlite:///{db_path.as_posix()}")
    TestingSessionLocal = sessionmaker(
        autocommit=False, autoflush=False, bind=test_engine
    )
    Base.metadata.create_all(bind=test_engine)

    # Isolate evidence directory inside tmp_path during test run
    from app.services import dispute_service

    ev_dir = tmp_path / "dispute_evidence"
    monkeypatch.setattr(dispute_service, "DISPUTE_EVIDENCE_DIR", ev_dir)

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
        payload["collector_subtype"] = worker_type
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
                full_name="Dispute Admin",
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


def _valid_png_bytes() -> bytes:
    buf = io.BytesIO()
    img = Image.new("RGB", (32, 32), color=(27, 94, 32))
    img.save(buf, format="PNG")
    return buf.getvalue()


def test_disputes_workflows_evidence_privacy_payment_safety_and_admin_audit(
    phase_d_env,
):
    client, session_factory = phase_d_env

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
        worker_type="kabadiwala" if False else "independent_collector",
    )
    rec_id, rec_tok = _register_and_login(
        client,
        email=f"rec-{uuid.uuid4().hex[:6]}@example.com",
        role="recycler",
        full_name="GreenCycle Plant",
    )
    str_id, str_tok = _register_and_login(
        client,
        email=f"str-{uuid.uuid4().hex[:6]}@example.com",
        role="household",
        full_name="Unrelated Bystander",
    )
    adm_id, adm_tok = _create_admin_and_login(
        client, session_factory, f"adm-{uuid.uuid4().hex[:6]}@example.com"
    )

    # Seed Pickup, Transaction, Payment Order, Auction Award & Recycler Batch
    db = session_factory()
    try:
        lid = str(uuid.uuid4())
        pid = str(uuid.uuid4())
        tx_id = str(uuid.uuid4())
        ord_id = str(uuid.uuid4())
        prof_id = str(uuid.uuid4())
        batch_id = str(uuid.uuid4())
        auc_id = str(uuid.uuid4())
        bid_id = str(uuid.uuid4())
        award_id = str(uuid.uuid4())
        now = datetime.now(timezone.utc)

        db.add(
            WasteListing(
                id=lid,
                household_id=hh_id,
                title="Sorted PET Bottles",
                category="plastic",
                estimated_weight_kg=14.0,
                city="Pune",
                area="Kothrud",
                status="picked_up",
                assigned_kabadiwala_id=col_id,
            )
        )
        db.flush()
        db.add(
            PickupRequest(
                id=pid,
                listing_id=lid,
                household_id=hh_id,
                kabadiwala_id=col_id,
                status="collected",
                actual_weight_kg=14.0,
                agreed_rate_per_kg=25.0,
                total_payout_inr=350.0,
                collector_handover_confirmed=True,
            )
        )
        db.flush()
        db.add(
            TransactionRecord(
                id=tx_id,
                pickup_id=pid,
                listing_id=lid,
                payer_user_id=col_id,
                payee_user_id=hh_id,
                material_category="plastic",
                verified_weight_kg=14.0,
                rate_per_kg=25.0,
                total_amount_inr=350.0,
                payment_status="manually_reported",
                payment_mode="direct_upi",
                reference_code="KS-TX-D1",
            )
        )
        db.flush()
        db.add(
            PaymentGatewayOrder(
                id=ord_id,
                order_reference="KS-PAY-DSP01",
                settlement_type="pickup_transaction",
                transaction_id=tx_id,
                payer_user_id=col_id,
                payee_user_id=hh_id,
                payer_role="kabadiwala",
                payee_role="household",
                payment_method="direct_upi",
                provider="direct_manual",
                provider_mode="manual",
                amount_inr=Decimal("350.00"),
                paid_amount_inr=Decimal("0.00"),
                currency="INR",
                payment_status="manually_reported",
                signature_verification_status="not_applicable",
                payer_claimed_reference="UTR8899001122",
            )
        )
        db.add(
            RecyclerProfile(
                id=prof_id,
                user_id=rec_id,
                facility_name="GreenCycle Plant",
                city="Pune",
                is_verified=True,
                verification_status="verified",
            )
        )
        db.flush()
        db.add(
            RecyclerBatch(
                id=batch_id,
                recycler_user_id=rec_id,
                pickup_id=pid,
                transaction_id=tx_id,
                material_category="plastic",
                intake_weight_kg=14.0,
                processing_stage="received",
            )
        )
        db.add(
            ScrapAuction(
                id=auc_id,
                auction_code="AUC-DSP-1",
                auction_kind="individual",
                seller_user_id=col_id,
                title="PET Auction Lot",
                material_category="plastic",
                quantity=Decimal("20.000"),
                unit="kg",
                reserve_price_total=Decimal("400.00"),
                reserve_price_per_unit=Decimal("20.00"),
                starts_at=now - timedelta(hours=2),
                closes_at=now - timedelta(minutes=10),
                status="awarded",
            )
        )
        db.flush()
        db.add(
            AuctionBid(
                id=bid_id,
                auction_id=auc_id,
                recycler_user_id=rec_id,
                recycler_profile_id=prof_id,
                bid_amount_total=Decimal("500.00"),
                bid_rate_per_unit=Decimal("25.00"),
                status="accepted",
            )
        )
        db.flush()
        db.add(
            AuctionAward(
                id=award_id,
                auction_id=auc_id,
                winning_bid_id=bid_id,
                seller_user_id=col_id,
                recycler_user_id=rec_id,
                awarded_by_user_id=col_id,
                agreed_amount_total=Decimal("500.00"),
                agreed_rate_per_unit=Decimal("25.00"),
                awarded_quantity=Decimal("20.000"),
                unit="kg",
                payment_status="unpaid",
                total_paid_amount=Decimal("0.00"),
            )
        )
        db.commit()
    finally:
        db.close()

    # 1. Stranger cannot open dispute on someone else's transaction (403)
    unrel_open = client.post(
        "/api/v1/disputes",
        headers=_auth_header(str_tok),
        json={
            "subject_type": "transaction",
            "subject_id": tx_id,
            "dispute_category": "payment_not_received",
            "title": "Fake dispute attempt",
            "description": "Should fail due to participant derivation.",
        },
    )
    assert unrel_open.status_code == 403

    # 2. Recycler cannot open dispute on private Household pickup or listing (403)
    rec_pickup = client.post(
        "/api/v1/disputes",
        headers=_auth_header(rec_tok),
        json={
            "subject_type": "pickup",
            "subject_id": pid,
            "dispute_category": "pickup_misconduct",
            "title": "Unauthorized access attempt",
            "description": "Recyclers are not participants in private household pickups.",
        },
    )
    assert rec_pickup.status_code == 403

    # 3. Household opens valid payment dispute on Collector->Household transaction
    hh_open = client.post(
        "/api/v1/disputes",
        headers=_auth_header(hh_tok),
        json={
            "subject_type": "transaction",
            "subject_id": tx_id,
            "dispute_category": "payment_not_received",
            "title": "UPI claim not credited",
            "description": "Collector reported UPI UTR8899001122 but funds have not arrived.",
            "priority": "high",
        },
    )
    assert hh_open.status_code == 201, hh_open.text
    d1 = hh_open.json()
    assert d1["case_reference"].startswith("KS-DSP-")
    assert d1["opened_by_user_id"] == hh_id
    assert d1["against_user_id"] == col_id
    assert d1["payment_context"]["payment_status"] == "manually_reported"
    assert d1["payment_context"]["order_amount_inr"] == 350.0
    d1_id = d1["id"]

    # Payment safety: transaction status & order amount untouched by dispute creation
    db = session_factory()
    try:
        tx_check = db.get(TransactionRecord, tx_id)
        ord_check = db.get(PaymentGatewayOrder, ord_id)
        assert tx_check is not None and tx_check.payment_status == "manually_reported"
        assert ord_check is not None and ord_check.payment_status == "manually_reported"
        assert ord_check.amount_inr == Decimal("350.00")
    finally:
        db.close()

    # 4. Spoofed / malicious binary evidence rejected (400), valid PNG image accepted (201)
    bad_ev = client.post(
        f"/api/v1/disputes/{d1_id}/evidence",
        headers=_auth_header(hh_tok),
        data={"evidence_kind": "image", "caption": "spoofed"},
        files={"file": ("evil.png", b"MZ\x90\x00not_actually_a_png", "image/png")},
    )
    assert bad_ev.status_code == 400

    good_ev = client.post(
        f"/api/v1/disputes/{d1_id}/evidence",
        headers=_auth_header(hh_tok),
        data={
            "evidence_kind": "payment_proof",
            "caption": "Passbook screenshot",
            "linked_payment_order_ref": "KS-PAY-DSP01",
        },
        files={"file": ("proof.png", _valid_png_bytes(), "image/png")},
    )
    assert good_ev.status_code == 201, good_ev.text
    ev_id = good_ev.json()["id"]

    # Evidence download authorized for participant (Collector/Household/Admin), rejected for bystander
    dl_col = client.get(
        f"/api/v1/disputes/{d1_id}/evidence/{ev_id}",
        headers=_auth_header(col_tok),
    )
    assert dl_col.status_code == 200
    assert dl_col.headers["content-type"].startswith("image/png")

    dl_stranger = client.get(
        f"/api/v1/disputes/{d1_id}/evidence/{ev_id}",
        headers=_auth_header(str_tok),
    )
    assert dl_stranger.status_code == 403

    # 5. Admin assigns, adds INTERNAL note (must remain invisible to non-admins!), requests party response, then resolves
    assign_resp = client.post(
        f"/api/v1/disputes/{d1_id}/admin/assign",
        headers=_auth_header(adm_tok),
        json={"note": "Taking ownership of payment check."},
    )
    assert assign_resp.status_code == 200
    assert assign_resp.json()["status"] == "under_review"

    note_resp = client.post(
        f"/api/v1/disputes/{d1_id}/admin/notes",
        headers=_auth_header(adm_tok),
        json={"note": "INTERNAL ONLY: Verify bank UTR timestamp before closing."},
    )
    assert note_resp.status_code == 200
    assert any(
        ev["is_internal_admin_only"] for ev in note_resp.json()["events"]
    )

    # Collector views dispute: MUST NOT see any internal admin note
    col_view = client.get(
        f"/api/v1/disputes/{d1_id}", headers=_auth_header(col_tok)
    )
    assert col_view.status_code == 200
    assert all(
        not ev["is_internal_admin_only"] for ev in col_view.json()["events"]
    )
    assert "INTERNAL ONLY" not in str(col_view.json())

    # Admin marks awaiting_party (Collector) -> Collector responds -> moves back to under_review -> Admin resolves
    await_resp = client.post(
        f"/api/v1/disputes/{d1_id}/admin/action",
        headers=_auth_header(adm_tok),
        json={
            "status": "awaiting_party",
            "awaiting_party_role": "against",
            "request_evidence_note": "Collector, please confirm settlement reference.",
        },
    )
    assert await_resp.status_code == 200
    assert await_resp.json()["status"] == "awaiting_party"

    col_reply = client.post(
        f"/api/v1/disputes/{d1_id}/responses",
        headers=_auth_header(col_tok),
        json={"message": "Re-sent INR 350 directly via UPI ref UTR990011."},
    )
    assert col_reply.status_code == 200
    assert col_reply.json()["status"] == "under_review"

    resolve_resp = client.post(
        f"/api/v1/disputes/{d1_id}/admin/action",
        headers=_auth_header(adm_tok),
        json={
            "status": "resolved",
            "admin_decision_code": "SETTLEMENT_CONFIRMED_MANUALLY",
            "resolution_summary": "Both parties verified settlement adjustment cleanly.",
        },
    )
    assert resolve_resp.status_code == 200
    assert resolve_resp.json()["status"] == "resolved"
    assert resolve_resp.json()["resolved_at"] is not None

    # 6. Recycler opens batch dispute (verified against RecyclerProfile + Collector)
    rec_batch_dsp = client.post(
        "/api/v1/disputes",
        headers=_auth_header(rec_tok),
        json={
            "subject_type": "material_batch",
            "subject_id": batch_id,
            "dispute_category": "material_quality_mismatch",
            "title": "Moisture content above tolerance",
            "description": "Batch KS-BATCH-D1 contained damp packaging liners.",
        },
    )
    assert rec_batch_dsp.status_code == 201
    assert rec_batch_dsp.json()["opened_by_user_id"] == rec_id
    assert rec_batch_dsp.json()["against_user_id"] == col_id

    # Admin overview search/filter + verify AuditLog & persistent notifications
    adm_q = client.get(
        "/api/v1/disputes/admin/overview?status_filter=resolved",
        headers=_auth_header(adm_tok),
    )
    assert adm_q.status_code == 200
    assert adm_q.json()["resolved_count"] >= 1

    db = session_factory()
    try:
        audits = (
            db.query(AuditLog)
            .filter(AuditLog.resource_id == d1["case_reference"])
            .all()
        )
        assert any(a.action == "dispute.resolved" for a in audits)
        notifs = (
            db.query(UserNotification)
            .filter(UserNotification.user_id == hh_id)
            .all()
        )
        assert any(n.event_type == "dispute.resolved" for n in notifs)
    finally:
        db.close()


def test_role_specific_onboarding_persistence_and_security(phase_d_env):
    client, session_factory = phase_d_env

    hh_id, hh_tok = _register_and_login(
        client,
        email=f"onb-hh-{uuid.uuid4().hex[:6]}@example.com",
        role="household",
        full_name="Onboard Household",
    )
    col_id, col_tok = _register_and_login(
        client,
        email=f"onb-col-{uuid.uuid4().hex[:6]}@example.com",
        role="kabadiwala",
        full_name="Onboard Collector",
        worker_type="independent_collector",
    )
    rec_id, rec_tok = _register_and_login(
        client,
        email=f"onb-rec-{uuid.uuid4().hex[:6]}@example.com",
        role="recycler",
        full_name="Onboard Recycler",
    )
    adm_id, adm_tok = _create_admin_and_login(
        client, session_factory, f"onb-adm-{uuid.uuid4().hex[:6]}@example.com"
    )

    # Admin registration remains forbidden publicly
    adm_signup = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Evil Admin",
            "email": "evil@example.com",
            "password": "StrongPassword!123",
            "role": "admin",
        },
    )
    assert adm_signup.status_code == 422

    # Check step counts & role-specific policies
    hh_state = client.get("/api/v1/auth/onboarding", headers=_auth_header(hh_tok))
    assert hh_state.status_code == 200
    assert hh_state.json()["total_steps_count"] == 12
    assert hh_state.json()["completed"] is False

    col_state = client.get("/api/v1/auth/onboarding", headers=_auth_header(col_tok))
    assert col_state.status_code == 200
    assert col_state.json()["total_steps_count"] == 15

    rec_state = client.get("/api/v1/auth/onboarding", headers=_auth_header(rec_tok))
    assert rec_state.status_code == 200
    assert rec_state.json()["total_steps_count"] == 12
    assert "Collector-mediated" in (rec_state.json()["privacy_notice"] or "")

    adm_state = client.get("/api/v1/auth/onboarding", headers=_auth_header(adm_tok))
    assert adm_state.status_code == 200
    assert adm_state.json()["total_steps_count"] == 8

    # Cross-role step injection rejected (Household cannot complete Admin step)
    bad_step = client.patch(
        "/api/v1/auth/onboarding",
        headers=_auth_header(hh_tok),
        json={"toggle_step_key": "adm_governance", "step_completed": True},
    )
    assert bad_step.status_code == 400

    # Household completes step 1 + sets resume index -> persisted across requests
    p1 = client.patch(
        "/api/v1/auth/onboarding",
        headers=_auth_header(hh_tok),
        json={
            "toggle_step_key": "hh_dashboard",
            "step_completed": True,
            "last_step_index": 3,
        },
    )
    assert p1.status_code == 200
    assert p1.json()["completed_steps_count"] == 1
    assert p1.json()["last_step_index"] == 3

    # Skip then complete onboarding; verify role & is_verified unchanged
    skip_resp = client.patch(
        "/api/v1/auth/onboarding",
        headers=_auth_header(rec_tok),
        json={"mark_skipped": True},
    )
    assert skip_resp.status_code == 200
    assert skip_resp.json()["skipped"] is True

    done_resp = client.patch(
        "/api/v1/auth/onboarding",
        headers=_auth_header(hh_tok),
        json={"mark_completed": True},
    )
    assert done_resp.status_code == 200
    assert done_resp.json()["completed"] is True
    assert done_resp.json()["progress_percentage"] == 100
    assert done_resp.json()["onboarding_completed_at"] is not None

    # Re-fetch profile: role unchanged, is_verified unchanged, onboarding_completed_at set
    me = client.get("/api/v1/auth/me", headers=_auth_header(hh_tok))
    assert me.status_code == 200
    assert me.json()["role"] == "household"
    assert me.json()["is_verified"] is False
    assert me.json()["onboarding_completed_at"] is not None
