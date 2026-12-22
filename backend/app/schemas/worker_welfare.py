"""Pydantic schemas for Phase 7: Informal Worker Profile, Training, Safety, Welfare & Group Initiatives."""

from __future__ import annotations

from datetime import date, datetime
from typing import Dict, List, Literal, Optional

from pydantic import BaseModel, Field, field_validator


LanguageCode = Literal["en", "hi", "mr"]
WorkerTypeCode = Literal[
    "independent_collector",
    "door_to_door_collector",
    "waste_picker",
    "scrap_aggregator",
    "sorting_worker",
    "approved_other",
]
TrainingCategoryCode = Literal[
    "waste_segregation",
    "material_grading",
    "scrap_weighing",
    "digital_payments",
    "inventory_business",
    "safe_handling",
    "ppe",
    "fire_chemical_hazard",
    "first_aid",
    "digital_literacy",
    "negotiation_pricing",
    "environmental_recycling",
]
HazardCategoryCode = Literal[
    "sharp_objects",
    "broken_glass",
    "chemical_exposure",
    "battery_hazards",
    "electronic_waste",
    "fire_hazards",
    "biological_contamination",
    "unsafe_lifting",
    "other",
]
SchemeCategoryCode = Literal[
    "worker_identity",
    "social_security",
    "health_accident_insurance",
    "pension_retirement",
    "skill_development",
    "financial_inclusion",
    "self_employment",
    "women_worker_support",
    "municipal_welfare",
    "cooperative_livelihood",
]
SupportCategoryCode = Literal[
    "training_enrollment",
    "scheme_information",
    "documentation_guidance",
    "safety_equipment",
    "cooperative_membership",
    "digital_account",
    "approved_other",
]
SupportStatusCode = Literal[
    "submitted",
    "under_review",
    "more_info_required",
    "referred",
    "resolved",
    "closed",
]


# ---------------------------------------------------------------------------
# PART A — Worker Digital Profile
# ---------------------------------------------------------------------------


class WorkerProfileUpdateRequest(BaseModel):
    display_name: Optional[str] = Field(default=None, min_length=2, max_length=120)
    preferred_language: Optional[LanguageCode] = None
    support_notification_language: Optional[LanguageCode] = None
    worker_type: Optional[WorkerTypeCode] = None
    experience_years: Optional[int] = Field(default=None, ge=0, le=80)
    work_areas: Optional[List[str]] = Field(default=None, max_length=20)
    work_categories: Optional[List[str]] = Field(default=None, max_length=20)
    skills: Optional[List[str]] = Field(default=None, max_length=30)
    cooperative_affiliation: Optional[str] = Field(default=None, max_length=160)


class GroupMembershipSummary(BaseModel):
    group_id: str
    group_name: str
    member_role: str
    status: str


class WorkerProfileOut(BaseModel):
    id: str
    user_id: str
    role: str
    display_name: str
    preferred_language: LanguageCode
    support_notification_language: LanguageCode
    worker_type: WorkerTypeCode
    experience_years: Optional[int] = None
    work_areas: List[str] = Field(default_factory=list)
    work_categories: List[str] = Field(default_factory=list)
    skills: List[str] = Field(default_factory=list)
    cooperative_affiliation: Optional[str] = None
    collector_groups: List[GroupMembershipSummary] = Field(default_factory=list)
    safety_trained: bool = False
    last_safety_training_at: Optional[datetime] = None
    completed_courses_count: int = 0
    certificates_count: int = 0
    support_status: str = "standard"
    updated_at: datetime


# ---------------------------------------------------------------------------
# PART B — Worker Training, Quizzes & Certification
# ---------------------------------------------------------------------------


class QuizQuestionInput(BaseModel):
    question_id: str = Field(..., min_length=1, max_length=40)
    prompt_en: str = Field(..., min_length=4, max_length=400)
    prompt_hi: Optional[str] = None
    prompt_mr: Optional[str] = None
    options_en: List[str] = Field(..., min_length=2, max_length=6)
    options_hi: Optional[List[str]] = None
    options_mr: Optional[List[str]] = None
    correct_index: int = Field(..., ge=0, le=5)


