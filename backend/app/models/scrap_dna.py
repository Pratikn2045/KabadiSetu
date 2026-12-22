"""SQLAlchemy ORM models for Advanced ScrapDNA Digital Material Passports & Traceability (Phase 5)."""

from __future__ import annotations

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


class ScrapDnaPassport(Base):
    """Evidence-backed, tamper-evident digital material passport for individual & collective scrap."""

    __tablename__ = "scrap_dna_passports"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    passport_code: Mapped[str] = mapped_column(
        String(64), unique=True, index=True, nullable=False
    )
    qr_payload: Mapped[str] = mapped_column(Text, nullable=False)
    source_type: Mapped[str] = mapped_column(
        String(32), nullable=False, default="manual", index=True
    )
    listing_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("waste_listings.id", ondelete="SET NULL"),
        nullable=True,
        unique=True,
    )
    pickup_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("pickup_requests.id", ondelete="SET NULL"),
        nullable=True,
        unique=True,
    )
    collector_inventory_item_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("collector_inventory_items.id", ondelete="SET NULL"),
        nullable=True,
        unique=True,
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
        unique=True,
    )
    auction_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("scrap_auctions.id", ondelete="SET NULL"),
        nullable=True,
        unique=True,
    )
    auction_award_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("auction_awards.id", ondelete="SET NULL"),
        nullable=True,
    )
    batch_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("recycler_batches.id", ondelete="SET NULL"),
        nullable=True,
    )
    household_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    collector_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    recycler_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    material_category: Mapped[str] = mapped_column(String(64), nullable=False, index=True)
    material_grade: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    quality: Mapped[str] = mapped_column(String(32), nullable=False, default="clean")
    weight_kg: Mapped[float] = mapped_column(Float, nullable=False)
    initial_quantity: Mapped[Optional[Decimal]] = mapped_column(
        Numeric(12, 3), nullable=True
    )
    current_quantity: Mapped[Optional[Decimal]] = mapped_column(
        Numeric(12, 3), nullable=True
    )
    unit: Mapped[str] = mapped_column(String(16), nullable=False, default="kg")
    origin_city: Mapped[Optional[str]] = mapped_column(String(100), nullable=True)
    created_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    current_custodian_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    current_stage: Mapped[str] = mapped_column(
        String(32), nullable=False, default="listed", index=True
    )
    verification_status: Mapped[str] = mapped_column(
        String(32), nullable=False, default="unverified", index=True
    )
    processing_status: Mapped[str] = mapped_column(
        String(32), nullable=False, default="not_started"
    )
    processing_claim_level: Mapped[str] = mapped_column(
        String(32), nullable=False, default="none"
    )
    expires_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    integrity_hash: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    events = relationship(
        "ScrapDnaEvent",
        back_populates="passport",
        order_by="ScrapDnaEvent.sequence_no.asc(), ScrapDnaEvent.created_at.asc()",
        cascade="all, delete-orphan",
    )
    provenance_links = relationship(
        "ScrapDnaProvenanceLink",
        foreign_keys="ScrapDnaProvenanceLink.child_passport_id",
        back_populates="child_passport",
        order_by="ScrapDnaProvenanceLink.share_percentage.desc()",
        cascade="all, delete-orphan",
    )
    evidences = relationship(
        "ScrapDnaEvidence",
        back_populates="passport",
        order_by="ScrapDnaEvidence.created_at.asc()",
        cascade="all, delete-orphan",
    )

    __table_args__ = (
        CheckConstraint("weight_kg > 0", name="ck_scrap_dna_positive_weight"),
        CheckConstraint(
            "current_stage IN ('listed', 'collected', 'pooled', 'auctioned', 'transferred', 'received_by_recycler', 'processed', 'recycled_recovered', 'rejected_disposed')",
            name="ck_scrap_dna_valid_stage",
        ),
        CheckConstraint(
            "verification_status IN ('unverified', 'evidence_attached', 'custody_verified', 'independently_audited')",
            name="ck_scrap_dna_valid_verification",
        ),
        CheckConstraint(
            "processing_status IN ('not_started', 'received', 'quality_inspected', 'sorted', 'processed', 'recycled_recovered', 'rejected_disposed')",
            name="ck_scrap_dna_valid_processing_status",
        ),
        CheckConstraint(
            "processing_claim_level IN ('none', 'declared_by_recycler', 'independently_certified')",
            name="ck_scrap_dna_valid_claim_level",
        ),
    )


