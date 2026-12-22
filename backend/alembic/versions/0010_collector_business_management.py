"""Add collector livelihood and business management tables.

Revision ID: 0010_collector_business_management
Revises: 0009_listing_image_uploads
Create Date: 2026-12-20
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "0010_collector_business_management"
down_revision: Union[str, Sequence[str], None] = "0009_listing_image_uploads"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Create collector_contacts, collector_inventory_items, collector_ledger_entries, and collector_cashbook_entries."""
    op.create_table(
        "collector_contacts",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("collector_user_id", sa.String(length=36), nullable=False),
        sa.Column("name", sa.String(length=120), nullable=False),
        sa.Column("contact_type", sa.String(length=24), nullable=False, server_default="supplier"),
        sa.Column("phone", sa.String(length=32), nullable=True),
        sa.Column("email", sa.String(length=255), nullable=True),
        sa.Column("city", sa.String(length=100), nullable=True),
        sa.Column("area", sa.String(length=120), nullable=True),
        sa.Column("address", sa.String(length=255), nullable=True),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("linked_user_id", sa.String(length=36), nullable=True),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint(
            "contact_type IN ('supplier', 'buyer', 'both')",
            name="ck_collector_contacts_valid_type",
        ),
        sa.ForeignKeyConstraint(["collector_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["linked_user_id"], ["users.id"], ondelete="SET NULL"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_collector_contacts_collector_user_id", "collector_contacts", ["collector_user_id"], unique=False)
    op.create_index("ix_collector_contacts_contact_type", "collector_contacts", ["contact_type"], unique=False)
    op.create_index("ix_collector_contacts_linked_user_id", "collector_contacts", ["linked_user_id"], unique=False)
    op.create_index(
        "ix_collector_contacts_owner_type",
        "collector_contacts",
        ["collector_user_id", "contact_type"],
        unique=False,
    )

    op.create_table(
        "collector_inventory_items",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("collector_user_id", sa.String(length=36), nullable=False),
        sa.Column("material_category", sa.String(length=64), nullable=False),
        sa.Column("unit", sa.String(length=16), nullable=False, server_default="kg"),
        sa.Column("initial_quantity", sa.Numeric(precision=12, scale=3), nullable=False),
        sa.Column("available_quantity", sa.Numeric(precision=12, scale=3), nullable=False),
        sa.Column("acquisition_source", sa.String(length=32), nullable=False, server_default="direct_purchase"),
        sa.Column("pickup_id", sa.String(length=36), nullable=True),
        sa.Column("contact_id", sa.String(length=36), nullable=True),
        sa.Column("acquired_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("initial_quantity > 0", name="ck_collector_inventory_positive_initial"),
        sa.CheckConstraint("available_quantity >= 0", name="ck_collector_inventory_non_negative_available"),
        sa.CheckConstraint("available_quantity <= initial_quantity", name="ck_collector_inventory_available_le_initial"),
        sa.CheckConstraint(
            "acquisition_source IN ('pickup', 'direct_purchase', 'opening_stock')",
            name="ck_collector_inventory_valid_source",
        ),
        sa.ForeignKeyConstraint(["collector_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["contact_id"], ["collector_contacts.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["pickup_id"], ["pickup_requests.id"], ondelete="SET NULL"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("pickup_id", name="uq_collector_inventory_pickup_id"),
    )
    op.create_index("ix_collector_inventory_items_collector_user_id", "collector_inventory_items", ["collector_user_id"], unique=False)
    op.create_index("ix_collector_inventory_items_material_category", "collector_inventory_items", ["material_category"], unique=False)
    op.create_index(
        "ix_collector_inventory_owner_material",
        "collector_inventory_items",
        ["collector_user_id", "material_category"],
        unique=False,
    )

    op.create_table(
        "collector_ledger_entries",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("collector_user_id", sa.String(length=36), nullable=False),
        sa.Column("entry_type", sa.String(length=24), nullable=False),
        sa.Column("contact_id", sa.String(length=36), nullable=True),
        sa.Column("pickup_id", sa.String(length=36), nullable=True),
        sa.Column("transaction_id", sa.String(length=36), nullable=True),
        sa.Column("inventory_item_id", sa.String(length=36), nullable=True),
        sa.Column("material_category", sa.String(length=64), nullable=False),
        sa.Column("quantity", sa.Numeric(precision=12, scale=3), nullable=False),
        sa.Column("unit", sa.String(length=16), nullable=False, server_default="kg"),
        sa.Column("rate_per_unit", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column("total_amount", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column("amount_paid", sa.Numeric(precision=12, scale=2), nullable=False, server_default="0.00"),
        sa.Column("payment_mode", sa.String(length=24), nullable=False, server_default="cash"),
        sa.Column("entry_date", sa.Date(), nullable=False),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("entry_type IN ('purchase', 'sale')", name="ck_collector_ledger_valid_type"),
        sa.CheckConstraint("quantity > 0", name="ck_collector_ledger_positive_qty"),
        sa.CheckConstraint("rate_per_unit >= 0", name="ck_collector_ledger_non_negative_rate"),
        sa.CheckConstraint("total_amount >= 0", name="ck_collector_ledger_non_negative_total"),
        sa.CheckConstraint(
            "amount_paid >= 0 AND amount_paid <= total_amount",
            name="ck_collector_ledger_valid_paid",
        ),
        sa.CheckConstraint(
            "payment_mode IN ('cash', 'upi', 'bank_transfer', 'credit')",
            name="ck_collector_ledger_valid_payment_mode",
        ),
        sa.ForeignKeyConstraint(["collector_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["contact_id"], ["collector_contacts.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["inventory_item_id"], ["collector_inventory_items.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["pickup_id"], ["pickup_requests.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["transaction_id"], ["transactions.id"], ondelete="SET NULL"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("transaction_id", name="uq_collector_ledger_transaction_id"),
    )
    op.create_index("ix_collector_ledger_entries_collector_user_id", "collector_ledger_entries", ["collector_user_id"], unique=False)
    op.create_index("ix_collector_ledger_entries_entry_type", "collector_ledger_entries", ["entry_type"], unique=False)
    op.create_index("ix_collector_ledger_entries_contact_id", "collector_ledger_entries", ["contact_id"], unique=False)
    op.create_index("ix_collector_ledger_entries_material_category", "collector_ledger_entries", ["material_category"], unique=False)
    op.create_index("ix_collector_ledger_entries_entry_date", "collector_ledger_entries", ["entry_date"], unique=False)
    op.create_index(
        "ix_collector_ledger_owner_date",
        "collector_ledger_entries",
        ["collector_user_id", "entry_date"],
        unique=False,
    )

    op.create_table(
        "collector_cashbook_entries",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("collector_user_id", sa.String(length=36), nullable=False),
        sa.Column("kind", sa.String(length=16), nullable=False),
        sa.Column("category", sa.String(length=48), nullable=False),
        sa.Column("amount", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column("entry_date", sa.Date(), nullable=False),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("contact_id", sa.String(length=36), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("kind IN ('income', 'expense')", name="ck_collector_cashbook_valid_kind"),
        sa.CheckConstraint("amount > 0", name="ck_collector_cashbook_positive_amount"),
        sa.ForeignKeyConstraint(["collector_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["contact_id"], ["collector_contacts.id"], ondelete="SET NULL"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_collector_cashbook_entries_collector_user_id", "collector_cashbook_entries", ["collector_user_id"], unique=False)
    op.create_index("ix_collector_cashbook_entries_kind", "collector_cashbook_entries", ["kind"], unique=False)
    op.create_index("ix_collector_cashbook_entries_category", "collector_cashbook_entries", ["category"], unique=False)
    op.create_index("ix_collector_cashbook_entries_entry_date", "collector_cashbook_entries", ["entry_date"], unique=False)
    op.create_index(
        "ix_collector_cashbook_owner_date",
        "collector_cashbook_entries",
        ["collector_user_id", "entry_date"],
        unique=False,
    )


def downgrade() -> None:
    """Drop collector business management tables."""
    op.drop_index("ix_collector_cashbook_owner_date", table_name="collector_cashbook_entries")
    op.drop_index("ix_collector_cashbook_entries_entry_date", table_name="collector_cashbook_entries")
    op.drop_index("ix_collector_cashbook_entries_category", table_name="collector_cashbook_entries")
    op.drop_index("ix_collector_cashbook_entries_kind", table_name="collector_cashbook_entries")
    op.drop_index("ix_collector_cashbook_entries_collector_user_id", table_name="collector_cashbook_entries")
    op.drop_table("collector_cashbook_entries")

    op.drop_index("ix_collector_ledger_owner_date", table_name="collector_ledger_entries")
    op.drop_index("ix_collector_ledger_entries_entry_date", table_name="collector_ledger_entries")
    op.drop_index("ix_collector_ledger_entries_material_category", table_name="collector_ledger_entries")
    op.drop_index("ix_collector_ledger_entries_contact_id", table_name="collector_ledger_entries")
    op.drop_index("ix_collector_ledger_entries_entry_type", table_name="collector_ledger_entries")
    op.drop_index("ix_collector_ledger_entries_collector_user_id", table_name="collector_ledger_entries")
    op.drop_table("collector_ledger_entries")

    op.drop_index("ix_collector_inventory_owner_material", table_name="collector_inventory_items")
    op.drop_index("ix_collector_inventory_items_material_category", table_name="collector_inventory_items")
    op.drop_index("ix_collector_inventory_items_collector_user_id", table_name="collector_inventory_items")
    op.drop_table("collector_inventory_items")

    op.drop_index("ix_collector_contacts_owner_type", table_name="collector_contacts")
    op.drop_index("ix_collector_contacts_linked_user_id", table_name="collector_contacts")
    op.drop_index("ix_collector_contacts_contact_type", table_name="collector_contacts")
    op.drop_index("ix_collector_contacts_collector_user_id", table_name="collector_contacts")
    op.drop_table("collector_contacts")
