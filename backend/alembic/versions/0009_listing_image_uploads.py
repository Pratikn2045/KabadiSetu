"""Add listing waste image storage columns.

Revision ID: 0009_listing_image_uploads
Revises: 0008_phase3_pickup_scrapdna_intake
Create Date: 2026-12-13
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "0009_listing_image_uploads"
down_revision: Union[str, Sequence[str], None] = "0008_phase3_pickup_scrapdna_intake"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    with op.batch_alter_table("waste_listings") as batch_op:
        batch_op.add_column(sa.Column("image_path", sa.String(length=255), nullable=True))
        batch_op.add_column(
            sa.Column("image_content_type", sa.String(length=64), nullable=True)
        )


def downgrade() -> None:
    with op.batch_alter_table("waste_listings") as batch_op:
        batch_op.drop_column("image_content_type")
        batch_op.drop_column("image_path")
