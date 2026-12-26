"""Direct payer-to-payee payment initiation, cryptographic verification, webhook idempotency & settlement sync."""

from __future__ import annotations

import hashlib
import json
import uuid
from datetime import datetime, timezone
from decimal import Decimal, ROUND_HALF_UP
from typing import Any, Dict, List, Optional

from fastapi import HTTPException, status
from sqlalchemy import desc, or_, select
from sqlalchemy.orm import Session

from app.core.config import settings
from app.db.session import with_row_lock
from app.models.auction import (
    AuctionAuditEvent,
    AuctionAward,
    AuctionContributorPayout,
    AuctionSettlementPayment,
    ScrapAuction,
)
from app.models.collector_business import CollectorLedgerEntry
from app.models.listing import ListingStatus, WasteListing
from app.models.payment import PaymentGatewayOrder, PaymentWebhookEvent
from app.models.pickup import PickupRequest, TransactionRecord
from app.models.user import AuditLog, User, UserRole
from app.schemas.payment import (
    AdminPaymentOverviewOut,
    GatewayCapabilitiesOut,
    PaymentGatewayVerifyRequest,
    PaymentInitiateRequest,
    PaymentManualConfirmRequest,
    PaymentOrderOut,
    PaymentWebhookProcessOut,
    SandboxCheckoutActionRequest,
)
from app.services.notification_service import notify_user
from app.services.payment_gateway_provider import (
    compute_sandbox_checkout_signature,
    get_payment_gateway_provider,
)
from app.services.receipt_service import create_payment_receipt_for_order

FINALIZED_ORDER_STATUSES = {"paid", "verified", "counterparty_confirmed"}
SETTLEMENT_LEDGER_MODE_MAP = {
    "manual_cash": "cash",
    "manual_upi": "upi",
    "manual_bank_transfer": "bank_transfer",
    "verified_gateway_reference": "bank_transfer",
}


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _q_money(val: Decimal | float | int) -> Decimal:
    return Decimal(str(val)).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)


def _q_qty(val: Decimal | float | int) -> Decimal:
    return Decimal(str(val)).quantize(Decimal("0.001"), rounding=ROUND_HALF_UP)


def _user_name(db: Session, user_id: Optional[str]) -> Optional[str]:
    if not user_id:
        return None
    user = db.get(User, user_id)
    return user.full_name if user else None


def _serialize_order(
    db: Session,
    order: PaymentGatewayOrder,
    *,
    checkout_payload: Optional[Dict[str, Any]] = None,
) -> PaymentOrderOut:
    return PaymentOrderOut(
        id=order.id,
        order_reference=order.order_reference,
        settlement_type=order.settlement_type,
        transaction_id=order.transaction_id,
        auction_award_id=order.auction_award_id,
        payer_user_id=order.payer_user_id,
        payee_user_id=order.payee_user_id,
        payer_name=_user_name(db, order.payer_user_id),
        payee_name=_user_name(db, order.payee_user_id),
        payer_role=order.payer_role,
        payee_role=order.payee_role,
        payment_method=order.payment_method,
        provider=order.provider,
        provider_mode=order.provider_mode,
        provider_order_id=order.provider_order_id,
        provider_payment_id=order.provider_payment_id,
        amount_inr=float(order.amount_inr),
        paid_amount_inr=float(order.paid_amount_inr),
        currency=order.currency,
        payment_status=order.payment_status,
        signature_verification_status=order.signature_verification_status,
        external_transaction_reference=order.external_transaction_reference,
        payer_claimed_reference=order.payer_claimed_reference,
        is_partial=bool(order.is_partial),
        dispute_flag=bool(order.dispute_flag),
        failure_reason=order.failure_reason,
        notes=order.notes,
        checkout_payload=checkout_payload or {},
        created_at=order.created_at,
        updated_at=order.updated_at,
        initiated_at=order.initiated_at,
        verified_at=order.verified_at,
        counterparty_confirmed_at=order.counterparty_confirmed_at,
    )


def get_gateway_capabilities() -> GatewayCapabilitiesOut:
    provider = get_payment_gateway_provider()
    return GatewayCapabilitiesOut(**provider.capabilities())


