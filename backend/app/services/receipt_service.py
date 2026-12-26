"""Immutable HMAC-signed Digital Receipt generation, lookup, verification, and HTML export."""

from __future__ import annotations

import hashlib
import hmac
import html
import json
import uuid
from datetime import datetime, timezone
from decimal import Decimal
from typing import Any, Dict, List, Optional

from fastapi import HTTPException, status
from sqlalchemy import desc, or_
from sqlalchemy.orm import Session

from app.core.config import settings
from app.models.auction import AuctionAward, ScrapAuction
from app.models.payment import DigitalReceipt, PaymentGatewayOrder
from app.models.pickup import PickupRequest, TransactionRecord
from app.models.user import AuditLog, User, UserRole
from app.schemas.payment import (
    DigitalReceiptOut,
    ValuationEstimateReceiptRequest,
)
from app.services.notification_service import notify_user

VALUATION_ESTIMATE_DISCLAIMER = "ESTIMATE ONLY — NOT FINAL SETTLEMENT"


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _receipt_hmac_key() -> bytes:
    configured = (settings.RECEIPT_HMAC_SECRET or "").strip()
    if configured:
        return configured.encode("utf-8")
    return hashlib.sha256(
        f"kabadisetu-receipt-v1:{settings.SECRET_KEY}".encode("utf-8")
    ).digest()


def _canonical_receipt_payload(
    *,
    receipt_code: str,
    receipt_type: str,
    issuer_user_id: Optional[str],
    counterparty_user_id: Optional[str],
    pickup_id: Optional[str],
    transaction_id: Optional[str],
    auction_award_id: Optional[str],
    material_description: str,
    weight_kg: Optional[Decimal],
    agreed_rate_inr: Optional[Decimal],
    amount_inr: Optional[Decimal],
    currency: str,
    estimate_only: bool,
    issued_at_iso: str,
) -> bytes:
    payload = {
        "receipt_code": receipt_code,
        "receipt_type": receipt_type,
        "issuer_user_id": issuer_user_id,
        "counterparty_user_id": counterparty_user_id,
        "pickup_id": pickup_id,
        "transaction_id": transaction_id,
        "auction_award_id": auction_award_id,
        "material_description": material_description,
        "weight_kg": f"{weight_kg:.3f}" if weight_kg is not None else None,
        "agreed_rate_inr": f"{agreed_rate_inr:.2f}" if agreed_rate_inr is not None else None,
        "amount_inr": f"{amount_inr:.2f}" if amount_inr is not None else None,
        "currency": currency,
        "estimate_only": bool(estimate_only),
        "issued_at": issued_at_iso,
    }
    return json.dumps(payload, sort_keys=True, separators=(",", ":")).encode("utf-8")


def compute_receipt_integrity_hash(
    *,
    receipt_code: str,
    receipt_type: str,
    issuer_user_id: Optional[str],
    counterparty_user_id: Optional[str],
    pickup_id: Optional[str],
    transaction_id: Optional[str],
    auction_award_id: Optional[str],
    material_description: str,
    weight_kg: Optional[Decimal],
    agreed_rate_inr: Optional[Decimal],
    amount_inr: Optional[Decimal],
    currency: str,
    estimate_only: bool,
    issued_at_iso: str,
) -> str:
    canonical = _canonical_receipt_payload(
        receipt_code=receipt_code,
        receipt_type=receipt_type,
        issuer_user_id=issuer_user_id,
        counterparty_user_id=counterparty_user_id,
        pickup_id=pickup_id,
        transaction_id=transaction_id,
        auction_award_id=auction_award_id,
        material_description=material_description,
        weight_kg=weight_kg,
        agreed_rate_inr=agreed_rate_inr,
        amount_inr=amount_inr,
        currency=currency,
        estimate_only=estimate_only,
        issued_at_iso=issued_at_iso,
    )
    return hmac.new(_receipt_hmac_key(), canonical, hashlib.sha256).hexdigest()


