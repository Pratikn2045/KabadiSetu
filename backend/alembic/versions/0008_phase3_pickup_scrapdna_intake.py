"""Add full pickup state machine tracking, ScrapDNA HMAC/expiry, and batch transaction uniqueness.

Revision ID: 0008_phase3_pickup_scrapdna_intake
Revises: 0007_matching_composite_indexes
Create Date: 2026-12-06
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "0008_phase3_pickup_scrapdna_intake"
down_revision: Union[str, Sequence[str], None] = "0007_matching_composite_indexes"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    with op.batch_alter_table("pickup_requests") as batch_op:
        batch_op.add_column(sa.Column("scheduled_for", sa.String(length=100), nullable=True))
        batch_op.add_column(
            sa.Column(
                "household_handover_confirmed",
                sa.Boolean(),
                nullable=False,
                server_default=sa.false(),
            )
        )
        batch_op.add_column(
            sa.Column(
                "collector_handover_confirmed",
                sa.Boolean(),
                nullable=False,
                server_default=sa.false(),
            )
        )
        batch_op.add_column(sa.Column("last_actor_user_id", sa.String(length=36), nullable=True))
        batch_op.add_column(sa.Column("assigned_at", sa.DateTime(timezone=True), nullable=True))
        batch_op.add_column(sa.Column("accepted_at", sa.DateTime(timezone=True), nullable=True))
        batch_op.add_column(sa.Column("scheduled_at", sa.DateTime(timezone=True), nullable=True))
        batch_op.add_column(sa.Column("started_at", sa.DateTime(timezone=True), nullable=True))
        batch_op.add_column(sa.Column("collected_at", sa.DateTime(timezone=True), nullable=True))
        batch_op.add_column(
            sa.Column("handover_confirmed_at", sa.DateTime(timezone=True), nullable=True)
        )
        batch_op.create_foreign_key(
            "fk_pickup_requests_last_actor",
            "users",
            ["last_actor_user_id"],
            ["id"],
            ondelete="SET NULL",
        )
        batch_op.create_index(
            "ix_pickup_requests_last_actor_user_id",
            ["last_actor_user_id"],
            unique=False,
        )
        batch_op.drop_constraint("ck_pickup_requests_valid_status", type_="check")
        batch_op.create_check_constraint(
            "ck_pickup_requests_valid_status",
            "status IN ('requested', 'assigned', 'accepted', 'scheduled', "
            "'in_progress', 'collected', 'completed', 'cancelled', 'rejected')",
        )

    op.create_table(
        "pickup_status_history",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("pickup_id", sa.String(length=36), nullable=False),
        sa.Column("from_status", sa.String(length=32), nullable=True),
        sa.Column("to_status", sa.String(length=32), nullable=False),
        sa.Column("actor_user_id", sa.String(length=36), nullable=True),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["actor_user_id"], ["users.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["pickup_id"], ["pickup_requests.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        "ix_pickup_status_history_pickup_id",
        "pickup_status_history",
        ["pickup_id"],
        unique=False,
    )

    with op.batch_alter_table("scrap_dna_passports") as batch_op:
        batch_op.add_column(sa.Column("expires_at", sa.DateTime(timezone=True), nullable=True))
        batch_op.add_column(sa.Column("integrity_hash", sa.String(length=64), nullable=True))
        batch_op.drop_constraint("ck_scrap_dna_valid_stage", type_="check")
        batch_op.create_check_constraint(
            "ck_scrap_dna_valid_stage",
            "current_stage IN ('listed', 'collected', 'transferred', 'received_by_recycler', 'processed')",
        )

    with op.batch_alter_table("recycler_batches") as batch_op:
        batch_op.add_column(sa.Column("transaction_id", sa.String(length=36), nullable=True))
        batch_op.create_foreign_key(
            "fk_recycler_batches_transaction_id",
            "transactions",
            ["transaction_id"],
            ["id"],
            ondelete="SET NULL",
        )
        batch_op.create_unique_constraint("uq_recycler_batches_pickup_id", ["pickup_id"])


def downgrade() -> None:
    with op.batch_alter_table("recycler_batches") as batch_op:
        batch_op.drop_constraint("uq_recycler_batches_pickup_id", type_="unique")
        batch_op.drop_constraint("fk_recycler_batches_transaction_id", type_="foreignkey")
        batch_op.drop_column("transaction_id")

    with op.batch_alter_table("scrap_dna_passports") as batch_op:
        batch_op.drop_constraint("ck_scrap_dna_valid_stage", type_="check")
        batch_op.create_check_constraint(
            "ck_scrap_dna_valid_stage",
            "current_stage IN ('listed', 'collected', 'received_by_recycler', 'processed')",
        )
        batch_op.drop_column("integrity_hash")
        batch_op.drop_column("expires_at")

    op.drop_index("ix_pickup_status_history_pickup_id", table_name="pickup_status_history")
    op.drop_table("pickup_status_history")

    with op.batch_alter_table("pickup_requests") as batch_op:
        batch_op.drop_constraint("ck_pickup_requests_valid_status", type_="check")
        batch_op.create_check_constraint(
            "ck_pickup_requests_valid_status",
            "status IN ('requested', 'assigned', 'in_progress', 'collected', 'cancelled')",
        )
        batch_op.drop_index("ix_pickup_requests_last_actor_user_id")
        batch_op.drop_constraint("fk_pickup_requests_last_actor", type_="foreignkey")
        batch_op.drop_column("handover_confirmed_at")
        batch_op.drop_column("collected_at")
        batch_op.drop_column("started_at")
        batch_op.drop_column("scheduled_at")
        batch_op.drop_column("accepted_at")
        batch_op.drop_column("assigned_at")
        batch_op.drop_column("last_actor_user_id")
        batch_op.drop_column("collector_handover_confirmed")
        batch_op.drop_column("household_handover_confirmed")
        batch_op.drop_column("scheduled_for")
