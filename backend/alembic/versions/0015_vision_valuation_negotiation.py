"""Extend vision_scans for human confirmation/correction & market_prices for rate validity/expiry.

Revision ID: 0015_vision_valuation_negotiation
Revises: 0014_scrapdna_advanced_traceability
Create Date: 2026-12-20
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "0015_vision_valuation_negotiation"
down_revision: Union[str, Sequence[str], None] = "0014_scrapdna_advanced_traceability"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Add confirmation, correction, and private image path columns to vision_scans; add rate metadata to market_prices."""
    with op.batch_alter_table("vision_scans") as batch_op:
        batch_op.add_column(
            sa.Column("model_classes_json", sa.Text(), nullable=True)
        )
        batch_op.add_column(
            sa.Column(
                "confidence_tier",
                sa.String(length=16),
                nullable=False,
                server_default="none",
            )
        )
        batch_op.add_column(
            sa.Column(
                "recognition_status",
                sa.String(length=32),
                nullable=False,
                server_default="unknown_unconfirmed",
            )
        )
        batch_op.add_column(
            sa.Column("confirmed_category", sa.String(length=64), nullable=True)
        )
        batch_op.add_column(
            sa.Column("material_grade", sa.String(length=64), nullable=True)
        )
        batch_op.add_column(
            sa.Column("declared_quality", sa.String(length=32), nullable=True)
        )
        batch_op.add_column(
            sa.Column(
                "declared_weight_kg",
                sa.Numeric(precision=12, scale=3),
                nullable=True,
            )
        )
        batch_op.add_column(
            sa.Column(
                "weight_verified",
                sa.Boolean(),
                nullable=False,
                server_default=sa.false(),
            )
        )
        batch_op.add_column(
            sa.Column(
                "is_manually_corrected",
                sa.Boolean(),
                nullable=False,
                server_default=sa.false(),
            )
        )
        batch_op.add_column(
            sa.Column("confirmed_by_user_id", sa.String(length=36), nullable=True)
        )
        batch_op.add_column(
            sa.Column("confirmed_at", sa.DateTime(timezone=True), nullable=True)
        )
        batch_op.add_column(
            sa.Column("correction_notes", sa.Text(), nullable=True)
        )
        batch_op.add_column(
            sa.Column("stored_image_path", sa.String(length=255), nullable=True)
        )
        batch_op.create_foreign_key(
            "fk_vision_scans_confirmed_by",
            "users",
            ["confirmed_by_user_id"],
            ["id"],
            ondelete="SET NULL",
        )

    with op.batch_alter_table("market_prices") as batch_op:
        batch_op.add_column(sa.Column("grade", sa.String(length=64), nullable=True))
        batch_op.add_column(
            sa.Column(
                "unit",
                sa.String(length=16),
                nullable=False,
                server_default="kg",
            )
        )
        batch_op.add_column(
            sa.Column(
                "rate_type",
                sa.String(length=32),
                nullable=False,
                server_default="admin_verified",
            )
        )
        batch_op.add_column(
            sa.Column("effective_at", sa.DateTime(timezone=True), nullable=True)
        )
        batch_op.add_column(
            sa.Column("expires_at", sa.DateTime(timezone=True), nullable=True)
        )
        batch_op.create_check_constraint(
            "ck_market_prices_valid_rate_type",
            "rate_type IN ('admin_verified', 'externally_verified', 'manual_user_entered')",
        )


def downgrade() -> None:
    with op.batch_alter_table("market_prices") as batch_op:
        batch_op.drop_constraint("ck_market_prices_valid_rate_type", type_="check")
        batch_op.drop_column("expires_at")
        batch_op.drop_column("effective_at")
        batch_op.drop_column("rate_type")
        batch_op.drop_column("unit")
        batch_op.drop_column("grade")

    with op.batch_alter_table("vision_scans") as batch_op:
        batch_op.drop_constraint("fk_vision_scans_confirmed_by", type_="foreignkey")
        batch_op.drop_column("stored_image_path")
        batch_op.drop_column("correction_notes")
        batch_op.drop_column("confirmed_at")
        batch_op.drop_column("confirmed_by_user_id")
        batch_op.drop_column("is_manually_corrected")
        batch_op.drop_column("weight_verified")
        batch_op.drop_column("declared_weight_kg")
        batch_op.drop_column("declared_quality")
        batch_op.drop_column("material_grade")
        batch_op.drop_column("confirmed_category")
        batch_op.drop_column("recognition_status")
        batch_op.drop_column("confidence_tier")
        batch_op.drop_column("model_classes_json")
