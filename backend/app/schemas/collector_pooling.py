"""Pydantic schemas for Collective Scrap Pooling & Smart Matching (Phase 2)."""

from __future__ import annotations

from datetime import date, datetime
from decimal import Decimal
from typing import List, Literal, Optional

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

GroupMemberRole = Literal["leader", "member"]
GroupMemberStatus = Literal["invited", "active", "left", "removed"]
PoolQualityRule = Literal["any", "clean", "mixed"]
ContributionQuality = Literal["clean", "mixed"]
ContributionSourceType = Literal["inventory_lot", "pickup", "direct_collection"]
PoolStatus = Literal["draft", "open", "collecting", "ready", "completed", "cancelled"]
ContributionStatus = Literal[
    "proposed", "accepted", "reserved", "withdrawn", "completed", "rejected"
]


def _clean_optional(val: Optional[str]) -> Optional[str]:
    if val is None:
        return None
    cleaned = val.strip()
    return cleaned or None


def _clean_token(val: str) -> str:
    return val.strip().lower()


class CollectorGroupCreate(BaseModel):
    """Create a voluntary collector group; creator becomes the active leader."""

    name: str = Field(..., min_length=2, max_length=140)
    description: Optional[str] = Field(default=None, max_length=1000)
    city: Optional[str] = Field(default=None, max_length=100)
    area: Optional[str] = Field(default=None, max_length=120)
    primary_material: Optional[str] = Field(default=None, max_length=64)

    @field_validator("name")
    @classmethod
    def _clean_name(cls, v: str) -> str:
        cleaned = v.strip()
        if len(cleaned) < 2:
            raise ValueError("Group name must be at least 2 characters.")
        return cleaned

    @field_validator("description", "city", "area")
    @classmethod
    def _trim_optional(cls, v: Optional[str]) -> Optional[str]:
        return _clean_optional(v)

    @field_validator("primary_material")
    @classmethod
    def _clean_material(cls, v: Optional[str]) -> Optional[str]:
        cleaned = _clean_optional(v)
        return cleaned.lower() if cleaned else None


