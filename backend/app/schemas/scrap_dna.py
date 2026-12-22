"""Pydantic schemas for Advanced ScrapDNA Digital Material Passports & Traceability (Phase 5)."""

from __future__ import annotations

from datetime import datetime
from decimal import Decimal
from typing import List, Literal, Optional

from pydantic import BaseModel, ConfigDict, Field, field_validator

VALID_PASSPORT_STAGES = {
    "listed",
    "collected",
    "pooled",
    "auctioned",
    "transferred",
    "received_by_recycler",
    "processed",
    "recycled_recovered",
    "rejected_disposed",
}

VALID_PROCESSING_STATUSES = {
    "not_started",
    "received",
    "quality_inspected",
    "sorted",
    "processed",
    "recycled_recovered",
    "rejected_disposed",
}

VALID_EVIDENCE_TYPES = {
    "material_photo",
    "collection_photo",
    "weighment_record",
    "pickup_confirmation",
    "auction_award_doc",
    "transport_dispatch",
    "recycler_intake_receipt",
    "processing_confirmation",
}


class ScrapDnaCreateRequest(BaseModel):
    """Issues a traceable ScrapDNA QR passport for a scrap bundle or batch."""

    material_category: str = Field(..., min_length=2, max_length=64)
    material_grade: Optional[str] = Field(default=None, max_length=64)
    quality: Literal["clean", "mixed", "graded"] = "clean"
    weight_kg: float = Field(..., gt=0, le=100000)
    unit: Literal["kg", "ton"] = "kg"
    origin_city: Optional[str] = Field(default=None, max_length=100)
    listing_id: Optional[str] = Field(default=None, max_length=36)
    pickup_id: Optional[str] = Field(default=None, max_length=36)
    batch_id: Optional[str] = Field(default=None, max_length=36)
    initial_stage: str = Field(default="listed")
    location: Optional[str] = Field(default=None, max_length=120)
    notes: Optional[str] = Field(default=None, max_length=1000)
    expires_in_days: int = Field(default=180, ge=1, le=3650)

    @field_validator("initial_stage")
    @classmethod
    def _validate_stage(cls, v: str) -> str:
        cleaned = v.strip().lower()
        if cleaned not in VALID_PASSPORT_STAGES:
            raise ValueError("Invalid initial_stage for ScrapDNA passport.")
        return cleaned


class ScrapDnaFromSourceRequest(BaseModel):
    """Issue or retrieve a traceability-linked passport from a verified workflow entity."""

    source_type: Literal[
        "listing",
        "pickup",
        "inventory_lot",
        "collective_pool",
        "auction",
        "recycler_batch",
    ]
    source_id: str = Field(..., min_length=1, max_length=36)
    expires_in_days: int = Field(default=365, ge=1, le=3650)


class ScrapDnaEventCreateRequest(BaseModel):
    """Records a custody or processing checkpoint scan on an existing passport."""

    stage: str
    event_type: Optional[str] = Field(default=None, max_length=40)
    recorded_quantity: Optional[Decimal] = Field(default=None, gt=0)
    client_event_id: Optional[str] = Field(default=None, max_length=64)
    location: Optional[str] = Field(default=None, max_length=120)
    notes: Optional[str] = Field(default=None, max_length=1000)

    @field_validator("stage")
    @classmethod
    def _validate_stage(cls, v: str) -> str:
        cleaned = v.strip().lower()
        if cleaned not in VALID_PASSPORT_STAGES:
            raise ValueError("Invalid ScrapDNA checkpoint stage.")
        return cleaned


class ScrapDnaTransferRequest(BaseModel):
    """Verified custody handover from current custodian to another registered partner."""

    to_custodian_id: str = Field(..., min_length=1, max_length=36)
    stage: str = Field(default="transferred")
    recorded_quantity: Optional[Decimal] = Field(default=None, gt=0)
    client_event_id: Optional[str] = Field(default=None, max_length=64)
    location: Optional[str] = Field(default=None, max_length=120)
    notes: Optional[str] = Field(default=None, max_length=500)

    @field_validator("stage")
    @classmethod
    def _validate_stage(cls, v: str) -> str:
        cleaned = v.strip().lower()
        if cleaned not in VALID_PASSPORT_STAGES:
            raise ValueError("Invalid ScrapDNA transfer stage.")
        return cleaned


class ScrapDnaProcessingRequest(BaseModel):
    """Recycler or Admin processing stage update with honest claim level tracking."""

    processing_status: str
    measured_weight_kg: Optional[Decimal] = Field(default=None, gt=0)
    claim_level: Literal["declared_by_recycler", "independently_certified"] = (
        "declared_by_recycler"
    )
    client_event_id: Optional[str] = Field(default=None, max_length=64)
    location: Optional[str] = Field(default=None, max_length=120)
    notes: Optional[str] = Field(default=None, max_length=1000)

    @field_validator("processing_status")
    @classmethod
    def _validate_processing(cls, v: str) -> str:
        cleaned = v.strip().lower()
        if cleaned not in VALID_PROCESSING_STATUSES or cleaned == "not_started":
            raise ValueError("Invalid processing_status transition.")
        return cleaned


