"""SQLAlchemy ORM models for Recycler Facility Profiles and Inventory Batches."""

from __future__ import annotations

import uuid
from datetime import datetime, timezone
from typing import Optional

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    DateTime,
    Float,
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


class RecyclerProfile(Base):
    """Verified recycling facility profile persisted in DB (zero mock recyclers)."""

    __tablename__ = "recycler_profiles"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        unique=True,
        index=True,
    )
    facility_name: Mapped[str] = mapped_column(String(160), nullable=False)
    city: Mapped[Optional[str]] = mapped_column(String(100), nullable=True, index=True)
    area: Mapped[Optional[str]] = mapped_column(String(120), nullable=True)
    address_line: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)
    latitude: Mapped[Optional[float]] = mapped_column(
        Numeric(9, 6, asdecimal=False), nullable=True
    )
    longitude: Mapped[Optional[float]] = mapped_column(
        Numeric(9, 6, asdecimal=False), nullable=True
    )
    accepted_categories_json: Mapped[str] = mapped_column(
        Text, nullable=False, default="[]"
    )
    operating_hours: Mapped[Optional[str]] = mapped_column(String(100), nullable=True)
    doorstep_pickup: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    license_number: Mapped[Optional[str]] = mapped_column(String(80), nullable=True)
    is_verified: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False, index=True)
    verification_status: Mapped[str] = mapped_column(
        String(32), nullable=False, default="pending", index=True
    )
    admin_remarks: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    reviewed_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36), nullable=True
    )
    reviewed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    evidence_path: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)
    evidence_mime: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    submitted_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    user = relationship("User")

    __table_args__ = (
        Index("ix_recycler_profiles_verified_city", "is_verified", "city"),
        CheckConstraint(
            "latitude IS NULL OR (latitude >= -90 AND latitude <= 90)",
            name="ck_recycler_profiles_latitude_range",
        ),
        CheckConstraint(
            "longitude IS NULL OR (longitude >= -180 AND longitude <= 180)",
            name="ck_recycler_profiles_longitude_range",
        ),
    )


class RecyclerBatch(Base):
    """Material batch intake & processing tracking for recycling facilities."""

    __tablename__ = "recycler_batches"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    recycler_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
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
    auction_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("scrap_auctions.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    passport_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        nullable=True,
        index=True,
    )
    material_category: Mapped[str] = mapped_column(String(64), nullable=False, index=True)
    declared_weight_kg: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    intake_weight_kg: Mapped[float] = mapped_column(Float, nullable=False)
    processing_stage: Mapped[str] = mapped_column(
        String(32), nullable=False, default="received", index=True
    )
    processing_claim_level: Mapped[str] = mapped_column(
        String(32), nullable=False, default="declared_by_recycler"
    )
    notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    __table_args__ = (
        CheckConstraint("intake_weight_kg > 0", name="ck_recycler_batches_positive_weight"),
        CheckConstraint(
            "processing_stage IN ('received', 'quality_inspected', 'sorting', 'processed', 'recycled_recovered', 'dispatched', 'rejected_disposed')",
            name="ck_recycler_batches_valid_stage",
        ),
        UniqueConstraint("pickup_id", name="uq_recycler_batches_pickup_id"),
    )