def verify_receipt_integrity(receipt: DigitalReceipt) -> bool:
    try:
        snapshot = json.loads(receipt.snapshot_json or "{}")
    except Exception:
        return False
    issued_at_iso = str(
        snapshot.get("issued_at_iso") or receipt.issued_at.astimezone(timezone.utc).isoformat()
    )
    expected = compute_receipt_integrity_hash(
        receipt_code=receipt.receipt_code,
        receipt_type=receipt.receipt_type,
        issuer_user_id=receipt.issuer_user_id,
        counterparty_user_id=receipt.counterparty_user_id,
        pickup_id=receipt.pickup_id,
        transaction_id=receipt.transaction_id,
        auction_award_id=receipt.auction_award_id,
        material_description=receipt.material_description,
        weight_kg=Decimal(str(receipt.weight_kg)) if receipt.weight_kg is not None else None,
        agreed_rate_inr=Decimal(str(receipt.agreed_rate_inr))
        if receipt.agreed_rate_inr is not None
        else None,
        amount_inr=Decimal(str(receipt.amount_inr)) if receipt.amount_inr is not None else None,
        currency=receipt.currency,
        estimate_only=receipt.estimate_only,
        issued_at_iso=issued_at_iso,
    )
    return hmac.compare_digest(expected, receipt.integrity_hash or "")


def _user_name(db: Session, user_id: Optional[str]) -> Optional[str]:
    if not user_id:
        return None
    user = db.get(User, user_id)
    return user.full_name if user else None


def _serialize_receipt(db: Session, receipt: DigitalReceipt) -> DigitalReceiptOut:
    try:
        snapshot = json.loads(receipt.snapshot_json or "{}")
    except Exception:
        snapshot = {}
    return DigitalReceiptOut(
        id=receipt.id,
        receipt_code=receipt.receipt_code,
        receipt_type=receipt.receipt_type,
        issuer_user_id=receipt.issuer_user_id,
        counterparty_user_id=receipt.counterparty_user_id,
        issuer_name=snapshot.get("issuer_name") or _user_name(db, receipt.issuer_user_id),
        counterparty_name=snapshot.get("counterparty_name")
        or _user_name(db, receipt.counterparty_user_id),
        pickup_id=receipt.pickup_id,
        transaction_id=receipt.transaction_id,
        auction_award_id=receipt.auction_award_id,
        payment_order_id=receipt.payment_order_id,
        gateway_payment_reference=receipt.gateway_payment_reference,
        material_description=receipt.material_description,
        weight_kg=float(receipt.weight_kg) if receipt.weight_kg is not None else None,
        agreed_rate_inr=float(receipt.agreed_rate_inr)
        if receipt.agreed_rate_inr is not None
        else None,
        amount_inr=float(receipt.amount_inr) if receipt.amount_inr is not None else None,
        currency=receipt.currency,
        payment_mode=receipt.payment_mode,
        estimate_only=bool(receipt.estimate_only),
        disclaimer=receipt.disclaimer,
        snapshot=snapshot,
        integrity_hash=receipt.integrity_hash,
        integrity_valid=verify_receipt_integrity(receipt),
        issued_at=receipt.issued_at,
        created_at=receipt.created_at,
    )


def _authorize_receipt_access(receipt: DigitalReceipt, current_user: User) -> None:
    if current_user.role == UserRole.admin.value:
        return
    if current_user.id in {receipt.issuer_user_id, receipt.counterparty_user_id}:
        return
    raise HTTPException(
        status_code=status.HTTP_403_FORBIDDEN,
        detail="You are not authorized to access this digital receipt.",
    )


