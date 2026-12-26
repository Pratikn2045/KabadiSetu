"""Pydantic schemas for Collector Routes, Optimization, Active Trips, and Privacy-Safe Tracking."""

from __future__ import annotations

import math
from datetime import date, datetime
from typing import List, Optional

from pydantic import BaseModel, ConfigDict, Field, field_validator


def _validate_finite_float(value: Optional[float], label: str) -> Optional[float]:
    if value is None:
        return None
    if not math.isfinite(value):
        raise ValueError(f"{label} must be a finite number.")
    return float(value)


class RouteStopOut(BaseModel):
    """Single pickup stop in a collector route (exact coordinates for owning collector)."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    route_id: str
    pickup_id: str
    listing_id: str
    sequence_order: int
    status: str
    pickup_status: str
    listing_title: Optional[str] = None
    listing_category: Optional[str] = None
    estimated_weight_kg: Optional[float] = None
    scheduled_window: Optional[str] = None
    area: Optional[str] = None
    city: Optional[str] = None
    address_line: Optional[str] = None
    latitude: Optional[float] = None
    longitude: Optional[float] = None
    has_coordinates: bool = False
    distance_from_prev_km: Optional[float] = None
    arrived_at: Optional[datetime] = None
    completed_at: Optional[datetime] = None
    skipped_at: Optional[datetime] = None
    notes: Optional[str] = None


class EligiblePickupOut(BaseModel):
    """Collector's assigned pickup eligible to be planned into a daily route."""

    pickup_id: str
    listing_id: str
    listing_title: Optional[str] = None
    listing_category: Optional[str] = None
    estimated_weight_kg: Optional[float] = None
    pickup_status: str
    scheduled_window: Optional[str] = None
    area: Optional[str] = None
    city: Optional[str] = None
    address_line: Optional[str] = None
    latitude: Optional[float] = None
    longitude: Optional[float] = None
    has_coordinates: bool = False
    assigned_route_id: Optional[str] = None


class CollectorRouteCreateRequest(BaseModel):
    """Payload to create a daily route with optional assigned pickups."""

    title: str = Field(default="Daily Collection Route", min_length=2, max_length=140)
    route_date: Optional[date] = None
    pickup_ids: List[str] = Field(default_factory=list)
    origin_latitude: Optional[float] = Field(default=None, ge=-90.0, le=90.0)
    origin_longitude: Optional[float] = Field(default=None, ge=-180.0, le=180.0)
    optimize_immediately: bool = False

    @field_validator("origin_latitude")
    @classmethod
    def _val_lat(cls, v: Optional[float]) -> Optional[float]:
        return _validate_finite_float(v, "Origin latitude")

    @field_validator("origin_longitude")
    @classmethod
    def _val_lng(cls, v: Optional[float]) -> Optional[float]:
        return _validate_finite_float(v, "Origin longitude")


class CollectorRouteAddStopsRequest(BaseModel):
    """Payload to add assigned pickup stops to an existing route."""

    pickup_ids: List[str] = Field(..., min_length=1)


class CollectorRouteReorderRequest(BaseModel):
    """Manual stop sequence override using ordered stop IDs."""

    stop_ids: List[str] = Field(..., min_length=1)


class CollectorRouteStopActionRequest(BaseModel):
    """Optional note when arriving at, completing, or skipping a stop."""

    notes: Optional[str] = Field(default=None, max_length=500)


class CollectorRouteOptimizeRequest(BaseModel):
    """Optional explicit starting coordinates for route optimization."""

    origin_latitude: Optional[float] = Field(default=None, ge=-90.0, le=90.0)
    origin_longitude: Optional[float] = Field(default=None, ge=-180.0, le=180.0)

    @field_validator("origin_latitude")
    @classmethod
    def _val_lat(cls, v: Optional[float]) -> Optional[float]:
        return _validate_finite_float(v, "Origin latitude")

    @field_validator("origin_longitude")
    @classmethod
    def _val_lng(cls, v: Optional[float]) -> Optional[float]:
        return _validate_finite_float(v, "Origin longitude")


