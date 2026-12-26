"""SQLAlchemy ORM models for Individual and Collective Scrap Auctions (Phase 3)."""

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
    Integer,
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


class ScrapAuction(Base):
    """Individual or collective scrap auction with reserve price, window, and lock tracking."""

    __tablename__ = "scrap_auctions"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    auction_code: Mapped[str] = mapped_column(
        String(32), nullable=False, unique=True, index=True
    )
    auction_kind: Mapped[str] = mapped_column(
        String(24), nullable=False, index=True
    )
    seller_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    collector_group_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("collector_groups.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    scrap_pool_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("scrap_pools.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    waste_listing_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("waste_listings.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    collector_inventory_item_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("collector_inventory_items.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    title: Mapped[str] = mapped_column(String(180), nullable=False)
    description: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    material_category: Mapped[str] = mapped_column(
        String(64), nullable=False, index=True
    )
    material_grade: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    quality: Mapped[str] = mapped_column(
        String(32), nullable=False, default="clean"
    )
    quantity: Mapped[Decimal] = mapped_column(Numeric(12, 3), nullable=False)
    unit: Mapped[str] = mapped_column(String(16), nullable=False, default="kg")
    reserve_price_total: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False
    )
    reserve_price_per_unit: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False
    )
    city: Mapped[Optional[str]] = mapped_column(String(100), nullable=True, index=True)
    area: Mapped[Optional[str]] = mapped_column(String(120), nullable=True)
    allowed_cities_json: Mapped[str] = mapped_column(
        Text, nullable=False, default="[]"
    )
    image_path: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)
    image_content_type: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    status: Mapped[str] = mapped_column(
        String(24), nullable=False, default="draft", index=True
    )
    allow_bid_revision: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=True
    )
    authorization_confirmed: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=True
    )
    lot_locked: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    starts_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )
    closes_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, index=True
    )
    closed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    awarded_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    settled_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    cancelled_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    cancellation_reason: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    seller = relationship("User", foreign_keys=[seller_user_id])
    bids = relationship(
        "AuctionBid",
        back_populates="auction",
        order_by="AuctionBid.bid_amount_total.desc(), AuctionBid.submitted_at.asc()",
        cascade="all, delete-orphan",
    )
    award = relationship(
        "AuctionAward",
        back_populates="auction",
        uselist=False,
        cascade="all, delete-orphan",
    )
    audit_events = relationship(
        "AuctionAuditEvent",
        back_populates="auction",
        order_by="AuctionAuditEvent.created_at.asc()",
        cascade="all, delete-orphan",
    )

    __table_args__ = (
        CheckConstraint(
            "auction_kind IN ('individual', 'collective')",
            name="ck_scrap_auctions_valid_kind",
        ),
        CheckConstraint(
            "quality IN ('clean', 'mixed', 'graded')",
            name="ck_scrap_auctions_valid_quality",
        ),
        CheckConstraint("quantity > 0", name="ck_scrap_auctions_positive_qty"),
        CheckConstraint(
            "reserve_price_total >= 0 AND reserve_price_per_unit >= 0",
            name="ck_scrap_auctions_non_negative_reserve",
        ),
        CheckConstraint(
            "closes_at > starts_at",
            name="ck_scrap_auctions_valid_window",
        ),
        CheckConstraint(
            "status IN ('draft', 'open', 'closed', 'awarded', 'in_settlement', 'settled', 'no_award', 'cancelled')",
            name="ck_scrap_auctions_valid_status",
        ),
        Index("ix_scrap_auctions_status_closes", "status", "closes_at"),
    )


class AuctionBid(Base):
    """Confidential sealed bid submitted by a verified recycler (one active slot per recycler)."""

    __tablename__ = "auction_bids"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    auction_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("scrap_auctions.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    recycler_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    recycler_profile_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("recycler_profiles.id", ondelete="CASCADE"),
        nullable=True,
    )
    bid_amount_total: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    bid_rate_per_unit: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    conditions_note: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    pickup_window: Mapped[Optional[str]] = mapped_column(String(120), nullable=True)
    revision_number: Mapped[int] = mapped_column(Integer, nullable=False, default=1)
    status: Mapped[str] = mapped_column(
        String(24), nullable=False, default="submitted", index=True
    )
    submitted_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )
    decided_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    decision_note: Mapped[Optional[str]] = mapped_column(Text, nullable=True)

    auction = relationship("ScrapAuction", back_populates="bids")
    recycler = relationship("User", foreign_keys=[recycler_user_id])
    recycler_profile = relationship("RecyclerProfile", foreign_keys=[recycler_profile_id])

    __table_args__ = (
        CheckConstraint(
            "bid_amount_total > 0 AND bid_rate_per_unit > 0",
            name="ck_auction_bids_positive_amount",
        ),
        CheckConstraint(
            "revision_number >= 1",
            name="ck_auction_bids_positive_revision",
        ),
        CheckConstraint(
            "status IN ('submitted', 'withdrawn', 'accepted', 'rejected')",
            name="ck_auction_bids_valid_status",
        ),
        UniqueConstraint(
            "auction_id",
            "recycler_user_id",
            name="uq_auction_bids_auction_recycler",
        ),
    )


