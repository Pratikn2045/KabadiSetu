"""Add individual and collective scrap auctions, sealed bidding, awards, and settlement payouts.

Revision ID: 0012_scrap_auctions
Revises: 0011_collective_scrap_pooling
Create Date: 2026-12-20
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "0012_scrap_auctions"
down_revision: Union[str, Sequence[str], None] = "0011_collective_scrap_pooling"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Create Phase 3 auction, sealed bid, award, settlement payment, and contributor payout tables."""
    op.create_table(
        "scrap_auctions",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("auction_code", sa.String(length=32), nullable=False),
        sa.Column("auction_kind", sa.String(length=24), nullable=False),
        sa.Column("seller_user_id", sa.String(length=36), nullable=False),
        sa.Column("collector_group_id", sa.String(length=36), nullable=True),
        sa.Column("scrap_pool_id", sa.String(length=36), nullable=True),
        sa.Column("waste_listing_id", sa.String(length=36), nullable=True),
        sa.Column("collector_inventory_item_id", sa.String(length=36), nullable=True),
        sa.Column("title", sa.String(length=180), nullable=False),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("material_category", sa.String(length=64), nullable=False),
        sa.Column("material_grade", sa.String(length=64), nullable=True),
        sa.Column("quality", sa.String(length=32), nullable=False, server_default="clean"),
        sa.Column("quantity", sa.Numeric(precision=12, scale=3), nullable=False),
        sa.Column("unit", sa.String(length=16), nullable=False, server_default="kg"),
        sa.Column("reserve_price_total", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column("reserve_price_per_unit", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column("city", sa.String(length=100), nullable=True),
        sa.Column("area", sa.String(length=120), nullable=True),
        sa.Column("allowed_cities_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("image_path", sa.String(length=255), nullable=True),
        sa.Column("image_content_type", sa.String(length=64), nullable=True),
        sa.Column("status", sa.String(length=24), nullable=False, server_default="draft"),
        sa.Column("allow_bid_revision", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("authorization_confirmed", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("lot_locked", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("starts_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("closes_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("closed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("awarded_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("settled_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("cancelled_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("cancellation_reason", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint(
            "auction_kind IN ('individual', 'collective')",
            name="ck_scrap_auctions_valid_kind",
        ),
        sa.CheckConstraint(
            "quality IN ('clean', 'mixed', 'graded')",
            name="ck_scrap_auctions_valid_quality",
        ),
        sa.CheckConstraint("quantity > 0", name="ck_scrap_auctions_positive_qty"),
        sa.CheckConstraint(
            "reserve_price_total >= 0 AND reserve_price_per_unit >= 0",
            name="ck_scrap_auctions_non_negative_reserve",
        ),
        sa.CheckConstraint(
            "closes_at > starts_at",
            name="ck_scrap_auctions_valid_window",
        ),
        sa.CheckConstraint(
            "status IN ('draft', 'open', 'closed', 'awarded', 'in_settlement', 'settled', 'no_award', 'cancelled')",
            name="ck_scrap_auctions_valid_status",
        ),
        sa.ForeignKeyConstraint(["seller_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["collector_group_id"], ["collector_groups.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["scrap_pool_id"], ["scrap_pools.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["waste_listing_id"], ["waste_listings.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(
            ["collector_inventory_item_id"],
            ["collector_inventory_items.id"],
            ondelete="SET NULL",
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("auction_code", name="uq_scrap_auctions_code"),
    )
    op.create_index("ix_scrap_auctions_seller_user_id", "scrap_auctions", ["seller_user_id"])
    op.create_index("ix_scrap_auctions_scrap_pool_id", "scrap_auctions", ["scrap_pool_id"])
    op.create_index("ix_scrap_auctions_waste_listing_id", "scrap_auctions", ["waste_listing_id"])
    op.create_index(
        "ix_scrap_auctions_collector_inventory_item_id",
        "scrap_auctions",
        ["collector_inventory_item_id"],
    )
    op.create_index("ix_scrap_auctions_material_category", "scrap_auctions", ["material_category"])
    op.create_index("ix_scrap_auctions_city", "scrap_auctions", ["city"])
    op.create_index("ix_scrap_auctions_status", "scrap_auctions", ["status"])
    op.create_index("ix_scrap_auctions_closes_at", "scrap_auctions", ["closes_at"])
    op.create_index("ix_scrap_auctions_status_closes", "scrap_auctions", ["status", "closes_at"])

    op.create_table(
        "auction_bids",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("auction_id", sa.String(length=36), nullable=False),
        sa.Column("recycler_user_id", sa.String(length=36), nullable=False),
        sa.Column("recycler_profile_id", sa.String(length=36), nullable=False),
        sa.Column("bid_amount_total", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column("bid_rate_per_unit", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column("conditions_note", sa.Text(), nullable=True),
        sa.Column("pickup_window", sa.String(length=120), nullable=True),
        sa.Column("revision_number", sa.Integer(), nullable=False, server_default="1"),
        sa.Column("status", sa.String(length=24), nullable=False, server_default="submitted"),
        sa.Column("submitted_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("decided_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("decision_note", sa.Text(), nullable=True),
        sa.CheckConstraint(
            "bid_amount_total > 0 AND bid_rate_per_unit > 0",
            name="ck_auction_bids_positive_amount",
        ),
        sa.CheckConstraint("revision_number >= 1", name="ck_auction_bids_positive_revision"),
        sa.CheckConstraint(
            "status IN ('submitted', 'withdrawn', 'accepted', 'rejected')",
            name="ck_auction_bids_valid_status",
        ),
        sa.ForeignKeyConstraint(["auction_id"], ["scrap_auctions.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["recycler_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(
            ["recycler_profile_id"], ["recycler_profiles.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint(
            "auction_id",
            "recycler_user_id",
            name="uq_auction_bids_auction_recycler",
        ),
    )
    op.create_index("ix_auction_bids_auction_id", "auction_bids", ["auction_id"])
    op.create_index("ix_auction_bids_recycler_user_id", "auction_bids", ["recycler_user_id"])
    op.create_index("ix_auction_bids_status", "auction_bids", ["status"])

    op.create_table(
        "auction_bid_history",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("bid_id", sa.String(length=36), nullable=False),
        sa.Column("auction_id", sa.String(length=36), nullable=False),
        sa.Column("recycler_user_id", sa.String(length=36), nullable=False),
        sa.Column("revision_number", sa.Integer(), nullable=False),
        sa.Column("bid_amount_total", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column("bid_rate_per_unit", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column("conditions_note", sa.Text(), nullable=True),
        sa.Column("action", sa.String(length=24), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["bid_id"], ["auction_bids.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["auction_id"], ["scrap_auctions.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["recycler_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_auction_bid_history_bid_id", "auction_bid_history", ["bid_id"])
    op.create_index("ix_auction_bid_history_auction_id", "auction_bid_history", ["auction_id"])

    op.create_table(
        "auction_awards",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("auction_id", sa.String(length=36), nullable=False),
        sa.Column("winning_bid_id", sa.String(length=36), nullable=False),
        sa.Column("seller_user_id", sa.String(length=36), nullable=False),
        sa.Column("recycler_user_id", sa.String(length=36), nullable=False),
        sa.Column("awarded_by_user_id", sa.String(length=36), nullable=True),
        sa.Column("agreed_amount_total", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column("agreed_rate_per_unit", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column("awarded_quantity", sa.Numeric(precision=12, scale=3), nullable=False),
        sa.Column("unit", sa.String(length=16), nullable=False, server_default="kg"),
        sa.Column(
            "fulfillment_status",
            sa.String(length=32),
            nullable=False,
            server_default="awarded",
        ),
        sa.Column("measured_weight_kg", sa.Numeric(precision=12, scale=3), nullable=True),
        sa.Column(
            "payment_status",
            sa.String(length=24),
            nullable=False,
            server_default="unpaid",
        ),
        sa.Column(
            "total_paid_amount",
            sa.Numeric(precision=12, scale=2),
            nullable=False,
            server_default="0.00",
        ),
        sa.Column("recycler_batch_id", sa.String(length=36), nullable=True),
        sa.Column("ledger_synced", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("selection_note", sa.Text(), nullable=True),
        sa.Column("dispute_note", sa.Text(), nullable=True),
        sa.Column("awarded_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("received_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("settled_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint(
            "agreed_amount_total > 0 AND agreed_rate_per_unit > 0 AND awarded_quantity > 0",
            name="ck_auction_awards_positive_values",
        ),
        sa.CheckConstraint(
            "total_paid_amount >= 0 AND total_paid_amount <= agreed_amount_total",
            name="ck_auction_awards_valid_paid",
        ),
        sa.CheckConstraint(
            "payment_status IN ('unpaid', 'partial', 'paid')",
            name="ck_auction_awards_valid_payment_status",
        ),
        sa.CheckConstraint(
            "fulfillment_status IN ('awarded', 'pickup_scheduled', 'dispatched', 'weighed_and_received', 'completed', 'disputed')",
            name="ck_auction_awards_valid_fulfillment",
        ),
        sa.ForeignKeyConstraint(["auction_id"], ["scrap_auctions.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["winning_bid_id"], ["auction_bids.id"], ondelete="RESTRICT"),
        sa.ForeignKeyConstraint(["seller_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["recycler_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["awarded_by_user_id"], ["users.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(
            ["recycler_batch_id"], ["recycler_batches.id"], ondelete="SET NULL"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("auction_id", name="uq_auction_awards_auction_id"),
        sa.UniqueConstraint("winning_bid_id", name="uq_auction_awards_winning_bid_id"),
    )
    op.create_index("ix_auction_awards_seller_user_id", "auction_awards", ["seller_user_id"])
    op.create_index("ix_auction_awards_recycler_user_id", "auction_awards", ["recycler_user_id"])

    op.create_table(
        "auction_settlement_payments",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("award_id", sa.String(length=36), nullable=False),
        sa.Column("auction_id", sa.String(length=36), nullable=False),
        sa.Column("recorded_by_user_id", sa.String(length=36), nullable=True),
        sa.Column("amount", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column("payment_channel", sa.String(length=32), nullable=False),
        sa.Column("reference_code", sa.String(length=80), nullable=True),
        sa.Column("is_verified_gateway", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("paid_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("amount > 0", name="ck_auction_settlement_payments_positive"),
        sa.CheckConstraint(
            "payment_channel IN ('manual_cash', 'manual_upi', 'manual_bank_transfer', 'verified_gateway_reference')",
            name="ck_auction_settlement_payments_valid_channel",
        ),
        sa.ForeignKeyConstraint(["award_id"], ["auction_awards.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["auction_id"], ["scrap_auctions.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["recorded_by_user_id"], ["users.id"], ondelete="SET NULL"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        "ix_auction_settlement_payments_award_id",
        "auction_settlement_payments",
        ["award_id"],
    )

    op.create_table(
        "auction_contributor_payouts",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("award_id", sa.String(length=36), nullable=False),
        sa.Column("auction_id", sa.String(length=36), nullable=False),
        sa.Column("scrap_pool_id", sa.String(length=36), nullable=False),
        sa.Column("collector_user_id", sa.String(length=36), nullable=False),
        sa.Column("contributed_quantity", sa.Numeric(precision=12, scale=3), nullable=False),
        sa.Column("share_percentage", sa.Numeric(precision=6, scale=2), nullable=False),
        sa.Column("gross_allocated_amount", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column(
            "paid_amount",
            sa.Numeric(precision=12, scale=2),
            nullable=False,
            server_default="0.00",
        ),
        sa.Column(
            "payout_status",
            sa.String(length=24),
            nullable=False,
            server_default="pending_settlement",
        ),
        sa.Column("payment_channel", sa.String(length=32), nullable=True),
        sa.Column("payout_reference", sa.String(length=80), nullable=True),
        sa.Column("confirmed_by_user_id", sa.String(length=36), nullable=True),
        sa.Column("paid_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint(
            "contributed_quantity > 0 AND gross_allocated_amount >= 0 AND paid_amount >= 0 AND paid_amount <= gross_allocated_amount",
            name="ck_auction_contributor_payouts_valid_amounts",
        ),
        sa.CheckConstraint(
            "payout_status IN ('pending_settlement', 'ready_for_distribution', 'partially_paid', 'paid')",
            name="ck_auction_contributor_payouts_valid_status",
        ),
        sa.ForeignKeyConstraint(["award_id"], ["auction_awards.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["auction_id"], ["scrap_auctions.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["scrap_pool_id"], ["scrap_pools.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["collector_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["confirmed_by_user_id"], ["users.id"], ondelete="SET NULL"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint(
            "award_id",
            "collector_user_id",
            name="uq_auction_contributor_payouts_award_collector",
        ),
    )
    op.create_index(
        "ix_auction_contributor_payouts_award_id",
        "auction_contributor_payouts",
        ["award_id"],
    )
    op.create_index(
        "ix_auction_contributor_payouts_collector_user_id",
        "auction_contributor_payouts",
        ["collector_user_id"],
    )

    op.create_table(
        "auction_audit_events",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("auction_id", sa.String(length=36), nullable=False),
        sa.Column("actor_user_id", sa.String(length=36), nullable=True),
        sa.Column("event_type", sa.String(length=48), nullable=False),
        sa.Column("from_status", sa.String(length=24), nullable=True),
        sa.Column("to_status", sa.String(length=24), nullable=True),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["auction_id"], ["scrap_auctions.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["actor_user_id"], ["users.id"], ondelete="SET NULL"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        "ix_auction_audit_events_auction_id", "auction_audit_events", ["auction_id"]
    )


def downgrade() -> None:
    """Drop Phase 3 auction tables cleanly in dependency order."""
    op.drop_index("ix_auction_audit_events_auction_id", table_name="auction_audit_events")
    op.drop_table("auction_audit_events")

    op.drop_index(
        "ix_auction_contributor_payouts_collector_user_id",
        table_name="auction_contributor_payouts",
    )
    op.drop_index(
        "ix_auction_contributor_payouts_award_id",
        table_name="auction_contributor_payouts",
    )
    op.drop_table("auction_contributor_payouts")

    op.drop_index(
        "ix_auction_settlement_payments_award_id",
        table_name="auction_settlement_payments",
    )
    op.drop_table("auction_settlement_payments")

    op.drop_index("ix_auction_awards_recycler_user_id", table_name="auction_awards")
    op.drop_index("ix_auction_awards_seller_user_id", table_name="auction_awards")
    op.drop_table("auction_awards")

    op.drop_index("ix_auction_bid_history_auction_id", table_name="auction_bid_history")
    op.drop_index("ix_auction_bid_history_bid_id", table_name="auction_bid_history")
    op.drop_table("auction_bid_history")

    op.drop_index("ix_auction_bids_status", table_name="auction_bids")
    op.drop_index("ix_auction_bids_recycler_user_id", table_name="auction_bids")
    op.drop_index("ix_auction_bids_auction_id", table_name="auction_bids")
    op.drop_table("auction_bids")

    op.drop_index("ix_scrap_auctions_status_closes", table_name="scrap_auctions")
    op.drop_index("ix_scrap_auctions_closes_at", table_name="scrap_auctions")
    op.drop_index("ix_scrap_auctions_status", table_name="scrap_auctions")
    op.drop_index("ix_scrap_auctions_city", table_name="scrap_auctions")
    op.drop_index("ix_scrap_auctions_material_category", table_name="scrap_auctions")
    op.drop_index(
        "ix_scrap_auctions_collector_inventory_item_id",
        table_name="scrap_auctions",
    )
    op.drop_index("ix_scrap_auctions_waste_listing_id", table_name="scrap_auctions")
    op.drop_index("ix_scrap_auctions_scrap_pool_id", table_name="scrap_auctions")
    op.drop_index("ix_scrap_auctions_seller_user_id", table_name="scrap_auctions")
    op.drop_table("scrap_auctions")
