"""SQLAlchemy ORM models for Collector Livelihood & Business Management (Phase 1)."""

from __future__ import annotations

import uuid
from datetime import date, datetime, timezone
from decimal import Decimal
from typing import Optional

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    Date,
    DateTime,
    ForeignKey,
    Index,
    Numeric,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.session import Base


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _uuid_str() -> str:
    return str(uuid.uuid4())


class CollectorContact(Base):
    """Customer (scrap supplier) or buyer (mandi/recycler) managed by a collector."""

    __tablename__ = "collector_contacts"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    collector_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    contact_type: Mapped[str] = mapped_column(
        String(24), nullable=False, default="supplier", index=True
    )
    phone: Mapped[Optional[str]] = mapped_column(String(32), nullable=True)
    email: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)
    city: Mapped[Optional[str]] = mapped_column(String(100), nullable=True)
    area: Mapped[Optional[str]] = mapped_column(String(120), nullable=True)
    address: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)
    notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    linked_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    is_active: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    ledger_entries = relationship("CollectorLedgerEntry", back_populates="contact")

    __table_args__ = (
        CheckConstraint(
            "contact_type IN ('supplier', 'buyer', 'both')",
            name="ck_collector_contacts_valid_type",
        ),
        Index(
            "ix_collector_contacts_owner_type",
            "collector_user_id",
            "contact_type",
        ),
    )


class CollectorInventoryItem(Base):
    """Material stock lot held by an informal waste collector."""

    __tablename__ = "collector_inventory_items"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    collector_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    material_category: Mapped[str] = mapped_column(
        String(64), nullable=False, index=True
    )
    unit: Mapped[str] = mapped_column(String(16), nullable=False, default="kg")
    initial_quantity: Mapped[Decimal] = mapped_column(Numeric(12, 3), nullable=False)
    available_quantity: Mapped[Decimal] = mapped_column(Numeric(12, 3), nullable=False)
    acquisition_source: Mapped[str] = mapped_column(
        String(32), nullable=False, default="direct_purchase"
    )
    pickup_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("pickup_requests.id", ondelete="SET NULL"),
        nullable=True,
    )
    contact_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("collector_contacts.id", ondelete="SET NULL"),
        nullable=True,
    )
    acquired_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    contact = relationship("CollectorContact", foreign_keys=[contact_id])

    __table_args__ = (
        CheckConstraint(
            "initial_quantity > 0",
            name="ck_collector_inventory_positive_initial",
        ),
        CheckConstraint(
            "available_quantity >= 0",
            name="ck_collector_inventory_non_negative_available",
        ),
        CheckConstraint(
            "available_quantity <= initial_quantity",
            name="ck_collector_inventory_available_le_initial",
        ),
        CheckConstraint(
            "acquisition_source IN ('pickup', 'direct_purchase', 'opening_stock')",
            name="ck_collector_inventory_valid_source",
        ),
        UniqueConstraint("pickup_id", name="uq_collector_inventory_pickup_id"),
        Index(
            "ix_collector_inventory_owner_material",
            "collector_user_id",
            "material_category",
        ),
    )


class CollectorLedgerEntry(Base):
    """Collection purchase or scrap sale ledger entry with exact Decimal settlement."""

    __tablename__ = "collector_ledger_entries"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    collector_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    entry_type: Mapped[str] = mapped_column(String(24), nullable=False, index=True)
    contact_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("collector_contacts.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    pickup_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("pickup_requests.id", ondelete="SET NULL"),
        nullable=True,
    )
    transaction_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("transactions.id", ondelete="SET NULL"),
        nullable=True,
    )
    inventory_item_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("collector_inventory_items.id", ondelete="SET NULL"),
        nullable=True,
    )
    material_category: Mapped[str] = mapped_column(
        String(64), nullable=False, index=True
    )
    quantity: Mapped[Decimal] = mapped_column(Numeric(12, 3), nullable=False)
    unit: Mapped[str] = mapped_column(String(16), nullable=False, default="kg")
    rate_per_unit: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    total_amount: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    amount_paid: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, default=Decimal("0.00")
    )
    payment_mode: Mapped[str] = mapped_column(
        String(24), nullable=False, default="cash"
    )
    entry_date: Mapped[date] = mapped_column(Date, nullable=False, index=True)
    notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    contact = relationship("CollectorContact", back_populates="ledger_entries")

    __table_args__ = (
        CheckConstraint(
            "entry_type IN ('purchase', 'sale')",
            name="ck_collector_ledger_valid_type",
        ),
        CheckConstraint(
            "quantity > 0",
            name="ck_collector_ledger_positive_qty",
        ),
        CheckConstraint(
            "rate_per_unit >= 0",
            name="ck_collector_ledger_non_negative_rate",
        ),
        CheckConstraint(
            "total_amount >= 0",
            name="ck_collector_ledger_non_negative_total",
        ),
        CheckConstraint(
            "amount_paid >= 0 AND amount_paid <= total_amount",
            name="ck_collector_ledger_valid_paid",
        ),
        CheckConstraint(
            "payment_mode IN ('cash', 'upi', 'bank_transfer', 'credit')",
            name="ck_collector_ledger_valid_payment_mode",
        ),
        UniqueConstraint("transaction_id", name="uq_collector_ledger_transaction_id"),
        Index(
            "ix_collector_ledger_owner_date",
            "collector_user_id",
            "entry_date",
        ),
    )


class CollectorCashbookEntry(Base):
    """Daily non-scrap operating income and expense records for a collector."""

    __tablename__ = "collector_cashbook_entries"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    collector_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    kind: Mapped[str] = mapped_column(String(16), nullable=False, index=True)
    category: Mapped[str] = mapped_column(String(48), nullable=False, index=True)
    amount: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    entry_date: Mapped[date] = mapped_column(Date, nullable=False, index=True)
    description: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    contact_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("collector_contacts.id", ondelete="SET NULL"),
        nullable=True,
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    contact = relationship("CollectorContact", foreign_keys=[contact_id])

    __table_args__ = (
        CheckConstraint(
            "kind IN ('income', 'expense')",
            name="ck_collector_cashbook_valid_kind",
        ),
        CheckConstraint(
            "amount > 0",
            name="ck_collector_cashbook_positive_amount",
        ),
        Index(
            "ix_collector_cashbook_owner_date",
            "collector_user_id",
            "entry_date",
        ),
    )
