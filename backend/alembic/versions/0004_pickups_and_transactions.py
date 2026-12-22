"""Create pickup_requests and transactions tables.

Revision ID: 0004_pickups_and_transactions
Revises: 0003_materials_and_market_prices
Create Date: 2026-12-06
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "0004_pickups_and_transactions"
down_revision: Union[str, Sequence[str], None] = "0003_materials_and_market_prices"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Create pickup_requests and transactions tables."""
    op.create_table(
        "pickup_requests",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("listing_id", sa.String(length=36), nullable=False),
        sa.Column("household_id", sa.String(length=36), nullable=False),
        sa.Column("kabadiwala_id", sa.String(length=36), nullable=True),
        sa.Column("scheduled_window", sa.String(length=100), nullable=True),
        sa.Column("pickup_notes", sa.Text(), nullable=True),
        sa.Column("status", sa.String(length=32), nullable=False, server_default="requested"),
        sa.Column("actual_weight_kg", sa.Float(), nullable=True),
        sa.Column("agreed_rate_per_kg", sa.Float(), nullable=True),
        sa.Column("total_payout_inr", sa.Float(), nullable=True),
        sa.Column("collector_notes", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("completed_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint(
            "status IN ('requested', 'assigned', 'in_progress', 'collected', 'cancelled')",
            name="ck_pickup_requests_valid_status",
        ),
        sa.CheckConstraint(
            "actual_weight_kg IS NULL OR actual_weight_kg > 0",
            name="ck_pickup_requests_positive_weight",
        ),
        sa.ForeignKeyConstraint(["household_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["kabadiwala_id"], ["users.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["listing_id"], ["waste_listings.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_pickup_requests_listing_id", "pickup_requests", ["listing_id"], unique=False)
    op.create_index("ix_pickup_requests_household_id", "pickup_requests", ["household_id"], unique=False)
    op.create_index("ix_pickup_requests_kabadiwala_id", "pickup_requests", ["kabadiwala_id"], unique=False)
    op.create_index("ix_pickup_requests_status", "pickup_requests", ["status"], unique=False)

    op.create_table(
        "transactions",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("pickup_id", sa.String(length=36), nullable=False),
        sa.Column("listing_id", sa.String(length=36), nullable=False),
        sa.Column("payer_user_id", sa.String(length=36), nullable=True),
        sa.Column("payee_user_id", sa.String(length=36), nullable=True),
        sa.Column("material_category", sa.String(length=64), nullable=False),
        sa.Column("verified_weight_kg", sa.Float(), nullable=False),
        sa.Column("rate_per_kg", sa.Float(), nullable=False),
        sa.Column("total_amount_inr", sa.Float(), nullable=False),
        sa.Column("payment_status", sa.String(length=32), nullable=False, server_default="recorded"),
        sa.Column("reference_code", sa.String(length=64), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("verified_weight_kg > 0", name="ck_transactions_positive_weight"),
        sa.CheckConstraint("rate_per_kg >= 0", name="ck_transactions_non_negative_rate"),
        sa.CheckConstraint("total_amount_inr >= 0", name="ck_transactions_non_negative_amount"),
        sa.ForeignKeyConstraint(["listing_id"], ["waste_listings.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["payee_user_id"], ["users.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["payer_user_id"], ["users.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["pickup_id"], ["pickup_requests.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("pickup_id", name="uq_transactions_pickup_id"),
        sa.UniqueConstraint("reference_code", name="uq_transactions_reference_code"),
    )
    op.create_index("ix_transactions_pickup_id", "transactions", ["pickup_id"], unique=True)
    op.create_index("ix_transactions_listing_id", "transactions", ["listing_id"], unique=False)
    op.create_index("ix_transactions_payer_user_id", "transactions", ["payer_user_id"], unique=False)
    op.create_index("ix_transactions_payee_user_id", "transactions", ["payee_user_id"], unique=False)


def downgrade() -> None:
    """Drop transactions and pickup_requests tables."""
    op.drop_index("ix_transactions_payee_user_id", table_name="transactions")
    op.drop_index("ix_transactions_payer_user_id", table_name="transactions")
    op.drop_index("ix_transactions_listing_id", table_name="transactions")
    op.drop_index("ix_transactions_pickup_id", table_name="transactions")
    op.drop_table("transactions")

    op.drop_index("ix_pickup_requests_status", table_name="pickup_requests")
    op.drop_index("ix_pickup_requests_kabadiwala_id", table_name="pickup_requests")
    op.drop_index("ix_pickup_requests_household_id", table_name="pickup_requests")
    op.drop_index("ix_pickup_requests_listing_id", table_name="pickup_requests")
    op.drop_table("pickup_requests")
