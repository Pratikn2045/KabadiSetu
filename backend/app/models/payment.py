"""ORM models for Direct Payment Gateway Orders, Webhook Events, and Digital Receipts."""

from __future__ import annotations

import uuid
from datetime import datetime, timezone
from decimal import Decimal
from typing import Optional

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    DateTime,
    ForeignKey,
    Index,
    Numeric,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.db.session import Base


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _uuid_str() -> str:
    return str(uuid.uuid4())


class PaymentGatewayOrder(Base):
    """Payer-to-payee direct payment order linked to a pickup transaction or auction award."""

    __tablename__ = "payment_gateway_orders"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    order_reference: Mapped[str] = mapped_column(
        String(64), unique=True, nullable=False, index=True
    )
    settlement_type: Mapped[str] = mapped_column(
        String(32), nullable=False, index=True
    )  # pickup_transaction | auction_award
    transaction_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("transactions.id", ondelete="CASCADE"),
        nullable=True,
        index=True,
    )
    auction_award_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("auction_awards.id", ondelete="CASCADE"),
        nullable=True,
        index=True,
    )
    payer_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    payee_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    payer_role: Mapped[str] = mapped_column(String(24), nullable=False)
    payee_role: Mapped[str] = mapped_column(String(24), nullable=False)
    payment_method: Mapped[str] = mapped_column(
        String(32), nullable=False
    )  # cash | direct_upi | digital_gateway
    provider: Mapped[str] = mapped_column(
        String(40), nullable=False
    )  # sandbox_gateway | razorpay_route | direct_manual
    provider_mode: Mapped[str] = mapped_column(
        String(24), nullable=False, default="sandbox"
    )  # sandbox | production | manual
    provider_order_id: Mapped[Optional[str]] = mapped_column(
        String(120), nullable=True, index=True
    )
    provider_payment_id: Mapped[Optional[str]] = mapped_column(
        String(120), nullable=True, index=True
    )
    amount_inr: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    paid_amount_inr: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, default=Decimal("0.00")
    )
    currency: Mapped[str] = mapped_column(String(8), nullable=False, default="INR")
    payment_status: Mapped[str] = mapped_column(
        String(32), nullable=False, default="created", index=True
    )
    signature_verification_status: Mapped[str] = mapped_column(
        String(32), nullable=False, default="not_applicable"
    )  # not_applicable | pending | verified | invalid_signature
    external_transaction_reference: Mapped[Optional[str]] = mapped_column(
        String(120), nullable=True
    )
    payer_claimed_reference: Mapped[Optional[str]] = mapped_column(
        String(120), nullable=True
    )
    is_partial: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    dispute_flag: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    failure_reason: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    initiated_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    confirmed_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, index=True
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )
    initiated_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    verified_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    counterparty_confirmed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    __table_args__ = (
        CheckConstraint(
            "settlement_type IN ('pickup_transaction', 'auction_award')",
            name="ck_payment_orders_settlement_type",
        ),
        CheckConstraint(
            "(settlement_type = 'pickup_transaction' AND transaction_id IS NOT NULL AND auction_award_id IS NULL) "
            "OR (settlement_type = 'auction_award' AND auction_award_id IS NOT NULL AND transaction_id IS NULL)",
            name="ck_payment_orders_target_xor",
        ),
        CheckConstraint(
            "payment_method IN ('cash', 'direct_upi', 'digital_gateway')",
            name="ck_payment_orders_method",
        ),
        CheckConstraint(
            "payment_status IN ('created', 'initiated', 'pending', 'partially_paid', "
            "'paid', 'verified', 'failed', 'cancelled', 'refunded', 'manually_reported', "
            "'counterparty_confirmed')",
            name="ck_payment_orders_status",
        ),
        CheckConstraint(
            "signature_verification_status IN ('not_applicable', 'pending', 'verified', 'invalid_signature')",
            name="ck_payment_orders_sig_status",
        ),
        CheckConstraint("amount_inr > 0", name="ck_payment_orders_positive_amount"),
        CheckConstraint(
            "paid_amount_inr >= 0 AND paid_amount_inr <= amount_inr",
            name="ck_payment_orders_valid_paid_amount",
        ),
        CheckConstraint("currency = 'INR'", name="ck_payment_orders_currency_inr"),
        Index(
            "ix_payment_orders_payer_status",
            "payer_user_id",
            "payment_status",
        ),
        Index(
            "ix_payment_orders_payee_status",
            "payee_user_id",
            "payment_status",
        ),
    )


class PaymentWebhookEvent(Base):
    """Idempotent audit log of inbound payment gateway webhooks."""

    __tablename__ = "payment_webhook_events"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    provider: Mapped[str] = mapped_column(String(40), nullable=False, index=True)
    provider_event_id: Mapped[str] = mapped_column(
        String(160), nullable=False, index=True
    )
    event_type: Mapped[str] = mapped_column(String(80), nullable=False)
    order_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("payment_gateway_orders.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    payload_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    signature_valid: Mapped[bool] = mapped_column(Boolean, nullable=False)
    processing_status: Mapped[str] = mapped_column(
        String(40), nullable=False, default="processed"
    )
    processed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    error_message: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, index=True
    )

    __table_args__ = (
        UniqueConstraint(
            "provider",
            "provider_event_id",
            name="uq_payment_webhook_provider_event",
        ),
        CheckConstraint(
            "processing_status IN ('processed', 'duplicate_ignored', 'rejected_invalid_signature', 'failed')",
            name="ck_payment_webhook_processing_status",
        ),
    )


class DigitalReceipt(Base):
    """Immutable, server-signed point-in-time snapshot receipt for pickup/weighment/estimate/payment."""

    __tablename__ = "digital_receipts"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    receipt_code: Mapped[str] = mapped_column(
        String(64), unique=True, nullable=False, index=True
    )
    receipt_type: Mapped[str] = mapped_column(
        String(32), nullable=False, index=True
    )  # pickup | weighment | valuation_estimate | payment
    issuer_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    counterparty_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    pickup_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("pickup_requests.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    transaction_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("transactions.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    auction_award_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("auction_awards.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    payment_order_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("payment_gateway_orders.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    gateway_payment_reference: Mapped[Optional[str]] = mapped_column(
        String(120), nullable=True
    )
    material_description: Mapped[str] = mapped_column(String(200), nullable=False)
    weight_kg: Mapped[Optional[Decimal]] = mapped_column(Numeric(12, 3), nullable=True)
    agreed_rate_inr: Mapped[Optional[Decimal]] = mapped_column(
        Numeric(12, 2), nullable=True
    )
    amount_inr: Mapped[Optional[Decimal]] = mapped_column(Numeric(12, 2), nullable=True)
    currency: Mapped[str] = mapped_column(String(8), nullable=False, default="INR")
    payment_mode: Mapped[Optional[str]] = mapped_column(String(32), nullable=True)
    estimate_only: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    disclaimer: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)
    snapshot_json: Mapped[str] = mapped_column(Text, nullable=False)
    integrity_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    issued_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, index=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )

    __table_args__ = (
        CheckConstraint(
            "receipt_type IN ('pickup', 'weighment', 'valuation_estimate', 'payment')",
            name="ck_digital_receipts_type",
        ),
        CheckConstraint("currency = 'INR'", name="ck_digital_receipts_currency_inr"),
        CheckConstraint(
            "estimate_only = false OR receipt_type = 'valuation_estimate'",
            name="ck_digital_receipts_estimate_flag",
        ),
        Index(
            "ix_digital_receipts_type_issued",
            "receipt_type",
            "issued_at",
        ),
    )
