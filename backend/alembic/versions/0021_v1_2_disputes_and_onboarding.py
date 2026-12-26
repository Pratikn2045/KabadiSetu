"""Add dispute_cases, dispute_events, dispute_evidence, and user onboarding persistence fields.

Revision ID: 0021_v1_2_disputes_and_onboarding
Revises: 0020_v1_2_payments_and_receipts
Create Date: 2026-12-26
"""

from __future__ import annotations

import sqlalchemy as sa
from alembic import op

revision = "0021_v1_2_disputes_and_onboarding"
down_revision = "0020_v1_2_payments_and_receipts"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("users") as batch_op:
        batch_op.add_column(
            sa.Column(
                "onboarding_completed_at",
                sa.DateTime(timezone=True),
                nullable=True,
            )
        )
        batch_op.add_column(
            sa.Column("onboarding_checklist_json", sa.Text(), nullable=True)
        )

    op.create_table(
        "dispute_cases",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("case_reference", sa.String(length=40), nullable=False),
        sa.Column("opened_by_user_id", sa.String(length=36), nullable=False),
        sa.Column("opened_by_role", sa.String(length=24), nullable=False),
        sa.Column("against_user_id", sa.String(length=36), nullable=True),
        sa.Column("subject_type", sa.String(length=32), nullable=False),
        sa.Column("subject_id", sa.String(length=64), nullable=True),
        sa.Column("dispute_category", sa.String(length=64), nullable=False),
        sa.Column("title", sa.String(length=180), nullable=False),
        sa.Column("description", sa.Text(), nullable=False),
        sa.Column(
            "priority",
            sa.String(length=16),
            nullable=False,
            server_default="normal",
        ),
        sa.Column(
            "status",
            sa.String(length=24),
            nullable=False,
            server_default="open",
        ),
        sa.Column("awaiting_user_id", sa.String(length=36), nullable=True),
        sa.Column("assigned_admin_id", sa.String(length=36), nullable=True),
        sa.Column("admin_decision_code", sa.String(length=64), nullable=True),
        sa.Column("resolution_summary", sa.Text(), nullable=True),
        sa.Column("resolved_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("closed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["against_user_id"], ["users.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["assigned_admin_id"], ["users.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["awaiting_user_id"], ["users.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["opened_by_user_id"], ["users.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("case_reference", name="uq_dispute_cases_ref"),
        sa.CheckConstraint(
            "subject_type IN ('pickup', 'transaction', 'listing', 'auction_award', 'material_batch', 'account_platform')",
            name="ck_dispute_cases_subject_type",
        ),
        sa.CheckConstraint(
            "priority IN ('low', 'normal', 'high', 'urgent')",
            name="ck_dispute_cases_priority",
        ),
        sa.CheckConstraint(
            "status IN ('open', 'under_review', 'awaiting_party', 'resolved', 'rejected', 'closed')",
            name="ck_dispute_cases_status",
        ),
    )
    op.create_index(
        "ix_dispute_cases_case_reference",
        "dispute_cases",
        ["case_reference"],
        unique=True,
    )
    op.create_index(
        "ix_dispute_cases_opened_by_user_id",
        "dispute_cases",
        ["opened_by_user_id"],
    )
    op.create_index(
        "ix_dispute_cases_opened_by_role",
        "dispute_cases",
        ["opened_by_role"],
    )
    op.create_index(
        "ix_dispute_cases_against_user_id",
        "dispute_cases",
        ["against_user_id"],
    )
    op.create_index(
        "ix_dispute_cases_subject_type",
        "dispute_cases",
        ["subject_type"],
    )
    op.create_index(
        "ix_dispute_cases_subject_id",
        "dispute_cases",
        ["subject_id"],
    )
    op.create_index(
        "ix_dispute_cases_dispute_category",
        "dispute_cases",
        ["dispute_category"],
    )
    op.create_index(
        "ix_dispute_cases_priority", "dispute_cases", ["priority"]
    )
    op.create_index("ix_dispute_cases_status", "dispute_cases", ["status"])
    op.create_index(
        "ix_dispute_cases_assigned_admin_id",
        "dispute_cases",
        ["assigned_admin_id"],
    )
    op.create_index(
        "ix_dispute_cases_created_at", "dispute_cases", ["created_at"]
    )
    op.create_index(
        "ix_dispute_cases_status_created",
        "dispute_cases",
        ["status", "created_at"],
    )

    op.create_table(
        "dispute_events",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("dispute_id", sa.String(length=36), nullable=False),
        sa.Column("actor_user_id", sa.String(length=36), nullable=True),
        sa.Column("actor_role", sa.String(length=24), nullable=False),
        sa.Column("event_type", sa.String(length=40), nullable=False),
        sa.Column("message", sa.Text(), nullable=False),
        sa.Column(
            "is_internal_admin_only",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
        sa.Column("evidence_id", sa.String(length=36), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["actor_user_id"], ["users.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["dispute_id"], ["dispute_cases.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        "ix_dispute_events_dispute_id", "dispute_events", ["dispute_id"]
    )
    op.create_index(
        "ix_dispute_events_actor_user_id", "dispute_events", ["actor_user_id"]
    )
    op.create_index(
        "ix_dispute_events_event_type", "dispute_events", ["event_type"]
    )
    op.create_index(
        "ix_dispute_events_is_internal_admin_only",
        "dispute_events",
        ["is_internal_admin_only"],
    )
    op.create_index(
        "ix_dispute_events_created_at", "dispute_events", ["created_at"]
    )

    op.create_table(
        "dispute_evidence",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("dispute_id", sa.String(length=36), nullable=False),
        sa.Column("uploaded_by_user_id", sa.String(length=36), nullable=True),
        sa.Column(
            "evidence_kind",
            sa.String(length=32),
            nullable=False,
            server_default="image",
        ),
        sa.Column("original_filename", sa.String(length=200), nullable=False),
        sa.Column("stored_rel_path", sa.String(length=255), nullable=False),
        sa.Column("content_type", sa.String(length=80), nullable=False),
        sa.Column("file_size_bytes", sa.Integer(), nullable=False),
        sa.Column("sha256_hash", sa.String(length=64), nullable=False),
        sa.Column("linked_receipt_code", sa.String(length=64), nullable=True),
        sa.Column("linked_payment_order_ref", sa.String(length=64), nullable=True),
        sa.Column("caption", sa.String(length=255), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["dispute_id"], ["dispute_cases.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["uploaded_by_user_id"], ["users.id"], ondelete="SET NULL"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.CheckConstraint(
            "evidence_kind IN ('image', 'payment_proof', 'receipt', 'document')",
            name="ck_dispute_evidence_kind",
        ),
        sa.CheckConstraint(
            "file_size_bytes > 0",
            name="ck_dispute_evidence_positive_size",
        ),
    )
    op.create_index(
        "ix_dispute_evidence_dispute_id", "dispute_evidence", ["dispute_id"]
    )
    op.create_index(
        "ix_dispute_evidence_uploaded_by_user_id",
        "dispute_evidence",
        ["uploaded_by_user_id"],
    )


def downgrade() -> None:
    op.drop_index("ix_dispute_evidence_uploaded_by_user_id", table_name="dispute_evidence")
    op.drop_index("ix_dispute_evidence_dispute_id", table_name="dispute_evidence")
    op.drop_table("dispute_evidence")

    op.drop_index("ix_dispute_events_created_at", table_name="dispute_events")
    op.drop_index("ix_dispute_events_is_internal_admin_only", table_name="dispute_events")
    op.drop_index("ix_dispute_events_event_type", table_name="dispute_events")
    op.drop_index("ix_dispute_events_actor_user_id", table_name="dispute_events")
    op.drop_index("ix_dispute_events_dispute_id", table_name="dispute_events")
    op.drop_table("dispute_events")

    op.drop_index("ix_dispute_cases_status_created", table_name="dispute_cases")
    op.drop_index("ix_dispute_cases_created_at", table_name="dispute_cases")
    op.drop_index("ix_dispute_cases_assigned_admin_id", table_name="dispute_cases")
    op.drop_index("ix_dispute_cases_status", table_name="dispute_cases")
    op.drop_index("ix_dispute_cases_priority", table_name="dispute_cases")
    op.drop_index("ix_dispute_cases_dispute_category", table_name="dispute_cases")
    op.drop_index("ix_dispute_cases_subject_id", table_name="dispute_cases")
    op.drop_index("ix_dispute_cases_subject_type", table_name="dispute_cases")
    op.drop_index("ix_dispute_cases_against_user_id", table_name="dispute_cases")
    op.drop_index("ix_dispute_cases_opened_by_role", table_name="dispute_cases")
    op.drop_index("ix_dispute_cases_opened_by_user_id", table_name="dispute_cases")
    op.drop_index("ix_dispute_cases_case_reference", table_name="dispute_cases")
    op.drop_table("dispute_cases")

    with op.batch_alter_table("users") as batch_op:
        batch_op.drop_column("onboarding_checklist_json")
        batch_op.drop_column("onboarding_completed_at")
