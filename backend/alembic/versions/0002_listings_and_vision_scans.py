"""Create vision_scans and waste_listings tables.

Revision ID: 0002_listings_and_vision_scans
Revises: 0001_auth_rbac_core
Create Date: 2026-12-06
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "0002_listings_and_vision_scans"
down_revision: Union[str, Sequence[str], None] = "0001_auth_rbac_core"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Create vision_scans and waste_listings tables."""
    op.create_table(
        "vision_scans",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("user_id", sa.String(length=36), nullable=True),
        sa.Column("filename", sa.String(length=255), nullable=False),
        sa.Column("content_type", sa.String(length=64), nullable=True),
        sa.Column("image_width", sa.Integer(), nullable=False),
        sa.Column("image_height", sa.Integer(), nullable=False),
        sa.Column("model_version", sa.String(length=64), nullable=False),
        sa.Column("detections_json", sa.Text(), nullable=False),
        sa.Column("detection_count", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("primary_category", sa.String(length=64), nullable=True),
        sa.Column("top_confidence", sa.Float(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="SET NULL"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_vision_scans_user_id", "vision_scans", ["user_id"], unique=False)

    op.create_table(
        "waste_listings",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("household_id", sa.String(length=36), nullable=False),
        sa.Column("title", sa.String(length=160), nullable=False),
        sa.Column("category", sa.String(length=64), nullable=False),
        sa.Column("estimated_weight_kg", sa.Float(), nullable=False),
        sa.Column("condition", sa.String(length=32), nullable=False, server_default="clean"),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("city", sa.String(length=100), nullable=True),
        sa.Column("area", sa.String(length=120), nullable=True),
        sa.Column("address_line", sa.String(length=255), nullable=True),
        sa.Column("preferred_time_slot", sa.String(length=64), nullable=True),
        sa.Column("status", sa.String(length=32), nullable=False, server_default="open"),
        sa.Column("assigned_kabadiwala_id", sa.String(length=36), nullable=True),
        sa.Column("ai_scan_id", sa.String(length=36), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint(
            "estimated_weight_kg > 0",
            name="ck_waste_listings_positive_weight",
        ),
        sa.CheckConstraint(
            "condition IN ('clean', 'mixed', 'contaminated')",
            name="ck_waste_listings_valid_condition",
        ),
        sa.CheckConstraint(
            "status IN ('draft', 'open', 'assigned', 'picked_up', 'completed', 'cancelled')",
            name="ck_waste_listings_valid_status",
        ),
        sa.ForeignKeyConstraint(["ai_scan_id"], ["vision_scans.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["assigned_kabadiwala_id"], ["users.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["household_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_waste_listings_household_id", "waste_listings", ["household_id"], unique=False)
    op.create_index("ix_waste_listings_category", "waste_listings", ["category"], unique=False)
    op.create_index("ix_waste_listings_city", "waste_listings", ["city"], unique=False)
    op.create_index("ix_waste_listings_status", "waste_listings", ["status"], unique=False)
    op.create_index(
        "ix_waste_listings_assigned_kabadiwala_id",
        "waste_listings",
        ["assigned_kabadiwala_id"],
        unique=False,
    )


def downgrade() -> None:
    """Drop waste_listings and vision_scans tables."""
    op.drop_index("ix_waste_listings_assigned_kabadiwala_id", table_name="waste_listings")
    op.drop_index("ix_waste_listings_status", table_name="waste_listings")
    op.drop_index("ix_waste_listings_city", table_name="waste_listings")
    op.drop_index("ix_waste_listings_category", table_name="waste_listings")
    op.drop_index("ix_waste_listings_household_id", table_name="waste_listings")
    op.drop_table("waste_listings")

    op.drop_index("ix_vision_scans_user_id", table_name="vision_scans")
    op.drop_table("vision_scans")