def _apply_verified_settlement(
    db: Session,
    order: PaymentGatewayOrder,
    *,
    paid_amount: Decimal,
    actor_user_id: Optional[str],
    now: datetime,
    is_gateway_verified: bool,
) -> None:
    """Applies atomic settlement state to TransactionRecord or AuctionAward + ledger + receipt."""
    order.paid_amount_inr = paid_amount
    if is_gateway_verified:
        order.payment_status = "verified"
        order.signature_verification_status = "verified"
        order.verified_at = now
    else:
        order.payment_status = "counterparty_confirmed"
        order.counterparty_confirmed_at = now
        order.confirmed_by_user_id = actor_user_id

    ref_code = (
        order.provider_payment_id
        or order.external_transaction_reference
        or order.payer_claimed_reference
        or order.order_reference
    )

    if order.settlement_type == "pickup_transaction" and order.transaction_id:
        tx = db.scalar(
            with_row_lock(
                select(TransactionRecord).where(
                    TransactionRecord.id == order.transaction_id
                ),
                db,
            )
        )
        if not tx:
            raise HTTPException(
                status_code=404, detail="Linked pickup transaction not found."
            )
        if (tx.payment_status or "").strip().lower() == "confirmed" and (
            tx.gateway_order_reference
            and tx.gateway_order_reference != order.order_reference
        ):
            raise HTTPException(
                status_code=409,
                detail="Pickup transaction has already been settled by another order.",
            )
        tx.payment_status = "confirmed"
        tx.payment_mode = order.payment_method
        tx.external_payment_reference = ref_code
        tx.gateway_order_reference = order.order_reference
        tx.payment_initiated_at = tx.payment_initiated_at or order.initiated_at or now
        tx.payment_verified_at = now
        if not is_gateway_verified:
            tx.payment_confirmed_by_user_id = actor_user_id

        pickup = db.get(PickupRequest, tx.pickup_id)
        if pickup and not pickup.household_handover_confirmed and not is_gateway_verified:
            # Counterparty manual confirmation confirms payout; keep handover flags consistent if already collected
            pass

    elif order.settlement_type == "auction_award" and order.auction_award_id:
        award = db.scalar(
            with_row_lock(
                select(AuctionAward).where(AuctionAward.id == order.auction_award_id),
                db,
            )
        )
        if not award:
            raise HTTPException(
                status_code=404, detail="Linked auction award not found."
            )
        agreed = _q_money(award.agreed_amount_total)
        already_paid = _q_money(award.total_paid_amount)
        remaining = _q_money(agreed - already_paid)
        if remaining <= Decimal("0.00"):
            raise HTTPException(
                status_code=409,
                detail="Auction award is already fully settled.",
            )
        if paid_amount > remaining:
            raise HTTPException(
                status_code=409,
                detail=f"Settlement exceeds remaining award balance ({remaining}).",
            )

        auction = db.scalar(
            with_row_lock(
                select(ScrapAuction).where(ScrapAuction.id == award.auction_id),
                db,
            )
        )
        channel = (
            "verified_gateway_reference"
            if is_gateway_verified
            else (
                "manual_cash" if order.payment_method == "cash" else "manual_upi"
            )
        )
        settlement_row = AuctionSettlementPayment(
            award_id=award.id,
            auction_id=award.auction_id,
            recorded_by_user_id=actor_user_id or order.payer_user_id,
            amount=paid_amount,
            payment_channel=channel,
            reference_code=ref_code[:80] if ref_code else None,
            is_verified_gateway=is_gateway_verified,
            notes=order.notes,
            paid_at=now,
        )
        db.add(settlement_row)
        db.flush()

        new_paid = _q_money(already_paid + paid_amount)
        award.total_paid_amount = new_paid
        award.payment_status = "paid" if new_paid >= agreed else "partial"

        if auction:
            prev_status = auction.status
            if award.payment_status == "paid":
                award.settled_at = now
                auction.status = "settled"
                auction.settled_at = now
                if auction.waste_listing_id:
                    listing = db.scalar(
                        with_row_lock(
                            select(WasteListing).where(
                                WasteListing.id == auction.waste_listing_id
                            ),
                            db,
                        )
                    )
                    if listing:
                        listing.status = ListingStatus.completed.value
                if auction.auction_kind == "individual" and not award.ledger_synced:
                    seller = db.get(User, auction.seller_user_id)
                    if seller and seller.role == UserRole.kabadiwala.value:
                        db.add(
                            CollectorLedgerEntry(
                                collector_user_id=seller.id,
                                entry_type="sale",
                                inventory_item_id=auction.collector_inventory_item_id,
                                material_category=auction.material_category,
                                quantity=_q_qty(award.awarded_quantity),
                                unit=award.unit,
                                rate_per_unit=_q_money(award.agreed_rate_per_unit),
                                total_amount=agreed,
                                amount_paid=new_paid,
                                payment_mode=SETTLEMENT_LEDGER_MODE_MAP.get(
                                    channel, "bank_transfer"
                                ),
                                entry_date=now.date(),
                                notes=f"Direct settlement {order.order_reference} for auction {auction.auction_code}.",
                            )
                        )
                        award.ledger_synced = True
            elif auction.status == "awarded":
                auction.status = "in_settlement"

            if auction.auction_kind == "collective":
                payouts = db.scalars(
                    with_row_lock(
                        select(AuctionContributorPayout).where(
                            AuctionContributorPayout.award_id == award.id
                        ),
                        db,
                    )
                ).all()
                for payout in payouts:
                    if payout.payout_status == "pending_settlement":
                        payout.payout_status = "ready_for_distribution"

            db.add(
                AuctionAuditEvent(
                    auction_id=auction.id,
                    actor_user_id=actor_user_id or order.payer_user_id,
                    event_type="direct_payment_settled",
                    from_status=prev_status,
                    to_status=auction.status,
                    notes=f"Direct order {order.order_reference} settled INR {paid_amount} via {channel}.",
                )
            )

    create_payment_receipt_for_order(db, order)

    if order.payee_user_id:
        event = "payment.verified" if is_gateway_verified else "payment.counterparty_confirmed"
        notify_user(
            db,
            user_id=order.payee_user_id,
            event_type=event,
            title="Payment verified & settled" if is_gateway_verified else "Payment receipt confirmed",
            body=f"Direct settlement of INR {paid_amount:.2f} ({order.order_reference}) is finalized.",
            category="payment",
            resource_type="payment_gateway_order",
            resource_id=order.id,
            priority="high",
            dedup_key=f"{event}:{order.id}:payee",
        )
    if order.payer_user_id:
        event = "payment.verified" if is_gateway_verified else "payment.counterparty_confirmed"
        notify_user(
            db,
            user_id=order.payer_user_id,
            event_type=event,
            title="Payment confirmed" if is_gateway_verified else "Settlement confirmed by counterparty",
            body=f"Payment {order.order_reference} for INR {paid_amount:.2f} is completed.",
            category="payment",
            resource_type="payment_gateway_order",
            resource_id=order.id,
            priority="normal",
            dedup_key=f"{event}:{order.id}:payer",
        )


