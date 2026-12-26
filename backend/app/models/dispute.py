"""ORM models for Unified Complaint & Dispute Centre and Protected Evidence Attachments."""

from __future__ import annotations

import uuid
from datetime import datetime, timezone
from typing import Optional

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    DateTime,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.session import Base


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _uuid_str() -> str:
    return str(uuid.uuid4())


class DisputeCase(Base):
    """Unified complaint & dispute case across pickups, transactions, auctions, batches, listings & platform accounts."""

    __tablename__ = "dispute_cases"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    case_reference: Mapped[str] = mapped_column(
        String(40), unique=True, nullable=False, index=True
    )
    opened_by_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    opened_by_role: Mapped[str] = mapped_column(String(24), nullable=False, index=True)
    against_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    subject_type: Mapped[str] = mapped_column(
        String(32), nullable=False, index=True
    )  # pickup | transaction | listing | auction_award | material_batch | account_platform
    subject_id: Mapped[Optional[str]] = mapped_column(
        String(64), nullable=True, index=True
    )
    dispute_category: Mapped[str] = mapped_column(String(64), nullable=False, index=True)
    title: Mapped[str] = mapped_column(String(180), nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False)
    priority: Mapped[str] = mapped_column(
        String(16), nullable=False, default="normal", index=True
    )
    status: Mapped[str] = mapped_column(
        String(24), nullable=False, default="open", index=True
    )
    awaiting_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    assigned_admin_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    admin_decision_code: Mapped[Optional[str]] = mapped_column(
        String(64), nullable=True
    )
    resolution_summary: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    resolved_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    closed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, index=True
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    events = relationship(
        "DisputeEvent",
        back_populates="dispute",
        order_by="DisputeEvent.created_at.asc()",
        cascade="all, delete-orphan",
    )
    evidence_items = relationship(
        "DisputeEvidence",
        back_populates="dispute",
        order_by="DisputeEvidence.created_at.asc()",
        cascade="all, delete-orphan",
    )

    __table_args__ = (
        CheckConstraint(
            "subject_type IN ('pickup', 'transaction', 'listing', 'auction_award', 'material_batch', 'account_platform')",
            name="ck_dispute_cases_subject_type",
        ),
        CheckConstraint(
            "priority IN ('low', 'normal', 'high', 'urgent')",
            name="ck_dispute_cases_priority",
        ),
        CheckConstraint(
            "status IN ('open', 'under_review', 'awaiting_party', 'resolved', 'rejected', 'closed')",
            name="ck_dispute_cases_status",
        ),
        Index("ix_dispute_cases_status_created", "status", "created_at"),
    )


class DisputeEvent(Base):
    """Immutable audit & communication timeline entry for a dispute case."""

    __tablename__ = "dispute_events"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    dispute_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("dispute_cases.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    actor_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    actor_role: Mapped[str] = mapped_column(String(24), nullable=False)
    event_type: Mapped[str] = mapped_column(String(40), nullable=False, index=True)
    message: Mapped[str] = mapped_column(Text, nullable=False)
    is_internal_admin_only: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, index=True
    )
    evidence_id: Mapped[Optional[str]] = mapped_column(
        String(36), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, index=True
    )

    dispute = relationship("DisputeCase", back_populates="events")


class DisputeEvidence(Base):
    """Validated private evidence attachment belonging to a dispute investigation."""

    __tablename__ = "dispute_evidence"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    dispute_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("dispute_cases.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    uploaded_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    evidence_kind: Mapped[str] = mapped_column(
        String(32), nullable=False, default="image"
    )  # image | payment_proof | receipt | document
    original_filename: Mapped[str] = mapped_column(String(200), nullable=False)
    stored_rel_path: Mapped[str] = mapped_column(String(255), nullable=False)
    content_type: Mapped[str] = mapped_column(String(80), nullable=False)
    file_size_bytes: Mapped[int] = mapped_column(Integer, nullable=False)
    sha256_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    linked_receipt_code: Mapped[Optional[str]] = mapped_column(
        String(64), nullable=True
    )
    linked_payment_order_ref: Mapped[Optional[str]] = mapped_column(
        String(64), nullable=True
    )
    caption: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )

    dispute = relationship("DisputeCase", back_populates="evidence_items")

    __table_args__ = (
        CheckConstraint(
            "evidence_kind IN ('image', 'payment_proof', 'receipt', 'document')",
            name="ck_dispute_evidence_kind",
        ),
        CheckConstraint(
            "file_size_bytes > 0",
            name="ck_dispute_evidence_positive_size",
        ),
    )
