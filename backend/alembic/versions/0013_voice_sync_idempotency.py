"""Add idempotent collector offline voice synchronization tracking table.

Revision ID: 0013_voice_sync_idempotency
Revises: 0012_scrap_auctions
Create Date: 2026-12-20
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "0013_voice_sync_idempotency"
down_revision: Union[str, Sequence[str], None] = "0012_scrap_auctions"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Create collector_voice_sync_ops with strict idempotency per collector and client operation ID."""
    op.create_table(
        "collector_voice_sync_ops",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("collector_user_id", sa.String(length=36), nullable=False),
        sa.Column("client_operation_id", sa.String(length=64), nullable=False),
        sa.Column("operation_type", sa.String(length=32), nullable=False),
        sa.Column("language", sa.String(length=10), nullable=False, server_default="en"),
        sa.Column("payload_json", sa.Text(), nullable=False),
        sa.Column("client_created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("sync_status", sa.String(length=24), nullable=False, server_default="synced"),
        sa.Column("result_resource_type", sa.String(length=32), nullable=True),
        sa.Column("result_resource_id", sa.String(length=36), nullable=True),
        sa.Column("result_summary", sa.Text(), nullable=True),
        sa.Column("synced_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["collector_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint(
            "collector_user_id",
            "client_operation_id",
            name="uq_voice_sync_ops_user_client_op",
        ),
        sa.CheckConstraint(
            "operation_type IN ('collection', 'purchase', 'sale', 'expense', 'income')",
            name="ck_collector_voice_sync_ops_valid_type",
        ),
        sa.CheckConstraint(
            "sync_status IN ('synced', 'failed')",
            name="ck_collector_voice_sync_ops_valid_status",
        ),
    )
    op.create_index(
        "ix_collector_voice_sync_ops_collector_user_id",
        "collector_voice_sync_ops",
        ["collector_user_id"],
    )
    op.create_index(
        "ix_collector_voice_sync_ops_user_synced",
        "collector_voice_sync_ops",
        ["collector_user_id", "synced_at"],
    )


def downgrade() -> None:
    """Drop collector_voice_sync_ops table."""
    op.drop_index(
        "ix_collector_voice_sync_ops_user_synced",
        table_name="collector_voice_sync_ops",
    )
    op.drop_index(
        "ix_collector_voice_sync_ops_collector_user_id",
        table_name="collector_voice_sync_ops",
    )
    op.drop_table("collector_voice_sync_ops")