def initiate_payment(
    db: Session,
    current_user: User,
    payload: PaymentInitiateRequest,
) -> PaymentOrderOut:
    """Initiates a strictly directional direct payment (Collector->Household or Recycler->Collector)."""
    if current_user.role == UserRole.household.value:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Households receive pickup payments and cannot initiate payer orders.",
        )

    now = _utcnow()

    if payload.settlement_type == "pickup_transaction":
        if not payload.transaction_id or payload.auction_award_id:
            raise HTTPException(
                status_code=400,
                detail="pickup_transaction orders require transaction_id (without auction_award_id).",
            )
        tx = db.scalar(
            with_row_lock(
                select(TransactionRecord).where(
                    TransactionRecord.id == payload.transaction_id
                ),
                db,
            )
        )
        if not tx:
            raise HTTPException(status_code=404, detail="Pickup transaction not found.")
        pickup = db.get(PickupRequest, tx.pickup_id)
        if not pickup or not tx.payer_user_id or not tx.payee_user_id:
            raise HTTPException(status_code=409, detail="Transaction is missing linked pickup parties.")

        if current_user.role == UserRole.recycler.value:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Recyclers cannot initiate Household pickup payments.",
            )
        if current_user.role != UserRole.admin.value and current_user.id != tx.payer_user_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the assigned Collector or Admin may initiate Household payment.",
            )
        if tx.payer_user_id == tx.payee_user_id:
            raise HTTPException(status_code=400, detail="Payer and payee cannot be the same user.")
        if (tx.payment_status or "").strip().lower() == "confirmed":
            raise HTTPException(status_code=409, detail="Pickup transaction is already confirmed/paid.")

        existing_live = (
            db.query(PaymentGatewayOrder)
            .filter(
                PaymentGatewayOrder.transaction_id == tx.id,
                PaymentGatewayOrder.payment_status.in_(
                    ["initiated", "pending", "manually_reported"]
                ),
            )
            .first()
        )
        if existing_live is not None:
            raise HTTPException(
                status_code=409,
                detail=f"An active payment order ({existing_live.order_reference}) is already pending for this transaction.",
            )

        expected_amount = _q_money(tx.total_amount_inr)
        if payload.amount_inr is not None and _q_money(payload.amount_inr) != expected_amount:
            raise HTTPException(
                status_code=400,
                detail=f"Pickup settlement amount must equal agreed INR {expected_amount:.2f}.",
            )
        order_amount = expected_amount
        is_partial = False
        payer_user_id = tx.payer_user_id
        payee_user_id = tx.payee_user_id
        payer_role = UserRole.kabadiwala.value
        payee_role = UserRole.household.value

    else:
        if not payload.auction_award_id or payload.transaction_id:
            raise HTTPException(
                status_code=400,
                detail="auction_award orders require auction_award_id (without transaction_id).",
            )
        award = db.scalar(
            with_row_lock(
                select(AuctionAward).where(AuctionAward.id == payload.auction_award_id),
                db,
            )
        )
        if not award:
            raise HTTPException(status_code=404, detail="Auction award not found.")
        if current_user.role != UserRole.admin.value and current_user.id != award.recycler_user_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the awarded buyer or Admin may initiate auction award settlement.",
            )
        if award.recycler_user_id == award.seller_user_id:
            raise HTTPException(status_code=400, detail="Payer and payee cannot be the same user.")
        agreed = _q_money(award.agreed_amount_total)
        already_paid = _q_money(award.total_paid_amount)
        remaining = _q_money(agreed - already_paid)
        if remaining <= Decimal("0.00") or award.payment_status == "paid":
            raise HTTPException(status_code=409, detail="Auction award is already fully settled.")

        order_amount = _q_money(payload.amount_inr) if payload.amount_inr is not None else remaining
        if order_amount <= Decimal("0.00") or order_amount > remaining:
            raise HTTPException(
                status_code=400,
                detail=f"Settlement amount must be between INR 0.01 and remaining INR {remaining:.2f}.",
            )
        existing_inflight = (
            db.query(PaymentGatewayOrder)
            .filter(
                PaymentGatewayOrder.auction_award_id == award.id,
                PaymentGatewayOrder.payment_status.in_(
                    ["initiated", "pending", "manually_reported"]
                ),
            )
            .first()
        )
        if existing_inflight is not None:
            raise HTTPException(
                status_code=409,
                detail=f"An active payment order ({existing_inflight.order_reference}) is already pending on this award.",
            )
        is_partial = order_amount < remaining or already_paid > Decimal("0.00")
        payer_user_id = award.recycler_user_id
        payee_user_id = award.seller_user_id
        payer_user = db.get(User, payer_user_id)
        payee_user = db.get(User, payee_user_id)
        payer_role = (
            payer_user.role if payer_user is not None else UserRole.recycler.value
        )
        payee_role = (
            payee_user.role if payee_user is not None else UserRole.kabadiwala.value
        )

    order_reference = f"KS-PAY-{uuid.uuid4().hex[:10].upper()}"
    checkout_payload: Dict[str, Any] = {}

    if payload.payment_method in {"cash", "direct_upi"}:
        ext_ref = (payload.external_reference or "").strip() or None
        if payload.payment_method == "direct_upi" and (not ext_ref or len(ext_ref) < 6):
            raise HTTPException(
                status_code=400,
                detail="Direct UPI / Bank Transfer requires a UTR or transaction reference (min 6 chars).",
            )
        order = PaymentGatewayOrder(
            order_reference=order_reference,
            settlement_type=payload.settlement_type,
            transaction_id=payload.transaction_id,
            auction_award_id=payload.auction_award_id,
            payer_user_id=payer_user_id,
            payee_user_id=payee_user_id,
            payer_role=payer_role,
            payee_role=payee_role,
            payment_method=payload.payment_method,
            provider="direct_manual",
            provider_mode="manual",
            amount_inr=order_amount,
            paid_amount_inr=Decimal("0.00"),
            currency="INR",
            payment_status="manually_reported",
            signature_verification_status="not_applicable",
            payer_claimed_reference=ext_ref,
            external_transaction_reference=ext_ref,
            is_partial=is_partial,
            notes=payload.notes.strip() if payload.notes else None,
            initiated_by_user_id=current_user.id,
            initiated_at=now,
            created_at=now,
            updated_at=now,
        )
        db.add(order)
        if payload.settlement_type == "pickup_transaction" and payload.transaction_id:
            tx = db.get(TransactionRecord, payload.transaction_id)
            if tx:
                tx.payment_status = "manually_reported"
                tx.payment_mode = payload.payment_method
                tx.external_payment_reference = ext_ref
                tx.gateway_order_reference = order_reference
                tx.payment_initiated_at = now
                tx.payment_reported_by_user_id = current_user.id

        notify_user(
            db,
            user_id=payee_user_id,
            event_type="payment.manually_reported",
            title="Payment reported — please confirm receipt",
            body=(
                f"Payer reported {payload.payment_method.replace('_', ' ')} settlement of "
                f"INR {order_amount:.2f} ({order_reference}). Confirm only after verifying receipt."
            ),
            category="payment",
            resource_type="payment_gateway_order",
            resource_id=order.id,
            priority="high",
            dedup_key=f"payment.manually_reported:{order.order_reference}",
        )
    else:
        gateway = get_payment_gateway_provider()
        try:
            provider_result = gateway.create_direct_order(
                order_reference=order_reference,
                amount_inr=order_amount,
                currency="INR",
                payer_user_id=payer_user_id,
                payee_user_id=payee_user_id,
                settlement_type=payload.settlement_type,
                notes=payload.notes,
            )
        except RuntimeError as exc:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail=str(exc),
            ) from exc

        checkout_payload = provider_result.checkout_payload
        order = PaymentGatewayOrder(
            order_reference=order_reference,
            settlement_type=payload.settlement_type,
            transaction_id=payload.transaction_id,
            auction_award_id=payload.auction_award_id,
            payer_user_id=payer_user_id,
            payee_user_id=payee_user_id,
            payer_role=payer_role,
            payee_role=payee_role,
            payment_method="digital_gateway",
            provider=provider_result.provider,
            provider_mode=provider_result.provider_mode,
            provider_order_id=provider_result.provider_order_id,
            amount_inr=order_amount,
            paid_amount_inr=Decimal("0.00"),
            currency="INR",
            payment_status="initiated",
            signature_verification_status="pending",
            is_partial=is_partial,
            notes=payload.notes.strip() if payload.notes else None,
            initiated_by_user_id=current_user.id,
            initiated_at=now,
            created_at=now,
            updated_at=now,
        )
        db.add(order)
        if payload.settlement_type == "pickup_transaction" and payload.transaction_id:
            tx = db.get(TransactionRecord, payload.transaction_id)
            if tx:
                tx.payment_status = "initiated"
                tx.payment_mode = "digital_gateway"
                tx.gateway_order_reference = order_reference
                tx.payment_initiated_at = now
                tx.payment_reported_by_user_id = current_user.id

        notify_user(
            db,
            user_id=payee_user_id,
            event_type="payment.initiated",
            title="Digital payment initiated",
            body=f"Payment order {order_reference} for INR {order_amount:.2f} has been initiated.",
            category="payment",
            resource_type="payment_gateway_order",
            resource_id=order.id,
            priority="normal",
            dedup_key=f"payment.initiated:{order.order_reference}",
        )

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="payment.order_initiated",
            resource_type="payment_gateway_order",
            resource_id=order.order_reference,
            detail=f"type={payload.settlement_type};method={payload.payment_method};amount={order_amount}",
        )
    )
    db.commit()
    db.refresh(order)
    return _serialize_order(db, order, checkout_payload=checkout_payload)


