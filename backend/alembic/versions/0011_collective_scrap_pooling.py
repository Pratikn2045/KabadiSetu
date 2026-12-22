"""Add collective scrap pooling, membership, contributions, and lifecycle audit tables.

Revision ID: 0011_collective_scrap_pooling
Revises: 0010_collector_business_management
Create Date: 2026-12-20
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "0011_collective_scrap_pooling"
down_revision: Union[str, Sequence[str], None] = "0010_collector_business_management"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Create collector_groups, collector_group_members, scrap_pools, pool_contributions, and pool_lifecycle_events."""
    op.create_table(
        "collector_groups",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("name", sa.String(length=140), nullable=False),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("leader_user_id", sa.String(length=36), nullable=False),
        sa.Column("city", sa.String(length=100), nullable=True),
        sa.Column("area", sa.String(length=120), nullable=True),
        sa.Column("primary_material", sa.String(length=64), nullable=True),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["leader_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_collector_groups_leader_user_id", "collector_groups", ["leader_user_id"], unique=False)
    op.create_index("ix_collector_groups_city", "collector_groups", ["city"], unique=False)

    op.create_table(
        "collector_group_members",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("group_id", sa.String(length=36), nullable=False),
        sa.Column("user_id", sa.String(length=36), nullable=False),
        sa.Column("member_role", sa.String(length=24), nullable=False, server_default="member"),
        sa.Column("status", sa.String(length=24), nullable=False, server_default="active"),
        sa.Column("invited_by_user_id", sa.String(length=36), nullable=True),
        sa.Column("joined_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("left_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("member_role IN ('leader', 'member')", name="ck_collector_group_members_valid_role"),
        sa.CheckConstraint(
            "status IN ('invited', 'active', 'left', 'removed')",
            name="ck_collector_group_members_valid_status",
        ),
        sa.ForeignKeyConstraint(["group_id"], ["collector_groups.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["invited_by_user_id"], ["users.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("group_id", "user_id", name="uq_collector_group_members_group_user"),
    )
    op.create_index("ix_collector_group_members_group_id", "collector_group_members", ["group_id"], unique=False)
    op.create_index("ix_collector_group_members_user_id", "collector_group_members", ["user_id"], unique=False)
    op.create_index("ix_collector_group_members_status", "collector_group_members", ["status"], unique=False)

    op.create_table(
        "scrap_pools",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("group_id", sa.String(length=36), nullable=False),
        sa.Column("created_by_user_id", sa.String(length=36), nullable=False),
        sa.Column("title", sa.String(length=160), nullable=False),
        sa.Column("material_category", sa.String(length=64), nullable=False),
        sa.Column("material_grade", sa.String(length=64), nullable=True),
        sa.Column("accepted_quality", sa.String(length=32), nullable=False, server_default="any"),
        sa.Column("unit", sa.String(length=16), nullable=False, server_default="kg"),
        sa.Column("target_quantity", sa.Numeric(precision=12, scale=3), nullable=False),
        sa.Column("min_threshold_quantity", sa.Numeric(precision=12, scale=3), nullable=False),
        sa.Column("city", sa.String(length=100), nullable=True),
        sa.Column("area", sa.String(length=120), nullable=True),
        sa.Column("status", sa.String(length=24), nullable=False, server_default="draft"),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("completed_reference", sa.String(length=120), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("completed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("cancelled_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint("accepted_quality IN ('any', 'clean', 'mixed')", name="ck_scrap_pools_valid_quality"),
        sa.CheckConstraint("target_quantity > 0", name="ck_scrap_pools_positive_target"),
        sa.CheckConstraint(
            "min_threshold_quantity > 0 AND min_threshold_quantity <= target_quantity",
            name="ck_scrap_pools_valid_threshold",
        ),
        sa.CheckConstraint(
            "status IN ('draft', 'open', 'collecting', 'ready', 'completed', 'cancelled')",
            name="ck_scrap_pools_valid_status",
        ),
        sa.ForeignKeyConstraint(["created_by_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["group_id"], ["collector_groups.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_scrap_pools_group_id", "scrap_pools", ["group_id"], unique=False)
    op.create_index("ix_scrap_pools_created_by_user_id", "scrap_pools", ["created_by_user_id"], unique=False)
    op.create_index("ix_scrap_pools_material_category", "scrap_pools", ["material_category"], unique=False)
    op.create_index("ix_scrap_pools_city", "scrap_pools", ["city"], unique=False)
    op.create_index("ix_scrap_pools_status", "scrap_pools", ["status"], unique=False)
    op.create_index("ix_scrap_pools_material_status", "scrap_pools", ["material_category", "status"], unique=False)

    op.create_table(
        "pool_contributions",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("pool_id", sa.String(length=36), nullable=False),
        sa.Column("collector_user_id", sa.String(length=36), nullable=False),
        sa.Column("inventory_item_id", sa.String(length=36), nullable=True),
        sa.Column("material_category", sa.String(length=64), nullable=False),
        sa.Column("material_grade", sa.String(length=64), nullable=True),
        sa.Column("quality", sa.String(length=32), nullable=False, server_default="clean"),
        sa.Column("quantity", sa.Numeric(precision=12, scale=3), nullable=False),
        sa.Column("unit", sa.String(length=16), nullable=False, server_default="kg"),
        sa.Column("source_type", sa.String(length=32), nullable=False, server_default="inventory_lot"),
        sa.Column("location", sa.String(length=160), nullable=True),
        sa.Column("contribution_date", sa.Date(), nullable=False),
        sa.Column("consent_confirmed", sa.Boolean(), nullable=False),
        sa.Column("status", sa.String(length=24), nullable=False, server_default="proposed"),
        sa.Column("member_approved_for_commit", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("approved_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("quantity > 0", name="ck_pool_contributions_positive_qty"),
        sa.CheckConstraint("quality IN ('clean', 'mixed')", name="ck_pool_contributions_valid_quality"),
        sa.CheckConstraint(
            "source_type IN ('inventory_lot', 'pickup', 'direct_collection')",
            name="ck_pool_contributions_valid_source",
        ),
        sa.CheckConstraint(
            "status IN ('proposed', 'accepted', 'reserved', 'withdrawn', 'completed', 'rejected')",
            name="ck_pool_contributions_valid_status",
        ),
        sa.CheckConstraint("consent_confirmed IS TRUE", name="ck_pool_contributions_consent_required"),
        sa.ForeignKeyConstraint(["collector_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["inventory_item_id"], ["collector_inventory_items.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["pool_id"], ["scrap_pools.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_pool_contributions_pool_id", "pool_contributions", ["pool_id"], unique=False)
    op.create_index("ix_pool_contributions_collector_user_id", "pool_contributions", ["collector_user_id"], unique=False)
    op.create_index("ix_pool_contributions_inventory_item_id", "pool_contributions", ["inventory_item_id"], unique=False)
    op.create_index("ix_pool_contributions_status", "pool_contributions", ["status"], unique=False)

    op.create_table(
        "pool_lifecycle_events",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("pool_id", sa.String(length=36), nullable=False),
        sa.Column("actor_user_id", sa.String(length=36), nullable=True),
        sa.Column("event_type", sa.String(length=48), nullable=False),
        sa.Column("from_status", sa.String(length=24), nullable=True),
        sa.Column("to_status", sa.String(length=24), nullable=True),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["actor_user_id"], ["users.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["pool_id"], ["scrap_pools.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_pool_lifecycle_events_pool_id", "pool_lifecycle_events", ["pool_id"], unique=False)


def downgrade() -> None:
    """Drop collective scrap pooling tables."""
    op.drop_index("ix_pool_lifecycle_events_pool_id", table_name="pool_lifecycle_events")
    op.drop_table("pool_lifecycle_events")

    op.drop_index("ix_pool_contributions_status", table_name="pool_contributions")
    op.drop_index("ix_pool_contributions_inventory_item_id", table_name="pool_contributions")
    op.drop_index("ix_pool_contributions_collector_user_id", table_name="pool_contributions")
    op.drop_index("ix_pool_contributions_pool_id", table_name="pool_contributions")
    op.drop_table("pool_contributions")

    op.drop_index("ix_scrap_pools_material_status", table_name="scrap_pools")
    op.drop_index("ix_scrap_pools_status", table_name="scrap_pools")
    op.drop_index("ix_scrap_pools_city", table_name="scrap_pools")
    op.drop_index("ix_scrap_pools_material_category", table_name="scrap_pools")
    op.drop_index("ix_scrap_pools_created_by_user_id", table_name="scrap_pools")
    op.drop_index("ix_scrap_pools_group_id", table_name="scrap_pools")
    op.drop_table("scrap_pools")

    op.drop_index("ix_collector_group_members_status", table_name="collector_group_members")
    op.drop_index("ix_collector_group_members_user_id", table_name="collector_group_members")
    op.drop_index("ix_collector_group_members_group_id", table_name="collector_group_members")
    op.drop_table("collector_group_members")

    op.drop_index("ix_collector_groups_city", table_name="collector_groups")
    op.drop_index("ix_collector_groups_leader_user_id", table_name="collector_groups")
    op.drop_table("collector_groups")