def _create_immutable_receipt(
    db: Session,
    *,
    receipt_type: str,
    issuer_user_id: Optional[str],
    counterparty_user_id: Optional[str],
    material_description: str,
    snapshot: Dict[str, Any],
    pickup_id: Optional[str] = None,
    transaction_id: Optional[str] = None,
    auction_award_id: Optional[str] = None,
    payment_order_id: Optional[str] = None,
    gateway_payment_reference: Optional[str] = None,
    weight_kg: Optional[Decimal] = None,
    agreed_rate_inr: Optional[Decimal] = None,
    amount_inr: Optional[Decimal] = None,
    payment_mode: Optional[str] = None,
    estimate_only: bool = False,
    disclaimer: Optional[str] = None,
) -> DigitalReceipt:
    now = _utcnow()
    issued_iso = now.isoformat()
    prefix = {
        "pickup": "PKP",
        "weighment": "WGH",
        "valuation_estimate": "EST",
        "payment": "PAY",
    }.get(receipt_type, "GEN")
    receipt_code = f"KS-RCP-{prefix}-{uuid.uuid4().hex[:8].upper()}"

    frozen_snapshot = dict(snapshot)
    frozen_snapshot.setdefault("issued_at_iso", issued_iso)
    frozen_snapshot.setdefault("issuer_name", _user_name(db, issuer_user_id))
    frozen_snapshot.setdefault("counterparty_name", _user_name(db, counterparty_user_id))

    integrity = compute_receipt_integrity_hash(
        receipt_code=receipt_code,
        receipt_type=receipt_type,
        issuer_user_id=issuer_user_id,
        counterparty_user_id=counterparty_user_id,
        pickup_id=pickup_id,
        transaction_id=transaction_id,
        auction_award_id=auction_award_id,
        material_description=material_description,
        weight_kg=weight_kg,
        agreed_rate_inr=agreed_rate_inr,
        amount_inr=amount_inr,
        currency="INR",
        estimate_only=estimate_only,
        issued_at_iso=issued_iso,
    )

    row = DigitalReceipt(
        receipt_code=receipt_code,
        receipt_type=receipt_type,
        issuer_user_id=issuer_user_id,
        counterparty_user_id=counterparty_user_id,
        pickup_id=pickup_id,
        transaction_id=transaction_id,
        auction_award_id=auction_award_id,
        payment_order_id=payment_order_id,
        gateway_payment_reference=gateway_payment_reference,
        material_description=material_description[:200],
        weight_kg=weight_kg,
        agreed_rate_inr=agreed_rate_inr,
        amount_inr=amount_inr,
        currency="INR",
        payment_mode=payment_mode,
        estimate_only=estimate_only,
        disclaimer=disclaimer,
        snapshot_json=json.dumps(frozen_snapshot, sort_keys=True),
        integrity_hash=integrity,
        issued_at=now,
        created_at=now,
    )
    db.add(row)
    db.flush()

    for recipient_id in {uid for uid in (issuer_user_id, counterparty_user_id) if uid}:
        notify_user(
            db,
            user_id=recipient_id,
            event_type="receipt.issued",
            title=f"Digital receipt ready ({row.receipt_code})",
            body=f"{row.receipt_type.replace('_', ' ').title()} receipt generated for {row.material_description}.",
            category="receipt",
            resource_type="digital_receipt",
            resource_id=row.receipt_code,
            priority="normal",
            dedup_key=f"receipt.issued:{row.id}:{recipient_id}",
        )
    return row


def issue_pickup_receipt(
    db: Session,
    pickup_id: str,
    current_user: User,
) -> DigitalReceiptOut:
    pickup = db.get(PickupRequest, pickup_id)
    if not pickup:
        raise HTTPException(status_code=404, detail="Pickup not found.")
    if current_user.role != UserRole.admin.value and current_user.id not in {
        pickup.household_id,
        pickup.kabadiwala_id,
    }:
        raise HTTPException(
            status_code=403,
            detail="Only participating household, assigned collector, or admin may generate pickup receipts.",
        )

    mat_desc = (
        f"{pickup.listing.title} ({pickup.listing.category})"
        if pickup.listing
        else f"Pickup {pickup.id[:8]}"
    )
    snapshot = {
        "pickup_id": pickup.id,
        "listing_id": pickup.listing_id,
        "pickup_status": pickup.status,
        "scheduled_window": pickup.scheduled_window,
        "scheduled_for": pickup.scheduled_for,
        "household_id": pickup.household_id,
        "collector_id": pickup.kabadiwala_id,
        "pickup_created_at": pickup.created_at.isoformat(),
    }
    receipt = _create_immutable_receipt(
        db,
        receipt_type="pickup",
        issuer_user_id=pickup.kabadiwala_id or current_user.id,
        counterparty_user_id=pickup.household_id,
        pickup_id=pickup.id,
        material_description=mat_desc,
        weight_kg=Decimal(str(pickup.actual_weight_kg))
        if pickup.actual_weight_kg is not None
        else None,
        snapshot=snapshot,
    )
    db.commit()
    db.refresh(receipt)
    return _serialize_receipt(db, receipt)


