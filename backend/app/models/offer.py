"""SQLAlchemy ORM model for Kabadiwala price offers on Household waste listings."""

from __future__ import annotations

import enum
import uuid
from datetime import datetime, timezone
from typing import Optional

from sqlalchemy import CheckConstraint, DateTime, Float, ForeignKey, String, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.session import Base


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _uuid_str() -> str:
    return str(uuid.uuid4())


class OfferStatus(str, enum.Enum):
    """Canonical statuses for Kabadiwala price offers."""

    pending = "pending"
    accepted = "accepted"
    rejected = "rejected"
    withdrawn = "withdrawn"


class PickupOffer(Base):
    """Persisted rate/pickup offer submitted by a Kabadiwala on an open listing."""

    __tablename__ = "pickup_offers"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    listing_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("waste_listings.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    kabadiwala_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    offered_rate_per_kg: Mapped[float] = mapped_column(Float, nullable=False)
    estimated_total_inr: Mapped[float] = mapped_column(Float, nullable=False)
    proposed_pickup_window: Mapped[Optional[str]] = mapped_column(
        String(100), nullable=True
    )
    message: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    status: Mapped[str] = mapped_column(
        String(32),
        nullable=False,
        default=OfferStatus.pending.value,
        index=True,
    )
    pickup_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("pickup_requests.id", ondelete="SET NULL"),
        nullable=True,
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    listing = relationship("WasteListing", foreign_keys=[listing_id])
    kabadiwala = relationship("User", foreign_keys=[kabadiwala_id])

    __table_args__ = (
        CheckConstraint(
            "offered_rate_per_kg > 0",
            name="ck_pickup_offers_positive_rate",
        ),
        CheckConstraint(
            "estimated_total_inr >= 0",
            name="ck_pickup_offers_non_negative_total",
        ),
        CheckConstraint(
            "status IN ('pending', 'accepted', 'rejected', 'withdrawn')",
            name="ck_pickup_offers_valid_status",
        ),
    )
