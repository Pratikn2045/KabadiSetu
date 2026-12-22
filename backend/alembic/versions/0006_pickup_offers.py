"""Create pickup_offers table for Kabadiwala offers & bidding workflow.

Revision ID: 0006_pickup_offers
Revises: 0005_recyclers_and_scrapdna
Create Date: 2026-12-06
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "0006_pickup_offers"
down_revision: Union[str, Sequence[str], None] = "0005_recyclers_and_scrapdna"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Create pickup_offers table."""
    op.create_table(
        "pickup_offers",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("listing_id", sa.String(length=36), nullable=False),
        sa.Column("kabadiwala_id", sa.String(length=36), nullable=False),
        sa.Column("offered_rate_per_kg", sa.Float(), nullable=False),
        sa.Column("estimated_total_inr", sa.Float(), nullable=False),
        sa.Column("proposed_pickup_window", sa.String(length=100), nullable=True),
        sa.Column("message", sa.Text(), nullable=True),
        sa.Column("status", sa.String(length=32), nullable=False, server_default="pending"),
        sa.Column("pickup_id", sa.String(length=36), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("offered_rate_per_kg > 0", name="ck_pickup_offers_positive_rate"),
        sa.CheckConstraint("estimated_total_inr >= 0", name="ck_pickup_offers_non_negative_total"),
        sa.CheckConstraint(
            "status IN ('pending', 'accepted', 'rejected', 'withdrawn')",
            name="ck_pickup_offers_valid_status",
        ),
        sa.ForeignKeyConstraint(["kabadiwala_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["listing_id"], ["waste_listings.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["pickup_id"], ["pickup_requests.id"], ondelete="SET NULL"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_pickup_offers_listing_id", "pickup_offers", ["listing_id"], unique=False)
    op.create_index("ix_pickup_offers_kabadiwala_id", "pickup_offers", ["kabadiwala_id"], unique=False)
    op.create_index("ix_pickup_offers_status", "pickup_offers", ["status"], unique=False)


def downgrade() -> None:
    """Drop pickup_offers table."""
    op.drop_index("ix_pickup_offers_status", table_name="pickup_offers")
    op.drop_index("ix_pickup_offers_kabadiwala_id", table_name="pickup_offers")
    op.drop_index("ix_pickup_offers_listing_id", table_name="pickup_offers")
    op.drop_table("pickup_offers")
