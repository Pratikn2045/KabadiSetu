"""Create materials taxonomy and market_prices tables.

Revision ID: 0003_materials_and_market_prices
Revises: 0002_listings_and_vision_scans
Create Date: 2026-12-06
"""

from datetime import datetime, timezone
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "0003_materials_and_market_prices"
down_revision: Union[str, Sequence[str], None] = "0002_listings_and_vision_scans"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

CANONICAL_MATERIALS = [
    ("pet_plastic", "PET Plastic", "plastic", True),
    ("hdpe_plastic", "HDPE Plastic", "plastic", True),
    ("paper_cardboard", "Paper & Cardboard", "paper", True),
    ("aluminium", "Aluminium", "metal", True),
    ("iron", "Iron / Steel", "metal", True),
    ("copper", "Copper", "metal", True),
    ("glass", "Glass Bottles & Cullet", "glass", True),
    ("ewaste", "Electronic Waste (E-Waste)", "ewaste", True),
]


def upgrade() -> None:
    """Create materials and market_prices tables and seed canonical material taxonomy."""
    materials_table = op.create_table(
        "materials",
        sa.Column("id", sa.String(length=64), nullable=False),
        sa.Column("name", sa.String(length=120), nullable=False),
        sa.Column("category_id", sa.String(length=64), nullable=False),
        sa.Column("recyclable", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("unit", sa.String(length=16), nullable=False, server_default="kg"),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_materials_category_id", "materials", ["category_id"], unique=False)

    op.create_table(
        "market_prices",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("material_id", sa.String(length=64), nullable=False),
        sa.Column("city", sa.String(length=100), nullable=True),
        sa.Column("rate_per_kg", sa.Float(), nullable=False),
        sa.Column("currency", sa.String(length=8), nullable=False, server_default="INR"),
        sa.Column("pricing_source", sa.String(length=160), nullable=False),
        sa.Column("quality_multipliers_json", sa.Text(), nullable=True),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("updated_by_user_id", sa.String(length=36), nullable=True),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("rate_per_kg > 0", name="ck_market_prices_positive_rate"),
        sa.ForeignKeyConstraint(["material_id"], ["materials.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["updated_by_user_id"], ["users.id"], ondelete="SET NULL"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_market_prices_material_id", "market_prices", ["material_id"], unique=False)
    op.create_index("ix_market_prices_city", "market_prices", ["city"], unique=False)
    op.create_index(
        "ix_market_prices_material_city_active",
        "market_prices",
        ["material_id", "city", "is_active"],
        unique=False,
    )

    now = datetime.now(timezone.utc)
    op.bulk_insert(
        materials_table,
        [
            {
                "id": mat_id,
                "name": name,
                "category_id": cat_id,
                "recyclable": recyclable,
                "unit": "kg",
                "is_active": True,
                "created_at": now,
            }
            for mat_id, name, cat_id, recyclable in CANONICAL_MATERIALS
        ],
    )


def downgrade() -> None:
    """Drop market_prices and materials tables."""
    op.drop_index("ix_market_prices_material_city_active", table_name="market_prices")
    op.drop_index("ix_market_prices_city", table_name="market_prices")
    op.drop_index("ix_market_prices_material_id", table_name="market_prices")
    op.drop_table("market_prices")

    op.drop_index("ix_materials_category_id", table_name="materials")
    op.drop_table("materials")