class QuizQuestionPublic(BaseModel):
    question_id: str
    prompt_en: str
    prompt_hi: Optional[str] = None
    prompt_mr: Optional[str] = None
    options_en: List[str] = Field(default_factory=list)
    options_hi: Optional[List[str]] = None
    options_mr: Optional[List[str]] = None


class TrainingLessonInput(BaseModel):
    order_index: int = Field(default=0, ge=0)
    lesson_type: Literal["text", "image_guide"] = "text"
    title_en: str = Field(..., min_length=2, max_length=180)
    title_hi: Optional[str] = None
    title_mr: Optional[str] = None
    content_en: str = Field(..., min_length=5)
    content_hi: Optional[str] = None
    content_mr: Optional[str] = None
    media_reference: Optional[str] = Field(default=None, max_length=255)


class TrainingLessonOut(BaseModel):
    id: str
    order_index: int
    lesson_type: str
    title_en: str
    title_hi: Optional[str] = None
    title_mr: Optional[str] = None
    content_en: str
    content_hi: Optional[str] = None
    content_mr: Optional[str] = None
    media_reference: Optional[str] = None


class TrainingCourseCreateRequest(BaseModel):
    slug: str = Field(..., min_length=3, max_length=80)
    category: TrainingCategoryCode
    level: Literal["beginner", "intermediate"] = "beginner"
    audience_role: Literal["collector", "recycler", "all_workers"] = "all_workers"
    title_en: str = Field(..., min_length=3, max_length=180)
    title_hi: Optional[str] = None
    title_mr: Optional[str] = None
    summary_en: str = Field(..., min_length=5)
    summary_hi: Optional[str] = None
    summary_mr: Optional[str] = None
    objectives: List[str] = Field(default_factory=list, max_length=12)
    estimated_minutes: int = Field(default=15, ge=1, le=240)
    pass_score_pct: int = Field(default=70, ge=50, le=100)
    offline_cacheable: bool = True
    is_published: bool = True
    lessons: List[TrainingLessonInput] = Field(..., min_length=1, max_length=30)
    quiz_questions: List[QuizQuestionInput] = Field(..., min_length=1, max_length=20)


class TrainingEnrollmentSummaryOut(BaseModel):
    id: str
    course_id: str
    user_id: str
    status: str
    completed_lesson_ids: List[str] = Field(default_factory=list)
    progress_pct: int = 0
    quiz_score_pct: Optional[int] = None
    quiz_passed: bool = False
    quiz_attempts: int = 0
    enrolled_at: datetime
    completed_at: Optional[datetime] = None


class TrainingCourseSummaryOut(BaseModel):
    id: str
    slug: str
    category: str
    level: str
    audience_role: str
    title_en: str
    title_hi: Optional[str] = None
    title_mr: Optional[str] = None
    summary_en: str
    summary_hi: Optional[str] = None
    summary_mr: Optional[str] = None
    objectives: List[str] = Field(default_factory=list)
    estimated_minutes: int
    pass_score_pct: int
    offline_cacheable: bool
    is_published: bool
    content_version: int
    lessons_count: int
    quiz_count: int
    enrollment: Optional[TrainingEnrollmentSummaryOut] = None


class TrainingCourseDetailOut(TrainingCourseSummaryOut):
    lessons: List[TrainingLessonOut] = Field(default_factory=list)
    quiz_questions: List[QuizQuestionPublic] = Field(default_factory=list)


class QuizSubmitRequest(BaseModel):
    answers: Dict[str, int] = Field(..., min_length=1)


class TrainingCertificateOut(BaseModel):
    id: str
    certificate_code: str
    course_id: str
    course_title_en: str
    holder_name: str
    score_pct: int
    issued_at: datetime


class QuizSubmitResponse(BaseModel):
    enrollment: TrainingEnrollmentSummaryOut
    score_pct: int
    passed: bool
    pass_score_pct: int
    all_lessons_completed: bool
    certificate: Optional[TrainingCertificateOut] = None
    message: str


# ---------------------------------------------------------------------------
# PART C — Safety Checklists, Guides & Incident Reports
# ---------------------------------------------------------------------------


