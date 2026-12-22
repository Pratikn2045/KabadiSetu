"""SQLAlchemy ORM models for Material Taxonomy and Verified Market Pricing."""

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
    String,
    Text,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.session import Base


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _uuid_str() -> str:
    return str(uuid.uuid4())


class Material(Base):
    """Canonical recyclable material taxonomy (no prices hardcoded here)."""

    __tablename__ = "materials"

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    category_id: Mapped[str] = mapped_column(String(64), nullable=False, index=True)
    recyclable: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    unit: Mapped[str] = mapped_column(String(16), nullable=False, default="kg")
    is_active: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )

    prices = relationship(
        "MarketPrice",
        back_populates="material",
        cascade="all, delete-orphan",
    )


class MarketPrice(Base):
    """Database-persisted verified scrap market price per material and optional city/grade."""

    __tablename__ = "market_prices"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    material_id: Mapped[str] = mapped_column(
        String(64),
        ForeignKey("materials.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    city: Mapped[Optional[str]] = mapped_column(String(100), nullable=True, index=True)
    grade: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    unit: Mapped[str] = mapped_column(String(16), nullable=False, default="kg")
    rate_per_kg: Mapped[float] = mapped_column(Float, nullable=False)
    currency: Mapped[str] = mapped_column(String(8), nullable=False, default="INR")
    pricing_source: Mapped[str] = mapped_column(String(160), nullable=False)
    rate_type: Mapped[str] = mapped_column(
        String(32), nullable=False, default="admin_verified"
    )
    quality_multipliers_json: Mapped[Optional[str]] = mapped_column(
        Text, nullable=True
    )
    effective_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    expires_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    is_active: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    updated_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    material = relationship("Material", back_populates="prices")

    __table_args__ = (
        CheckConstraint("rate_per_kg > 0", name="ck_market_prices_positive_rate"),
        CheckConstraint(
            "rate_type IN ('admin_verified', 'externally_verified', 'manual_user_entered')",
            name="ck_market_prices_valid_rate_type",
        ),
        Index("ix_market_prices_material_city_active", "material_id", "city", "is_active"),
    )
