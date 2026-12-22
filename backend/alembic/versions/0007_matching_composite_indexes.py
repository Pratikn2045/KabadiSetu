"""Add composite index on recycler_profiles(is_verified, city) for matching queries.

Revision ID: 0007_matching_composite_indexes
Revises: 0006_pickup_offers
Create Date: 2026-12-06
"""

from typing import Sequence, Union

from alembic import op


revision: str = "0007_matching_composite_indexes"
down_revision: Union[str, Sequence[str], None] = "0006_pickup_offers"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_index(
        "ix_recycler_profiles_verified_city",
        "recycler_profiles",
        ["is_verified", "city"],
        unique=False,
    )


def downgrade() -> None:
    op.drop_index("ix_recycler_profiles_verified_city", table_name="recycler_profiles")
