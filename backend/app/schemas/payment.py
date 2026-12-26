"""Pydantic schemas for Direct Payment Orders, Verification, Webhooks, and Digital Receipts."""

from __future__ import annotations

from datetime import datetime
from decimal import Decimal
from typing import Any, Dict, List, Literal, Optional

from pydantic import BaseModel, ConfigDict, Field, field_validator


PaymentMethodLiteral = Literal["cash", "direct_upi", "digital_gateway"]
SettlementTypeLiteral = Literal["pickup_transaction", "auction_award"]


class GatewayCapabilitiesOut(BaseModel):
    """Safe, non-secret gateway configuration & onboarding readiness status."""

    active_provider: str
    provider_mode: str
    sandbox_available: bool
    live_payouts_enabled: bool
    wallet_or_escrow_used: bool = False
    supported_methods: List[str]
    onboarding_requirements: List[str]
    blocking_reason: Optional[str] = None


class PaymentInitiateRequest(BaseModel):
    """Request by an authorized payer (Collector->Household or Recycler->Collector)."""

    settlement_type: SettlementTypeLiteral
    transaction_id: Optional[str] = Field(default=None, max_length=36)
    auction_award_id: Optional[str] = Field(default=None, max_length=36)
    payment_method: PaymentMethodLiteral
    amount_inr: Optional[Decimal] = Field(default=None, gt=0, le=Decimal("10000000.00"))
    currency: str = Field(default="INR", max_length=8)
    external_reference: Optional[str] = Field(default=None, max_length=120)
    notes: Optional[str] = Field(default=None, max_length=500)

    @field_validator("currency")
    @classmethod
    def _upper_inr(cls, value: str) -> str:
        cleaned = (value or "").strip().upper()
        if cleaned != "INR":
            raise ValueError("Only INR currency is supported.")
        return cleaned


class PaymentGatewayVerifyRequest(BaseModel):
    """Server-verified gateway callback payload (never trusts client-supplied verified flags)."""

    provider_order_id: str = Field(..., min_length=3, max_length=120)
    provider_payment_id: str = Field(..., min_length=3, max_length=120)
    provider_signature: str = Field(..., min_length=8, max_length=256)
    paid_amount_inr: Optional[Decimal] = Field(default=None, gt=0)
    currency: str = Field(default="INR", max_length=8)


class SandboxCheckoutActionRequest(BaseModel):
    """Explicit sandbox simulation action (disabled in production or live mode)."""

    outcome: Literal["paid", "failed", "pending", "cancelled"] = "paid"
    failure_reason: Optional[str] = Field(default=None, max_length=300)


class PaymentManualConfirmRequest(BaseModel):
    """Counterparty (or Admin) confirmation for cash or direct UPI reported payments."""

    external_reference: Optional[str] = Field(default=None, max_length=120)
    notes: Optional[str] = Field(default=None, max_length=500)


class PaymentOrderOut(BaseModel):
    """Serialized direct payer-to-payee payment order."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    order_reference: str
    settlement_type: str
    transaction_id: Optional[str] = None
    auction_award_id: Optional[str] = None
    payer_user_id: Optional[str] = None
    payee_user_id: Optional[str] = None
    payer_name: Optional[str] = None
    payee_name: Optional[str] = None
    payer_role: str
    payee_role: str
    payment_method: str
    provider: str
    provider_mode: str
    provider_order_id: Optional[str] = None
    provider_payment_id: Optional[str] = None
    amount_inr: float
    paid_amount_inr: float
    currency: str
    payment_status: str
    signature_verification_status: str
    external_transaction_reference: Optional[str] = None
    payer_claimed_reference: Optional[str] = None
    is_partial: bool = False
    dispute_flag: bool = False
    failure_reason: Optional[str] = None
    notes: Optional[str] = None
    checkout_payload: Dict[str, Any] = Field(default_factory=dict)
    created_at: datetime
    updated_at: datetime
    initiated_at: Optional[datetime] = None
    verified_at: Optional[datetime] = None
    counterparty_confirmed_at: Optional[datetime] = None


class PaymentWebhookProcessOut(BaseModel):
    """Result returned by webhook verification endpoint."""

    status: str
    provider: str
    provider_event_id: str
    order_reference: Optional[str] = None
    payment_status: Optional[str] = None


class AdminPaymentOverviewOut(BaseModel):
    """Admin operational payment metrics and searchable orders (zero secrets exposed)."""

    total_orders: int
    pending_count: int
    failed_count: int
    manually_reported_count: int
    verified_or_confirmed_count: int
    disputed_count: int
    orders: List[PaymentOrderOut] = Field(default_factory=list)


class ValuationEstimateReceiptRequest(BaseModel):
    """Request to freeze an estimate-only digital receipt from indicative calculation."""

    material_name: str = Field(..., min_length=2, max_length=120)
    weight_kg: Decimal = Field(..., gt=0, le=Decimal("100000.000"))
    indicative_rate_inr: Decimal = Field(..., ge=0, le=Decimal("100000.00"))
    estimated_amount_inr: Decimal = Field(..., ge=0, le=Decimal("100000000.00"))
    grade: Optional[str] = Field(default=None, max_length=60)
    city: Optional[str] = Field(default=None, max_length=80)
    notes: Optional[str] = Field(default=None, max_length=400)


class DigitalReceiptOut(BaseModel):
    """Serialized immutable digital receipt with live HMAC integrity result."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    receipt_code: str
    receipt_type: str
    issuer_user_id: Optional[str] = None
    counterparty_user_id: Optional[str] = None
    issuer_name: Optional[str] = None
    counterparty_name: Optional[str] = None
    pickup_id: Optional[str] = None
    transaction_id: Optional[str] = None
    auction_award_id: Optional[str] = None
    payment_order_id: Optional[str] = None
    gateway_payment_reference: Optional[str] = None
    material_description: str
    weight_kg: Optional[float] = None
    agreed_rate_inr: Optional[float] = None
    amount_inr: Optional[float] = None
    currency: str
    payment_mode: Optional[str] = None
    estimate_only: bool = False
    disclaimer: Optional[str] = None
    snapshot: Dict[str, Any] = Field(default_factory=dict)
    integrity_hash: str
    integrity_valid: bool = True
    issued_at: datetime
    created_at: datetime
