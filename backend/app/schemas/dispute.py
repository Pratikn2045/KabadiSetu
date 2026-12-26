"""Pydantic schemas for Unified Complaint & Dispute Centre and Role-Specific Onboarding."""

from __future__ import annotations

from datetime import datetime
from typing import Any, Dict, List, Literal, Optional

from pydantic import BaseModel, ConfigDict, Field


DisputeSubjectTypeLiteral = Literal[
    "pickup",
    "transaction",
    "listing",
    "auction_award",
    "material_batch",
    "account_platform",
]
DisputePriorityLiteral = Literal["low", "normal", "high", "urgent"]
DisputeStatusLiteral = Literal[
    "open",
    "under_review",
    "awaiting_party",
    "resolved",
    "rejected",
    "closed",
]
EvidenceKindLiteral = Literal["image", "payment_proof", "receipt", "document"]


class DisputeCreateRequest(BaseModel):
    """Creates a unified complaint/dispute case. Payer/payee/opened_by/against_user_id derived strictly on server."""

    subject_type: DisputeSubjectTypeLiteral
    subject_id: Optional[str] = Field(default=None, max_length=64)
    dispute_category: str = Field(..., min_length=2, max_length=64)
    title: str = Field(..., min_length=4, max_length=180)
    description: str = Field(..., min_length=8, max_length=3000)
    priority: DisputePriorityLiteral = "normal"


class DisputeResponseCreateRequest(BaseModel):
    """Participant or Admin message/response on an active dispute."""

    message: str = Field(..., min_length=2, max_length=3000)


class DisputeAdminAssignRequest(BaseModel):
    assigned_admin_id: Optional[str] = Field(default=None, max_length=36)
    note: Optional[str] = Field(default=None, max_length=500)


class DisputeAdminNoteRequest(BaseModel):
    note: str = Field(..., min_length=2, max_length=3000)


class DisputeAdminActionRequest(BaseModel):
    status: Literal["under_review", "awaiting_party", "resolved", "rejected", "closed"]
    awaiting_party_role: Optional[Literal["opener", "against"]] = None
    admin_decision_code: Optional[str] = Field(default=None, max_length=64)
    resolution_summary: Optional[str] = Field(default=None, max_length=3000)
    request_evidence_note: Optional[str] = Field(default=None, max_length=1000)


class DisputeEvidenceOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    dispute_id: str
    uploaded_by_user_id: Optional[str] = None
    evidence_kind: str
    original_filename: str
    content_type: str
    file_size_bytes: int
    sha256_hash: str
    linked_receipt_code: Optional[str] = None
    linked_payment_order_ref: Optional[str] = None
    caption: Optional[str] = None
    download_url: str
    created_at: datetime


class DisputeEventOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    dispute_id: str
    actor_user_id: Optional[str] = None
    actor_name: Optional[str] = None
    actor_role: str
    event_type: str
    message: str
    is_internal_admin_only: bool = False
    evidence_id: Optional[str] = None
    created_at: datetime


class DisputePaymentContextOut(BaseModel):
    """Non-mutating read-only payment context shown on transaction/auction disputes."""

    transaction_reference: Optional[str] = None
    payment_status: Optional[str] = None
    payment_mode: Optional[str] = None
    gateway_order_reference: Optional[str] = None
    order_status: Optional[str] = None
    order_amount_inr: Optional[float] = None
    receipt_codes: List[str] = Field(default_factory=list)


class DisputeOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    case_reference: str
    opened_by_user_id: str
    opened_by_name: Optional[str] = None
    opened_by_role: str
    against_user_id: Optional[str] = None
    against_user_name: Optional[str] = None
    subject_type: str
    subject_id: Optional[str] = None
    dispute_category: str
    title: str
    description: str
    priority: str
    status: str
    awaiting_user_id: Optional[str] = None
    assigned_admin_id: Optional[str] = None
    admin_decision_code: Optional[str] = None
    resolution_summary: Optional[str] = None
    resolved_at: Optional[datetime] = None
    closed_at: Optional[datetime] = None
    created_at: datetime
    updated_at: datetime
    payment_context: Optional[DisputePaymentContextOut] = None
    events: List[DisputeEventOut] = Field(default_factory=list)
    evidence_items: List[DisputeEvidenceOut] = Field(default_factory=list)


class AdminDisputeOverviewOut(BaseModel):
    total_cases: int
    open_count: int
    under_review_count: int
    awaiting_party_count: int
    resolved_count: int
    rejected_count: int
    closed_count: int
    cases: List[DisputeOut] = Field(default_factory=list)


class OnboardingStepDefOut(BaseModel):
    step_key: str
    order: int
    title: str
    description: str
    action_label: str
    action_route: str
    completed: bool = False


class RoleOnboardingStateOut(BaseModel):
    role: str
    role_title: str
    privacy_notice: Optional[str] = None
    completed: bool
    skipped: bool = False
    last_step_index: int = 0
    completed_steps_count: int
    total_steps_count: int
    progress_percentage: int
    onboarding_completed_at: Optional[datetime] = None
    steps: List[OnboardingStepDefOut] = Field(default_factory=list)


class RoleOnboardingUpdateRequest(BaseModel):
    toggle_step_key: Optional[str] = Field(default=None, max_length=64)
    step_completed: Optional[bool] = None
    completed_step_keys: Optional[List[str]] = None
    last_step_index: Optional[int] = Field(default=None, ge=0, le=50)
    mark_completed: Optional[bool] = None
    mark_skipped: Optional[bool] = None
    reset: Optional[bool] = None