class SafetyGuideUpsertRequest(BaseModel):
    id: Optional[str] = None
    category: str = Field(..., min_length=2, max_length=40)
    title_en: str = Field(..., min_length=3, max_length=180)
    title_hi: Optional[str] = None
    title_mr: Optional[str] = None
    body_en: str = Field(..., min_length=5)
    body_hi: Optional[str] = None
    body_mr: Optional[str] = None
    ppe_items: List[str] = Field(default_factory=list)
    emergency_notice_en: str = Field(
        default="In any medical, chemical, or fire emergency, stop work immediately and call official emergency services (112 / 108 / 101). App guidance is informational and does not replace medical care.",
    )
    emergency_notice_hi: Optional[str] = None
    emergency_notice_mr: Optional[str] = None
    is_active: bool = True


class SafetyGuideOut(BaseModel):
    id: str
    category: str
    title_en: str
    title_hi: Optional[str] = None
    title_mr: Optional[str] = None
    body_en: str
    body_hi: Optional[str] = None
    body_mr: Optional[str] = None
    ppe_items: List[str] = Field(default_factory=list)
    emergency_notice_en: str
    emergency_notice_hi: Optional[str] = None
    emergency_notice_mr: Optional[str] = None
    is_active: bool
    updated_at: datetime


class SafetyChecklistCreateRequest(BaseModel):
    check_date: Optional[date] = None
    gloves_available: bool = False
    protective_footwear: bool = False
    mask_available: bool = False
    sharp_objects_checked: bool = False
    batteries_ewaste_separated: bool = False
    hazardous_materials_isolated: bool = False
    safe_storage_transport: bool = False
    notes: Optional[str] = Field(default=None, max_length=1000)


class SafetyChecklistOut(BaseModel):
    id: str
    user_id: str
    check_date: date
    gloves_available: bool
    protective_footwear: bool
    mask_available: bool
    sharp_objects_checked: bool
    batteries_ewaste_separated: bool
    hazardous_materials_isolated: bool
    safe_storage_transport: bool
    completed_items_count: int
    total_items_count: int = 7
    notes: Optional[str] = None
    created_at: datetime


class SafetyIncidentAdminReviewRequest(BaseModel):
    status: Literal["reported", "under_review", "resolved", "closed"]
    admin_review_notes: Optional[str] = Field(default=None, max_length=1500)


class SafetyIncidentOut(BaseModel):
    id: str
    reporter_user_id: str
    hazard_category: str
    report_type: str
    occurred_at: datetime
    approx_work_area: Optional[str] = None
    description: str
    has_evidence: bool = False
    evidence_url: Optional[str] = None
    status: str
    admin_review_notes: Optional[str] = None
    reviewed_at: Optional[datetime] = None
    created_at: datetime
    emergency_disclaimer: str = (
        "Safety reports do not replace urgent medical care. For emergencies, contact 112 / 108 / local hospital."
    )


# ---------------------------------------------------------------------------
# PART D — Verified Welfare Scheme Catalogue
# ---------------------------------------------------------------------------


