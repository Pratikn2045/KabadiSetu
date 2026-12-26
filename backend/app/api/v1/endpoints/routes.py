"""Collector Route Planning & Haversine Route Optimization API (/api/v1/routes)."""

from __future__ import annotations

from typing import List, Optional

from fastapi import APIRouter, Body, Depends
from sqlalchemy.orm import Session

from app.core.security import require_roles
from app.db.session import get_db
from app.models.user import User, UserRole
from app.schemas.route_trip import (
    CollectorRouteAddStopsRequest,
    CollectorRouteCreateRequest,
    CollectorRouteOptimizeRequest,
    CollectorRouteOut,
    CollectorRouteReorderRequest,
    CollectorRouteStopActionRequest,
    EligiblePickupOut,
)
from app.services import route_trip_service

router = APIRouter()
CollectorOnlyDep = Depends(require_roles(UserRole.kabadiwala.value))


@router.get("/eligible-pickups", response_model=List[EligiblePickupOut])
def list_eligible_pickups(
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> List[EligiblePickupOut]:
    """Lists assigned pickups owned by the authenticated collector for route planning."""
    return route_trip_service.list_eligible_pickups(db, current_user)


@router.get("", response_model=List[CollectorRouteOut])
def list_routes(
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> List[CollectorRouteOut]:
    """Lists collector's daily routes."""
    return route_trip_service.list_routes(db, current_user)


@router.post("", response_model=CollectorRouteOut, status_code=201)
def create_route(
    payload: CollectorRouteCreateRequest,
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> CollectorRouteOut:
    """Creates a collector-owned daily route from assigned pickups."""
    return route_trip_service.create_route(db, current_user, payload)


@router.get("/{route_id}", response_model=CollectorRouteOut)
def get_route_detail(
    route_id: str,
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> CollectorRouteOut:
    """Retrieves an owned collector route with ordered stops."""
    return route_trip_service.get_route_detail(db, route_id, current_user)


@router.post("/{route_id}/stops", response_model=CollectorRouteOut)
def add_stops(
    route_id: str,
    payload: CollectorRouteAddStopsRequest,
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> CollectorRouteOut:
    """Appends assigned pickups as new pending stops on an owned route."""
    return route_trip_service.add_stops_to_route(db, route_id, current_user, payload)


@router.patch("/{route_id}/reorder", response_model=CollectorRouteOut)
def reorder_stops(
    route_id: str,
    payload: CollectorRouteReorderRequest,
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> CollectorRouteOut:
    """Applies manual stop sequence while keeping completed/arrived/skipped stops locked."""
    return route_trip_service.reorder_route_stops(db, route_id, current_user, payload)


@router.post("/{route_id}/optimize", response_model=CollectorRouteOut)
def optimize_route(
    route_id: str,
    payload: Optional[CollectorRouteOptimizeRequest] = Body(default=None),
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> CollectorRouteOut:
    """Optimizes pending stops using Nearest-Neighbor + 2-opt Haversine routing."""
    return route_trip_service.optimize_route(db, route_id, current_user, payload)


@router.post("/{route_id}/recalculate", response_model=CollectorRouteOut)
def recalculate_route(
    route_id: str,
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> CollectorRouteOut:
    """Recalculates straight-line stop distances for the current sequence."""
    return route_trip_service.recalculate_route(db, route_id, current_user)


@router.post("/{route_id}/stops/{stop_id}/arrive", response_model=CollectorRouteOut)
def arrive_at_stop(
    route_id: str,
    stop_id: str,
    payload: Optional[CollectorRouteStopActionRequest] = Body(default=None),
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> CollectorRouteOut:
    """Marks collector arrival at an ordered route stop."""
    return route_trip_service.update_stop_status(
        db, route_id, stop_id, "arrived", current_user, payload
    )


@router.post("/{route_id}/stops/{stop_id}/complete", response_model=CollectorRouteOut)
def complete_stop(
    route_id: str,
    stop_id: str,
    payload: Optional[CollectorRouteStopActionRequest] = Body(default=None),
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> CollectorRouteOut:
    """Marks a route stop completed and locks its ordering."""
    return route_trip_service.update_stop_status(
        db, route_id, stop_id, "completed", current_user, payload
    )


@router.post("/{route_id}/stops/{stop_id}/skip", response_model=CollectorRouteOut)
def skip_stop(
    route_id: str,
    stop_id: str,
    payload: Optional[CollectorRouteStopActionRequest] = Body(default=None),
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> CollectorRouteOut:
    """Marks a route stop skipped."""
    return route_trip_service.update_stop_status(
        db, route_id, stop_id, "skipped", current_user, payload
    )


@router.post("/{route_id}/complete", response_model=CollectorRouteOut)
def complete_route(
    route_id: str,
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> CollectorRouteOut:
    """Completes a route and stops live location sharing for linked active trips."""
    return route_trip_service.complete_or_cancel_route(
        db, route_id, "completed", current_user
    )


@router.post("/{route_id}/cancel", response_model=CollectorRouteOut)
def cancel_route(
    route_id: str,
    current_user: User = CollectorOnlyDep,
    db: Session = Depends(get_db),
) -> CollectorRouteOut:
    """Cancels a planned/active route and stops linked live location sharing."""
    return route_trip_service.complete_or_cancel_route(
        db, route_id, "cancelled", current_user
    )