class CollectorGroupUpdate(BaseModel):
    """Update collector group details (leader/admin only)."""

    name: Optional[str] = Field(default=None, min_length=2, max_length=140)
    description: Optional[str] = Field(default=None, max_length=1000)
    city: Optional[str] = Field(default=None, max_length=100)
    area: Optional[str] = Field(default=None, max_length=120)
    primary_material: Optional[str] = Field(default=None, max_length=64)
    is_active: Optional[bool] = None

    @field_validator("name")
    @classmethod
    def _clean_name(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return None
        cleaned = v.strip()
        if len(cleaned) < 2:
            raise ValueError("Group name must be at least 2 characters.")
        return cleaned

    @field_validator("description", "city", "area")
    @classmethod
    def _trim_optional(cls, v: Optional[str]) -> Optional[str]:
        return _clean_optional(v)

    @field_validator("primary_material")
    @classmethod
    def _clean_material(cls, v: Optional[str]) -> Optional[str]:
        cleaned = _clean_optional(v)
        return cleaned.lower() if cleaned else None


class CollectorGroupMemberInviteRequest(BaseModel):
    """Invite another registered collector by user ID, email, or phone."""

    collector_user_id: Optional[str] = Field(default=None, max_length=36)
    email_or_phone: Optional[str] = Field(default=None, max_length=255)
    member_role: GroupMemberRole = "member"

    @field_validator("collector_user_id", "email_or_phone")
    @classmethod
    def _trim_optional(cls, v: Optional[str]) -> Optional[str]:
        return _clean_optional(v)

    @model_validator(mode="after")
    def _validate_target(self) -> "CollectorGroupMemberInviteRequest":
        if not self.collector_user_id and not self.email_or_phone:
            raise ValueError("Provide either collector_user_id or email_or_phone.")
        return self


class CollectorGroupMemberOut(BaseModel):
    """Collector group member or pending invite summary."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    group_id: str
    user_id: str
    collector_name: str
    collector_city: Optional[str] = None
    collector_area: Optional[str] = None
    member_role: GroupMemberRole
    status: GroupMemberStatus
    invited_by_user_id: Optional[str] = None
    joined_at: Optional[datetime] = None
    left_at: Optional[datetime] = None
    created_at: datetime


class CollectorGroupOut(BaseModel):
    """Summary of a collector group visible to collectors."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    name: str
    description: Optional[str] = None
    leader_user_id: str
    leader_name: str
    city: Optional[str] = None
    area: Optional[str] = None
    primary_material: Optional[str] = None
    is_active: bool
    active_member_count: int
    active_pool_count: int
    my_membership_status: Optional[GroupMemberStatus] = None
    my_member_role: Optional[GroupMemberRole] = None
    created_at: datetime
    updated_at: datetime


class CollectorGroupDetailOut(CollectorGroupOut):
    """Detailed collector group with member roster."""

    members: List[CollectorGroupMemberOut] = Field(default_factory=list)


class ScrapPoolCreate(BaseModel):
    """Create a material-compatible scrap pool inside a group."""

    group_id: str = Field(..., min_length=1, max_length=36)
    title: str = Field(..., min_length=3, max_length=160)
    material_category: str = Field(..., min_length=2, max_length=64)
    material_grade: Optional[str] = Field(default=None, max_length=64)
    accepted_quality: PoolQualityRule = "any"
    unit: str = Field(default="kg", min_length=1, max_length=16)
    target_quantity: Decimal = Field(..., gt=Decimal("0"))
    min_threshold_quantity: Decimal = Field(..., gt=Decimal("0"))
    city: Optional[str] = Field(default=None, max_length=100)
    area: Optional[str] = Field(default=None, max_length=120)
    notes: Optional[str] = Field(default=None, max_length=1500)
    open_immediately: bool = False

    @field_validator("title")
    @classmethod
    def _clean_title(cls, v: str) -> str:
        cleaned = v.strip()
        if len(cleaned) < 3:
            raise ValueError("Pool title must be at least 3 characters.")
        return cleaned

    @field_validator("material_category", "unit")
    @classmethod
    def _clean_required_token(cls, v: str) -> str:
        cleaned = _clean_token(v)
        if not cleaned:
            raise ValueError("Value must not be blank.")
        return cleaned

    @field_validator("material_grade")
    @classmethod
    def _clean_grade(cls, v: Optional[str]) -> Optional[str]:
        cleaned = _clean_optional(v)
        return cleaned.lower() if cleaned else None

    @field_validator("city", "area", "notes")
    @classmethod
    def _trim_optional(cls, v: Optional[str]) -> Optional[str]:
        return _clean_optional(v)

    @model_validator(mode="after")
    def _validate_thresholds(self) -> "ScrapPoolCreate":
        if self.min_threshold_quantity > self.target_quantity:
            raise ValueError(
                "min_threshold_quantity cannot exceed target_quantity."
            )
        return self


class ScrapPoolCompleteRequest(BaseModel):
    """Complete a ready scrap pool after all contributors approve commitment."""

    completed_reference: Optional[str] = Field(default=None, max_length=120)
    notes: Optional[str] = Field(default=None, max_length=1000)

    @field_validator("completed_reference", "notes")
    @classmethod
    def _trim_optional(cls, v: Optional[str]) -> Optional[str]:
        return _clean_optional(v)


class ScrapPoolCancelRequest(BaseModel):
    """Cancel a non-completed pool and release any reserved/accepted inventory."""

    reason: Optional[str] = Field(default=None, max_length=1000)

    @field_validator("reason")
    @classmethod
    def _trim_optional(cls, v: Optional[str]) -> Optional[str]:
        return _clean_optional(v)


class PoolContributionCreate(BaseModel):
    """Voluntary material contribution proposal with explicit consent."""

    inventory_item_id: Optional[str] = Field(default=None, max_length=36)
    material_category: str = Field(..., min_length=2, max_length=64)
    material_grade: Optional[str] = Field(default=None, max_length=64)
    quality: ContributionQuality = "clean"
    quantity: Decimal = Field(..., gt=Decimal("0"))
    unit: str = Field(default="kg", min_length=1, max_length=16)
    source_type: ContributionSourceType = "inventory_lot"
    location: Optional[str] = Field(default=None, max_length=160)
    contribution_date: Optional[date] = None
    consent_confirmed: bool
    notes: Optional[str] = Field(default=None, max_length=1000)

    @field_validator("material_category", "unit")
    @classmethod
    def _clean_required_token(cls, v: str) -> str:
        cleaned = _clean_token(v)
        if not cleaned:
            raise ValueError("Value must not be blank.")
        return cleaned

    @field_validator("material_grade")
    @classmethod
    def _clean_grade(cls, v: Optional[str]) -> Optional[str]:
        cleaned = _clean_optional(v)
        return cleaned.lower() if cleaned else None

    @field_validator("inventory_item_id", "location", "notes")
    @classmethod
    def _trim_optional(cls, v: Optional[str]) -> Optional[str]:
        return _clean_optional(v)

    @field_validator("consent_confirmed")
    @classmethod
    def _must_consent(cls, v: bool) -> bool:
        if not v:
            raise ValueError(
                "Explicit consent (consent_confirmed=true) is required to pool material."
            )
        return v


class PoolContributionRejectRequest(BaseModel):
    """Reason for rejecting a proposed contribution."""

    reason: Optional[str] = Field(default=None, max_length=500)

    @field_validator("reason")
    @classmethod
    def _trim_optional(cls, v: Optional[str]) -> Optional[str]:
        return _clean_optional(v)


class PoolContributionOut(BaseModel):
    """Individual contributor lot commitment with ownership attribution."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    pool_id: str
    collector_user_id: str
    collector_name: str
    inventory_item_id: Optional[str] = None
    material_category: str
    material_grade: Optional[str] = None
    quality: ContributionQuality
    quantity: Decimal
    unit: str
    source_type: ContributionSourceType
    location: Optional[str] = None
    contribution_date: date
    consent_confirmed: bool
    status: ContributionStatus
    member_approved_for_commit: bool
    approved_at: Optional[datetime] = None
    notes: Optional[str] = None
    created_at: datetime
    updated_at: datetime


class PoolContributorSummaryOut(BaseModel):
    """Aggregated contributor ownership & share in a scrap pool."""

    collector_user_id: str
    collector_name: str
    proposed_quantity: Decimal
    available_quantity: Decimal
    reserved_quantity: Decimal
    withdrawn_quantity: Decimal
    completed_quantity: Decimal
    active_quantity: Decimal
    committed_quantity: Decimal
    share_percentage: Decimal
    all_active_approved_for_commit: bool
    latest_approved_at: Optional[datetime] = None


class PoolMaterialSummaryOut(BaseModel):
    """Material-level pooled quantities separated by lifecycle bucket."""

    material_category: str
    material_grade: Optional[str] = None
    unit: str
    proposed_quantity: Decimal
    available_quantity: Decimal
    reserved_quantity: Decimal
    withdrawn_quantity: Decimal
    completed_quantity: Decimal
    total_active_quantity: Decimal


class PoolInventoryBreakdownOut(BaseModel):
    """Full transparent breakdown of pooled inventory and ownership."""

    pool_id: str
    target_quantity: Decimal
    min_threshold_quantity: Decimal
    proposed_quantity: Decimal
    available_quantity: Decimal
    reserved_quantity: Decimal
    withdrawn_quantity: Decimal
    completed_quantity: Decimal
    total_committed_quantity: Decimal
    remaining_to_target: Decimal
    threshold_met: bool
    all_contributors_approved_for_commit: bool
    material_breakdown: List[PoolMaterialSummaryOut] = Field(default_factory=list)
    contributor_attribution: List[PoolContributorSummaryOut] = Field(
        default_factory=list
    )


class PoolLifecycleEventOut(BaseModel):
    """Audit trail entry for pool status and contribution events."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    pool_id: str
    actor_user_id: Optional[str] = None
    actor_name: Optional[str] = None
    event_type: str
    from_status: Optional[str] = None
    to_status: Optional[str] = None
    notes: Optional[str] = None
    created_at: datetime


class ScrapPoolOut(BaseModel):
    """Scrap pool summary with live pooled inventory counters."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    group_id: str
    group_name: str
    created_by_user_id: str
    created_by_name: str
    title: str
    material_category: str
    material_grade: Optional[str] = None
    accepted_quality: PoolQualityRule
    unit: str
    target_quantity: Decimal
    min_threshold_quantity: Decimal
    city: Optional[str] = None
    area: Optional[str] = None
    status: PoolStatus
    notes: Optional[str] = None
    completed_reference: Optional[str] = None
    proposed_quantity: Decimal
    available_quantity: Decimal
    reserved_quantity: Decimal
    withdrawn_quantity: Decimal
    completed_quantity: Decimal
    total_committed_quantity: Decimal
    contributor_count: int
    threshold_met: bool
    all_contributors_approved_for_commit: bool
    created_at: datetime
    updated_at: datetime
    completed_at: Optional[datetime] = None
    cancelled_at: Optional[datetime] = None


class ScrapPoolDetailOut(ScrapPoolOut):
    """Full scrap pool detail including inventory breakdown, contributions, and audit trail."""

    inventory_breakdown: PoolInventoryBreakdownOut
    contributions: List[PoolContributionOut] = Field(default_factory=list)
    lifecycle_events: List[PoolLifecycleEventOut] = Field(default_factory=list)


class PoolCandidateCollectorOut(BaseModel):
    """Explainable recommendation of a compatible collector for a scrap pool."""

    collector_user_id: str
    collector_name: str
    city: Optional[str] = None
    area: Optional[str] = None
    participation_status: Literal["confirmed_member", "recommended_candidate"]
    compatible_available_quantity: Decimal
    unit: str
    compatible_lot_count: int
    distance_km: Optional[float] = None
    suitability_score: float = Field(..., ge=0.0, le=100.0)
    match_reasons: List[str] = Field(default_factory=list)


class PoolCollectorMatchResponse(BaseModel):
    """Smart matching recommendations of collectors for a specific pool."""

    pool_id: str
    material_category: str
    material_grade: Optional[str] = None
    unit: str
    remaining_to_target: Decimal
    geolocation_available: bool = False
    distance_note: str
    recommendations: List[PoolCandidateCollectorOut] = Field(default_factory=list)


class RecommendedPoolOut(BaseModel):
    """Explainable recommendation of an open/collecting scrap pool for the current collector."""

    pool_id: str
    group_id: str
    group_name: str
    title: str
    material_category: str
    material_grade: Optional[str] = None
    accepted_quality: PoolQualityRule
    unit: str
    status: PoolStatus
    city: Optional[str] = None
    area: Optional[str] = None
    target_quantity: Decimal
    remaining_to_target: Decimal
    my_compatible_available_quantity: Decimal
    distance_km: Optional[float] = None
    participation_status: Literal["confirmed_member", "recommended_candidate"]
    suitability_score: float = Field(..., ge=0.0, le=100.0)
    match_reasons: List[str] = Field(default_factory=list)


class CollectorPoolMatchResponse(BaseModel):
    """Smart matching recommendations of pools for the current collector."""

    collector_user_id: str
    geolocation_available: bool = False
    distance_note: str
    recommendations: List[RecommendedPoolOut] = Field(default_factory=list)