class WelfareSchemeUpsertRequest(BaseModel):
    scheme_name: str = Field(..., min_length=3, max_length=200)
    issuing_authority: str = Field(..., min_length=3, max_length=180)
    category: SchemeCategoryCode
    description: str = Field(..., min_length=10)
    state_applicability: str = Field(default="India", min_length=2, max_length=120)
    intended_beneficiaries: str = Field(..., min_length=4)
    eligibility_summary: str = Field(..., min_length=5)
    required_documents: List[str] = Field(default_factory=list, max_length=25)
    official_application_url: Optional[str] = Field(default=None, max_length=500)
    official_info_url: str = Field(..., min_length=8, max_length=500)
    source_authority: str = Field(..., min_length=3, max_length=180)
    effective_date: Optional[date] = None
    expiry_date: Optional[date] = None
    mark_verified: bool = False
    status: Literal["verification_required", "active", "inactive", "expired"] = (
        "verification_required"
    )

    @field_validator("official_info_url", "official_application_url")
    @classmethod
    def _validate_url(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return None
        cleaned = v.strip()
        if not cleaned:
            return None
        if not (cleaned.startswith("https://") or cleaned.startswith("http://")):
            raise ValueError("Official scheme URL must begin with https:// or http://.")
        return cleaned


class WelfareSchemeOut(BaseModel):
    id: str
    scheme_name: str
    issuing_authority: str
    category: str
    description: str
    state_applicability: str
    intended_beneficiaries: str
    eligibility_summary: str
    required_documents: List[str] = Field(default_factory=list)
    official_application_url: Optional[str] = None
    official_info_url: str
    source_authority: str
    source_verification_date: Optional[datetime] = None
    last_reviewed_at: Optional[datetime] = None
    effective_date: Optional[date] = None
    expiry_date: Optional[date] = None
    status: str
    is_expired: bool = False
    is_verified: bool = False
    warning_banner: Optional[str] = None
    relevance_advisory: str = (
        "Potentially relevant — verify exact eligibility and requirements directly with the issuing authority before applying."
    )
    is_saved: bool = False
    updated_at: datetime


# ---------------------------------------------------------------------------
# PART E — Worker Support & Referral Requests
# ---------------------------------------------------------------------------


class SupportRequestCreate(BaseModel):
    request_category: SupportCategoryCode
    related_scheme_id: Optional[str] = None
    preferred_language: LanguageCode = "en"
    subject: str = Field(..., min_length=4, max_length=180)
    description: str = Field(..., min_length=8, max_length=2500)


class SupportRequestAdminUpdate(BaseModel):
    status: SupportStatusCode
    assigned_contact: Optional[str] = Field(default=None, max_length=140)
    referral_detail: Optional[str] = Field(default=None, max_length=1500)
    resolution_summary: Optional[str] = Field(default=None, max_length=1500)
    user_visible_notes: Optional[str] = Field(default=None, max_length=1500)
    internal_admin_notes: Optional[str] = Field(default=None, max_length=2000)


class WorkerSupportRequestOut(BaseModel):
    """Worker-safe representation: NEVER exposes internal_admin_notes."""

    id: str
    user_id: str
    request_category: str
    related_scheme_id: Optional[str] = None
    preferred_language: str
    subject: str
    description: str
    status: str
    assigned_contact: Optional[str] = None
    referral_detail: Optional[str] = None
    resolution_summary: Optional[str] = None
    user_visible_notes: Optional[str] = None
    created_at: datetime
    updated_at: datetime


class AdminSupportRequestOut(WorkerSupportRequestOut):
    """Admin-only view including internal notes & worker display name."""

    worker_name: Optional[str] = None
    internal_admin_notes: Optional[str] = None


# ---------------------------------------------------------------------------
# PART F — Collective Group Training & Support Initiatives
# ---------------------------------------------------------------------------


class GroupInitiativeCreate(BaseModel):
    group_id: str
    course_id: Optional[str] = None
    initiative_type: Literal[
        "group_training",
        "safety_awareness",
        "shared_resource",
        "support_initiative",
    ] = "group_training"
    title: str = Field(..., min_length=4, max_length=180)
    description: Optional[str] = Field(default=None, max_length=1500)
    scheduled_for: Optional[datetime] = None


class GroupInitiativeOut(BaseModel):
    id: str
    group_id: str
    group_name: Optional[str] = None
    course_id: Optional[str] = None
    initiative_type: str
    title: str
    description: Optional[str] = None
    scheduled_for: Optional[datetime] = None
    admin_reviewed: bool = False
    attendance_count: int = 0
    attended_by_me: bool = False
    created_at: datetime


# ---------------------------------------------------------------------------
# PART G — Admin Aggregate Analytics
# ---------------------------------------------------------------------------


class ProgrammeAnalyticsOut(BaseModel):
    enrolled_workers_count: int
    total_enrollments: int
    completed_enrollments: int
    completion_rate_pct: float
    certificates_issued: int
    top_categories: List[Dict[str, object]] = Field(default_factory=list)
    safety_checklists_logged: int
    safety_trained_workers: int
    reported_incidents_count: int
    incidents_by_status: Dict[str, int] = Field(default_factory=dict)
    support_requests_by_status: Dict[str, int] = Field(default_factory=dict)
    verified_active_schemes_count: int
    saved_schemes_count: int
    group_initiatives_count: int