def issue_weighment_receipt(
    db: Session,
    pickup_id: str,
    current_user: User,
) -> DigitalReceiptOut:
    pickup = db.get(PickupRequest, pickup_id)
    if not pickup:
        raise HTTPException(status_code=404, detail="Pickup not found.")
    if current_user.role != UserRole.admin.value and current_user.id not in {
        pickup.household_id,
        pickup.kabadiwala_id,
    }:
        raise HTTPException(
            status_code=403,
            detail="Only participating household, assigned collector, or admin may generate weighment receipts.",
        )
    if pickup.actual_weight_kg is None or pickup.agreed_rate_per_kg is None:
        raise HTTPException(
            status_code=409,
            detail="Verified weighment has not been recorded for this pickup yet.",
        )

    weight_dec = Decimal(str(pickup.actual_weight_kg)).quantize(Decimal("0.001"))
    rate_dec = Decimal(str(pickup.agreed_rate_per_kg)).quantize(Decimal("0.01"))
    amount_dec = (
        Decimal(str(pickup.total_payout_inr)).quantize(Decimal("0.01"))
        if pickup.total_payout_inr is not None
        else (weight_dec * rate_dec).quantize(Decimal("0.01"))
    )
    mat_desc = (
        f"{pickup.listing.category} — {pickup.listing.title}"
        if pickup.listing
        else "Verified Scrap Weighment"
    )
    snapshot = {
        "pickup_id": pickup.id,
        "transaction_id": pickup.transaction.id if pickup.transaction else None,
        "material": mat_desc,
        "measured_weight_kg": f"{weight_dec:.3f}",
        "agreed_rate_per_kg_inr": f"{rate_dec:.2f}",
        "calculated_amount_inr": f"{amount_dec:.2f}",
        "collector_confirmed": bool(pickup.collector_handover_confirmed),
        "household_confirmed": bool(pickup.household_handover_confirmed),
        "weighment_date": (
            pickup.collected_at or pickup.updated_at
        ).isoformat(),
    }
    receipt = _create_immutable_receipt(
        db,
        receipt_type="weighment",
        issuer_user_id=pickup.kabadiwala_id or current_user.id,
        counterparty_user_id=pickup.household_id,
        pickup_id=pickup.id,
        transaction_id=pickup.transaction.id if pickup.transaction else None,
        material_description=mat_desc,
        weight_kg=weight_dec,
        agreed_rate_inr=rate_dec,
        amount_inr=amount_dec,
        snapshot=snapshot,
    )
    db.commit()
    db.refresh(receipt)
    return _serialize_receipt(db, receipt)


def issue_valuation_estimate_receipt(
    db: Session,
    current_user: User,
    payload: ValuationEstimateReceiptRequest,
) -> DigitalReceiptOut:
    weight_dec = payload.weight_kg.quantize(Decimal("0.001"))
    rate_dec = payload.indicative_rate_inr.quantize(Decimal("0.01"))
    amount_dec = payload.estimated_amount_inr.quantize(Decimal("0.01"))
    mat_desc = (
        f"{payload.material_name.strip()} ({payload.grade.strip()})"
        if payload.grade and payload.grade.strip()
        else payload.material_name.strip()
    )
    snapshot = {
        "material_name": payload.material_name.strip(),
        "grade": payload.grade.strip() if payload.grade else None,
        "city": payload.city.strip() if payload.city else None,
        "estimated_weight_kg": f"{weight_dec:.3f}",
        "indicative_rate_per_kg_inr": f"{rate_dec:.2f}",
        "estimated_value_inr": f"{amount_dec:.2f}",
        "estimate_only": True,
        "disclaimer": VALUATION_ESTIMATE_DISCLAIMER,
        "notes": payload.notes.strip() if payload.notes else None,
    }
    receipt = _create_immutable_receipt(
        db,
        receipt_type="valuation_estimate",
        issuer_user_id=current_user.id,
        counterparty_user_id=None,
        material_description=mat_desc,
        weight_kg=weight_dec,
        agreed_rate_inr=rate_dec,
        amount_inr=amount_dec,
        estimate_only=True,
        disclaimer=VALUATION_ESTIMATE_DISCLAIMER,
        snapshot=snapshot,
    )
    db.commit()
    db.refresh(receipt)
    return _serialize_receipt(db, receipt)


