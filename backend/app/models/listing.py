"""SQLAlchemy ORM models for AI Vision Scans and Household Waste Listings."""

from __future__ import annotations

import enum
import uuid
from datetime import datetime, timezone
from decimal import Decimal
from typing import Optional

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    DateTime,
    Float,
    ForeignKey,
    Integer,
    Numeric,
    String,
    Text,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.session import Base


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _uuid_str() -> str:
    return str(uuid.uuid4())


class ListingStatus(str, enum.Enum):
    """Canonical lifecycle statuses for household waste listings."""

    draft = "draft"
    open = "open"
    assigned = "assigned"
    picked_up = "picked_up"
    completed = "completed"
    cancelled = "cancelled"


class VisionScan(Base):
    """Persisted result of a YOLOv8 waste inference call plus human confirmation/correction."""

    __tablename__ = "vision_scans"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    filename: Mapped[str] = mapped_column(String(255), nullable=False)
    content_type: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    image_width: Mapped[int] = mapped_column(Integer, nullable=False)
    image_height: Mapped[int] = mapped_column(Integer, nullable=False)
    model_version: Mapped[str] = mapped_column(String(64), nullable=False)
    model_classes_json: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    detections_json: Mapped[str] = mapped_column(Text, nullable=False)
    detection_count: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    primary_category: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    top_confidence: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    confidence_tier: Mapped[str] = mapped_column(
        String(16), nullable=False, default="none"
    )
    recognition_status: Mapped[str] = mapped_column(
        String(32), nullable=False, default="unknown_unconfirmed"
    )
    confirmed_category: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    material_grade: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    declared_quality: Mapped[Optional[str]] = mapped_column(String(32), nullable=True)
    declared_weight_kg: Mapped[Optional[Decimal]] = mapped_column(
        Numeric(12, 3), nullable=True
    )
    weight_verified: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    is_manually_corrected: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False
    )
    confirmed_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    confirmed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    correction_notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    stored_image_path: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )


class WasteListing(Base):
    """Household scrap listing posted for collection."""

    __tablename__ = "waste_listings"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    household_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    title: Mapped[str] = mapped_column(String(160), nullable=False)
    category: Mapped[str] = mapped_column(String(64), nullable=False, index=True)
    estimated_weight_kg: Mapped[float] = mapped_column(Float, nullable=False)
    condition: Mapped[str] = mapped_column(String(32), nullable=False, default="clean")
    description: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    city: Mapped[Optional[str]] = mapped_column(String(100), nullable=True, index=True)
    area: Mapped[Optional[str]] = mapped_column(String(120), nullable=True)
    address_line: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)
    latitude: Mapped[Optional[float]] = mapped_column(
        Numeric(9, 6, asdecimal=False), nullable=True
    )
    longitude: Mapped[Optional[float]] = mapped_column(
        Numeric(9, 6, asdecimal=False), nullable=True
    )
    preferred_time_slot: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    status: Mapped[str] = mapped_column(
        String(32),
        nullable=False,
        default=ListingStatus.open.value,
        index=True,
    )
    assigned_kabadiwala_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    ai_scan_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("vision_scans.id", ondelete="SET NULL"),
        nullable=True,
    )
    image_path: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)
    image_content_type: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    __table_args__ = (
        CheckConstraint(
            "latitude IS NULL OR (latitude >= -90 AND latitude <= 90)",
            name="ck_waste_listings_latitude_range",
        ),
        CheckConstraint(
            "longitude IS NULL OR (longitude >= -180 AND longitude <= 180)",
            name="ck_waste_listings_longitude_range",
        ),
    )

    household = relationship("User", foreign_keys=[household_id])
    assigned_kabadiwala = relationship("User", foreign_keys=[assigned_kabadiwala_id])
    ai_scan = relationship("VisionScan", foreign_keys=[ai_scan_id])

    __table_args__ = (
        CheckConstraint("estimated_weight_kg > 0", name="ck_waste_listings_positive_weight"),
        CheckConstraint(
            "status IN ('draft', 'open', 'assigned', 'picked_up', 'completed', 'cancelled')",
            name="ck_waste_listings_valid_status",
        ),
    )
