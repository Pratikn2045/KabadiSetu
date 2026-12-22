"""SQLAlchemy ORM models for Phase 7: Informal Worker Profile, Training, Safety, Welfare & Group Initiatives."""

from __future__ import annotations

import uuid
from datetime import date, datetime, timezone
from typing import Optional

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    Date,
    DateTime,
    ForeignKey,
    Index,
    Integer,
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


WORKER_TYPES = (
    "independent_collector",
    "door_to_door_collector",
    "waste_picker",
    "scrap_aggregator",
    "sorting_worker",
    "approved_other",
)

TRAINING_CATEGORIES = (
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
)

HAZARD_CATEGORIES = (
    "sharp_objects",
    "broken_glass",
    "chemical_exposure",
    "battery_hazards",
    "electronic_waste",
    "fire_hazards",
    "biological_contamination",
    "unsafe_lifting",
    "other",
)

SCHEME_CATEGORIES = (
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
)

SUPPORT_CATEGORIES = (
    "training_enrollment",
    "scheme_information",
    "documentation_guidance",
    "safety_equipment",
    "cooperative_membership",
    "digital_account",
    "approved_other",
)

SUPPORT_STATUSES = (
    "submitted",
    "under_review",
    "more_info_required",
    "referred",
    "resolved",
    "closed",
)


class WorkerProfile(Base):
    """Optional worker profile enrichment linked 1:1 with existing User account (no sensitive credentials)."""

    __tablename__ = "worker_profiles"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        unique=True,
        index=True,
    )
    display_name: Mapped[str] = mapped_column(String(120), nullable=False)
    preferred_language: Mapped[str] = mapped_column(String(8), nullable=False, default="en")
    support_notification_language: Mapped[str] = mapped_column(
        String(8), nullable=False, default="en"
    )
    worker_type: Mapped[str] = mapped_column(
        String(40), nullable=False, default="independent_collector"
    )
    experience_years: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
    work_areas_json: Mapped[str] = mapped_column(Text, nullable=False, default="[]")
    work_categories_json: Mapped[str] = mapped_column(Text, nullable=False, default="[]")
    skills_json: Mapped[str] = mapped_column(Text, nullable=False, default="[]")
    cooperative_affiliation: Mapped[Optional[str]] = mapped_column(String(160), nullable=True)
    safety_trained: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    last_safety_training_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    support_status: Mapped[str] = mapped_column(
        String(32), nullable=False, default="standard"
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    __table_args__ = (
        CheckConstraint(
            "preferred_language IN ('en', 'hi', 'mr')",
            name="ck_worker_profiles_pref_lang",
        ),
        CheckConstraint(
            "support_notification_language IN ('en', 'hi', 'mr')",
            name="ck_worker_profiles_notif_lang",
        ),
        CheckConstraint(
            "experience_years IS NULL OR (experience_years >= 0 AND experience_years <= 80)",
            name="ck_worker_profiles_exp_range",
        ),
    )


class TrainingCourse(Base):
    """Multilingual (EN/HI/MR) worker training & safety curriculum module."""

    __tablename__ = "training_courses"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    slug: Mapped[str] = mapped_column(String(80), unique=True, nullable=False, index=True)
    category: Mapped[str] = mapped_column(String(40), nullable=False, index=True)
    level: Mapped[str] = mapped_column(String(24), nullable=False, default="beginner")
    audience_role: Mapped[str] = mapped_column(String(24), nullable=False, default="all_workers")
    title_en: Mapped[str] = mapped_column(String(180), nullable=False)
    title_hi: Mapped[Optional[str]] = mapped_column(String(180), nullable=True)
    title_mr: Mapped[Optional[str]] = mapped_column(String(180), nullable=True)
    summary_en: Mapped[str] = mapped_column(Text, nullable=False)
    summary_hi: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    summary_mr: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    objectives_json: Mapped[str] = mapped_column(Text, nullable=False, default="[]")
    quiz_questions_json: Mapped[str] = mapped_column(Text, nullable=False, default="[]")
    estimated_minutes: Mapped[int] = mapped_column(Integer, nullable=False, default=15)
    pass_score_pct: Mapped[int] = mapped_column(Integer, nullable=False, default=70)
    offline_cacheable: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    is_published: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True, index=True)
    content_version: Mapped[int] = mapped_column(Integer, nullable=False, default=1)
    created_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    lessons = relationship(
        "TrainingLesson",
        back_populates="course",
        cascade="all, delete-orphan",
        order_by="TrainingLesson.order_index",
    )

    __table_args__ = (
        CheckConstraint("level IN ('beginner', 'intermediate')", name="ck_courses_level"),
        CheckConstraint(
            "pass_score_pct >= 50 AND pass_score_pct <= 100",
            name="ck_courses_pass_score",
        ),
        CheckConstraint("estimated_minutes > 0", name="ck_courses_minutes"),
    )