def create_payment_receipt_for_order(
    db: Session,
    order: PaymentGatewayOrder,
) -> DigitalReceipt:
    existing = (
        db.query(DigitalReceipt)
        .filter(
            DigitalReceipt.payment_order_id == order.id,
            DigitalReceipt.receipt_type == "payment",
        )
        .first()
    )
    if existing is not None:
        return existing

    material_desc = "Scrap Settlement"
    weight_dec: Optional[Decimal] = None
    rate_dec: Optional[Decimal] = None
    pickup_id: Optional[str] = None
    if order.transaction_id:
        tx = db.get(TransactionRecord, order.transaction_id)
        if tx:
            pickup_id = tx.pickup_id
            material_desc = f"{tx.material_category} Pickup Settlement"
            weight_dec = Decimal(str(tx.verified_weight_kg)).quantize(Decimal("0.001"))
            rate_dec = Decimal(str(tx.rate_per_kg)).quantize(Decimal("0.01"))
    elif order.auction_award_id:
        award = db.get(AuctionAward, order.auction_award_id)
        if award:
            auction = db.get(ScrapAuction, award.auction_id)
            material_desc = (
                f"{auction.material_category} — {auction.title}"
                if auction
                else "Scrap Auction Settlement"
            )
            weight_dec = Decimal(str(award.awarded_quantity)).quantize(Decimal("0.001"))
            rate_dec = Decimal(str(award.agreed_rate_per_unit)).quantize(Decimal("0.01"))

    ref_str = (
        order.provider_payment_id
        or order.external_transaction_reference
        or order.payer_claimed_reference
        or order.order_reference
    )
    snapshot = {
        "order_reference": order.order_reference,
        "settlement_type": order.settlement_type,
        "payer_user_id": order.payer_user_id,
        "payer_role": order.payer_role,
        "payee_user_id": order.payee_user_id,
        "payee_role": order.payee_role,
        "payment_method": order.payment_method,
        "provider": order.provider,
        "provider_mode": order.provider_mode,
        "payment_status": order.payment_status,
        "signature_verification_status": order.signature_verification_status,
        "gateway_or_utr_reference": ref_str,
        "amount_inr": f"{order.amount_inr:.2f}",
        "paid_amount_inr": f"{order.paid_amount_inr:.2f}",
        "verified_at": order.verified_at.isoformat() if order.verified_at else None,
        "counterparty_confirmed_at": order.counterparty_confirmed_at.isoformat()
        if order.counterparty_confirmed_at
        else None,
    }
    return _create_immutable_receipt(
        db,
        receipt_type="payment",
        issuer_user_id=order.payer_user_id,
        counterparty_user_id=order.payee_user_id,
        pickup_id=pickup_id,
        transaction_id=order.transaction_id,
        auction_award_id=order.auction_award_id,
        payment_order_id=order.id,
        gateway_payment_reference=ref_str,
        material_description=material_desc,
        weight_kg=weight_dec,
        agreed_rate_inr=rate_dec,
        amount_inr=order.paid_amount_inr if order.paid_amount_inr > 0 else order.amount_inr,
        payment_mode=order.payment_method,
        snapshot=snapshot,
    )


