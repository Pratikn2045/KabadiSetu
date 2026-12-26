"""SQLAlchemy ORM models for Collector Routes, Route Stops, Active Trips & GPS Pings."""

from __future__ import annotations

import uuid
from datetime import date, datetime, timezone
from typing import Optional

from sqlalchemy import (
    CheckConstraint,
    Date,
    DateTime,
    Float,
    ForeignKey,
    Index,
    Integer,
    Numeric,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.session import Base


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _today_utc() -> date:
    return datetime.now(timezone.utc).date()


def _uuid_str() -> str:
    return str(uuid.uuid4())


class CollectorRoute(Base):
    """Collector-owned daily pickup route combining assigned household pickups."""

    __tablename__ = "collector_routes"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    collector_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    route_date: Mapped[date] = mapped_column(
        Date, nullable=False, default=_today_utc, index=True
    )
    title: Mapped[str] = mapped_column(
        String(140), nullable=False, default="Daily Collection Route"
    )
    status: Mapped[str] = mapped_column(
        String(24), nullable=False, default="planned", index=True
    )
    optimization_mode: Mapped[str] = mapped_column(
        String(32), nullable=False, default="manual"
    )
    origin_latitude: Mapped[Optional[float]] = mapped_column(
        Numeric(9, 6, asdecimal=False), nullable=True
    )
    origin_longitude: Mapped[Optional[float]] = mapped_column(
        Numeric(9, 6, asdecimal=False), nullable=True
    )
    estimated_distance_km: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    distance_label: Mapped[Optional[str]] = mapped_column(String(160), nullable=True)
    missing_coordinates_count: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )
    completed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    cancelled_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    collector = relationship("User")
    stops = relationship(
        "CollectorRouteStop",
        back_populates="route",
        cascade="all, delete-orphan",
        order_by="CollectorRouteStop.sequence_order.asc()",
    )

    __table_args__ = (
        CheckConstraint(
            "status IN ('planned', 'active', 'completed', 'cancelled')",
            name="ck_collector_routes_status",
        ),
        CheckConstraint(
            "origin_latitude IS NULL OR (origin_latitude >= -90 AND origin_latitude <= 90)",
            name="ck_collector_routes_origin_lat",
        ),
        CheckConstraint(
            "origin_longitude IS NULL OR (origin_longitude >= -180 AND origin_longitude <= 180)",
            name="ck_collector_routes_origin_lng",
        ),
        Index(
            "ix_collector_routes_collector_date_status",
            "collector_user_id",
            "route_date",
            "status",
        ),
    )


class CollectorRouteStop(Base):
    """Ordered pickup stop inside a collector route."""

    __tablename__ = "collector_route_stops"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    route_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("collector_routes.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    pickup_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("pickup_requests.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    sequence_order: Mapped[int] = mapped_column(Integer, nullable=False)
    status: Mapped[str] = mapped_column(
        String(24), nullable=False, default="pending", index=True
    )
    distance_from_prev_km: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    arrived_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    completed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    skipped_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    route = relationship("CollectorRoute", back_populates="stops")
    pickup = relationship("PickupRequest")

    __table_args__ = (
        UniqueConstraint("route_id", "pickup_id", name="uq_route_stop_route_pickup"),
        CheckConstraint("sequence_order >= 1", name="ck_collector_route_stops_seq_pos"),
        CheckConstraint(
            "status IN ('pending', 'arrived', 'completed', 'skipped')",
            name="ck_collector_route_stops_status",
        ),
        Index("ix_collector_route_stops_route_seq", "route_id", "sequence_order"),
    )


class CollectorTrip(Base):
    """Explicit foreground active-trip GPS session started by a collector."""

    __tablename__ = "collector_trips"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    collector_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    route_id: Mapped[Optional[str]] = mapped_column(
        String(36),
        ForeignKey("collector_routes.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    status: Mapped[str] = mapped_column(
        String(24), nullable=False, default="active", index=True
    )
    started_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    paused_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    stopped_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    completed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    last_latitude: Mapped[Optional[float]] = mapped_column(
        Numeric(9, 6, asdecimal=False), nullable=True
    )
    last_longitude: Mapped[Optional[float]] = mapped_column(
        Numeric(9, 6, asdecimal=False), nullable=True
    )
    last_accuracy_m: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    last_ping_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow
    )

    collector = relationship("User")
    route = relationship("CollectorRoute")
    location_points = relationship(
        "TripLocationPoint",
        back_populates="trip",
        cascade="all, delete-orphan",
        order_by="TripLocationPoint.recorded_at.desc()",
    )

    __table_args__ = (
        CheckConstraint(
            "status IN ('active', 'paused', 'stopped', 'completed')",
            name="ck_collector_trips_status",
        ),
        CheckConstraint(
            "last_latitude IS NULL OR (last_latitude >= -90 AND last_latitude <= 90)",
            name="ck_collector_trips_last_lat",
        ),
        CheckConstraint(
            "last_longitude IS NULL OR (last_longitude >= -180 AND last_longitude <= 180)",
            name="ck_collector_trips_last_lng",
        ),
        Index("ix_collector_trips_collector_status", "collector_user_id", "status"),
    )


class TripLocationPoint(Base):
    """Bounded active-trip GPS breadcrumb subject to strict retention pruning."""

    __tablename__ = "trip_location_points"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    trip_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("collector_trips.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    collector_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    latitude: Mapped[float] = mapped_column(
        Numeric(9, 6, asdecimal=False), nullable=False
    )
    longitude: Mapped[float] = mapped_column(
        Numeric(9, 6, asdecimal=False), nullable=False
    )
    accuracy_m: Mapped[float] = mapped_column(Float, nullable=False, default=15.0)
    recorded_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, index=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )

    trip = relationship("CollectorTrip", back_populates="location_points")

    __table_args__ = (
        CheckConstraint(
            "latitude >= -90 AND latitude <= 90",
            name="ck_trip_location_points_lat",
        ),
        CheckConstraint(
            "longitude >= -180 AND longitude <= 180",
            name="ck_trip_location_points_lng",
        ),
        CheckConstraint(
            "accuracy_m >= 0 AND accuracy_m <= 5000",
            name="ck_trip_location_points_accuracy",
        ),
        Index("ix_trip_location_points_trip_recorded", "trip_id", "recorded_at"),
    )
