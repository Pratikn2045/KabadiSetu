"""SQLAlchemy ORM models for Collective Scrap Pooling & Smart Matching (Phase 2)."""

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


class CollectorGroup(Base):
    """Voluntary collector collective for coordinated scrap pooling."""

    __tablename__ = "collector_groups"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    name: Mapped[str] = mapped_column(String(140), nullable=False)
    description: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    leader_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    city: Mapped[Optional[str]] = mapped_column(String(100), nullable=True, index=True)
    area: Mapped[Optional[str]] = mapped_column(String(120), nullable=True)
    primary_material: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    is_active: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    members = relationship(
        "CollectorGroupMember",
        back_populates="group",
        cascade="all, delete-orphan",
    )
    pools = relationship(
        "ScrapPool",
        back_populates="group",
        cascade="all, delete-orphan",
    )


class CollectorGroupMember(Base):
    """Membership & invitation record inside a CollectorGroup."""

    __tablename__ = "collector_group_members"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    group_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("collector_groups.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    member_role: Mapped[str] = mapped_column(
        String(24), nullable=False, default="member"
    )
    status: Mapped[str] = mapped_column(
        String(24), nullable=False, default="active", index=True
    )
    invited_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    joined_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    left_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    group = relationship("CollectorGroup", back_populates="members")
    user = relationship("User", foreign_keys=[user_id])

    __table_args__ = (
        CheckConstraint(
            "member_role IN ('leader', 'member')",
            name="ck_collector_group_members_valid_role",
        ),
        CheckConstraint(
            "status IN ('invited', 'active', 'left', 'removed')",
            name="ck_collector_group_members_valid_status",
        ),
        UniqueConstraint(
            "group_id", "user_id", name="uq_collector_group_members_group_user"
        ),
    )


class ScrapPool(Base):
    """Material-compatible collective scrap pool managed by a CollectorGroup."""

    __tablename__ = "scrap_pools"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    group_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("collector_groups.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    created_by_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    title: Mapped[str] = mapped_column(String(160), nullable=False)
    material_category: Mapped[str] = mapped_column(
        String(64), nullable=False, index=True
    )
    material_grade: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    accepted_quality: Mapped[str] = mapped_column(
        String(32), nullable=False, default="any"
    )
    unit: Mapped[str] = mapped_column(String(16), nullable=False, default="kg")
    target_quantity: Mapped[Decimal] = mapped_column(Numeric(12, 3), nullable=False)
    min_threshold_quantity: Mapped[Decimal] = mapped_column(
        Numeric(12, 3), nullable=False
    )
    city: Mapped[Optional[str]] = mapped_column(String(100), nullable=True, index=True)
    area: Mapped[Optional[str]] = mapped_column(String(120), nullable=True)
    status: Mapped[str] = mapped_column(
        String(24), nullable=False, default="draft", index=True
    )
    notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    completed_reference: Mapped[Optional[str]] = mapped_column(
        String(120), nullable=True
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
    cancelled_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    group = relationship("CollectorGroup", back_populates="pools")
    contributions = relationship(
        "PoolContribution",
        back_populates="pool",
        order_by="PoolContribution.created_at.asc()",
        cascade="all, delete-orphan",
    )
    lifecycle_events = relationship(
        "PoolLifecycleEvent",
        back_populates="pool",
        order_by="PoolLifecycleEvent.created_at.asc()",
        cascade="all, delete-orphan",
    )

    __table_args__ = (
        CheckConstraint(
            "accepted_quality IN ('any', 'clean', 'mixed')",
            name="ck_scrap_pools_valid_quality",
        ),
        CheckConstraint(
            "target_quantity > 0",
            name="ck_scrap_pools_positive_target",
        ),
        CheckConstraint(
            "min_threshold_quantity > 0 AND min_threshold_quantity <= target_quantity",
            name="ck_scrap_pools_valid_threshold",
        ),
        CheckConstraint(
            "status IN ('draft', 'open', 'collecting', 'ready', 'completed', 'cancelled')",
            name="ck_scrap_pools_valid_status",
        ),
        Index("ix_scrap_pools_material_status", "material_category", "status"),
    )


class PoolContribution(Base):
    """Voluntary material contribution preserving contributor ownership & stock reservation."""

    __tablename__ = "pool_contributions"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    pool_id: Mapped[str] = mapped_column(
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
    inventory_item_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("collector_inventory_items.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    material_category: Mapped[str] = mapped_column(String(64), nullable=False)
    material_grade: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    quality: Mapped[str] = mapped_column(String(32), nullable=False, default="clean")
    quantity: Mapped[Decimal] = mapped_column(Numeric(12, 3), nullable=False)
    unit: Mapped[str] = mapped_column(String(16), nullable=False, default="kg")
    source_type: Mapped[str] = mapped_column(
        String(32), nullable=False, default="inventory_lot"
    )
    location: Mapped[Optional[str]] = mapped_column(String(160), nullable=True)
    contribution_date: Mapped[date] = mapped_column(Date, nullable=False)
    consent_confirmed: Mapped[bool] = mapped_column(Boolean, nullable=False)
    status: Mapped[str] = mapped_column(
        String(24), nullable=False, default="proposed", index=True
    )
    member_approved_for_commit: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False
    )
    approved_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    pool = relationship("ScrapPool", back_populates="contributions")
    collector = relationship("User", foreign_keys=[collector_user_id])

    __table_args__ = (
        CheckConstraint("quantity > 0", name="ck_pool_contributions_positive_qty"),
        CheckConstraint(
            "quality IN ('clean', 'mixed')",
            name="ck_pool_contributions_valid_quality",
        ),
        CheckConstraint(
            "source_type IN ('inventory_lot', 'pickup', 'direct_collection')",
            name="ck_pool_contributions_valid_source",
        ),
        CheckConstraint(
            "status IN ('proposed', 'accepted', 'reserved', 'withdrawn', 'completed', 'rejected')",
            name="ck_pool_contributions_valid_status",
        ),
        CheckConstraint(
            "consent_confirmed IS TRUE",
            name="ck_pool_contributions_consent_required",
        ),
    )


class PoolLifecycleEvent(Base):
    """Immutable lifecycle and contribution audit event inside a ScrapPool."""

    __tablename__ = "pool_lifecycle_events"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    pool_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("scrap_pools.id", ondelete="CASCADE"),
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

    pool = relationship("ScrapPool", back_populates="lifecycle_events")
