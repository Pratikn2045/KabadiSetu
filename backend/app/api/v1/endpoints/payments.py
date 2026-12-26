"""Direct Payment Gateway & Payer-to-Payee Settlement API (/api/v1/payments)."""

from __future__ import annotations

from typing import List, Optional

from fastapi import APIRouter, Body, Depends, Header, Query, Request
from sqlalchemy.orm import Session

from app.core.security import get_current_user, require_roles
from app.db.session import get_db
from app.models.user import User, UserRole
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
from app.services import payment_service

router = APIRouter()


@router.get("/capabilities", response_model=GatewayCapabilitiesOut)
def get_capabilities(
    current_user: User = Depends(get_current_user),
) -> GatewayCapabilitiesOut:
    """Returns non-secret gateway configuration & live activation status."""
    return payment_service.get_gateway_capabilities()


@router.get("/orders", response_model=List[PaymentOrderOut])
def list_my_orders(
    settlement_type: Optional[str] = Query(default=None),
    payment_status: Optional[str] = Query(default=None),
    limit: int = Query(default=50, ge=1, le=200),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[PaymentOrderOut]:
    """Lists payment orders where the caller is payer, payee, or admin."""
    return payment_service.list_my_payment_orders(
        db,
        current_user,
        settlement_type=settlement_type,
        payment_status=payment_status,
        limit=limit,
    )


@router.post("/orders", response_model=PaymentOrderOut, status_code=201)
def create_payment_order(
    payload: PaymentInitiateRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> PaymentOrderOut:
    """Initiates direct Collector->Household or Recycler->Collector payment."""
    return payment_service.initiate_payment(db, current_user, payload)


@router.get("/orders/{order_id}", response_model=PaymentOrderOut)
def get_order_detail(
    order_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> PaymentOrderOut:
    """Retrieves an authorized payment order."""
    return payment_service.get_payment_order_detail(db, order_id, current_user)


@router.post("/orders/{order_id}/verify", response_model=PaymentOrderOut)
def verify_gateway_order(
    order_id: str,
    payload: PaymentGatewayVerifyRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> PaymentOrderOut:
    """Verifies gateway payment signature & amount server-side before settling."""
    return payment_service.verify_gateway_checkout(db, order_id, current_user, payload)


@router.post("/orders/{order_id}/sandbox-checkout", response_model=PaymentOrderOut)
def run_sandbox_checkout(
    order_id: str,
    payload: SandboxCheckoutActionRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> PaymentOrderOut:
    """Executes server-side sandbox gateway outcome (disabled outside sandbox mode)."""
    return payment_service.execute_sandbox_checkout_action(
        db, order_id, current_user, payload
    )


@router.post("/orders/{order_id}/confirm-manual", response_model=PaymentOrderOut)
def confirm_manual_receipt(
    order_id: str,
    payload: PaymentManualConfirmRequest = Body(default=PaymentManualConfirmRequest()),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> PaymentOrderOut:
    """Payee confirmation of reported cash or direct UPI payment."""
    return payment_service.confirm_manual_payment(db, order_id, current_user, payload)


@router.post("/orders/{order_id}/cancel", response_model=PaymentOrderOut)
def cancel_order(
    order_id: str,
    reason: Optional[str] = Body(default=None, embed=True),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> PaymentOrderOut:
    """Cancels an unsettled payment order."""
    return payment_service.cancel_payment_order(db, order_id, current_user, reason=reason)


@router.post("/orders/{order_id}/refund", response_model=PaymentOrderOut)
def refund_order(
    order_id: str,
    reason: Optional[str] = Body(default=None, embed=True),
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> PaymentOrderOut:
    """Admin-audited refund status update."""
    return payment_service.admin_mark_refunded(db, order_id, admin_user, reason=reason)


@router.post("/webhooks/{provider}", response_model=PaymentWebhookProcessOut)
async def receive_payment_webhook(
    provider: str,
    request: Request,
    x_kabadi_signature: Optional[str] = Header(default=None),
    x_razorpay_signature: Optional[str] = Header(default=None),
    x_razorpay_event_id: Optional[str] = Header(default=None),
    db: Session = Depends(get_db),
) -> PaymentWebhookProcessOut:
    """Idempotent webhook endpoint verifying HMAC signatures over raw request bytes."""
    raw_body = await request.body()
    sig = x_razorpay_signature or x_kabadi_signature
    return payment_service.process_webhook_event(
        db,
        provider_name=provider,
        raw_body=raw_body,
        signature_header=sig,
        event_id_header=x_razorpay_event_id,
    )


@router.get("/admin/overview", response_model=AdminPaymentOverviewOut)
def admin_payments_overview(
    status_filter: Optional[str] = Query(default=None),
    q: Optional[str] = Query(default=None),
    limit: int = Query(default=100, ge=1, le=200),
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> AdminPaymentOverviewOut:
    """Audited Admin operational payment search & status monitor."""
    return payment_service.get_admin_payments_overview(
        db, admin_user, status_filter=status_filter, q=q, limit=limit
    )
