"""Allow nullable recycler_profile_id on auction_bids for Collector bids on Household auctions."""

from __future__ import annotations

from alembic import op
import sqlalchemy as sa

# revision identifiers, used by Alembic.
revision = "0022_v1_2_household_collector_auctions"
down_revision = "0021_v1_2_disputes_and_onboarding"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("auction_bids") as batch_op:
        batch_op.alter_column(
            "recycler_profile_id",
            existing_type=sa.String(length=36),
            nullable=True,
        )


def downgrade() -> None:
    with op.batch_alter_table("auction_bids") as batch_op:
        batch_op.alter_column(
            "recycler_profile_id",
            existing_type=sa.String(length=36),
            nullable=False,
        )