def verify_gateway_checkout(
    db: Session,
    order_id: str,
    current_user: User,
    payload: PaymentGatewayVerifyRequest,
) -> PaymentOrderOut:
    """Server-side cryptographic signature + amount/currency + ownership verification."""
    now = _utcnow()
    order = db.scalar(
        with_row_lock(
            select(PaymentGatewayOrder).where(PaymentGatewayOrder.id == order_id), db
        )
    )
    if not order:
        raise HTTPException(status_code=404, detail="Payment order not found.")
    if current_user.role != UserRole.admin.value and current_user.id != order.payer_user_id:
        raise HTTPException(
            status_code=403,
            detail="Only the order payer or Admin may submit gateway verification.",
        )
    if order.payment_method != "digital_gateway":
        raise HTTPException(
            status_code=400,
            detail="Signature verification applies only to digital gateway orders.",
        )
    if order.payment_status in FINALIZED_ORDER_STATUSES:
        raise HTTPException(
            status_code=409,
            detail="Payment order has already been verified and settled.",
        )
    if (order.currency or "").upper() != (payload.currency or "").strip().upper():
        order.signature_verification_status = "invalid_signature"
        order.payment_status = "failed"
        order.failure_reason = "Currency mismatch during gateway verification."
        db.commit()
        raise HTTPException(status_code=400, detail="Currency mismatch.")

    if payload.paid_amount_inr is not None and _q_money(payload.paid_amount_inr) != _q_money(order.amount_inr):
        order.signature_verification_status = "invalid_signature"
        order.payment_status = "failed"
        order.failure_reason = "Paid amount mismatch against server order."
        db.commit()
        raise HTTPException(
            status_code=400,
            detail="Paid amount does not match server order amount.",
        )
    if (order.provider_order_id or "") != payload.provider_order_id.strip():
        order.signature_verification_status = "invalid_signature"
        order.payment_status = "failed"
        order.failure_reason = "Provider order ID mismatch."
        db.commit()
        raise HTTPException(status_code=400, detail="Provider order ID mismatch.")

    provider = get_payment_gateway_provider(order.provider)
    sig_ok = provider.verify_checkout_signature(
        provider_order_id=payload.provider_order_id.strip(),
        provider_payment_id=payload.provider_payment_id.strip(),
        provider_signature=payload.provider_signature.strip(),
    )
    if not sig_ok:
        order.signature_verification_status = "invalid_signature"
        order.payment_status = "failed"
        order.failure_reason = "Cryptographic checkout signature verification failed."
        db.add(
            AuditLog(
                actor_user_id=current_user.id,
                action="payment.invalid_signature",
                resource_type="payment_gateway_order",
                resource_id=order.order_reference,
                detail="checkout verification failed",
            )
        )
        if order.payer_user_id:
            notify_user(
                db,
                user_id=order.payer_user_id,
                event_type="payment.failed",
                title="Payment verification failed",
                body=f"Signature verification failed for order {order.order_reference}.",
                category="payment",
                resource_type="payment_gateway_order",
                resource_id=order.id,
                priority="high",
                dedup_key=f"payment.failed:{order.id}:{order.payment_status}",
            )
        db.commit()
        raise HTTPException(
            status_code=400,
            detail="Gateway signature verification failed.",
        )

    order.provider_payment_id = payload.provider_payment_id.strip()
    order.external_transaction_reference = payload.provider_payment_id.strip()
    _apply_verified_settlement(
        db,
        order,
        paid_amount=_q_money(order.amount_inr),
        actor_user_id=current_user.id,
        now=now,
        is_gateway_verified=True,
    )
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="payment.gateway_verified",
            resource_type="payment_gateway_order",
            resource_id=order.order_reference,
            detail=f"provider={order.provider};payment_id={order.provider_payment_id}",
        )
    )
    db.commit()
    db.refresh(order)
    return _serialize_order(db, order)