class CollectorRouteOut(BaseModel):
    """Full collector route representation with ordered stops."""

    id: str
    collector_user_id: str
    route_date: date
    title: str
    status: str
    optimization_mode: str
    origin_latitude: Optional[float] = None
    origin_longitude: Optional[float] = None
    estimated_distance_km: Optional[float] = None
    distance_label: Optional[str] = None
    missing_coordinates_count: int = 0
    completed_stops_count: int = 0
    pending_stops_count: int = 0
    stops: List[RouteStopOut] = Field(default_factory=list)
    created_at: datetime
    updated_at: datetime
    completed_at: Optional[datetime] = None
    cancelled_at: Optional[datetime] = None


class TripStartRequest(BaseModel):
    """Start an explicit foreground active trip session."""

    route_id: Optional[str] = Field(default=None, max_length=36)


class TripGpsPingRequest(BaseModel):
    """Foreground GPS ping submitted strictly during an active trip."""

    latitude: float = Field(..., ge=-90.0, le=90.0)
    longitude: float = Field(..., ge=-180.0, le=180.0)
    accuracy_m: float = Field(default=15.0, ge=0.0, le=5000.0)
    recorded_at: Optional[datetime] = None

    @field_validator("latitude")
    @classmethod
    def _val_lat(cls, v: float) -> float:
        res = _validate_finite_float(v, "Latitude")
        assert res is not None
        return res

    @field_validator("longitude")
    @classmethod
    def _val_lng(cls, v: float) -> float:
        res = _validate_finite_float(v, "Longitude")
        assert res is not None
        return res

    @field_validator("accuracy_m")
    @classmethod
    def _val_acc(cls, v: float) -> float:
        res = _validate_finite_float(v, "Accuracy")
        assert res is not None
        return res


class TripOut(BaseModel):
    """Collector-owned active/paused/completed trip details."""

    id: str
    collector_user_id: str
    route_id: Optional[str] = None
    status: str
    started_at: datetime
    paused_at: Optional[datetime] = None
    stopped_at: Optional[datetime] = None
    completed_at: Optional[datetime] = None
    last_latitude: Optional[float] = None
    last_longitude: Optional[float] = None
    last_accuracy_m: Optional[float] = None
    last_ping_at: Optional[datetime] = None
    points_retained_count: int = 0


class TripProgressOut(BaseModel):
    """Progress summary for a collector trip & linked route."""

    trip_id: str
    collector_user_id: str
    status: str
    route_id: Optional[str] = None
    route_status: Optional[str] = None
    total_stops: int = 0
    completed_stops: int = 0
    skipped_stops: int = 0
    pending_stops: int = 0
    current_stop: Optional[RouteStopOut] = None
    next_stop: Optional[RouteStopOut] = None
    estimated_distance_km: Optional[float] = None
    distance_label: Optional[str] = None
    points_retained_count: int = 0
    last_ping_at: Optional[datetime] = None


class CurrentTripResponse(BaseModel):
    """Wrapper returned by GET /api/v1/trips/current."""

    has_active_trip: bool = False
    trip: Optional[TripOut] = None
    route: Optional[CollectorRouteOut] = None
    progress: Optional[TripProgressOut] = None


class HouseholdPickupTrackingOut(BaseModel):
    """Privacy-preserving household pickup trip status (NEVER exposes exact collector coords or GPS history)."""

    pickup_id: str
    pickup_status: str
    tracking_status: str
    tracking_active: bool = False
    approx_latitude: Optional[float] = None
    approx_longitude: Optional[float] = None
    approx_distance_km: Optional[float] = None
    location_precision: str = "unavailable"
    stop_sequence: Optional[int] = None
    last_updated_at: Optional[datetime] = None
    privacy_note: str = (
        "Live approximate tracking area is visible only during an active trip; "
        "exact collector coordinates and GPS history remain private."
    )


class AdminActiveTripSummaryOut(BaseModel):
    """Restricted operational trip summary for authorized Admin oversight."""

    trip_id: str
    collector_user_id: str
    collector_name: str
    status: str
    route_id: Optional[str] = None
    route_title: Optional[str] = None
    total_stops: int = 0
    completed_stops: int = 0
    pending_stops: int = 0
    started_at: datetime
    last_ping_at: Optional[datetime] = None


class AdminTripsOverviewOut(BaseModel):
    """Operational summary of active/paused trips (audit-logged, no unrestricted GPS trail)."""

    active_trip_count: int = 0
    paused_trip_count: int = 0
    total_active_or_paused: int = 0
    trips: List[AdminActiveTripSummaryOut] = Field(default_factory=list)