class ScrapDnaAdminAuditRequest(BaseModel):
    """Admin-only verification override or correction audit entry."""

    verification_status: Literal[
        "unverified",
        "evidence_attached",
        "custody_verified",
        "independently_audited",
    ]
    processing_claim_level: Optional[
        Literal["none", "declared_by_recycler", "independently_certified"]
    ] = None
    notes: str = Field(..., min_length=3, max_length=1000)


class ScrapDnaEventOut(BaseModel):
    """Single immutable hash-linked custody event inside an authenticated ScrapDNA timeline."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    passport_id: str
    sequence_no: int = 1
    event_type: str = "custody_checkpoint"
    actor_user_id: Optional[str] = None
    actor_name: Optional[str] = None
    actor_role: Optional[str] = None
    previous_custodian_id: Optional[str] = None
    next_custodian_id: Optional[str] = None
    stage: str
    recorded_quantity: Optional[Decimal] = None
    related_resource_type: Optional[str] = None
    related_resource_id: Optional[str] = None
    verification_status: str = "verified"
    location: Optional[str] = None
    notes: Optional[str] = None
    prev_event_hash: Optional[str] = None
    event_hash: Optional[str] = None
    created_at: datetime


class PublicScrapDnaEventOut(BaseModel):
    """Privacy-safe public custody checkpoint (exposes zero actor IDs or contact info)."""

    model_config = ConfigDict(from_attributes=True)

    sequence_no: int = 1
    event_type: str = "custody_checkpoint"
    stage: str
    location: Optional[str] = None
    verification_status: str = "verified"
    created_at: datetime


class ScrapDnaProvenanceOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    child_passport_id: str
    parent_passport_id: Optional[str] = None
    scrap_pool_id: Optional[str] = None
    pool_contribution_id: Optional[str] = None
    collector_inventory_item_id: Optional[str] = None
    contributor_user_id: str
    contributor_name: Optional[str] = None
    contributed_quantity: Decimal
    unit: str
    share_percentage: Decimal
    created_at: datetime


class ScrapDnaEvidenceOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    passport_id: str
    event_id: Optional[str] = None
    uploaded_by_user_id: Optional[str] = None
    uploaded_by_role: Optional[str] = None
    evidence_type: str
    title: str
    content_type: str
    file_size_bytes: int
    sha256_digest: str
    is_private: bool
    file_url: str
    notes: Optional[str] = None
    created_at: datetime


class ScrapDnaPassportOut(BaseModel):
    """Full ScrapDNA Material Passport for authenticated stakeholders."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    passport_code: str
    qr_payload: str
    source_type: str = "manual"
    listing_id: Optional[str] = None
    pickup_id: Optional[str] = None
    collector_inventory_item_id: Optional[str] = None
    collector_group_id: Optional[str] = None
    scrap_pool_id: Optional[str] = None
    auction_id: Optional[str] = None
    auction_award_id: Optional[str] = None
    batch_id: Optional[str] = None
    household_user_id: Optional[str] = None
    collector_user_id: Optional[str] = None
    recycler_user_id: Optional[str] = None
    material_category: str
    material_grade: Optional[str] = None
    quality: str = "clean"
    weight_kg: float
    initial_quantity: Optional[Decimal] = None
    current_quantity: Optional[Decimal] = None
    unit: str = "kg"
    origin_city: Optional[str] = None
    created_by_user_id: Optional[str] = None
    current_custodian_id: Optional[str] = None
    current_custodian_name: Optional[str] = None
    current_stage: str
    verification_status: str = "unverified"
    processing_status: str = "not_started"
    processing_claim_level: str = "none"
    auction_payment_status: Optional[str] = None
    auction_code: Optional[str] = None
    declared_vs_received_diff_kg: Optional[Decimal] = None
    expires_at: Optional[datetime] = None
    is_expired: bool = False
    signature_valid: bool = True
    event_chain_valid: bool = True
    created_at: datetime
    updated_at: datetime
    events: List[ScrapDnaEventOut] = Field(default_factory=list)
    provenance_links: List[ScrapDnaProvenanceOut] = Field(default_factory=list)
    evidences: List[ScrapDnaEvidenceOut] = Field(default_factory=list)


class PublicScrapDnaOut(BaseModel):
    """Privacy-safe public QR verification response (zero user IDs or contact details)."""

    passport_code: str
    qr_payload: str
    source_type: str = "manual"
    material_category: str
    material_grade: Optional[str] = None
    quality: str = "clean"
    weight_kg: float
    unit: str = "kg"
    origin_city: Optional[str] = None
    current_stage: str
    verification_status: str = "unverified"
    processing_status: str = "not_started"
    processing_claim_level: str = "none"
    evidence_count: int = 0
    contributor_count: int = 0
    expires_at: Optional[datetime] = None
    is_expired: bool = False
    signature_valid: bool = True
    event_chain_valid: bool = True
    created_at: datetime
    events: List[PublicScrapDnaEventOut] = Field(default_factory=list)