def issue_payment_receipt_for_transaction(
    db: Session,
    transaction_id: str,
    current_user: User,
) -> DigitalReceiptOut:
    tx = db.get(TransactionRecord, transaction_id)
    if not tx:
        raise HTTPException(status_code=404, detail="Transaction record not found.")
    if current_user.role != UserRole.admin.value and current_user.id not in {
        tx.payer_user_id,
        tx.payee_user_id,
    }:
        raise HTTPException(
            status_code=403,
            detail="Only payer, payee, or admin may generate a transaction receipt.",
        )

    snapshot = {
        "transaction_reference": tx.reference_code or tx.id,
        "gateway_order_reference": tx.gateway_order_reference,
        "external_payment_reference": tx.external_payment_reference,
        "payer_user_id": tx.payer_user_id,
        "payee_user_id": tx.payee_user_id,
        "payment_method": tx.payment_mode or "recorded",
        "payment_status": tx.payment_status,
        "verified_at": tx.payment_verified_at.isoformat() if tx.payment_verified_at else None,
    }
    receipt = _create_immutable_receipt(
        db,
        receipt_type="payment",
        issuer_user_id=tx.payer_user_id,
        counterparty_user_id=tx.payee_user_id,
        pickup_id=tx.pickup_id,
        transaction_id=tx.id,
        gateway_payment_reference=tx.external_payment_reference or tx.reference_code,
        material_description=f"{tx.material_category} Pickup Settlement",
        weight_kg=Decimal(str(tx.verified_weight_kg)).quantize(Decimal("0.001")),
        agreed_rate_inr=Decimal(str(tx.rate_per_kg)).quantize(Decimal("0.01")),
        amount_inr=Decimal(str(tx.total_amount_inr)).quantize(Decimal("0.01")),
        payment_mode=tx.payment_mode or "recorded",
        snapshot=snapshot,
    )
    db.commit()
    db.refresh(receipt)
    return _serialize_receipt(db, receipt)


def issue_payment_receipt_for_auction_award(
    db: Session,
    award_id: str,
    current_user: User,
) -> DigitalReceiptOut:
    award = db.get(AuctionAward, award_id)
    if not award:
        raise HTTPException(status_code=404, detail="Auction award not found.")
    if current_user.role != UserRole.admin.value and current_user.id not in {
        award.recycler_user_id,
        award.seller_user_id,
    }:
        raise HTTPException(
            status_code=403,
            detail="Only awarded recycler, seller, or admin may generate an auction payment receipt.",
        )

    auction = db.get(ScrapAuction, award.auction_id)
    snapshot = {
        "auction_id": award.auction_id,
        "auction_code": auction.auction_code if auction else award.auction_id,
        "payer_user_id": award.recycler_user_id,
        "payee_user_id": award.seller_user_id,
        "payment_status": award.payment_status,
        "agreed_amount_total": f"{award.agreed_amount_total:.2f}",
        "total_paid_amount": f"{award.total_paid_amount:.2f}",
    }
    receipt = _create_immutable_receipt(
        db,
        receipt_type="payment",
        issuer_user_id=award.recycler_user_id,
        counterparty_user_id=award.seller_user_id,
        auction_award_id=award.id,
        material_description=(
            f"{auction.material_category} — {auction.title}"
            if auction
            else "Scrap Auction Settlement"
        ),
        weight_kg=Decimal(str(award.awarded_quantity)).quantize(Decimal("0.001")),
        agreed_rate_inr=Decimal(str(award.agreed_rate_per_unit)).quantize(Decimal("0.01")),
        amount_inr=Decimal(str(award.total_paid_amount))
        if award.total_paid_amount > 0
        else Decimal(str(award.agreed_amount_total)),
        payment_mode="auction_settlement",
        snapshot=snapshot,
    )
    db.commit()
    db.refresh(receipt)
    return _serialize_receipt(db, receipt)


def list_receipts(
    db: Session,
    current_user: User,
    *,
    receipt_type: Optional[str] = None,
    q: Optional[str] = None,
    limit: int = 50,
) -> List[DigitalReceiptOut]:
    query = db.query(DigitalReceipt)
    if current_user.role != UserRole.admin.value:
        query = query.filter(
            or_(
                DigitalReceipt.issuer_user_id == current_user.id,
                DigitalReceipt.counterparty_user_id == current_user.id,
            )
        )
    else:
        db.add(
            AuditLog(
                actor_user_id=current_user.id,
                action="admin.receipts_searched",
                resource_type="digital_receipt",
                resource_id=None,
                detail=f"type={receipt_type or 'all'};q={(q or '')[:60]}",
            )
        )
        db.commit()

    if receipt_type:
        query = query.filter(DigitalReceipt.receipt_type == receipt_type)
    if q and q.strip():
        needle = f"%{q.strip()}%"
        query = query.filter(
            or_(
                DigitalReceipt.receipt_code.ilike(needle),
                DigitalReceipt.material_description.ilike(needle),
                DigitalReceipt.gateway_payment_reference.ilike(needle),
            )
        )
    rows = query.order_by(desc(DigitalReceipt.issued_at)).limit(min(max(limit, 1), 200)).all()
    return [_serialize_receipt(db, r) for r in rows]