class AuctionBidHistory(Base):
    """Immutable audit record of every sealed bid submission, revision, and withdrawal."""

    __tablename__ = "auction_bid_history"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    bid_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("auction_bids.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    auction_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("scrap_auctions.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    recycler_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    revision_number: Mapped[int] = mapped_column(Integer, nullable=False)
    bid_amount_total: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    bid_rate_per_unit: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    conditions_note: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    action: Mapped[str] = mapped_column(String(24), nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )


class AuctionAward(Base):
    """Seller-selected winning award bridging auction closure to pickup, intake, and settlement."""

    __tablename__ = "auction_awards"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    auction_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("scrap_auctions.id", ondelete="CASCADE"),
        nullable=False,
        unique=True,
        index=True,
    )
    winning_bid_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("auction_bids.id", ondelete="RESTRICT"),
        nullable=False,
        unique=True,
    )
    seller_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    recycler_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    awarded_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    agreed_amount_total: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    agreed_rate_per_unit: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    awarded_quantity: Mapped[Decimal] = mapped_column(Numeric(12, 3), nullable=False)
    unit: Mapped[str] = mapped_column(String(16), nullable=False, default="kg")
    fulfillment_status: Mapped[str] = mapped_column(
        String(32), nullable=False, default="awarded", index=True
    )
    measured_weight_kg: Mapped[Optional[Decimal]] = mapped_column(
        Numeric(12, 3), nullable=True
    )
    payment_status: Mapped[str] = mapped_column(
        String(24), nullable=False, default="unpaid", index=True
    )
    total_paid_amount: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, default=Decimal("0.00")
    )
    recycler_batch_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("recycler_batches.id", ondelete="SET NULL"),
        nullable=True,
    )
    ledger_synced: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    selection_note: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    dispute_note: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    awarded_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    received_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    settled_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    auction = relationship("ScrapAuction", back_populates="award")
    payments = relationship(
        "AuctionSettlementPayment",
        back_populates="award",
        order_by="AuctionSettlementPayment.paid_at.asc()",
        cascade="all, delete-orphan",
    )
    contributor_payouts = relationship(
        "AuctionContributorPayout",
        back_populates="award",
        order_by="AuctionContributorPayout.share_percentage.desc()",
        cascade="all, delete-orphan",
    )

    __table_args__ = (
        CheckConstraint(
            "agreed_amount_total > 0 AND agreed_rate_per_unit > 0 AND awarded_quantity > 0",
            name="ck_auction_awards_positive_values",
        ),
        CheckConstraint(
            "total_paid_amount >= 0 AND total_paid_amount <= agreed_amount_total",
            name="ck_auction_awards_valid_paid",
        ),
        CheckConstraint(
            "payment_status IN ('unpaid', 'partial', 'paid')",
            name="ck_auction_awards_valid_payment_status",
        ),
        CheckConstraint(
            "fulfillment_status IN ('awarded', 'pickup_scheduled', 'dispatched', 'weighed_and_received', 'completed', 'disputed')",
            name="ck_auction_awards_valid_fulfillment",
        ),
    )


class AuctionSettlementPayment(Base):
    """Explicit manual confirmation or verified gateway reference against an AuctionAward."""

    __tablename__ = "auction_settlement_payments"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    award_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("auction_awards.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    auction_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("scrap_auctions.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    recorded_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    amount: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    payment_channel: Mapped[str] = mapped_column(String(32), nullable=False)
    reference_code: Mapped[Optional[str]] = mapped_column(String(80), nullable=True)
    is_verified_gateway: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False
    )
    notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    paid_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )

    award = relationship("AuctionAward", back_populates="payments")

    __table_args__ = (
        CheckConstraint("amount > 0", name="ck_auction_settlement_payments_positive"),
        CheckConstraint(
            "payment_channel IN ('manual_cash', 'manual_upi', 'manual_bank_transfer', 'verified_gateway_reference')",
            name="ck_auction_settlement_payments_valid_channel",
        ),
    )


class AuctionContributorPayout(Base):
    """Exact Decimal payout statement per contributor inside a collective scrap auction."""

    __tablename__ = "auction_contributor_payouts"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    award_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("auction_awards.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    auction_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("scrap_auctions.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    scrap_pool_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("scrap_pools.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    collector_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    contributed_quantity: Mapped[Decimal] = mapped_column(
        Numeric(12, 3), nullable=False
    )
    share_percentage: Mapped[Decimal] = mapped_column(Numeric(6, 2), nullable=False)
    gross_allocated_amount: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False
    )
    paid_amount: Mapped[Decimal] = mapped_column(
        Numeric(12, 2), nullable=False, default=Decimal("0.00")
    )
    payout_status: Mapped[str] = mapped_column(
        String(24), nullable=False, default="pending_settlement", index=True
    )
    payment_channel: Mapped[Optional[str]] = mapped_column(String(32), nullable=True)
    payout_reference: Mapped[Optional[str]] = mapped_column(String(80), nullable=True)
    confirmed_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    paid_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    award = relationship("AuctionAward", back_populates="contributor_payouts")
    collector = relationship("User", foreign_keys=[collector_user_id])

    __table_args__ = (
        CheckConstraint(
            "contributed_quantity > 0 AND gross_allocated_amount >= 0 AND paid_amount >= 0 AND paid_amount <= gross_allocated_amount",
            name="ck_auction_contributor_payouts_valid_amounts",
        ),
        CheckConstraint(
            "payout_status IN ('pending_settlement', 'ready_for_distribution', 'partially_paid', 'paid')",
            name="ck_auction_contributor_payouts_valid_status",
        ),
        UniqueConstraint(
            "award_id",
            "collector_user_id",
            name="uq_auction_contributor_payouts_award_collector",
        ),
    )


class AuctionAuditEvent(Base):
    """Immutable lifecycle, bidding, award, and settlement audit trail for an auction."""

    __tablename__ = "auction_audit_events"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    auction_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("scrap_auctions.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    actor_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    event_type: Mapped[str] = mapped_column(String(48), nullable=False)
    from_status: Mapped[Optional[str]] = mapped_column(String(24), nullable=True)
    to_status: Mapped[Optional[str]] = mapped_column(String(24), nullable=True)
    notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )

    auction = relationship("ScrapAuction", back_populates="audit_events")