def execute_sandbox_checkout_action(
    db: Session,
    order_id: str,
    current_user: User,
    payload: SandboxCheckoutActionRequest,
) -> PaymentOrderOut:
    """Simulates sandbox gateway provider response cleanly on the backend without leaking secrets."""
    if settings.ENVIRONMENT.strip().lower() == "production" or (
        settings.PAYMENT_PROVIDER_MODE or "sandbox"
    ).strip().lower() != "sandbox":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Sandbox checkout simulator is disabled outside sandbox mode.",
        )

    now = _utcnow()
    order = db.scalar(
        with_row_lock(
            select(PaymentGatewayOrder).where(PaymentGatewayOrder.id == order_id), db
        )
    )
    if not order:
        raise HTTPException(status_code=404, detail="Payment order not found.")
    if current_user.role != UserRole.admin.value and current_user.id != order.payer_user_id:
        raise HTTPException(status_code=403, detail="Only payer or Admin may run sandbox checkout.")
    if order.provider != "sandbox_gateway" or order.provider_mode != "sandbox":
        raise HTTPException(status_code=400, detail="Order is not a sandbox gateway order.")
    if order.payment_status in FINALIZED_ORDER_STATUSES:
        raise HTTPException(status_code=409, detail="Payment order is already settled.")

    if payload.outcome == "paid":
        sbx_payment_id = f"pay_sbx_{uuid.uuid4().hex[:14]}"
        sig = compute_sandbox_checkout_signature(
            order.provider_order_id or "", sbx_payment_id
        )
        return verify_gateway_checkout(
            db,
            order_id,
            current_user,
            PaymentGatewayVerifyRequest(
                provider_order_id=order.provider_order_id or "",
                provider_payment_id=sbx_payment_id,
                provider_signature=sig,
                paid_amount_inr=order.amount_inr,
                currency=order.currency,
            ),
        )

    if payload.outcome == "pending":
        order.payment_status = "pending"
        if order.transaction_id:
            tx = db.get(TransactionRecord, order.transaction_id)
            if tx:
                tx.payment_status = "pending"
        if order.payee_user_id:
            notify_user(
                db,
                user_id=order.payee_user_id,
                event_type="payment.pending",
                title="Payment pending",
                body=f"Payment order {order.order_reference} is pending gateway confirmation.",
                category="payment",
                resource_type="payment_gateway_order",
                resource_id=order.id,
                priority="normal",
                dedup_key=f"payment.pending:{order.id}",
            )
    elif payload.outcome == "cancelled":
        order.payment_status = "cancelled"
        order.failure_reason = payload.failure_reason or "Cancelled by payer in sandbox checkout."
        if order.transaction_id:
            tx = db.get(TransactionRecord, order.transaction_id)
            if tx:
                tx.payment_status = "cancelled"
    else:
        order.payment_status = "failed"
        order.failure_reason = payload.failure_reason or "Simulated sandbox payment failure."
        if order.transaction_id:
            tx = db.get(TransactionRecord, order.transaction_id)
            if tx:
                tx.payment_status = "failed"
        if order.payer_user_id:
            notify_user(
                db,
                user_id=order.payer_user_id,
                event_type="payment.failed",
                title="Payment failed — retry available",
                body=f"Order {order.order_reference} failed ({order.failure_reason}).",
                category="payment",
                resource_type="payment_gateway_order",
                resource_id=order.id,
                priority="high",
                dedup_key=f"payment.failed:{order.id}:{order.payment_status}",
            )

    db.commit()
    db.refresh(order)
    return _serialize_order(db, order)