class TrainingLesson(Base):
    """Short text or image-guided lesson within a TrainingCourse."""

    __tablename__ = "training_lessons"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    course_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("training_courses.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    order_index: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    lesson_type: Mapped[str] = mapped_column(String(24), nullable=False, default="text")
    title_en: Mapped[str] = mapped_column(String(180), nullable=False)
    title_hi: Mapped[Optional[str]] = mapped_column(String(180), nullable=True)
    title_mr: Mapped[Optional[str]] = mapped_column(String(180), nullable=True)
    content_en: Mapped[str] = mapped_column(Text, nullable=False)
    content_hi: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    content_mr: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    media_reference: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)

    course = relationship("TrainingCourse", back_populates="lessons")


class TrainingEnrollment(Base):
    """Worker enrollment, lesson completion tracking, and quiz results."""

    __tablename__ = "training_enrollments"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    course_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("training_courses.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    status: Mapped[str] = mapped_column(String(24), nullable=False, default="enrolled")
    completed_lesson_ids_json: Mapped[str] = mapped_column(
        Text, nullable=False, default="[]"
    )
    progress_pct: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    quiz_score_pct: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
    quiz_passed: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    quiz_attempts: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    enrolled_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    completed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    __table_args__ = (
        UniqueConstraint("course_id", "user_id", name="uq_enrollment_course_user"),
        CheckConstraint(
            "status IN ('enrolled', 'in_progress', 'completed')",
            name="ck_enrollment_status",
        ),
        CheckConstraint(
            "progress_pct >= 0 AND progress_pct <= 100",
            name="ck_enrollment_progress",
        ),
    )


class TrainingCertificate(Base):
    """Issued only after all course lessons AND passing quiz criteria are satisfied."""

    __tablename__ = "training_certificates"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    certificate_code: Mapped[str] = mapped_column(
        String(40), unique=True, nullable=False, index=True
    )
    enrollment_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("training_enrollments.id", ondelete="CASCADE"),
        nullable=False,
        unique=True,
    )
    course_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("training_courses.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    holder_name: Mapped[str] = mapped_column(String(120), nullable=False)
    course_title_en: Mapped[str] = mapped_column(String(180), nullable=False)
    score_pct: Mapped[int] = mapped_column(Integer, nullable=False)
    issued_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )


class SafetyGuide(Base):
    """Admin-managed PPE, hazard awareness, and safe handling guidance (not medical advice)."""

    __tablename__ = "safety_guides"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    category: Mapped[str] = mapped_column(String(40), nullable=False, index=True)
    title_en: Mapped[str] = mapped_column(String(180), nullable=False)
    title_hi: Mapped[Optional[str]] = mapped_column(String(180), nullable=True)
    title_mr: Mapped[Optional[str]] = mapped_column(String(180), nullable=True)
    body_en: Mapped[str] = mapped_column(Text, nullable=False)
    body_hi: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    body_mr: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    ppe_items_json: Mapped[str] = mapped_column(Text, nullable=False, default="[]")
    emergency_notice_en: Mapped[str] = mapped_column(Text, nullable=False)
    emergency_notice_hi: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    emergency_notice_mr: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    is_active: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    created_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )


class SafetyChecklistLog(Base):
    """Daily pre-work PPE & workspace safety checklist logged by worker."""

    __tablename__ = "safety_checklists"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    check_date: Mapped[date] = mapped_column(Date, nullable=False, index=True)
    gloves_available: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    protective_footwear: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    mask_available: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    sharp_objects_checked: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    batteries_ewaste_separated: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    hazardous_materials_isolated: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False
    )
    safe_storage_transport: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )


class SafetyIncidentReport(Base):
    """Private hazard, near-miss, or injury report (visible only to reporter & Admin)."""

    __tablename__ = "safety_incidents"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    reporter_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    hazard_category: Mapped[str] = mapped_column(String(40), nullable=False, index=True)
    report_type: Mapped[str] = mapped_column(String(24), nullable=False, default="near_miss")
    occurred_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    approx_work_area: Mapped[Optional[str]] = mapped_column(String(120), nullable=True)
    description: Mapped[str] = mapped_column(Text, nullable=False)
    evidence_path: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)
    evidence_mime: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    status: Mapped[str] = mapped_column(
        String(24), nullable=False, default="reported", index=True
    )
    admin_review_notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    reviewed_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    reviewed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )

    __table_args__ = (
        CheckConstraint(
            "report_type IN ('near_miss', 'injury', 'hazard')",
            name="ck_safety_incident_type",
        ),
        CheckConstraint(
            "status IN ('reported', 'under_review', 'resolved', 'closed')",
            name="ck_safety_incident_status",
        ),
    )


