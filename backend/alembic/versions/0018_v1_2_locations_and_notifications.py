"""Add saved_locations, user_notifications, and listing/recycler coordinates.

Revision ID: 0018_v1_2_locations_and_notifications
Revises: 0017_final_v1_stabilization
Create Date: 2026-12-25
"""

from __future__ import annotations

import sqlalchemy as sa
from alembic import op

revision = "0018_v1_2_locations_and_notifications"
down_revision = "0017_final_v1_stabilization"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "saved_locations",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("user_id", sa.String(length=36), nullable=False),
        sa.Column("label", sa.String(length=80), nullable=False),
        sa.Column("address_line", sa.String(length=255), nullable=True),
        sa.Column("area", sa.String(length=120), nullable=True),
        sa.Column("city", sa.String(length=100), nullable=True),
        sa.Column("latitude", sa.Numeric(precision=9, scale=6), nullable=False),
        sa.Column("longitude", sa.Numeric(precision=9, scale=6), nullable=False),
        sa.Column("is_default", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.CheckConstraint(
            "latitude >= -90 AND latitude <= 90",
            name="ck_saved_locations_latitude_range",
        ),
        sa.CheckConstraint(
            "longitude >= -180 AND longitude <= 180",
            name="ck_saved_locations_longitude_range",
        ),
    )
    op.create_index("ix_saved_locations_user_id", "saved_locations", ["user_id"])
    op.create_index("ix_saved_locations_city", "saved_locations", ["city"])
    op.create_index(
        "ix_saved_locations_user_default",
        "saved_locations",
        ["user_id", "is_default"],
    )

    op.create_table(
        "user_notifications",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("user_id", sa.String(length=36), nullable=False),
        sa.Column("event_type", sa.String(length=64), nullable=False),
        sa.Column("title", sa.String(length=160), nullable=False),
        sa.Column("body", sa.Text(), nullable=False),
        sa.Column("category", sa.String(length=48), nullable=False),
        sa.Column("resource_type", sa.String(length=48), nullable=True),
        sa.Column("resource_id", sa.String(length=64), nullable=True),
        sa.Column("priority", sa.String(length=16), nullable=False, server_default="normal"),
        sa.Column("dedup_key", sa.String(length=160), nullable=True),
        sa.Column("is_read", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("read_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.CheckConstraint(
            "priority IN ('low', 'normal', 'high')",
            name="ck_user_notifications_priority",
        ),
        sa.UniqueConstraint(
            "user_id",
            "dedup_key",
            name="uq_user_notifications_user_dedup",
        ),
    )
    op.create_index("ix_user_notifications_user_id", "user_notifications", ["user_id"])
    op.create_index(
        "ix_user_notifications_event_type", "user_notifications", ["event_type"]
    )
    op.create_index("ix_user_notifications_category", "user_notifications", ["category"])
    op.create_index(
        "ix_user_notifications_resource_id", "user_notifications", ["resource_id"]
    )
    op.create_index(
        "ix_user_notifications_created_at", "user_notifications", ["created_at"]
    )
    op.create_index(
        "ix_user_notifications_user_read_created",
        "user_notifications",
        ["user_id", "is_read", "created_at"],
    )

    with op.batch_alter_table("waste_listings") as batch_op:
        batch_op.add_column(
            sa.Column("latitude", sa.Numeric(precision=9, scale=6), nullable=True)
        )
        batch_op.add_column(
            sa.Column("longitude", sa.Numeric(precision=9, scale=6), nullable=True)
        )
        batch_op.create_check_constraint(
            "ck_waste_listings_latitude_range",
            "latitude IS NULL OR (latitude >= -90 AND latitude <= 90)",
        )
        batch_op.create_check_constraint(
            "ck_waste_listings_longitude_range",
            "longitude IS NULL OR (longitude >= -180 AND longitude <= 180)",
        )

    with op.batch_alter_table("recycler_profiles") as batch_op:
        batch_op.add_column(
            sa.Column("latitude", sa.Numeric(precision=9, scale=6), nullable=True)
        )
        batch_op.add_column(
            sa.Column("longitude", sa.Numeric(precision=9, scale=6), nullable=True)
        )
        batch_op.create_check_constraint(
            "ck_recycler_profiles_latitude_range",
            "latitude IS NULL OR (latitude >= -90 AND latitude <= 90)",
        )
        batch_op.create_check_constraint(
            "ck_recycler_profiles_longitude_range",
            "longitude IS NULL OR (longitude >= -180 AND longitude <= 180)",
        )


def downgrade() -> None:
    with op.batch_alter_table("recycler_profiles") as batch_op:
        batch_op.drop_constraint("ck_recycler_profiles_longitude_range", type_="check")
        batch_op.drop_constraint("ck_recycler_profiles_latitude_range", type_="check")
        batch_op.drop_column("longitude")
        batch_op.drop_column("latitude")

    with op.batch_alter_table("waste_listings") as batch_op:
        batch_op.drop_constraint("ck_waste_listings_longitude_range", type_="check")
        batch_op.drop_constraint("ck_waste_listings_latitude_range", type_="check")
        batch_op.drop_column("longitude")
        batch_op.drop_column("latitude")

    op.drop_index(
        "ix_user_notifications_user_read_created", table_name="user_notifications"
    )
    op.drop_index("ix_user_notifications_created_at", table_name="user_notifications")
    op.drop_index("ix_user_notifications_resource_id", table_name="user_notifications")
    op.drop_index("ix_user_notifications_category", table_name="user_notifications")
    op.drop_index("ix_user_notifications_event_type", table_name="user_notifications")
    op.drop_index("ix_user_notifications_user_id", table_name="user_notifications")
    op.drop_table("user_notifications")

    op.drop_index("ix_saved_locations_user_default", table_name="saved_locations")
    op.drop_index("ix_saved_locations_city", table_name="saved_locations")
    op.drop_index("ix_saved_locations_user_id", table_name="saved_locations")
    op.drop_table("saved_locations")