def confirm_manual_payment(
    db: Session,
    order_id: str,
    current_user: User,
    payload: PaymentManualConfirmRequest,
) -> PaymentOrderOut:
    """Payee (or Admin) confirms actual receipt of reported cash or direct UPI payment."""
    now = _utcnow()
    order = db.scalar(
        with_row_lock(
            select(PaymentGatewayOrder).where(PaymentGatewayOrder.id == order_id), db
        )
    )
    if not order:
        raise HTTPException(status_code=404, detail="Payment order not found.")
    if current_user.role != UserRole.admin.value and current_user.id != order.payee_user_id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the payee receiving the funds or Admin may confirm manual receipt.",
        )
    if order.payment_method == "digital_gateway":
        raise HTTPException(
            status_code=400,
            detail="Digital gateway orders require cryptographic verification, not manual confirmation.",
        )
    if order.payment_status != "manually_reported":
        raise HTTPException(
            status_code=409,
            detail=f"Cannot confirm order in '{order.payment_status}' state.",
        )

    if payload.external_reference and payload.external_reference.strip():
        order.external_transaction_reference = payload.external_reference.strip()
    if payload.notes and payload.notes.strip():
        order.notes = payload.notes.strip()

    _apply_verified_settlement(
        db,
        order,
        paid_amount=_q_money(order.amount_inr),
        actor_user_id=current_user.id,
        now=now,
        is_gateway_verified=False,
    )
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="payment.manual_confirmed",
            resource_type="payment_gateway_order",
            resource_id=order.order_reference,
            detail=f"method={order.payment_method};amount={order.amount_inr}",
        )
    )
    db.commit()
    db.refresh(order)
    return _serialize_order(db, order)


