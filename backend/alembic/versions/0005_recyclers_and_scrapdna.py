"""Create recycler_profiles, recycler_batches, scrap_dna_passports, and scrap_dna_events tables.

Revision ID: 0005_recyclers_and_scrapdna
Revises: 0004_pickups_and_transactions
Create Date: 2026-12-06
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "0005_recyclers_and_scrapdna"
down_revision: Union[str, Sequence[str], None] = "0004_pickups_and_transactions"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Create recycler directory, batch intake, and ScrapDNA traceability tables."""
    op.create_table(
        "recycler_profiles",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("user_id", sa.String(length=36), nullable=False),
        sa.Column("facility_name", sa.String(length=160), nullable=False),
        sa.Column("city", sa.String(length=100), nullable=True),
        sa.Column("area", sa.String(length=120), nullable=True),
        sa.Column("address_line", sa.String(length=255), nullable=True),
        sa.Column("accepted_categories_json", sa.Text(), nullable=False, server_default="[]"),
        sa.Column("operating_hours", sa.String(length=100), nullable=True),
        sa.Column("doorstep_pickup", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("license_number", sa.String(length=80), nullable=True),
        sa.Column("is_verified", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("user_id", name="uq_recycler_profiles_user_id"),
    )
    op.create_index("ix_recycler_profiles_user_id", "recycler_profiles", ["user_id"], unique=True)
    op.create_index("ix_recycler_profiles_city", "recycler_profiles", ["city"], unique=False)
    op.create_index("ix_recycler_profiles_is_verified", "recycler_profiles", ["is_verified"], unique=False)

    op.create_table(
        "recycler_batches",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("recycler_user_id", sa.String(length=36), nullable=False),
        sa.Column("pickup_id", sa.String(length=36), nullable=True),
        sa.Column("material_category", sa.String(length=64), nullable=False),
        sa.Column("intake_weight_kg", sa.Float(), nullable=False),
        sa.Column("processing_stage", sa.String(length=32), nullable=False, server_default="received"),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("intake_weight_kg > 0", name="ck_recycler_batches_positive_weight"),
        sa.CheckConstraint(
            "processing_stage IN ('received', 'sorting', 'processed', 'dispatched')",
            name="ck_recycler_batches_valid_stage",
        ),
        sa.ForeignKeyConstraint(["pickup_id"], ["pickup_requests.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["recycler_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_recycler_batches_recycler_user_id", "recycler_batches", ["recycler_user_id"], unique=False)
    op.create_index("ix_recycler_batches_material_category", "recycler_batches", ["material_category"], unique=False)
    op.create_index("ix_recycler_batches_processing_stage", "recycler_batches", ["processing_stage"], unique=False)

    op.create_table(
        "scrap_dna_passports",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("passport_code", sa.String(length=64), nullable=False),
        sa.Column("qr_payload", sa.Text(), nullable=False),
        sa.Column("listing_id", sa.String(length=36), nullable=True),
        sa.Column("pickup_id", sa.String(length=36), nullable=True),
        sa.Column("batch_id", sa.String(length=36), nullable=True),
        sa.Column("material_category", sa.String(length=64), nullable=False),
        sa.Column("weight_kg", sa.Float(), nullable=False),
        sa.Column("origin_city", sa.String(length=100), nullable=True),
        sa.Column("created_by_user_id", sa.String(length=36), nullable=True),
        sa.Column("current_custodian_id", sa.String(length=36), nullable=True),
        sa.Column("current_stage", sa.String(length=32), nullable=False, server_default="listed"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("weight_kg > 0", name="ck_scrap_dna_positive_weight"),
        sa.CheckConstraint(
            "current_stage IN ('listed', 'collected', 'received_by_recycler', 'processed')",
            name="ck_scrap_dna_valid_stage",
        ),
        sa.ForeignKeyConstraint(["batch_id"], ["recycler_batches.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["created_by_user_id"], ["users.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["current_custodian_id"], ["users.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["listing_id"], ["waste_listings.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["pickup_id"], ["pickup_requests.id"], ondelete="SET NULL"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("passport_code", name="uq_scrap_dna_passports_code"),
    )
    op.create_index("ix_scrap_dna_passports_passport_code", "scrap_dna_passports", ["passport_code"], unique=True)
    op.create_index("ix_scrap_dna_passports_material_category", "scrap_dna_passports", ["material_category"], unique=False)
    op.create_index("ix_scrap_dna_passports_created_by_user_id", "scrap_dna_passports", ["created_by_user_id"], unique=False)
    op.create_index("ix_scrap_dna_passports_current_custodian_id", "scrap_dna_passports", ["current_custodian_id"], unique=False)
    op.create_index("ix_scrap_dna_passports_current_stage", "scrap_dna_passports", ["current_stage"], unique=False)

    op.create_table(
        "scrap_dna_events",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("passport_id", sa.String(length=36), nullable=False),
        sa.Column("actor_user_id", sa.String(length=36), nullable=True),
        sa.Column("stage", sa.String(length=32), nullable=False),
        sa.Column("location", sa.String(length=120), nullable=True),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["actor_user_id"], ["users.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["passport_id"], ["scrap_dna_passports.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_scrap_dna_events_passport_id", "scrap_dna_events", ["passport_id"], unique=False)


def downgrade() -> None:
    """Drop ScrapDNA and Recycler tables."""
    op.drop_index("ix_scrap_dna_events_passport_id", table_name="scrap_dna_events")
    op.drop_table("scrap_dna_events")

    op.drop_index("ix_scrap_dna_passports_current_stage", table_name="scrap_dna_passports")
    op.drop_index("ix_scrap_dna_passports_current_custodian_id", table_name="scrap_dna_passports")
    op.drop_index("ix_scrap_dna_passports_created_by_user_id", table_name="scrap_dna_passports")
    op.drop_index("ix_scrap_dna_passports_material_category", table_name="scrap_dna_passports")
    op.drop_index("ix_scrap_dna_passports_passport_code", table_name="scrap_dna_passports")
    op.drop_table("scrap_dna_passports")

    op.drop_index("ix_recycler_batches_processing_stage", table_name="recycler_batches")
    op.drop_index("ix_recycler_batches_material_category", table_name="recycler_batches")
    op.drop_index("ix_recycler_batches_recycler_user_id", table_name="recycler_batches")
    op.drop_table("recycler_batches")

    op.drop_index("ix_recycler_profiles_is_verified", table_name="recycler_profiles")
    op.drop_index("ix_recycler_profiles_city", table_name="recycler_profiles")
    op.drop_index("ix_recycler_profiles_user_id", table_name="recycler_profiles")
    op.drop_table("recycler_profiles")