class ScrapDnaEvent(Base):
    """Append-only, hash-linked custody & lifecycle checkpoint for a ScrapDNA passport."""

    __tablename__ = "scrap_dna_events"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    passport_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("scrap_dna_passports.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    sequence_no: Mapped[int] = mapped_column(Integer, nullable=False, default=1)
    event_type: Mapped[str] = mapped_column(
        String(40), nullable=False, default="custody_checkpoint"
    )
    actor_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    actor_role: Mapped[Optional[str]] = mapped_column(String(32), nullable=True)
    previous_custodian_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    next_custodian_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    stage: Mapped[str] = mapped_column(String(32), nullable=False)
    recorded_quantity: Mapped[Optional[Decimal]] = mapped_column(
        Numeric(12, 3), nullable=True
    )
    related_resource_type: Mapped[Optional[str]] = mapped_column(
        String(40), nullable=True
    )
    related_resource_id: Mapped[Optional[str]] = mapped_column(
        String(36), nullable=True
    )
    verification_status: Mapped[str] = mapped_column(
        String(24), nullable=False, default="verified"
    )
    client_event_id: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    location: Mapped[Optional[str]] = mapped_column(String(120), nullable=True)
    notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    prev_event_hash: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    event_hash: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )

    passport = relationship("ScrapDnaPassport", back_populates="events")

    __table_args__ = (
        UniqueConstraint(
            "passport_id",
            "client_event_id",
            name="uq_scrap_dna_events_passport_client_event",
        ),
        Index("ix_scrap_dna_events_passport_seq", "passport_id", "sequence_no"),
    )


class ScrapDnaProvenanceLink(Base):
    """Links parent individual collector contributions/passports into collective ScrapDNA passports."""

    __tablename__ = "scrap_dna_provenance_links"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    child_passport_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("scrap_dna_passports.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    parent_passport_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("scrap_dna_passports.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    scrap_pool_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("scrap_pools.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    pool_contribution_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("pool_contributions.id", ondelete="SET NULL"),
        nullable=True,
    )
    collector_inventory_item_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("collector_inventory_items.id", ondelete="SET NULL"),
        nullable=True,
    )
    contributor_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    contributed_quantity: Mapped[Decimal] = mapped_column(Numeric(12, 3), nullable=False)
    unit: Mapped[str] = mapped_column(String(16), nullable=False, default="kg")
    share_percentage: Mapped[Decimal] = mapped_column(Numeric(6, 2), nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )

    child_passport = relationship(
        "ScrapDnaPassport",
        foreign_keys=[child_passport_id],
        back_populates="provenance_links",
    )

    __table_args__ = (
        CheckConstraint(
            "contributed_quantity > 0",
            name="ck_scrap_dna_provenance_positive_qty",
        ),
        UniqueConstraint(
            "child_passport_id",
            "contributor_user_id",
            "pool_contribution_id",
            name="uq_scrap_dna_provenance_unique_link",
        ),
    )


class ScrapDnaEvidence(Base):
    """Authenticated photographic, weighment, dispatch, or certification evidence attached to a passport."""

    __tablename__ = "scrap_dna_evidences"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    passport_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("scrap_dna_passports.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    event_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("scrap_dna_events.id", ondelete="SET NULL"),
        nullable=True,
    )
    uploaded_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    uploaded_by_role: Mapped[Optional[str]] = mapped_column(String(32), nullable=True)
    evidence_type: Mapped[str] = mapped_column(String(40), nullable=False)
    title: Mapped[str] = mapped_column(String(160), nullable=False)
    file_path: Mapped[str] = mapped_column(String(255), nullable=False)
    content_type: Mapped[str] = mapped_column(String(64), nullable=False)
    file_size_bytes: Mapped[int] = mapped_column(Integer, nullable=False)
    sha256_digest: Mapped[str] = mapped_column(String(64), nullable=False)
    is_private: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )

    passport = relationship("ScrapDnaPassport", back_populates="evidences")

    __table_args__ = (
        CheckConstraint(
            "evidence_type IN ('material_photo', 'collection_photo', 'weighment_record', 'pickup_confirmation', 'auction_award_doc', 'transport_dispatch', 'recycler_intake_receipt', 'processing_confirmation')",
            name="ck_scrap_dna_evidences_valid_type",
        ),
        CheckConstraint("file_size_bytes > 0", name="ck_scrap_dna_evidences_positive_size"),
    )
