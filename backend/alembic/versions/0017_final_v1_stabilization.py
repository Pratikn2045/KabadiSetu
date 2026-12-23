"""Final V1 stabilization: user profile/MFA fields, password reset tokens, and recycler verification lifecycle.

Revision ID: 0017_final_v1_stabilization
Revises: 0016_worker_training_safety_welfare
Create Date: 2026-12-23
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "0017_final_v1_stabilization"
down_revision: Union[str, Sequence[str], None] = "0016_worker_training_safety_welfare"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column("users", sa.Column("pickup_address", sa.Text(), nullable=True))
    op.add_column("users", sa.Column("pickup_preferences", sa.Text(), nullable=True))
    op.add_column(
        "users",
        sa.Column(
            "preferred_language",
            sa.String(length=8),
            nullable=False,
            server_default="en",
        ),
    )
    op.add_column(
        "users",
        sa.Column(
            "notifications_enabled",
            sa.Boolean(),
            nullable=False,
            server_default=sa.true(),
        ),
    )
    op.add_column(
        "users", sa.Column("collector_subtype", sa.String(length=40), nullable=True)
    )
    op.add_column(
        "users",
        sa.Column(
            "mfa_enabled", sa.Boolean(), nullable=False, server_default=sa.false()
        ),
    )
    op.add_column(
        "users", sa.Column("mfa_secret", sa.String(length=64), nullable=True)
    )

    op.create_table(
        "password_reset_tokens",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column(
            "user_id",
            sa.String(length=36),
            sa.ForeignKey("users.id", ondelete="CASCADE"),
            nullable=False,
            index=True,
        ),
        sa.Column(
            "token_hash", sa.String(length=64), nullable=False, unique=True, index=True
        ),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("used_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )

    op.add_column(
        "recycler_profiles",
        sa.Column(
            "verification_status",
            sa.String(length=32),
            nullable=False,
            server_default="pending",
        ),
    )
    op.add_column(
        "recycler_profiles", sa.Column("admin_remarks", sa.Text(), nullable=True)
    )
    op.add_column(
        "recycler_profiles",
        sa.Column("reviewed_by_user_id", sa.String(length=36), nullable=True),
    )
    op.add_column(
        "recycler_profiles",
        sa.Column("reviewed_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.add_column(
        "recycler_profiles",
        sa.Column("evidence_path", sa.String(length=255), nullable=True),
    )
    op.add_column(
        "recycler_profiles",
        sa.Column("evidence_mime", sa.String(length=64), nullable=True),
    )
    op.add_column(
        "recycler_profiles",
        sa.Column("submitted_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_index(
        "ix_recycler_profiles_verification_status",
        "recycler_profiles",
        ["verification_status"],
    )

    # Preserve existing verified/pending states accurately
    op.execute(
        "UPDATE recycler_profiles SET verification_status = CASE WHEN is_verified THEN 'verified' ELSE 'pending' END"
    )


def downgrade() -> None:
    op.drop_index(
        "ix_recycler_profiles_verification_status", table_name="recycler_profiles"
    )
    op.drop_column("recycler_profiles", "submitted_at")
    op.drop_column("recycler_profiles", "evidence_mime")
    op.drop_column("recycler_profiles", "evidence_path")
    op.drop_column("recycler_profiles", "reviewed_at")
    op.drop_column("recycler_profiles", "reviewed_by_user_id")
    op.drop_column("recycler_profiles", "admin_remarks")
    op.drop_column("recycler_profiles", "verification_status")

    op.drop_table("password_reset_tokens")

    op.drop_column("users", "mfa_secret")
    op.drop_column("users", "mfa_enabled")
    op.drop_column("users", "collector_subtype")
    op.drop_column("users", "notifications_enabled")
    op.drop_column("users", "preferred_language")
    op.drop_column("users", "pickup_preferences")
    op.drop_column("users", "pickup_address")
