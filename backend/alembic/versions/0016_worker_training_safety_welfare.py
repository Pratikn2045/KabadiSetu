"""Phase 7 worker profile enrichment, training, safety, verified welfare schemes & support requests.

Revision ID: 0016_worker_training_safety_welfare
Revises: 0015_vision_valuation_negotiation
Create Date: 2026-12-21
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "0016_worker_training_safety_welfare"
down_revision: Union[str, Sequence[str], None] = "0015_vision_valuation_negotiation"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "worker_profiles",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column("user_id", sa.String(length=36), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False, unique=True),
        sa.Column("display_name", sa.String(length=120), nullable=False),
        sa.Column("preferred_language", sa.String(length=8), nullable=False, server_default="en"),
        sa.Column("support_notification_language", sa.String(length=8), nullable=False, server_default="en"),
        sa.Column("worker_type", sa.String(length=40), nullable=False, server_default="independent_collector"),
        sa.Column("experience_years", sa.Integer(), nullable=True),
        sa.Column("work_areas_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("work_categories_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("skills_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("cooperative_affiliation", sa.String(length=160), nullable=True),
        sa.Column("safety_trained", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("last_safety_training_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("support_status", sa.String(length=32), nullable=False, server_default="standard"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("preferred_language IN ('en', 'hi', 'mr')", name="ck_worker_profiles_pref_lang"),
        sa.CheckConstraint("support_notification_language IN ('en', 'hi', 'mr')", name="ck_worker_profiles_notif_lang"),
        sa.CheckConstraint("experience_years IS NULL OR (experience_years >= 0 AND experience_years <= 80)", name="ck_worker_profiles_exp_range"),
    )
    op.create_index("ix_worker_profiles_user_id", "worker_profiles", ["user_id"])

    op.create_table(
        "training_courses",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column("slug", sa.String(length=80), nullable=False, unique=True),
        sa.Column("category", sa.String(length=40), nullable=False),
        sa.Column("level", sa.String(length=24), nullable=False, server_default="beginner"),
        sa.Column("audience_role", sa.String(length=24), nullable=False, server_default="all_workers"),
        sa.Column("title_en", sa.String(length=180), nullable=False),
        sa.Column("title_hi", sa.String(length=180), nullable=True),
        sa.Column("title_mr", sa.String(length=180), nullable=True),
        sa.Column("summary_en", sa.Text(), nullable=False),
        sa.Column("summary_hi", sa.Text(), nullable=True),
        sa.Column("summary_mr", sa.Text(), nullable=True),
        sa.Column("objectives_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("quiz_questions_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("estimated_minutes", sa.Integer(), nullable=False, server_default="15"),
        sa.Column("pass_score_pct", sa.Integer(), nullable=False, server_default="70"),
        sa.Column("offline_cacheable", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("is_published", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("content_version", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("created_by_user_id", sa.String(length=36), sa.ForeignKey("users.id", ondelete="SET NULL"), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("level IN ('beginner', 'intermediate')", name="ck_courses_level"),
        sa.CheckConstraint("pass_score_pct >= 50 AND pass_score_pct <= 100", name="ck_courses_pass_score"),
        sa.CheckConstraint("estimated_minutes > 0", name="ck_courses_minutes"),
    )
    op.create_index("ix_training_courses_category", "training_courses", ["category"])
    op.create_index("ix_training_courses_is_published", "training_courses", ["is_published"])

    op.create_table(
        "training_lessons",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column("course_id", sa.String(length=36), sa.ForeignKey("training_courses.id", ondelete="CASCADE"), nullable=False),
        sa.Column("order_index", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("lesson_type", sa.String(length=24), nullable=False, server_default="text"),
        sa.Column("title_en", sa.String(length=180), nullable=False),
        sa.Column("title_hi", sa.String(length=180), nullable=True),
        sa.Column("title_mr", sa.String(length=180), nullable=True),
        sa.Column("content_en", sa.Text(), nullable=False),
        sa.Column("content_hi", sa.Text(), nullable=True),
        sa.Column("content_mr", sa.Text(), nullable=True),
        sa.Column("media_reference", sa.String(length=255), nullable=True),
    )
    op.create_index("ix_training_lessons_course_id", "training_lessons", ["course_id"])

    op.create_table(
        "training_enrollments",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column("course_id", sa.String(length=36), sa.ForeignKey("training_courses.id", ondelete="CASCADE"), nullable=False),
        sa.Column("user_id", sa.String(length=36), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("status", sa.String(length=24), nullable=False, server_default="enrolled"),
        sa.Column("completed_lesson_ids_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("progress_pct", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("quiz_score_pct", sa.Integer(), nullable=True),
        sa.Column("quiz_passed", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("quiz_attempts", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("enrolled_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("completed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint("course_id", "user_id", name="uq_enrollment_course_user"),
        sa.CheckConstraint("status IN ('enrolled', 'in_progress', 'completed')", name="ck_enrollment_status"),
        sa.CheckConstraint("progress_pct >= 0 AND progress_pct <= 100", name="ck_enrollment_progress"),
    )
    op.create_index("ix_training_enrollments_course_id", "training_enrollments", ["course_id"])
    op.create_index("ix_training_enrollments_user_id", "training_enrollments", ["user_id"])

    op.create_table(
        "training_certificates",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column("certificate_code", sa.String(length=40), nullable=False, unique=True),
        sa.Column("enrollment_id", sa.String(length=36), sa.ForeignKey("training_enrollments.id", ondelete="CASCADE"), nullable=False, unique=True),
        sa.Column("course_id", sa.String(length=36), sa.ForeignKey("training_courses.id", ondelete="CASCADE"), nullable=False),
        sa.Column("user_id", sa.String(length=36), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("holder_name", sa.String(length=120), nullable=False),
        sa.Column("course_title_en", sa.String(length=180), nullable=False),
        sa.Column("score_pct", sa.Integer(), nullable=False),
        sa.Column("issued_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_training_certificates_course_id", "training_certificates", ["course_id"])
    op.create_index("ix_training_certificates_user_id", "training_certificates", ["user_id"])

    op.create_table(
        "safety_guides",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column("category", sa.String(length=40), nullable=False),
        sa.Column("title_en", sa.String(length=180), nullable=False),
        sa.Column("title_hi", sa.String(length=180), nullable=True),
        sa.Column("title_mr", sa.String(length=180), nullable=True),
        sa.Column("body_en", sa.Text(), nullable=False),
        sa.Column("body_hi", sa.Text(), nullable=True),
        sa.Column("body_mr", sa.Text(), nullable=True),
        sa.Column("ppe_items_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("emergency_notice_en", sa.Text(), nullable=False),
        sa.Column("emergency_notice_hi", sa.Text(), nullable=True),
        sa.Column("emergency_notice_mr", sa.Text(), nullable=True),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("created_by_user_id", sa.String(length=36), sa.ForeignKey("users.id", ondelete="SET NULL"), nullable=True),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_safety_guides_category", "safety_guides", ["category"])

    op.create_table(
        "safety_checklists",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column("user_id", sa.String(length=36), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("check_date", sa.Date(), nullable=False),
        sa.Column("gloves_available", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("protective_footwear", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("mask_available", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("sharp_objects_checked", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("batteries_ewaste_separated", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("hazardous_materials_isolated", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("safe_storage_transport", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_safety_checklists_user_id", "safety_checklists", ["user_id"])
    op.create_index("ix_safety_checklists_check_date", "safety_checklists", ["check_date"])

    op.create_table(
        "safety_incidents",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column("reporter_user_id", sa.String(length=36), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("hazard_category", sa.String(length=40), nullable=False),
        sa.Column("report_type", sa.String(length=24), nullable=False, server_default="near_miss"),
        sa.Column("occurred_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("approx_work_area", sa.String(length=120), nullable=True),
        sa.Column("description", sa.Text(), nullable=False),
        sa.Column("evidence_path", sa.String(length=255), nullable=True),
        sa.Column("evidence_mime", sa.String(length=64), nullable=True),
        sa.Column("status", sa.String(length=24), nullable=False, server_default="reported"),
        sa.Column("admin_review_notes", sa.Text(), nullable=True),
        sa.Column("reviewed_by_user_id", sa.String(length=36), sa.ForeignKey("users.id", ondelete="SET NULL"), nullable=True),
        sa.Column("reviewed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("report_type IN ('near_miss', 'injury', 'hazard')", name="ck_safety_incident_type"),
        sa.CheckConstraint("status IN ('reported', 'under_review', 'resolved', 'closed')", name="ck_safety_incident_status"),
    )
    op.create_index("ix_safety_incidents_reporter_user_id", "safety_incidents", ["reporter_user_id"])
    op.create_index("ix_safety_incidents_status", "safety_incidents", ["status"])

    op.create_table(
        "welfare_schemes",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column("scheme_name", sa.String(length=200), nullable=False),
        sa.Column("issuing_authority", sa.String(length=180), nullable=False),
        sa.Column("category", sa.String(length=48), nullable=False),
        sa.Column("description", sa.Text(), nullable=False),
        sa.Column("state_applicability", sa.String(length=120), nullable=False, server_default="India"),
        sa.Column("intended_beneficiaries", sa.Text(), nullable=False),
        sa.Column("eligibility_summary", sa.Text(), nullable=False),
        sa.Column("required_documents_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("official_application_url", sa.String(length=500), nullable=True),
        sa.Column("official_info_url", sa.String(length=500), nullable=False),
        sa.Column("source_authority", sa.String(length=180), nullable=False),
        sa.Column("source_verification_date", sa.DateTime(timezone=True), nullable=True),
        sa.Column("last_reviewed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("effective_date", sa.Date(), nullable=True),
        sa.Column("expiry_date", sa.Date(), nullable=True),
        sa.Column("status", sa.String(length=32), nullable=False, server_default="verification_required"),
        sa.Column("verified_by_user_id", sa.String(length=36), sa.ForeignKey("users.id", ondelete="SET NULL"), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("status IN ('verification_required', 'active', 'inactive', 'expired')", name="ck_welfare_scheme_status"),
    )
    op.create_index("ix_welfare_schemes_category", "welfare_schemes", ["category"])
    op.create_index("ix_welfare_schemes_status", "welfare_schemes", ["status"])

    op.create_table(
        "saved_worker_schemes",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column("user_id", sa.String(length=36), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("scheme_id", sa.String(length=36), sa.ForeignKey("welfare_schemes.id", ondelete="CASCADE"), nullable=False),
        sa.Column("saved_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint("user_id", "scheme_id", name="uq_saved_scheme_user"),
    )
    op.create_index("ix_saved_worker_schemes_user_id", "saved_worker_schemes", ["user_id"])

    op.create_table(
        "worker_support_requests",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column("user_id", sa.String(length=36), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("request_category", sa.String(length=48), nullable=False),
        sa.Column("related_scheme_id", sa.String(length=36), sa.ForeignKey("welfare_schemes.id", ondelete="SET NULL"), nullable=True),
        sa.Column("preferred_language", sa.String(length=8), nullable=False, server_default="en"),
        sa.Column("subject", sa.String(length=180), nullable=False),
        sa.Column("description", sa.Text(), nullable=False),
        sa.Column("status", sa.String(length=32), nullable=False, server_default="submitted"),
        sa.Column("assigned_contact", sa.String(length=140), nullable=True),
        sa.Column("referral_detail", sa.Text(), nullable=True),
        sa.Column("resolution_summary", sa.Text(), nullable=True),
        sa.Column("user_visible_notes", sa.Text(), nullable=True),
        sa.Column("internal_admin_notes", sa.Text(), nullable=True),
        sa.Column("updated_by_user_id", sa.String(length=36), sa.ForeignKey("users.id", ondelete="SET NULL"), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("status IN ('submitted', 'under_review', 'more_info_required', 'referred', 'resolved', 'closed')", name="ck_worker_support_status"),
    )
    op.create_index("ix_worker_support_requests_user_id", "worker_support_requests", ["user_id"])
    op.create_index("ix_worker_support_requests_status", "worker_support_requests", ["status"])

    op.create_table(
        "group_worker_initiatives",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column("group_id", sa.String(length=36), sa.ForeignKey("collector_groups.id", ondelete="CASCADE"), nullable=False),
        sa.Column("course_id", sa.String(length=36), sa.ForeignKey("training_courses.id", ondelete="SET NULL"), nullable=True),
        sa.Column("initiative_type", sa.String(32), nullable=False, server_default="group_training"),
        sa.Column("title", sa.String(180), nullable=False),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("scheduled_for", sa.DateTime(timezone=True), nullable=True),
        sa.Column("admin_reviewed", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("reviewed_by_user_id", sa.String(length=36), sa.ForeignKey("users.id", ondelete="SET NULL"), nullable=True),
        sa.Column("created_by_user_id", sa.String(length=36), sa.ForeignKey("users.id", ondelete="SET NULL"), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("initiative_type IN ('group_training', 'safety_awareness', 'shared_resource', 'support_initiative')", name="ck_group_initiative_type"),
    )
    op.create_index("ix_group_worker_initiatives_group_id", "group_worker_initiatives", ["group_id"])

    op.create_table(
        "group_initiative_attendance",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column("initiative_id", sa.String(length=36), sa.ForeignKey("group_worker_initiatives.id", ondelete="CASCADE"), nullable=False),
        sa.Column("user_id", sa.String(length=36), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("attended_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint("initiative_id", "user_id", name="uq_group_initiative_user"),
    )
    op.create_index("ix_group_initiative_attendance_initiative_id", "group_initiative_attendance", ["initiative_id"])


def downgrade() -> None:
    op.drop_index("ix_group_initiative_attendance_initiative_id", table_name="group_initiative_attendance")
    op.drop_table("group_initiative_attendance")
    op.drop_index("ix_group_worker_initiatives_group_id", table_name="group_worker_initiatives")
    op.drop_table("group_worker_initiatives")
    op.drop_index("ix_worker_support_requests_status", table_name="worker_support_requests")
    op.drop_index("ix_worker_support_requests_user_id", table_name="worker_support_requests")
    op.drop_table("worker_support_requests")
    op.drop_index("ix_saved_worker_schemes_user_id", table_name="saved_worker_schemes")
    op.drop_table("saved_worker_schemes")
    op.drop_index("ix_welfare_schemes_status", table_name="welfare_schemes")
    op.drop_index("ix_welfare_schemes_category", table_name="welfare_schemes")
    op.drop_table("welfare_schemes")
    op.drop_index("ix_safety_incidents_status", table_name="safety_incidents")
    op.drop_index("ix_safety_incidents_reporter_user_id", table_name="safety_incidents")
    op.drop_table("safety_incidents")
    op.drop_index("ix_safety_checklists_check_date", table_name="safety_checklists")
    op.drop_index("ix_safety_checklists_user_id", table_name="safety_checklists")
    op.drop_table("safety_checklists")
    op.drop_index("ix_safety_guides_category", table_name="safety_guides")
    op.drop_table("safety_guides")
    op.drop_index("ix_training_certificates_user_id", table_name="training_certificates")
    op.drop_index("ix_training_certificates_course_id", table_name="training_certificates")
    op.drop_table("training_certificates")
    op.drop_index("ix_training_enrollments_user_id", table_name="training_enrollments")
    op.drop_index("ix_training_enrollments_course_id", table_name="training_enrollments")
    op.drop_table("training_enrollments")
    op.drop_index("ix_training_lessons_course_id", table_name="training_lessons")
    op.drop_table("training_lessons")
    op.drop_index("ix_training_courses_is_published", table_name="training_courses")
    op.drop_index("ix_training_courses_category", table_name="training_courses")
    op.drop_table("training_courses")
    op.drop_index("ix_worker_profiles_user_id", table_name="worker_profiles")
    op.drop_table("worker_profiles")