class WelfareScheme(Base):
    """Admin-verified welfare and support scheme catalogue entry with strict source verification."""

    __tablename__ = "welfare_schemes"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    scheme_name: Mapped[str] = mapped_column(String(200), nullable=False)
    issuing_authority: Mapped[str] = mapped_column(String(180), nullable=False)
    category: Mapped[str] = mapped_column(String(48), nullable=False, index=True)
    description: Mapped[str] = mapped_column(Text, nullable=False)
    state_applicability: Mapped[str] = mapped_column(String(120), nullable=False, default="India")
    intended_beneficiaries: Mapped[str] = mapped_column(Text, nullable=False)
    eligibility_summary: Mapped[str] = mapped_column(Text, nullable=False)
    required_documents_json: Mapped[str] = mapped_column(Text, nullable=False, default="[]")
    official_application_url: Mapped[Optional[str]] = mapped_column(String(500), nullable=True)
    official_info_url: Mapped[str] = mapped_column(String(500), nullable=False)
    source_authority: Mapped[str] = mapped_column(String(180), nullable=False)
    source_verification_date: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    last_reviewed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    effective_date: Mapped[Optional[date]] = mapped_column(Date, nullable=True)
    expiry_date: Mapped[Optional[date]] = mapped_column(Date, nullable=True)
    status: Mapped[str] = mapped_column(
        String(32), nullable=False, default="verification_required", index=True
    )
    verified_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    __table_args__ = (
        CheckConstraint(
            "status IN ('verification_required', 'active', 'inactive', 'expired')",
            name="ck_welfare_scheme_status",
        ),
    )


class WorkerSavedScheme(Base):
    """Bookmarks of welfare schemes saved by a worker."""

    __tablename__ = "saved_worker_schemes"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    user_id: Mapped[str] = mapped_column(
        String(36), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    scheme_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("welfare_schemes.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    saved_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )

    __table_args__ = (
        UniqueConstraint("user_id", "scheme_id", name="uq_saved_scheme_user"),
    )


class WorkerSupportRequest(Base):
    """Assistance & referral request workflow with internal vs user-visible Admin notes."""

    __tablename__ = "worker_support_requests"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    user_id: Mapped[str] = mapped_column(
        String(36), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    request_category: Mapped[str] = mapped_column(String(48), nullable=False, index=True)
    related_scheme_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("welfare_schemes.id", ondelete="SET NULL"),
        nullable=True,
    )
    preferred_language: Mapped[str] = mapped_column(String(8), nullable=False, default="en")
    subject: Mapped[str] = mapped_column(String(180), nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False)
    status: Mapped[str] = mapped_column(
        String(32), nullable=False, default="submitted", index=True
    )
    assigned_contact: Mapped[Optional[str]] = mapped_column(String(140), nullable=True)
    referral_detail: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    resolution_summary: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    user_visible_notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    internal_admin_notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    updated_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    __table_args__ = (
        CheckConstraint(
            "status IN ('submitted', 'under_review', 'more_info_required', 'referred', 'resolved', 'closed')",
            name="ck_worker_support_status",
        ),
    )


class GroupWorkerInitiative(Base):
    """Group-level training sessions, safety events, and support initiatives linked to CollectorGroup."""

    __tablename__ = "group_worker_initiatives"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    group_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("collector_groups.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    course_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("training_courses.id", ondelete="SET NULL"),
        nullable=True,
    )
    initiative_type: Mapped[str] = mapped_column(
        String(32), nullable=False, default="group_training"
    )
    title: Mapped[str] = mapped_column(String(180), nullable=False)
    description: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    scheduled_for: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    admin_reviewed: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    reviewed_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    created_by_user_id: Mapped[Optional[str]] = mapped_column(
        String(36), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )

    __table_args__ = (
        CheckConstraint(
            "initiative_type IN ('group_training', 'safety_awareness', 'shared_resource', 'support_initiative')",
            name="ck_group_initiative_type",
        ),
    )


class GroupInitiativeAttendance(Base):
    """Individual attendance tracking for a CollectorGroup training or safety session."""

    __tablename__ = "group_initiative_attendance"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    initiative_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("group_worker_initiatives.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    attended_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )

    __table_args__ = (
        UniqueConstraint("initiative_id", "user_id", name="uq_group_initiative_user"),
    )
