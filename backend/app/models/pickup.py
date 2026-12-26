"""SQLAlchemy ORM models for Kabadiwala Pickups and Financial Transactions."""

from __future__ import annotations

import enum
import uuid
from datetime import datetime, timezone
from typing import Optional

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    DateTime,
    Float,
    ForeignKey,
    String,
    Text,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.session import Base


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _uuid_str() -> str:
    return str(uuid.uuid4())


class PickupStatus(str, enum.Enum):
    """Canonical lifecycle statuses for Kabadiwala pickup requests."""

    requested = "requested"
    assigned = "assigned"
    accepted = "accepted"
    scheduled = "scheduled"
    in_progress = "in_progress"
    collected = "collected"
    completed = "completed"
    cancelled = "cancelled"
    rejected = "rejected"


class PickupRequest(Base):
    """Pickup request connecting a household waste listing to a Kabadiwala."""

    __tablename__ = "pickup_requests"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    listing_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("waste_listings.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    household_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    kabadiwala_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    scheduled_window: Mapped[Optional[str]] = mapped_column(String(100), nullable=True)
    pickup_notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    status: Mapped[str] = mapped_column(
        String(32),
        nullable=False,
        default=PickupStatus.requested.value,
        index=True,
    )
    actual_weight_kg: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    agreed_rate_per_kg: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    total_payout_inr: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    collector_notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    scheduled_for: Mapped[Optional[str]] = mapped_column(String(100), nullable=True)
    household_handover_confirmed: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False
    )
    collector_handover_confirmed: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False
    )
    last_actor_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    assigned_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    accepted_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    scheduled_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    started_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    collected_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    handover_confirmed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )
    completed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    listing = relationship("WasteListing", foreign_keys=[listing_id])
    transaction = relationship(
        "TransactionRecord",
        back_populates="pickup",
        uselist=False,
        cascade="all, delete-orphan",
    )
    status_history = relationship(
        "PickupStatusHistory",
        back_populates="pickup",
        order_by="PickupStatusHistory.created_at.asc()",
        cascade="all, delete-orphan",
    )

    __table_args__ = (
        CheckConstraint(
            "status IN ('requested', 'assigned', 'accepted', 'scheduled', "
            "'in_progress', 'collected', 'completed', 'cancelled', 'rejected')",
            name="ck_pickup_requests_valid_status",
        ),
        CheckConstraint(
            "actual_weight_kg IS NULL OR actual_weight_kg > 0",
            name="ck_pickup_requests_positive_weight",
        ),
    )


class PickupStatusHistory(Base):
    """Immutable timestamp & actor trail for every pickup status transition."""

    __tablename__ = "pickup_status_history"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    pickup_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("pickup_requests.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    from_status: Mapped[Optional[str]] = mapped_column(String(32), nullable=True)
    to_status: Mapped[str] = mapped_column(String(32), nullable=False)
    actor_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )

    pickup = relationship("PickupRequest", back_populates="status_history")


class TransactionRecord(Base):
    """Persisted financial settlement created upon verified pickup collection."""

    __tablename__ = "transactions"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    pickup_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("pickup_requests.id", ondelete="CASCADE"),
        nullable=False,
        unique=True,
        index=True,
    )
    listing_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("waste_listings.id", ondelete="CASCADE"),
        nullable=False,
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
    material_category: Mapped[str] = mapped_column(String(64), nullable=False)
    verified_weight_kg: Mapped[float] = mapped_column(Float, nullable=False)
    rate_per_kg: Mapped[float] = mapped_column(Float, nullable=False)
    total_amount_inr: Mapped[float] = mapped_column(Float, nullable=False)
    payment_status: Mapped[str] = mapped_column(
        String(32), nullable=False, default="recorded"
    )
    payment_mode: Mapped[Optional[str]] = mapped_column(
        String(32), nullable=True
    )
    reference_code: Mapped[Optional[str]] = mapped_column(
        String(64), unique=True, nullable=True
    )
    external_payment_reference: Mapped[Optional[str]] = mapped_column(
        String(120), nullable=True
    )
    gateway_order_reference: Mapped[Optional[str]] = mapped_column(
        String(64), nullable=True, index=True
    )
    payment_initiated_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    payment_verified_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    payment_reported_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    payment_confirmed_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )

    pickup = relationship("PickupRequest", back_populates="transaction")

    __table_args__ = (
        CheckConstraint(
            "verified_weight_kg > 0",
            name="ck_transactions_positive_weight",
        ),
        CheckConstraint(
            "rate_per_kg >= 0",
            name="ck_transactions_non_negative_rate",
        ),
        CheckConstraint(
            "total_amount_inr >= 0",
            name="ck_transactions_non_negative_amount",
        ),
    )
