"""Add collector_routes, collector_route_stops, collector_trips, and trip_location_points.

Revision ID: 0019_v1_2_routes_and_active_trips
Revises: 0018_v1_2_locations_and_notifications
Create Date: 2026-12-25
"""

from __future__ import annotations

import sqlalchemy as sa
from alembic import op

revision = "0019_v1_2_routes_and_active_trips"
down_revision = "0018_v1_2_locations_and_notifications"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "collector_routes",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("collector_user_id", sa.String(length=36), nullable=False),
        sa.Column("route_date", sa.Date(), nullable=False),
        sa.Column("title", sa.String(length=140), nullable=False),
        sa.Column("status", sa.String(length=24), nullable=False, server_default="planned"),
        sa.Column("optimization_mode", sa.String(length=32), nullable=False, server_default="manual"),
        sa.Column("origin_latitude", sa.Numeric(precision=9, scale=6), nullable=True),
        sa.Column("origin_longitude", sa.Numeric(precision=9, scale=6), nullable=True),
        sa.Column("estimated_distance_km", sa.Float(), nullable=True),
        sa.Column("distance_label", sa.String(length=160), nullable=True),
        sa.Column("missing_coordinates_count", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("completed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("cancelled_at", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(["collector_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.CheckConstraint(
            "status IN ('planned', 'active', 'completed', 'cancelled')",
            name="ck_collector_routes_status",
        ),
        sa.CheckConstraint(
            "origin_latitude IS NULL OR (origin_latitude >= -90 AND origin_latitude <= 90)",
            name="ck_collector_routes_origin_lat",
        ),
        sa.CheckConstraint(
            "origin_longitude IS NULL OR (origin_longitude >= -180 AND origin_longitude <= 180)",
            name="ck_collector_routes_origin_lng",
        ),
    )
    op.create_index("ix_collector_routes_collector_user_id", "collector_routes", ["collector_user_id"])
    op.create_index("ix_collector_routes_route_date", "collector_routes", ["route_date"])
    op.create_index("ix_collector_routes_status", "collector_routes", ["status"])
    op.create_index(
        "ix_collector_routes_collector_date_status",
        "collector_routes",
        ["collector_user_id", "route_date", "status"],
    )

    op.create_table(
        "collector_route_stops",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("route_id", sa.String(length=36), nullable=False),
        sa.Column("pickup_id", sa.String(length=36), nullable=False),
        sa.Column("sequence_order", sa.Integer(), nullable=False),
        sa.Column("status", sa.String(length=24), nullable=False, server_default="pending"),
        sa.Column("distance_from_prev_km", sa.Float(), nullable=True),
        sa.Column("arrived_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("completed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("skipped_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["pickup_id"], ["pickup_requests.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["route_id"], ["collector_routes.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("route_id", "pickup_id", name="uq_route_stop_route_pickup"),
        sa.CheckConstraint("sequence_order >= 1", name="ck_collector_route_stops_seq_pos"),
        sa.CheckConstraint(
            "status IN ('pending', 'arrived', 'completed', 'skipped')",
            name="ck_collector_route_stops_status",
        ),
    )
    op.create_index("ix_collector_route_stops_route_id", "collector_route_stops", ["route_id"])
    op.create_index("ix_collector_route_stops_pickup_id", "collector_route_stops", ["pickup_id"])
    op.create_index("ix_collector_route_stops_status", "collector_route_stops", ["status"])
    op.create_index(
        "ix_collector_route_stops_route_seq",
        "collector_route_stops",
        ["route_id", "sequence_order"],
    )

    op.create_table(
        "collector_trips",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("collector_user_id", sa.String(length=36), nullable=False),
        sa.Column("route_id", sa.String(length=36), nullable=True),
        sa.Column("status", sa.String(length=24), nullable=False, server_default="active"),
        sa.Column("started_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("paused_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("stopped_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("completed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("last_latitude", sa.Numeric(precision=9, scale=6), nullable=True),
        sa.Column("last_longitude", sa.Numeric(precision=9, scale=6), nullable=True),
        sa.Column("last_accuracy_m", sa.Float(), nullable=True),
        sa.Column("last_ping_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["collector_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["route_id"], ["collector_routes.id"], ondelete="SET NULL"),
        sa.PrimaryKeyConstraint("id"),
        sa.CheckConstraint(
            "status IN ('active', 'paused', 'stopped', 'completed')",
            name="ck_collector_trips_status",
        ),
        sa.CheckConstraint(
            "last_latitude IS NULL OR (last_latitude >= -90 AND last_latitude <= 90)",
            name="ck_collector_trips_last_lat",
        ),
        sa.CheckConstraint(
            "last_longitude IS NULL OR (last_longitude >= -180 AND last_longitude <= 180)",
            name="ck_collector_trips_last_lng",
        ),
    )
    op.create_index("ix_collector_trips_collector_user_id", "collector_trips", ["collector_user_id"])
    op.create_index("ix_collector_trips_route_id", "collector_trips", ["route_id"])
    op.create_index("ix_collector_trips_status", "collector_trips", ["status"])
    op.create_index(
        "ix_collector_trips_collector_status",
        "collector_trips",
        ["collector_user_id", "status"],
    )

    op.create_table(
        "trip_location_points",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("trip_id", sa.String(length=36), nullable=False),
        sa.Column("collector_user_id", sa.String(length=36), nullable=False),
        sa.Column("latitude", sa.Numeric(precision=9, scale=6), nullable=False),
        sa.Column("longitude", sa.Numeric(precision=9, scale=6), nullable=False),
        sa.Column("accuracy_m", sa.Float(), nullable=False, server_default="15.0"),
        sa.Column("recorded_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["collector_user_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["trip_id"], ["collector_trips.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.CheckConstraint(
            "latitude >= -90 AND latitude <= 90",
            name="ck_trip_location_points_lat",
        ),
        sa.CheckConstraint(
            "longitude >= -180 AND longitude <= 180",
            name="ck_trip_location_points_lng",
        ),
        sa.CheckConstraint(
            "accuracy_m >= 0 AND accuracy_m <= 5000",
            name="ck_trip_location_points_accuracy",
        ),
    )
    op.create_index("ix_trip_location_points_trip_id", "trip_location_points", ["trip_id"])
    op.create_index(
        "ix_trip_location_points_collector_user_id",
        "trip_location_points",
        ["collector_user_id"],
    )
    op.create_index("ix_trip_location_points_recorded_at", "trip_location_points", ["recorded_at"])
    op.create_index(
        "ix_trip_location_points_trip_recorded",
        "trip_location_points",
        ["trip_id", "recorded_at"],
    )


def downgrade() -> None:
    op.drop_index("ix_trip_location_points_trip_recorded", table_name="trip_location_points")
    op.drop_index("ix_trip_location_points_recorded_at", table_name="trip_location_points")
    op.drop_index(
        "ix_trip_location_points_collector_user_id", table_name="trip_location_points"
    )
    op.drop_index("ix_trip_location_points_trip_id", table_name="trip_location_points")
    op.drop_table("trip_location_points")

    op.drop_index("ix_collector_trips_collector_status", table_name="collector_trips")
    op.drop_index("ix_collector_trips_status", table_name="collector_trips")
    op.drop_index("ix_collector_trips_route_id", table_name="collector_trips")
    op.drop_index("ix_collector_trips_collector_user_id", table_name="collector_trips")
    op.drop_table("collector_trips")

    op.drop_index("ix_collector_route_stops_route_seq", table_name="collector_route_stops")
    op.drop_index("ix_collector_route_stops_status", table_name="collector_route_stops")
    op.drop_index("ix_collector_route_stops_pickup_id", table_name="collector_route_stops")
    op.drop_index("ix_collector_route_stops_route_id", table_name="collector_route_stops")
    op.drop_table("collector_route_stops")

    op.drop_index("ix_collector_routes_collector_date_status", table_name="collector_routes")
    op.drop_index("ix_collector_routes_status", table_name="collector_routes")
    op.drop_index("ix_collector_routes_route_date", table_name="collector_routes")
    op.drop_index("ix_collector_routes_collector_user_id", table_name="collector_routes")
    op.drop_table("collector_routes")