def get_receipt_by_code(
    db: Session,
    receipt_code: str,
    current_user: User,
) -> DigitalReceiptOut:
    row = (
        db.query(DigitalReceipt)
        .filter(DigitalReceipt.receipt_code == receipt_code.strip())
        .first()
    )
    if not row:
        raise HTTPException(status_code=404, detail="Digital receipt not found.")
    _authorize_receipt_access(row, current_user)
    return _serialize_receipt(db, row)


def render_receipt_html(
    db: Session,
    receipt_code: str,
    current_user: User,
) -> str:
    receipt = get_receipt_by_code(db, receipt_code, current_user)
    banner = ""
    if receipt.estimate_only:
        banner = (
            f'<div class="estimate-banner">{html.escape(receipt.disclaimer or VALUATION_ESTIMATE_DISCLAIMER)}</div>'
        )
    rows_html = []
    rows_html.append(("Receipt Code", receipt.receipt_code))
    rows_html.append(("Receipt Type", receipt.receipt_type.replace("_", " ").title()))
    rows_html.append(("Material", receipt.material_description))
    if receipt.issuer_name:
        rows_html.append(("Issuer / Payer", receipt.issuer_name))
    if receipt.counterparty_name:
        rows_html.append(("Counterparty / Payee", receipt.counterparty_name))
    if receipt.weight_kg is not None:
        rows_html.append(("Weight", f"{receipt.weight_kg:.3f} kg"))
    if receipt.agreed_rate_inr is not None:
        rows_html.append(("Rate", f"INR {receipt.agreed_rate_inr:.2f} / kg"))
    if receipt.amount_inr is not None:
        rows_html.append(("Amount", f"INR {receipt.amount_inr:.2f}"))
    if receipt.payment_mode:
        rows_html.append(("Payment Mode", receipt.payment_mode.replace("_", " ").title()))
    if receipt.gateway_payment_reference:
        rows_html.append(("Payment Reference", receipt.gateway_payment_reference))
    rows_html.append(("Issued At", receipt.issued_at.isoformat()))
    rows_html.append(
        ("Server Integrity Check", "VERIFIED" if receipt.integrity_valid else "MISMATCH")
    )

    tr_html = "\n".join(
        f"<tr><th>{html.escape(k)}</th><td>{html.escape(v)}</td></tr>"
        for k, v in rows_html
    )
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <title>KabadiSetu Receipt {html.escape(receipt.receipt_code)}</title>
  <style>
    body {{ font-family: Arial, sans-serif; background: #f4f8f5; color: #1a2e22; padding: 24px; }}
    .card {{ max-width: 680px; margin: 0 auto; background: #fff; border: 1px solid #d5e3d8; border-radius: 12px; padding: 24px; }}
    h1 {{ color: #1b5e20; margin: 0 0 8px 0; font-size: 22px; }}
    .estimate-banner {{ background: #fff3e0; color: #e65100; border: 1px solid #ffb74d; padding: 10px 14px; border-radius: 8px; font-weight: 700; margin-bottom: 14px; }}
    table {{ width: 100%; border-collapse: collapse; margin-top: 12px; }}
    th, td {{ text-align: left; padding: 8px 10px; border-bottom: 1px solid #e6eee8; font-size: 14px; }}
    th {{ width: 38%; color: #4a6354; }}
    .sig {{ margin-top: 16px; font-family: monospace; font-size: 11px; color: #5b7263; word-break: break-all; }}
  </style>
</head>
<body>
  <div class="card">
    <h1>KabadiSetu Digital Receipt</h1>
    {banner}
    <table>{tr_html}</table>
    <div class="sig">Integrity HMAC-SHA256: {html.escape(receipt.integrity_hash)}</div>
  </div>
</body>
</html>"""
