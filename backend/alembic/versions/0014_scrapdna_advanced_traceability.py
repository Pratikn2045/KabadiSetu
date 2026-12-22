"""Upgrade ScrapDNA to end-to-end digital material passports, provenance links, evidence, and hash-linked events.

Revision ID: 0014_scrapdna_advanced_traceability
Revises: 0013_voice_sync_idempotency
Create Date: 2026-12-20
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "0014_scrapdna_advanced_traceability"
down_revision: Union[str, Sequence[str], None] = "0013_voice_sync_idempotency"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Extend ScrapDNA passports/events & RecyclerBatches; add provenance links and evidence tables."""
    with op.batch_alter_table("scrap_dna_passports") as batch_op:
        batch_op.add_column(
            sa.Column(
                "source_type",
                sa.String(length=32),
                nullable=False,
                server_default="manual",
            )
        )
        batch_op.add_column(
            sa.Column("collector_inventory_item_id", sa.String(length=36), nullable=True)
        )
        batch_op.add_column(
            sa.Column("collector_group_id", sa.String(length=36), nullable=True)
        )
        batch_op.add_column(
            sa.Column("scrap_pool_id", sa.String(length=36), nullable=True)
        )
        batch_op.add_column(
            sa.Column("auction_id", sa.String(length=36), nullable=True)
        )
        batch_op.add_column(
            sa.Column("auction_award_id", sa.String(length=36), nullable=True)
        )
        batch_op.add_column(
            sa.Column("household_user_id", sa.String(length=36), nullable=True)
        )
        batch_op.add_column(
            sa.Column("collector_user_id", sa.String(length=36), nullable=True)
        )
        batch_op.add_column(
            sa.Column("recycler_user_id", sa.String(length=36), nullable=True)
        )
        batch_op.add_column(
            sa.Column("material_grade", sa.String(length=64), nullable=True)
        )
        batch_op.add_column(
            sa.Column(
                "quality",
                sa.String(length=32),
                nullable=False,
                server_default="clean",
            )
        )
        batch_op.add_column(
            sa.Column("initial_quantity", sa.Numeric(precision=12, scale=3), nullable=True)
        )
        batch_op.add_column(
            sa.Column("current_quantity", sa.Numeric(precision=12, scale=3), nullable=True)
        )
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
                "verification_status",
                sa.String(length=32),
                nullable=False,
                server_default="unverified",
            )
        )
        batch_op.add_column(
            sa.Column(
                "processing_status",
                sa.String(length=32),
                nullable=False,
                server_default="not_started",
            )
        )
        batch_op.add_column(
            sa.Column(
                "processing_claim_level",
                sa.String(length=32),
                nullable=False,
                server_default="none",
            )
        )

        batch_op.create_foreign_key(
            "fk_scrap_dna_inventory_lot",
            "collector_inventory_items",
            ["collector_inventory_item_id"],
            ["id"],
            ondelete="SET NULL",
        )
        batch_op.create_foreign_key(
            "fk_scrap_dna_collector_group",
            "collector_groups",
            ["collector_group_id"],
            ["id"],
            ondelete="SET NULL",
        )
        batch_op.create_foreign_key(
            "fk_scrap_dna_scrap_pool",
            "scrap_pools",
            ["scrap_pool_id"],
            ["id"],
            ondelete="SET NULL",
        )
        batch_op.create_foreign_key(
            "fk_scrap_dna_auction",
            "scrap_auctions",
            ["auction_id"],
            ["id"],
            ondelete="SET NULL",
        )
        batch_op.create_foreign_key(
            "fk_scrap_dna_auction_award",
            "auction_awards",
            ["auction_award_id"],
            ["id"],
            ondelete="SET NULL",
        )
        batch_op.create_foreign_key(
            "fk_scrap_dna_household_user",
            "users",
            ["household_user_id"],
            ["id"],
            ondelete="SET NULL",
        )
        batch_op.create_foreign_key(
            "fk_scrap_dna_collector_user",
            "users",
            ["collector_user_id"],
            ["id"],
            ondelete="SET NULL",
        )
        batch_op.create_foreign_key(
            "fk_scrap_dna_recycler_user",
            "users",
            ["recycler_user_id"],
            ["id"],
            ondelete="SET NULL",
        )

        batch_op.create_unique_constraint("uq_scrap_dna_listing_id", ["listing_id"])
        batch_op.create_unique_constraint("uq_scrap_dna_pickup_id", ["pickup_id"])
        batch_op.create_unique_constraint(
            "uq_scrap_dna_inventory_item_id", ["collector_inventory_item_id"]
        )
        batch_op.create_unique_constraint("uq_scrap_dna_scrap_pool_id", ["scrap_pool_id"])
        batch_op.create_unique_constraint("uq_scrap_dna_auction_id", ["auction_id"])

        batch_op.drop_constraint("ck_scrap_dna_valid_stage", type_="check")
        batch_op.create_check_constraint(
            "ck_scrap_dna_valid_stage",
            "current_stage IN ('listed', 'collected', 'pooled', 'auctioned', 'transferred', 'received_by_recycler', 'processed', 'recycled_recovered', 'rejected_disposed')",
        )
        batch_op.create_check_constraint(
            "ck_scrap_dna_valid_verification",
            "verification_status IN ('unverified', 'evidence_attached', 'custody_verified', 'independently_audited')",
        )
        batch_op.create_check_constraint(
            "ck_scrap_dna_valid_processing_status",
            "processing_status IN ('not_started', 'received', 'quality_inspected', 'sorted', 'processed', 'recycled_recovered', 'rejected_disposed')",
        )
        batch_op.create_check_constraint(
            "ck_scrap_dna_valid_claim_level",
            "processing_claim_level IN ('none', 'declared_by_recycler', 'independently_certified')",
        )

    with op.batch_alter_table("scrap_dna_events") as batch_op:
        batch_op.add_column(
            sa.Column("sequence_no", sa.Integer(), nullable=False, server_default="1")
        )
        batch_op.add_column(
            sa.Column(
                "event_type",
                sa.String(length=40),
                nullable=False,
                server_default="custody_checkpoint",
            )
        )
        batch_op.add_column(
            sa.Column("actor_role", sa.String(length=32), nullable=True)
        )
        batch_op.add_column(
            sa.Column("previous_custodian_id", sa.String(length=36), nullable=True)
        )
        batch_op.add_column(
            sa.Column("next_custodian_id", sa.String(length=36), nullable=True)
        )
        batch_op.add_column(
            sa.Column("recorded_quantity", sa.Numeric(precision=12, scale=3), nullable=True)
        )
        batch_op.add_column(
            sa.Column("related_resource_type", sa.String(length=40), nullable=True)
        )
        batch_op.add_column(
            sa.Column("related_resource_id", sa.String(length=36), nullable=True)
        )
        batch_op.add_column(
            sa.Column(
                "verification_status",
                sa.String(length=24),
                nullable=False,
                server_default="verified",
            )
        )
        batch_op.add_column(
            sa.Column("client_event_id", sa.String(length=64), nullable=True)
        )
        batch_op.add_column(
            sa.Column("prev_event_hash", sa.String(length=64), nullable=True)
        )
        batch_op.add_column(
            sa.Column("event_hash", sa.String(length=64), nullable=True)
        )
        batch_op.create_foreign_key(
            "fk_scrap_dna_events_prev_custodian",
            "users",
            ["previous_custodian_id"],
            ["id"],
            ondelete="SET NULL",
        )
        batch_op.create_foreign_key(
            "fk_scrap_dna_events_next_custodian",
            "users",
            ["next_custodian_id"],
            ["id"],
            ondelete="SET NULL",
        )
        batch_op.create_unique_constraint(
            "uq_scrap_dna_events_passport_client_event",
            ["passport_id", "client_event_id"],
        )
        batch_op.create_index(
            "ix_scrap_dna_events_passport_seq",
            ["passport_id", "sequence_no"],
        )

    op.create_table(
        "scrap_dna_provenance_links",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("child_passport_id", sa.String(length=36), nullable=False),
        sa.Column("parent_passport_id", sa.String(length=36), nullable=True),
        sa.Column("scrap_pool_id", sa.String(length=36), nullable=True),
        sa.Column("pool_contribution_id", sa.String(length=36), nullable=True),
        sa.Column("collector_inventory_item_id", sa.String(length=36), nullable=True),
        sa.Column("contributor_user_id", sa.String(length=36), nullable=False),
        sa.Column("contributed_quantity", sa.Numeric(precision=12, scale=3), nullable=False),
        sa.Column("unit", sa.String(length=16), nullable=False, server_default="kg"),
        sa.Column("share_percentage", sa.Numeric(precision=6, scale=2), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["child_passport_id"], ["scrap_dna_passports.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["parent_passport_id"], ["scrap_dna_passports.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["scrap_pool_id"], ["scrap_pools.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["pool_contribution_id"], ["pool_contributions.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["collector_inventory_item_id"],
            ["collector_inventory_items.id"],
            ondelete="SET NULL",
        ),
        sa.ForeignKeyConstraint(
            ["contributor_user_id"], ["users.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.CheckConstraint(
            "contributed_quantity > 0",
            name="ck_scrap_dna_provenance_positive_qty",
        ),
        sa.UniqueConstraint(
            "child_passport_id",
            "contributor_user_id",
            "pool_contribution_id",
            name="uq_scrap_dna_provenance_unique_link",
        ),
    )
    op.create_index(
        "ix_scrap_dna_provenance_child_passport_id",
        "scrap_dna_provenance_links",
        ["child_passport_id"],
    )
    op.create_index(
        "ix_scrap_dna_provenance_contributor_user_id",
        "scrap_dna_provenance_links",
        ["contributor_user_id"],
    )

    op.create_table(
        "scrap_dna_evidences",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("passport_id", sa.String(length=36), nullable=False),
        sa.Column("event_id", sa.String(length=36), nullable=True),
        sa.Column("uploaded_by_user_id", sa.String(length=36), nullable=True),
        sa.Column("uploaded_by_role", sa.String(length=32), nullable=True),
        sa.Column("evidence_type", sa.String(length=40), nullable=False),
        sa.Column("title", sa.String(length=160), nullable=False),
        sa.Column("file_path", sa.String(length=255), nullable=False),
        sa.Column("content_type", sa.String(length=64), nullable=False),
        sa.Column("file_size_bytes", sa.Integer(), nullable=False),
        sa.Column("sha256_digest", sa.String(length=64), nullable=False),
        sa.Column("is_private", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["passport_id"], ["scrap_dna_passports.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["event_id"], ["scrap_dna_events.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["uploaded_by_user_id"], ["users.id"], ondelete="SET NULL"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.CheckConstraint(
            "evidence_type IN ('material_photo', 'collection_photo', 'weighment_record', 'pickup_confirmation', 'auction_award_doc', 'transport_dispatch', 'recycler_intake_receipt', 'processing_confirmation')",
            name="ck_scrap_dna_evidences_valid_type",
        ),
        sa.CheckConstraint(
            "file_size_bytes > 0",
            name="ck_scrap_dna_evidences_positive_size",
        ),
    )
    op.create_index(
        "ix_scrap_dna_evidences_passport_id",
        "scrap_dna_evidences",
        ["passport_id"],
    )

    with op.batch_alter_table("recycler_batches") as batch_op:
        batch_op.add_column(sa.Column("auction_id", sa.String(length=36), nullable=True))
        batch_op.add_column(sa.Column("passport_id", sa.String(length=36), nullable=True))
        batch_op.add_column(sa.Column("declared_weight_kg", sa.Float(), nullable=True))
        batch_op.add_column(
            sa.Column(
                "processing_claim_level",
                sa.String(length=32),
                nullable=False,
                server_default="declared_by_recycler",
            )
        )
        batch_op.create_foreign_key(
            "fk_recycler_batches_auction_id",
            "scrap_auctions",
            ["auction_id"],
            ["id"],
            ondelete="SET NULL",
        )
        batch_op.create_index("ix_recycler_batches_auction_id", ["auction_id"])
        batch_op.create_index("ix_recycler_batches_passport_id", ["passport_id"])
        batch_op.drop_constraint("ck_recycler_batches_valid_stage", type_="check")
        batch_op.create_check_constraint(
            "ck_recycler_batches_valid_stage",
            "processing_stage IN ('received', 'quality_inspected', 'sorting', 'processed', 'recycled_recovered', 'dispatched', 'rejected_disposed')",
        )


def downgrade() -> None:
    with op.batch_alter_table("recycler_batches") as batch_op:
        batch_op.drop_constraint("ck_recycler_batches_valid_stage", type_="check")
        batch_op.create_check_constraint(
            "ck_recycler_batches_valid_stage",
            "processing_stage IN ('received', 'sorting', 'processed', 'dispatched')",
        )
        batch_op.drop_index("ix_recycler_batches_passport_id")
        batch_op.drop_index("ix_recycler_batches_auction_id")
        batch_op.drop_constraint("fk_recycler_batches_auction_id", type_="foreignkey")
        batch_op.drop_column("processing_claim_level")
        batch_op.drop_column("declared_weight_kg")
        batch_op.drop_column("passport_id")
        batch_op.drop_column("auction_id")

    op.drop_index("ix_scrap_dna_evidences_passport_id", table_name="scrap_dna_evidences")
    op.drop_table("scrap_dna_evidences")
    op.drop_index(
        "ix_scrap_dna_provenance_contributor_user_id",
        table_name="scrap_dna_provenance_links",
    )
    op.drop_index(
        "ix_scrap_dna_provenance_child_passport_id",
        table_name="scrap_dna_provenance_links",
    )
    op.drop_table("scrap_dna_provenance_links")

    with op.batch_alter_table("scrap_dna_events") as batch_op:
        batch_op.drop_index("ix_scrap_dna_events_passport_seq")
        batch_op.drop_constraint(
            "uq_scrap_dna_events_passport_client_event", type_="unique"
        )
        batch_op.drop_constraint("fk_scrap_dna_events_next_custodian", type_="foreignkey")
        batch_op.drop_constraint("fk_scrap_dna_events_prev_custodian", type_="foreignkey")
        batch_op.drop_column("event_hash")
        batch_op.drop_column("prev_event_hash")
        batch_op.drop_column("client_event_id")
        batch_op.drop_column("verification_status")
        batch_op.drop_column("related_resource_id")
        batch_op.drop_column("related_resource_type")
        batch_op.drop_column("recorded_quantity")
        batch_op.drop_column("next_custodian_id")
        batch_op.drop_column("previous_custodian_id")
        batch_op.drop_column("actor_role")
        batch_op.drop_column("event_type")
        batch_op.drop_column("sequence_no")

    with op.batch_alter_table("scrap_dna_passports") as batch_op:
        batch_op.drop_constraint("ck_scrap_dna_valid_claim_level", type_="check")
        batch_op.drop_constraint("ck_scrap_dna_valid_processing_status", type_="check")
        batch_op.drop_constraint("ck_scrap_dna_valid_verification", type_="check")
        batch_op.drop_constraint("ck_scrap_dna_valid_stage", type_="check")
        batch_op.create_check_constraint(
            "ck_scrap_dna_valid_stage",
            "current_stage IN ('listed', 'collected', 'transferred', 'received_by_recycler', 'processed')",
        )
        batch_op.drop_constraint("uq_scrap_dna_auction_id", type_="unique")
        batch_op.drop_constraint("uq_scrap_dna_scrap_pool_id", type_="unique")
        batch_op.drop_constraint("uq_scrap_dna_inventory_item_id", type_="unique")
        batch_op.drop_constraint("uq_scrap_dna_pickup_id", type_="unique")
        batch_op.drop_constraint("uq_scrap_dna_listing_id", type_="unique")
        batch_op.drop_constraint("fk_scrap_dna_recycler_user", type_="foreignkey")
        batch_op.drop_constraint("fk_scrap_dna_collector_user", type_="foreignkey")
        batch_op.drop_constraint("fk_scrap_dna_household_user", type_="foreignkey")
        batch_op.drop_constraint("fk_scrap_dna_auction_award", type_="foreignkey")
        batch_op.drop_constraint("fk_scrap_dna_auction", type_="foreignkey")
        batch_op.drop_constraint("fk_scrap_dna_scrap_pool", type_="foreignkey")
        batch_op.drop_constraint("fk_scrap_dna_collector_group", type_="foreignkey")
        batch_op.drop_constraint("fk_scrap_dna_inventory_lot", type_="foreignkey")
        batch_op.drop_column("processing_claim_level")
        batch_op.drop_column("processing_status")
        batch_op.drop_column("verification_status")
        batch_op.drop_column("unit")
        batch_op.drop_column("current_quantity")
        batch_op.drop_column("initial_quantity")
        batch_op.drop_column("quality")
        batch_op.drop_column("material_grade")
        batch_op.drop_column("recycler_user_id")
        batch_op.drop_column("collector_user_id")
        batch_op.drop_column("household_user_id")
        batch_op.drop_column("auction_award_id")
        batch_op.drop_column("auction_id")
        batch_op.drop_column("scrap_pool_id")
        batch_op.drop_column("collector_group_id")
        batch_op.drop_column("collector_inventory_item_id")
        batch_op.drop_column("source_type")