def process_webhook_event(
    db: Session,
    *,
    provider_name: str,
    raw_body: bytes,
    signature_header: Optional[str],
    event_id_header: Optional[str],
) -> PaymentWebhookProcessOut:
    """Verifies webhook signature on raw bytes, enforces idempotency, and prevents replay/double settlement."""
    now = _utcnow()
    payload_hash = hashlib.sha256(raw_body).hexdigest()
    try:
        parsed: Dict[str, Any] = json.loads(raw_body.decode("utf-8"))
    except Exception as exc:
        raise HTTPException(status_code=400, detail="Invalid webhook JSON payload.") from exc

    provider_event_id = (
        event_id_header
        or str(parsed.get("event_id") or parsed.get("id") or "")
    ).strip()
    event_type = str(parsed.get("event") or parsed.get("event_type") or "payment.captured").strip()
    if not provider_event_id:
        raise HTTPException(status_code=400, detail="Missing provider event ID for webhook idempotency.")

    existing = (
        db.query(PaymentWebhookEvent)
        .filter(
            PaymentWebhookEvent.provider == provider_name,
            PaymentWebhookEvent.provider_event_id == provider_event_id,
        )
        .first()
    )
    if existing is not None:
        return PaymentWebhookProcessOut(
            status="duplicate_ignored",
            provider=provider_name,
            provider_event_id=provider_event_id,
            order_reference=None,
            payment_status=None,
        )

    provider = get_payment_gateway_provider(provider_name)
    sig_valid = provider.verify_webhook_signature(
        raw_body=raw_body,
        signature_header=signature_header,
    )
    if not sig_valid:
        db.add(
            PaymentWebhookEvent(
                provider=provider_name,
                provider_event_id=provider_event_id,
                event_type=event_type,
                payload_hash=payload_hash,
                signature_valid=False,
                processing_status="rejected_invalid_signature",
                processed_at=now,
                error_message="Webhook signature verification failed.",
                created_at=now,
            )
        )
        db.commit()
        raise HTTPException(
            status_code=400,
            detail="Invalid payment webhook signature.",
        )

    provider_order_id = str(parsed.get("provider_order_id") or "").strip()
    provider_payment_id = str(parsed.get("provider_payment_id") or "").strip()
    if not provider_order_id and isinstance(parsed.get("payload"), dict):
        entity = (
            parsed["payload"].get("payment", {}).get("entity", {})
            if isinstance(parsed["payload"].get("payment"), dict)
            else {}
        )
        provider_order_id = str(entity.get("order_id") or "").strip()
        provider_payment_id = str(entity.get("id") or provider_payment_id).strip()
        webhook_currency = str(entity.get("currency") or parsed.get("currency") or "INR").strip().upper()
        raw_paise = entity.get("amount")
        webhook_amount = (
            _q_money(Decimal(str(raw_paise)) / Decimal("100"))
            if raw_paise is not None
            else None
        )
    else:
        webhook_currency = str(parsed.get("currency") or "INR").strip().upper()
        raw_inr = parsed.get("amount_inr")
        webhook_amount = _q_money(Decimal(str(raw_inr))) if raw_inr is not None else None

    order = (
        db.scalar(
            with_row_lock(
                select(PaymentGatewayOrder).where(
                    PaymentGatewayOrder.provider_order_id == provider_order_id
                ),
                db,
            )
        )
        if provider_order_id
        else None
    )
    if not order:
        db.add(
            PaymentWebhookEvent(
                provider=provider_name,
                provider_event_id=provider_event_id,
                event_type=event_type,
                payload_hash=payload_hash,
                signature_valid=True,
                processing_status="failed",
                processed_at=now,
                error_message="Matching payment order not found.",
                created_at=now,
            )
        )
        db.commit()
        raise HTTPException(status_code=404, detail="Payment order for webhook not found.")

    if order.payment_status in FINALIZED_ORDER_STATUSES:
        db.add(
            PaymentWebhookEvent(
                provider=provider_name,
                provider_event_id=provider_event_id,
                event_type=event_type,
                order_id=order.id,
                payload_hash=payload_hash,
                signature_valid=True,
                processing_status="duplicate_ignored",
                processed_at=now,
                error_message="Order already settled prior to webhook.",
                created_at=now,
            )
        )
        db.commit()
        return PaymentWebhookProcessOut(
            status="duplicate_ignored",
            provider=provider_name,
            provider_event_id=provider_event_id,
            order_reference=order.order_reference,
            payment_status=order.payment_status,
        )

    if webhook_currency != order.currency or (
        webhook_amount is not None and webhook_amount != _q_money(order.amount_inr)
    ):
        db.add(
            PaymentWebhookEvent(
                provider=provider_name,
                provider_event_id=provider_event_id,
                event_type=event_type,
                order_id=order.id,
                payload_hash=payload_hash,
                signature_valid=True,
                processing_status="failed",
                processed_at=now,
                error_message="Amount or currency mismatch on webhook.",
                created_at=now,
            )
        )
        db.commit()
        raise HTTPException(status_code=400, detail="Webhook amount or currency mismatch.")

    if "failed" in event_type.lower():
        order.payment_status = "failed"
        order.failure_reason = str(parsed.get("reason") or "Gateway reported payment failure.")
        if order.transaction_id:
            tx = db.get(TransactionRecord, order.transaction_id)
            if tx:
                tx.payment_status = "failed"
        if order.payer_user_id:
            notify_user(
                db,
                user_id=order.payer_user_id,
                event_type="payment.failed",
                title="Payment failed",
                body=f"Payment order {order.order_reference} failed ({order.failure_reason}).",
                category="payment",
                resource_type="payment_gateway_order",
                resource_id=order.id,
                priority="high",
                dedup_key=f"payment.failed:{order.id}:webhook",
            )
    else:
        if provider_payment_id:
            order.provider_payment_id = provider_payment_id
            order.external_transaction_reference = provider_payment_id
        _apply_verified_settlement(
            db,
            order,
            paid_amount=_q_money(order.amount_inr),
            actor_user_id=order.payer_user_id,
            now=now,
            is_gateway_verified=True,
        )

    db.add(
        PaymentWebhookEvent(
            provider=provider_name,
            provider_event_id=provider_event_id,
            event_type=event_type,
            order_id=order.id,
            payload_hash=payload_hash,
            signature_valid=True,
            processing_status="processed",
            processed_at=now,
            created_at=now,
        )
    )
    db.commit()
    db.refresh(order)
    return PaymentWebhookProcessOut(
        status="processed",
        provider=provider_name,
        provider_event_id=provider_event_id,
        order_reference=order.order_reference,
        payment_status=order.payment_status,
    )


def list_my_payment_orders(
    db: Session,
    current_user: User,
    *,
    settlement_type: Optional[str] = None,
    payment_status: Optional[str] = None,
    limit: int = 50,
) -> List[PaymentOrderOut]:
    query = db.query(PaymentGatewayOrder)
    if current_user.role != UserRole.admin.value:
        query = query.filter(
            or_(
                PaymentGatewayOrder.payer_user_id == current_user.id,
                PaymentGatewayOrder.payee_user_id == current_user.id,
            )
        )
    if settlement_type:
        query = query.filter(PaymentGatewayOrder.settlement_type == settlement_type)
    if payment_status:
        query = query.filter(PaymentGatewayOrder.payment_status == payment_status)
    rows = query.order_by(desc(PaymentGatewayOrder.created_at)).limit(min(max(limit, 1), 200)).all()
    return [_serialize_order(db, row) for row in rows]


