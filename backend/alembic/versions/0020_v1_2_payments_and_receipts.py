"""Add payment_gateway_orders, payment_webhook_events, digital_receipts, and extend transactions.

Revision ID: 0020_v1_2_payments_and_receipts
Revises: 0019_v1_2_routes_and_active_trips
Create Date: 2026-12-26
"""

from __future__ import annotations

import sqlalchemy as sa
from alembic import op

revision = "0020_v1_2_payments_and_receipts"
down_revision = "0019_v1_2_routes_and_active_trips"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("transactions") as batch_op:
        batch_op.add_column(
            sa.Column("payment_mode", sa.String(length=32), nullable=True)
        )
        batch_op.add_column(
            sa.Column(
                "external_payment_reference",
                sa.String(length=120),
                nullable=True,
            )
        )
        batch_op.add_column(
            sa.Column(
                "gateway_order_reference",
                sa.String(length=64),
                nullable=True,
            )
        )
        batch_op.add_column(
            sa.Column(
                "payment_initiated_at",
                sa.DateTime(timezone=True),
                nullable=True,
            )
        )
        batch_op.add_column(
            sa.Column(
                "payment_verified_at",
                sa.DateTime(timezone=True),
                nullable=True,
            )
        )
        batch_op.add_column(
            sa.Column(
                "payment_reported_by_user_id",
                sa.String(length=36),
                nullable=True,
            )
        )
        batch_op.add_column(
            sa.Column(
                "payment_confirmed_by_user_id",
                sa.String(length=36),
                nullable=True,
            )
        )
        batch_op.create_foreign_key(
            "fk_transactions_payment_reported_by_user",
            "users",
            ["payment_reported_by_user_id"],
            ["id"],
            ondelete="SET NULL",
        )
        batch_op.create_foreign_key(
            "fk_transactions_payment_confirmed_by_user",
            "users",
            ["payment_confirmed_by_user_id"],
            ["id"],
            ondelete="SET NULL",
        )
        batch_op.create_index(
            "ix_transactions_gateway_order_reference",
            ["gateway_order_reference"],
        )

    op.create_table(
        "payment_gateway_orders",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("order_reference", sa.String(length=64), nullable=False),
        sa.Column("settlement_type", sa.String(length=32), nullable=False),
        sa.Column("transaction_id", sa.String(length=36), nullable=True),
        sa.Column("auction_award_id", sa.String(length=36), nullable=True),
        sa.Column("payer_user_id", sa.String(length=36), nullable=True),
        sa.Column("payee_user_id", sa.String(length=36), nullable=True),
        sa.Column("payer_role", sa.String(length=24), nullable=False),
        sa.Column("payee_role", sa.String(length=24), nullable=False),
        sa.Column("payment_method", sa.String(length=32), nullable=False),
        sa.Column("provider", sa.String(length=40), nullable=False),
        sa.Column(
            "provider_mode",
            sa.String(length=24),
            nullable=False,
            server_default="sandbox",
        ),
        sa.Column("provider_order_id", sa.String(length=120), nullable=True),
        sa.Column("provider_payment_id", sa.String(length=120), nullable=True),
        sa.Column("amount_inr", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column(
            "paid_amount_inr",
            sa.Numeric(precision=12, scale=2),
            nullable=False,
            server_default="0.00",
        ),
        sa.Column(
            "currency",
            sa.String(length=8),
            nullable=False,
            server_default="INR",
        ),
        sa.Column(
            "payment_status",
            sa.String(length=32),
            nullable=False,
            server_default="created",
        ),
        sa.Column(
            "signature_verification_status",
            sa.String(length=32),
            nullable=False,
            server_default="not_applicable",
        ),
        sa.Column(
            "external_transaction_reference",
            sa.String(length=120),
            nullable=True,
        ),
        sa.Column("payer_claimed_reference", sa.String(length=120), nullable=True),
        sa.Column(
            "is_partial",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
        sa.Column(
            "dispute_flag",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
        sa.Column("failure_reason", sa.Text(), nullable=True),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("initiated_by_user_id", sa.String(length=36), nullable=True),
        sa.Column("confirmed_by_user_id", sa.String(length=36), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("initiated_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("verified_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "counterparty_confirmed_at",
            sa.DateTime(timezone=True),
            nullable=True,
        ),
        sa.ForeignKeyConstraint(
            ["auction_award_id"], ["auction_awards.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["confirmed_by_user_id"], ["users.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["initiated_by_user_id"], ["users.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["payee_user_id"], ["users.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["payer_user_id"], ["users.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["transaction_id"], ["transactions.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("order_reference", name="uq_payment_orders_order_ref"),
        sa.CheckConstraint(
            "settlement_type IN ('pickup_transaction', 'auction_award')",
            name="ck_payment_orders_settlement_type",
        ),
        sa.CheckConstraint(
            "(settlement_type = 'pickup_transaction' AND transaction_id IS NOT NULL AND auction_award_id IS NULL) "
            "OR (settlement_type = 'auction_award' AND auction_award_id IS NOT NULL AND transaction_id IS NULL)",
            name="ck_payment_orders_target_xor",
        ),
        sa.CheckConstraint(
            "payment_method IN ('cash', 'direct_upi', 'digital_gateway')",
            name="ck_payment_orders_method",
        ),
        sa.CheckConstraint(
            "payment_status IN ('created', 'initiated', 'pending', 'partially_paid', "
            "'paid', 'verified', 'failed', 'cancelled', 'refunded', 'manually_reported', "
            "'counterparty_confirmed')",
            name="ck_payment_orders_status",
        ),
        sa.CheckConstraint(
            "signature_verification_status IN ('not_applicable', 'pending', 'verified', 'invalid_signature')",
            name="ck_payment_orders_sig_status",
        ),
        sa.CheckConstraint(
            "amount_inr > 0", name="ck_payment_orders_positive_amount"
        ),
        sa.CheckConstraint(
            "paid_amount_inr >= 0 AND paid_amount_inr <= amount_inr",
            name="ck_payment_orders_valid_paid_amount",
        ),
        sa.CheckConstraint(
            "currency = 'INR'", name="ck_payment_orders_currency_inr"
        ),
    )
    op.create_index(
        "ix_payment_gateway_orders_order_reference",
        "payment_gateway_orders",
        ["order_reference"],
        unique=True,
    )
    op.create_index(
        "ix_payment_gateway_orders_settlement_type",
        "payment_gateway_orders",
        ["settlement_type"],
    )
    op.create_index(
        "ix_payment_gateway_orders_transaction_id",
        "payment_gateway_orders",
        ["transaction_id"],
    )
    op.create_index(
        "ix_payment_gateway_orders_auction_award_id",
        "payment_gateway_orders",
        ["auction_award_id"],
    )
    op.create_index(
        "ix_payment_gateway_orders_payer_user_id",
        "payment_gateway_orders",
        ["payer_user_id"],
    )
    op.create_index(
        "ix_payment_gateway_orders_payee_user_id",
        "payment_gateway_orders",
        ["payee_user_id"],
    )
    op.create_index(
        "ix_payment_gateway_orders_provider_order_id",
        "payment_gateway_orders",
        ["provider_order_id"],
    )
    op.create_index(
        "ix_payment_gateway_orders_provider_payment_id",
        "payment_gateway_orders",
        ["provider_payment_id"],
    )
    op.create_index(
        "ix_payment_gateway_orders_payment_status",
        "payment_gateway_orders",
        ["payment_status"],
    )
    op.create_index(
        "ix_payment_gateway_orders_created_at",
        "payment_gateway_orders",
        ["created_at"],
    )
    op.create_index(
        "ix_payment_orders_payer_status",
        "payment_gateway_orders",
        ["payer_user_id", "payment_status"],
    )
    op.create_index(
        "ix_payment_orders_payee_status",
        "payment_gateway_orders",
        ["payee_user_id", "payment_status"],
    )

    op.create_table(
        "payment_webhook_events",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("provider", sa.String(length=40), nullable=False),
        sa.Column("provider_event_id", sa.String(length=160), nullable=False),
        sa.Column("event_type", sa.String(length=80), nullable=False),
        sa.Column("order_id", sa.String(length=36), nullable=True),
        sa.Column("payload_hash", sa.String(length=64), nullable=False),
        sa.Column("signature_valid", sa.Boolean(), nullable=False),
        sa.Column(
            "processing_status",
            sa.String(length=40),
            nullable=False,
            server_default="processed",
        ),
        sa.Column("processed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("error_message", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["order_id"], ["payment_gateway_orders.id"], ondelete="SET NULL"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint(
            "provider",
            "provider_event_id",
            name="uq_payment_webhook_provider_event",
        ),
        sa.CheckConstraint(
            "processing_status IN ('processed', 'duplicate_ignored', 'rejected_invalid_signature', 'failed')",
            name="ck_payment_webhook_processing_status",
        ),
    )
    op.create_index(
        "ix_payment_webhook_events_provider",
        "payment_webhook_events",
        ["provider"],
    )
    op.create_index(
        "ix_payment_webhook_events_provider_event_id",
        "payment_webhook_events",
        ["provider_event_id"],
    )
    op.create_index(
        "ix_payment_webhook_events_order_id",
        "payment_webhook_events",
        ["order_id"],
    )
    op.create_index(
        "ix_payment_webhook_events_created_at",
        "payment_webhook_events",
        ["created_at"],
    )

    op.create_table(
        "digital_receipts",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("receipt_code", sa.String(length=64), nullable=False),
        sa.Column("receipt_type", sa.String(length=32), nullable=False),
        sa.Column("issuer_user_id", sa.String(length=36), nullable=True),
        sa.Column("counterparty_user_id", sa.String(length=36), nullable=True),
        sa.Column("pickup_id", sa.String(length=36), nullable=True),
        sa.Column("transaction_id", sa.String(length=36), nullable=True),
        sa.Column("auction_award_id", sa.String(length=36), nullable=True),
        sa.Column("payment_order_id", sa.String(length=36), nullable=True),
        sa.Column("gateway_payment_reference", sa.String(length=120), nullable=True),
        sa.Column("material_description", sa.String(length=200), nullable=False),
        sa.Column("weight_kg", sa.Numeric(precision=12, scale=3), nullable=True),
        sa.Column("agreed_rate_inr", sa.Numeric(precision=12, scale=2), nullable=True),
        sa.Column("amount_inr", sa.Numeric(precision=12, scale=2), nullable=True),
        sa.Column(
            "currency",
            sa.String(length=8),
            nullable=False,
            server_default="INR",
        ),
        sa.Column("payment_mode", sa.String(length=32), nullable=True),
        sa.Column(
            "estimate_only",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
        sa.Column("disclaimer", sa.String(length=255), nullable=True),
        sa.Column("snapshot_json", sa.Text(), nullable=False),
        sa.Column("integrity_hash", sa.String(length=64), nullable=False),
        sa.Column("issued_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["auction_award_id"], ["auction_awards.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["counterparty_user_id"], ["users.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["issuer_user_id"], ["users.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["payment_order_id"], ["payment_gateway_orders.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["pickup_id"], ["pickup_requests.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["transaction_id"], ["transactions.id"], ondelete="SET NULL"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("receipt_code", name="uq_digital_receipts_code"),
        sa.CheckConstraint(
            "receipt_type IN ('pickup', 'weighment', 'valuation_estimate', 'payment')",
            name="ck_digital_receipts_type",
        ),
        sa.CheckConstraint(
            "currency = 'INR'", name="ck_digital_receipts_currency_inr"
        ),
        sa.CheckConstraint(
            "estimate_only = false OR receipt_type = 'valuation_estimate'",
            name="ck_digital_receipts_estimate_flag",
        ),
    )
    op.create_index(
        "ix_digital_receipts_receipt_code",
        "digital_receipts",
        ["receipt_code"],
        unique=True,
    )
    op.create_index(
        "ix_digital_receipts_receipt_type", "digital_receipts", ["receipt_type"]
    )
    op.create_index(
        "ix_digital_receipts_issuer_user_id",
        "digital_receipts",
        ["issuer_user_id"],
    )
    op.create_index(
        "ix_digital_receipts_counterparty_user_id",
        "digital_receipts",
        ["counterparty_user_id"],
    )
    op.create_index(
        "ix_digital_receipts_pickup_id", "digital_receipts", ["pickup_id"]
    )
    op.create_index(
        "ix_digital_receipts_transaction_id",
        "digital_receipts",
        ["transaction_id"],
    )
    op.create_index(
        "ix_digital_receipts_auction_award_id",
        "digital_receipts",
        ["auction_award_id"],
    )
    op.create_index(
        "ix_digital_receipts_payment_order_id",
        "digital_receipts",
        ["payment_order_id"],
    )
    op.create_index(
        "ix_digital_receipts_issued_at", "digital_receipts", ["issued_at"]
    )
    op.create_index(
        "ix_digital_receipts_type_issued",
        "digital_receipts",
        ["receipt_type", "issued_at"],
    )


def downgrade() -> None:
    op.drop_index("ix_digital_receipts_type_issued", table_name="digital_receipts")
    op.drop_index("ix_digital_receipts_issued_at", table_name="digital_receipts")
    op.drop_index("ix_digital_receipts_payment_order_id", table_name="digital_receipts")
    op.drop_index("ix_digital_receipts_auction_award_id", table_name="digital_receipts")
    op.drop_index("ix_digital_receipts_transaction_id", table_name="digital_receipts")
    op.drop_index("ix_digital_receipts_pickup_id", table_name="digital_receipts")
    op.drop_index("ix_digital_receipts_counterparty_user_id", table_name="digital_receipts")
    op.drop_index("ix_digital_receipts_issuer_user_id", table_name="digital_receipts")
    op.drop_index("ix_digital_receipts_receipt_type", table_name="digital_receipts")
    op.drop_index("ix_digital_receipts_receipt_code", table_name="digital_receipts")
    op.drop_table("digital_receipts")

    op.drop_index("ix_payment_webhook_events_created_at", table_name="payment_webhook_events")
    op.drop_index("ix_payment_webhook_events_order_id", table_name="payment_webhook_events")
    op.drop_index("ix_payment_webhook_events_provider_event_id", table_name="payment_webhook_events")
    op.drop_index("ix_payment_webhook_events_provider", table_name="payment_webhook_events")
    op.drop_table("payment_webhook_events")

    op.drop_index("ix_payment_orders_payee_status", table_name="payment_gateway_orders")
    op.drop_index("ix_payment_orders_payer_status", table_name="payment_gateway_orders")
    op.drop_index("ix_payment_gateway_orders_created_at", table_name="payment_gateway_orders")
    op.drop_index("ix_payment_gateway_orders_payment_status", table_name="payment_gateway_orders")
    op.drop_index("ix_payment_gateway_orders_provider_payment_id", table_name="payment_gateway_orders")
    op.drop_index("ix_payment_gateway_orders_provider_order_id", table_name="payment_gateway_orders")
    op.drop_index("ix_payment_gateway_orders_payee_user_id", table_name="payment_gateway_orders")
    op.drop_index("ix_payment_gateway_orders_payer_user_id", table_name="payment_gateway_orders")
    op.drop_index("ix_payment_gateway_orders_auction_award_id", table_name="payment_gateway_orders")
    op.drop_index("ix_payment_gateway_orders_transaction_id", table_name="payment_gateway_orders")
    op.drop_index("ix_payment_gateway_orders_settlement_type", table_name="payment_gateway_orders")
    op.drop_index("ix_payment_gateway_orders_order_reference", table_name="payment_gateway_orders")
    op.drop_table("payment_gateway_orders")

    with op.batch_alter_table("transactions") as batch_op:
        batch_op.drop_index("ix_transactions_gateway_order_reference")
        batch_op.drop_constraint(
            "fk_transactions_payment_confirmed_by_user", type_="foreignkey"
        )
        batch_op.drop_constraint(
            "fk_transactions_payment_reported_by_user", type_="foreignkey"
        )
        batch_op.drop_column("payment_confirmed_by_user_id")
        batch_op.drop_column("payment_reported_by_user_id")
        batch_op.drop_column("payment_verified_at")
        batch_op.drop_column("payment_initiated_at")
        batch_op.drop_column("gateway_order_reference")
        batch_op.drop_column("external_payment_reference")
        batch_op.drop_column("payment_mode")
