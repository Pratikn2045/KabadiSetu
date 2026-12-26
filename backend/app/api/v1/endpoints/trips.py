"""Active Trip Foreground GPS & Role-Isolated Tracking API (/api/v1/trips)."""

from __future__ import annotations

from fastapi import APIRouter, Body, Depends
from sqlalchemy.orm import Session

from app.core.security import require_roles
from app.db.session import get_db
from app.models.user import User, UserRole
from app.schemas.route_trip import (
    AdminTripsOverviewOut,
    CurrentTripResponse,
    HouseholdPickupTrackingOut,
    TripGpsPingRequest,
    TripOut,
    TripProgressOut,
    TripStartRequest,
)
from app.services import route_trip_service

router = APIRouter()
CollectorOnlyDep = Depends(require_roles(UserRole.kabadiwala.value))
AdminOnlyDep = Depends(require_roles(UserRole.admin.value))


@router.get("/current", response_model=CurrentTripResponse)
def get_current_trip(
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> CurrentTripResponse:
    """Returns the authenticated collector's current active or paused trip."""
    return route_trip_service.get_current_trip(db, current_user)


@router.post("/start", response_model=CurrentTripResponse, status_code=201)
def start_trip(
    payload: TripStartRequest = Body(default=TripStartRequest()),
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> CurrentTripResponse:
    """Starts an explicit foreground active-trip tracking session."""
    return route_trip_service.start_trip(db, current_user, payload)


@router.post("/{trip_id}/pause", response_model=TripOut)
def pause_trip(
    trip_id: str,
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> TripOut:
    """Pauses active GPS ping ingestion for the trip."""
    return route_trip_service.transition_trip(db, trip_id, "pause", current_user)


@router.post("/{trip_id}/resume", response_model=TripOut)
def resume_trip(
    trip_id: str,
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> TripOut:
    """Resumes a paused trip."""
    return route_trip_service.transition_trip(db, trip_id, "resume", current_user)


@router.post("/{trip_id}/ping", response_model=TripOut)
def submit_gps_ping(
    trip_id: str,
    payload: TripGpsPingRequest,
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> TripOut:
    """Ingests a foreground GPS ping strictly while trip is active (bounded retention)."""
    return route_trip_service.record_gps_ping(db, trip_id, current_user, payload)


@router.post("/{trip_id}/stop", response_model=TripOut)
def stop_trip(
    trip_id: str,
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> TripOut:
    """Stops active trip and clears live coordinate exposure immediately."""
    return route_trip_service.transition_trip(db, trip_id, "stop", current_user)


@router.post("/{trip_id}/complete", response_model=TripOut)
def complete_trip(
    trip_id: str,
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> TripOut:
    """Completes active trip and stops live location exposure."""
    return route_trip_service.transition_trip(db, trip_id, "complete", current_user)


@router.get("/{trip_id}/progress", response_model=TripProgressOut)
def get_trip_progress(
    trip_id: str,
    current_user: User = Depends(
        require_roles(UserRole.kabadiwala.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> TripProgressOut:
    """Returns route progress for owning collector or audit-logged admin."""
    return route_trip_service.get_trip_progress(db, trip_id, current_user)


@router.get("/pickups/{pickup_id}/status", response_model=HouseholdPickupTrackingOut)
def get_household_pickup_tracking(
    pickup_id: str,
    current_user: User = Depends(
        require_roles(UserRole.household.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> HouseholdPickupTrackingOut:
    """Returns privacy-preserving approximate trip status strictly for owning household (403 for recycler/other households)."""
    return route_trip_service.get_household_pickup_tracking(db, pickup_id, current_user)


@router.get("/admin/overview", response_model=AdminTripsOverviewOut)
def get_admin_trips_overview(
    current_user: User = AdminOnlyDep,
    db: Session = Depends(get_db),
) -> AdminTripsOverviewOut:
    """Restricted operational trip overview for Admin only (audit-logged)."""
    return route_trip_service.get_admin_trips_overview(db, current_user)