def get_payment_order_detail(
    db: Session,
    order_id: str,
    current_user: User,
) -> PaymentOrderOut:
    order = db.get(PaymentGatewayOrder, order_id)
    if not order:
        raise HTTPException(status_code=404, detail="Payment order not found.")
    if current_user.role != UserRole.admin.value and current_user.id not in {
        order.payer_user_id,
        order.payee_user_id,
    }:
        raise HTTPException(status_code=403, detail="Not authorized to view this payment order.")
    return _serialize_order(db, order)


def get_admin_payments_overview(
    db: Session,
    current_user: User,
    *,
    status_filter: Optional[str] = None,
    q: Optional[str] = None,
    limit: int = 100,
) -> AdminPaymentOverviewOut:
    if current_user.role != UserRole.admin.value:
        raise HTTPException(status_code=403, detail="Admin role required.")

    all_rows = db.query(PaymentGatewayOrder).order_by(desc(PaymentGatewayOrder.created_at)).all()
    pending_count = sum(
        1 for r in all_rows if r.payment_status in {"created", "initiated", "pending"}
    )
    failed_count = sum(1 for r in all_rows if r.payment_status == "failed")
    manually_reported_count = sum(
        1 for r in all_rows if r.payment_status == "manually_reported"
    )
    verified_or_confirmed_count = sum(
        1 for r in all_rows if r.payment_status in FINALIZED_ORDER_STATUSES
    )
    disputed_count = sum(1 for r in all_rows if r.dispute_flag)

    filtered = all_rows
    if status_filter and status_filter.strip():
        st = status_filter.strip().lower()
        if st == "disputed":
            filtered = [r for r in filtered if r.dispute_flag]
        else:
            filtered = [r for r in filtered if r.payment_status == st]
    if q and q.strip():
        needle = q.strip().lower()
        filtered = [
            r
            for r in filtered
            if needle in r.order_reference.lower()
            or needle in (r.external_transaction_reference or "").lower()
            or needle in (r.provider_payment_id or "").lower()
        ]

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="admin.payments_overview_viewed",
            resource_type="payment_gateway_order",
            resource_id=None,
            detail=f"status={status_filter or 'all'};q={(q or '')[:50]}",
        )
    )
    db.commit()

    return AdminPaymentOverviewOut(
        total_orders=len(all_rows),
        pending_count=pending_count,
        failed_count=failed_count,
        manually_reported_count=manually_reported_count,
        verified_or_confirmed_count=verified_or_confirmed_count,
        disputed_count=disputed_count,
        orders=[_serialize_order(db, r) for r in filtered[: min(max(limit, 1), 200)]],
    )


def cancel_payment_order(
    db: Session,
    order_id: str,
    current_user: User,
    reason: Optional[str] = None,
) -> PaymentOrderOut:
    """Cancels an unsettled payment order cleanly so payer can retry or change method."""
    order = db.scalar(
        with_row_lock(
            select(PaymentGatewayOrder).where(PaymentGatewayOrder.id == order_id), db
        )
    )
    if not order:
        raise HTTPException(status_code=404, detail="Payment order not found.")
    if current_user.role != UserRole.admin.value and current_user.id != order.payer_user_id:
        raise HTTPException(status_code=403, detail="Only payer or Admin can cancel this order.")
    if order.payment_status in FINALIZED_ORDER_STATUSES or order.payment_status == "refunded":
        raise HTTPException(status_code=409, detail="Settled or refunded orders cannot be cancelled.")

    order.payment_status = "cancelled"
    order.failure_reason = (reason or "Cancelled by payer.").strip()
    if order.transaction_id:
        tx = db.get(TransactionRecord, order.transaction_id)
        if tx and (tx.payment_status or "").lower() != "confirmed":
            tx.payment_status = "cancelled"
    db.commit()
    db.refresh(order)
    return _serialize_order(db, order)


def admin_mark_refunded(
    db: Session,
    order_id: str,
    admin_user: User,
    reason: Optional[str] = None,
) -> PaymentOrderOut:
    """Admin-only audited refund transition for a settled order."""
    if admin_user.role != UserRole.admin.value:
        raise HTTPException(status_code=403, detail="Admin role required for refund recording.")
    order = db.scalar(
        with_row_lock(
            select(PaymentGatewayOrder).where(PaymentGatewayOrder.id == order_id), db
        )
    )
    if not order:
        raise HTTPException(status_code=404, detail="Payment order not found.")
    if order.payment_status not in FINALIZED_ORDER_STATUSES:
        raise HTTPException(status_code=409, detail="Only settled orders may be marked refunded.")

    order.payment_status = "refunded"
    order.dispute_flag = True
    order.failure_reason = (reason or "Refund processed by Admin.").strip()
    if order.transaction_id:
        tx = db.get(TransactionRecord, order.transaction_id)
        if tx:
            tx.payment_status = "refunded"

    for uid in {u for u in (order.payer_user_id, order.payee_user_id) if u}:
        notify_user(
            db,
            user_id=uid,
            event_type="payment.refunded",
            title=f"Payment marked refunded ({order.order_reference})",
            body=f"Settlement {order.order_reference} has been marked refunded ({order.failure_reason}).",
            category="payment",
            resource_type="payment_gateway_order",
            resource_id=order.id,
            priority="high",
            dedup_key=f"payment.refunded:{order.id}:{uid}",
        )
    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="payment.refunded",
            resource_type="payment_gateway_order",
            resource_id=order.order_reference,
            detail=order.failure_reason,
        )
    )
    db.commit()
    db.refresh(order)
    return _serialize_order(db, order)
