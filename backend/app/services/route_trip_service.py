"""Service layer for Collector Routes, Stop Management, Active Trips & GPS Privacy."""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from typing import Dict, Iterable, List, Optional, Tuple

from fastapi import HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import settings
from app.db.session import with_row_lock
from app.models.listing import WasteListing
from app.models.pickup import PickupRequest, PickupStatus
from app.models.route_trip import (
    CollectorRoute,
    CollectorRouteStop,
    CollectorTrip,
    TripLocationPoint,
)
from app.models.user import AuditLog, User, UserRole
from app.schemas.route_trip import (
    AdminActiveTripSummaryOut,
    AdminTripsOverviewOut,
    CollectorRouteAddStopsRequest,
    CollectorRouteCreateRequest,
    CollectorRouteOptimizeRequest,
    CollectorRouteOut,
    CollectorRouteReorderRequest,
    CollectorRouteStopActionRequest,
    CurrentTripResponse,
    EligiblePickupOut,
    HouseholdPickupTrackingOut,
    RouteStopOut,
    TripGpsPingRequest,
    TripOut,
    TripProgressOut,
    TripStartRequest,
)
from app.services.geo_service import (
    coarsen_coordinates,
    get_user_default_coordinates,
    haversine_km,
    is_valid_coordinate_pair,
    normalize_coordinate_pair,
)
from app.services.notification_service import notify_user
from app.services.route_optimization_service import (
    HaversineRouteOptimizer,
    StopNode,
    recalculate_sequence,
)

ACTIVE_ROUTE_STATUSES = ("planned", "active")
LOCKED_STOP_STATUSES = ("arrived", "completed", "skipped")
OPEN_PICKUP_FOR_ROUTE_STATUSES = (
    PickupStatus.assigned.value,
    PickupStatus.accepted.value,
    PickupStatus.scheduled.value,
    PickupStatus.in_progress.value,
)
ACTIVE_OR_PAUSED_TRIP_STATUSES = ("active", "paused")

_optimizer = HaversineRouteOptimizer()


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _get_route_or_404(db: Session, route_id: str, *, lock: bool = False) -> CollectorRoute:
    q = select(CollectorRoute).where(CollectorRoute.id == route_id)
    if lock:
        q = with_row_lock(q, db)
    route = db.scalar(q)
    if route is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Collector route not found.",
        )
    return route


def _require_route_owner(route: CollectorRoute, user: User) -> None:
    if route.collector_user_id != user.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You are not authorized to access or modify another collector's route.",
        )


def _get_trip_or_404(db: Session, trip_id: str, *, lock: bool = False) -> CollectorTrip:
    q = select(CollectorTrip).where(CollectorTrip.id == trip_id)
    if lock:
        q = with_row_lock(q, db)
    trip = db.scalar(q)
    if trip is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Collector trip not found.",
        )
    return trip


def _require_trip_owner(trip: CollectorTrip, user: User) -> None:
    if trip.collector_user_id != user.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the owning collector may control or submit GPS pings for this trip.",
        )


def _load_pickups_and_listings(
    db: Session, pickup_ids: Iterable[str]
) -> Tuple[Dict[str, PickupRequest], Dict[str, WasteListing]]:
    ids = list(dict.fromkeys(pickup_ids))
    if not ids:
        return {}, {}
    pickups = db.scalars(select(PickupRequest).where(PickupRequest.id.in_(ids))).all()
    pickup_map = {p.id: p for p in pickups}
    listing_ids = [p.listing_id for p in pickups]
    listings = (
        db.scalars(select(WasteListing).where(WasteListing.id.in_(listing_ids))).all()
        if listing_ids
        else []
    )
    listing_map = {lst.id: lst for lst in listings}
    return pickup_map, listing_map


def _validate_and_lock_pickups_for_route(
    db: Session,
    collector: User,
    pickup_ids: List[str],
    *,
    target_route_id: Optional[str] = None,
) -> Tuple[List[str], Dict[str, PickupRequest], Dict[str, WasteListing]]:
    unique_ids = [pid.strip() for pid in dict.fromkeys(pickup_ids) if pid and pid.strip()]
    if not unique_ids:
        return [], {}, {}

    pickups = db.scalars(
        with_row_lock(select(PickupRequest).where(PickupRequest.id.in_(unique_ids)), db)
    ).all()
    pickup_map = {p.id: p for p in pickups}

    for pid in unique_ids:
        pickup = pickup_map.get(pid)
        if pickup is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Pickup request '{pid}' was not found.",
            )
        if pickup.kabadiwala_id != collector.id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=f"Pickup '{pid}' is not assigned to you.",
            )
        if pickup.status in {
            PickupStatus.cancelled.value,
            PickupStatus.rejected.value,
            PickupStatus.completed.value,
        }:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Pickup '{pid}' is in '{pickup.status}' state and cannot be added to a route.",
            )

    # Prevent duplicate active route assignment across planned/active routes
    existing_stops = db.execute(
        select(CollectorRouteStop, CollectorRoute)
        .join(CollectorRoute, CollectorRouteStop.route_id == CollectorRoute.id)
        .where(
            CollectorRouteStop.pickup_id.in_(unique_ids),
            CollectorRoute.status.in_(ACTIVE_ROUTE_STATUSES),
            CollectorRouteStop.status.in_(("pending", "arrived")),
        )
    ).all()
    for stop_row, route_row in existing_stops:
        if target_route_id and route_row.id == target_route_id:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Pickup '{stop_row.pickup_id}' is already on this route.",
            )
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Pickup '{stop_row.pickup_id}' is already assigned to another active/planned route.",
        )

    listing_ids = [p.listing_id for p in pickups]
    listings = (
        db.scalars(select(WasteListing).where(WasteListing.id.in_(listing_ids))).all()
        if listing_ids
        else []
    )
    listing_map = {lst.id: lst for lst in listings}
    return unique_ids, pickup_map, listing_map


def _build_stop_nodes(
    stops: List[CollectorRouteStop],
    pickup_map: Dict[str, PickupRequest],
    listing_map: Dict[str, WasteListing],
) -> List[StopNode]:
    nodes: List[StopNode] = []
    for stop in stops:
        pickup = pickup_map.get(stop.pickup_id)
        listing = listing_map.get(pickup.listing_id) if pickup else None
        lat = float(listing.latitude) if listing and listing.latitude is not None else None
        lng = float(listing.longitude) if listing and listing.longitude is not None else None
        nodes.append(
            StopNode(
                stop_id=stop.id,
                current_sequence=stop.sequence_order,
                locked=stop.status in LOCKED_STOP_STATUSES,
                latitude=lat,
                longitude=lng,
            )
        )
    return nodes


def _apply_plan_to_route(
    db: Session,
    route: CollectorRoute,
    stops: List[CollectorRouteStop],
    plan,
) -> None:
    by_id = {s.id: s for s in stops}
    for seq, stop_id in enumerate(plan.ordered_stop_ids, start=1):
        stop = by_id[stop_id]
        stop.sequence_order = seq
        stop.distance_from_prev_km = plan.leg_distances_km.get(stop_id)

    route.estimated_distance_km = plan.estimated_distance_km
    route.distance_label = plan.distance_label
    route.optimization_mode = plan.optimization_mode
    route.missing_coordinates_count = plan.missing_coordinates_count
    db.flush()


def _serialize_route(db: Session, route: CollectorRoute) -> CollectorRouteOut:
    stops = db.scalars(
        select(CollectorRouteStop)
        .where(CollectorRouteStop.route_id == route.id)
        .order_by(CollectorRouteStop.sequence_order.asc())
    ).all()
    pickup_map, listing_map = _load_pickups_and_listings(db, [s.pickup_id for s in stops])

    stop_outs: List[RouteStopOut] = []
    completed_count = 0
    pending_count = 0
    for s in stops:
        p = pickup_map.get(s.pickup_id)
        lst = listing_map.get(p.listing_id) if p else None
        has_coords = bool(
            lst and is_valid_coordinate_pair(lst.latitude, lst.longitude)
        )
        if s.status == "completed":
            completed_count += 1
        elif s.status in ("pending", "arrived"):
            pending_count += 1
        stop_outs.append(
            RouteStopOut(
                id=s.id,
                route_id=s.route_id,
                pickup_id=s.pickup_id,
                listing_id=p.listing_id if p else "",
                sequence_order=s.sequence_order,
                status=s.status,
                pickup_status=p.status if p else "unknown",
                listing_title=lst.title if lst else None,
                listing_category=lst.category if lst else None,
                estimated_weight_kg=lst.estimated_weight_kg if lst else None,
                scheduled_window=p.scheduled_for or (p.scheduled_window if p else None),
                area=lst.area if lst else None,
                city=lst.city if lst else None,
                address_line=lst.address_line if lst else None,
                latitude=float(lst.latitude) if has_coords else None,
                longitude=float(lst.longitude) if has_coords else None,
                has_coordinates=has_coords,
                distance_from_prev_km=s.distance_from_prev_km,
                arrived_at=s.arrived_at,
                completed_at=s.completed_at,
                skipped_at=s.skipped_at,
                notes=s.notes,
            )
        )

    return CollectorRouteOut(
        id=route.id,
        collector_user_id=route.collector_user_id,
        route_date=route.route_date,
        title=route.title,
        status=route.status,
        optimization_mode=route.optimization_mode,
        origin_latitude=float(route.origin_latitude) if route.origin_latitude is not None else None,
        origin_longitude=float(route.origin_longitude) if route.origin_longitude is not None else None,
        estimated_distance_km=route.estimated_distance_km,
        distance_label=route.distance_label,
        missing_coordinates_count=route.missing_coordinates_count,
        completed_stops_count=completed_count,
        pending_stops_count=pending_count,
        stops=stop_outs,
        created_at=route.created_at,
        updated_at=route.updated_at,
        completed_at=route.completed_at,
        cancelled_at=route.cancelled_at,
    )


def list_eligible_pickups(db: Session, current_user: User) -> List[EligiblePickupOut]:
    pickups = db.scalars(
        select(PickupRequest)
        .where(
            PickupRequest.kabadiwala_id == current_user.id,
            PickupRequest.status.in_(OPEN_PICKUP_FOR_ROUTE_STATUSES),
        )
        .order_by(PickupRequest.created_at.desc())
    ).all()
    if not pickups:
        return []

    listing_ids = [p.listing_id for p in pickups]
    listings = {
        lst.id: lst
        for lst in db.scalars(
            select(WasteListing).where(WasteListing.id.in_(listing_ids))
        ).all()
    }
    assigned_rows = db.execute(
        select(CollectorRouteStop.pickup_id, CollectorRoute.id)
        .join(CollectorRoute, CollectorRouteStop.route_id == CollectorRoute.id)
        .where(
            CollectorRouteStop.pickup_id.in_([p.id for p in pickups]),
            CollectorRoute.status.in_(ACTIVE_ROUTE_STATUSES),
            CollectorRouteStop.status.in_(("pending", "arrived")),
        )
    ).all()
    assigned_map = {pid: rid for pid, rid in assigned_rows}

    out: List[EligiblePickupOut] = []
    for p in pickups:
        lst = listings.get(p.listing_id)
        has_coords = bool(
            lst and is_valid_coordinate_pair(lst.latitude, lst.longitude)
        )
        out.append(
            EligiblePickupOut(
                pickup_id=p.id,
                listing_id=p.listing_id,
                listing_title=lst.title if lst else None,
                listing_category=lst.category if lst else None,
                estimated_weight_kg=lst.estimated_weight_kg if lst else None,
                pickup_status=p.status,
                scheduled_window=p.scheduled_for or p.scheduled_window,
                area=lst.area if lst else None,
                city=lst.city if lst else None,
                address_line=lst.address_line if lst else None,
                latitude=float(lst.latitude) if has_coords else None,
                longitude=float(lst.longitude) if has_coords else None,
                has_coordinates=has_coords,
                assigned_route_id=assigned_map.get(p.id),
            )
        )
    return out


def list_routes(db: Session, current_user: User) -> List[CollectorRouteOut]:
    routes = db.scalars(
        select(CollectorRoute)
        .where(CollectorRoute.collector_user_id == current_user.id)
        .order_by(CollectorRoute.route_date.desc(), CollectorRoute.created_at.desc())
    ).all()
    return [_serialize_route(db, r) for r in routes]


def get_route_detail(db: Session, route_id: str, current_user: User) -> CollectorRouteOut:
    route = _get_route_or_404(db, route_id)
    _require_route_owner(route, current_user)
    return _serialize_route(db, route)


def _resolve_origin(
    db: Session,
    user: User,
    req_lat: Optional[float],
    req_lng: Optional[float],
    existing_route: Optional[CollectorRoute] = None,
) -> Tuple[Optional[float], Optional[float]]:
    if req_lat is not None or req_lng is not None:
        try:
            return normalize_coordinate_pair(req_lat, req_lng)
        except ValueError as exc:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail=str(exc),
            ) from exc
    if existing_route and is_valid_coordinate_pair(
        existing_route.origin_latitude, existing_route.origin_longitude
    ):
        return float(existing_route.origin_latitude), float(existing_route.origin_longitude)
    return get_user_default_coordinates(db, user.id)


def create_route(
    db: Session,
    current_user: User,
    payload: CollectorRouteCreateRequest,
) -> CollectorRouteOut:
    origin_lat, origin_lng = _resolve_origin(
        db, current_user, payload.origin_latitude, payload.origin_longitude
    )
    unique_ids, pickup_map, listing_map = _validate_and_lock_pickups_for_route(
        db, current_user, payload.pickup_ids
    )

    route = CollectorRoute(
        collector_user_id=current_user.id,
        route_date=payload.route_date or _utcnow().date(),
        title=payload.title.strip(),
        status="planned",
        optimization_mode="manual",
        origin_latitude=origin_lat,
        origin_longitude=origin_lng,
    )
    db.add(route)
    db.flush()

    stops: List[CollectorRouteStop] = []
    for seq, pid in enumerate(unique_ids, start=1):
        stop = CollectorRouteStop(
            route_id=route.id,
            pickup_id=pid,
            sequence_order=seq,
            status="pending",
        )
        db.add(stop)
        stops.append(stop)
    db.flush()

    origin = (origin_lat, origin_lng) if origin_lat is not None and origin_lng is not None else None
    nodes = _build_stop_nodes(stops, pickup_map, listing_map)
    if payload.optimize_immediately and stops:
        plan = _optimizer.optimize(nodes, origin=origin)
    else:
        plan = recalculate_sequence(nodes, origin=origin, mode="manual")
    _apply_plan_to_route(db, route, stops, plan)

    notify_user(
        db,
        user_id=current_user.id,
        event_type="route.created",
        title="Daily collection route created",
        body=f"Route '{route.title}' created with {len(stops)} stop(s).",
        category="route",
        resource_type="collector_route",
        resource_id=route.id,
        dedup_key=f"route.created:{route.id}",
    )
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="route.created",
            resource_type="collector_route",
            resource_id=route.id,
            detail=f"stops={len(stops)};mode={route.optimization_mode}",
        )
    )
    db.commit()
    db.refresh(route)
    return _serialize_route(db, route)


def add_stops_to_route(
    db: Session,
    route_id: str,
    current_user: User,
    payload: CollectorRouteAddStopsRequest,
) -> CollectorRouteOut:
    route = _get_route_or_404(db, route_id, lock=True)
    _require_route_owner(route, current_user)
    if route.status not in ACTIVE_ROUTE_STATUSES:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Cannot add stops to a route in '{route.status}' state.",
        )

    unique_ids, new_pickups, new_listings = _validate_and_lock_pickups_for_route(
        db, current_user, payload.pickup_ids, target_route_id=route.id
    )
    existing_stops = db.scalars(
        with_row_lock(
            select(CollectorRouteStop)
            .where(CollectorRouteStop.route_id == route.id)
            .order_by(CollectorRouteStop.sequence_order.asc()),
            db,
        )
    ).all()
    next_seq = max((s.sequence_order for s in existing_stops), default=0) + 1

    new_stops: List[CollectorRouteStop] = []
    for pid in unique_ids:
        s = CollectorRouteStop(
            route_id=route.id,
            pickup_id=pid,
            sequence_order=next_seq,
            status="pending",
        )
        next_seq += 1
        db.add(s)
        new_stops.append(s)
    db.flush()

    all_stops = [*existing_stops, *new_stops]
    pickup_map, listing_map = _load_pickups_and_listings(
        db, [s.pickup_id for s in existing_stops]
    )
    pickup_map.update(new_pickups)
    listing_map.update(new_listings)
    origin = (
        (float(route.origin_latitude), float(route.origin_longitude))
        if is_valid_coordinate_pair(route.origin_latitude, route.origin_longitude)
        else None
    )
    nodes = _build_stop_nodes(all_stops, pickup_map, listing_map)
    plan = recalculate_sequence(nodes, origin=origin, mode=route.optimization_mode)
    _apply_plan_to_route(db, route, all_stops, plan)

    notify_user(
        db,
        user_id=current_user.id,
        event_type="route.updated",
        title="Collection route updated",
        body=f"Added {len(new_stops)} stop(s) to '{route.title}' ({len(all_stops)} total).",
        category="route",
        resource_type="collector_route",
        resource_id=route.id,
        dedup_key=f"route.updated:{route.id}:stops:{len(all_stops)}",
    )
    db.commit()
    db.refresh(route)
    return _serialize_route(db, route)


def reorder_route_stops(
    db: Session,
    route_id: str,
    current_user: User,
    payload: CollectorRouteReorderRequest,
) -> CollectorRouteOut:
    route = _get_route_or_404(db, route_id, lock=True)
    _require_route_owner(route, current_user)
    if route.status not in ACTIVE_ROUTE_STATUSES:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Cannot reorder stops for a route in '{route.status}' state.",
        )

    stops = db.scalars(
        with_row_lock(
            select(CollectorRouteStop)
            .where(CollectorRouteStop.route_id == route.id)
            .order_by(CollectorRouteStop.sequence_order.asc()),
            db,
        )
    ).all()
    if not stops:
        raise HTTPException(status_code=409, detail="Route has no stops to reorder.")

    existing_ids = [s.id for s in stops]
    if len(payload.stop_ids) != len(stops) or set(payload.stop_ids) != set(existing_ids):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="stop_ids must contain every stop ID on this route exactly once.",
        )

    # Protect completed/skipped/arrived stops from moving out of their locked sequence slots
    by_id = {s.id: s for s in stops}
    for idx, stop_id in enumerate(payload.stop_ids, start=1):
        stop = by_id[stop_id]
        if stop.status in LOCKED_STOP_STATUSES and stop.sequence_order != idx:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=(
                    f"Completed/arrived/skipped stop '{stop.id}' is locked at position "
                    f"{stop.sequence_order} and cannot be reordered."
                ),
            )

    reordered_stops = [by_id[sid] for sid in payload.stop_ids]
    for idx, stop in enumerate(reordered_stops, start=1):
        stop.sequence_order = idx
    db.flush()

    pickup_map, listing_map = _load_pickups_and_listings(
        db, [s.pickup_id for s in reordered_stops]
    )
    origin = (
        (float(route.origin_latitude), float(route.origin_longitude))
        if is_valid_coordinate_pair(route.origin_latitude, route.origin_longitude)
        else None
    )
    nodes = _build_stop_nodes(reordered_stops, pickup_map, listing_map)
    plan = recalculate_sequence(nodes, origin=origin, mode="manual")
    _apply_plan_to_route(db, route, reordered_stops, plan)

    notify_user(
        db,
        user_id=current_user.id,
        event_type="route.updated",
        title="Route stop order updated",
        body=f"Manual stop sequence saved for '{route.title}'.",
        category="route",
        resource_type="collector_route",
        resource_id=route.id,
        dedup_key=f"route.reordered:{route.id}:{'-'.join(payload.stop_ids[:6])}",
    )
    db.commit()
    db.refresh(route)
    return _serialize_route(db, route)


def optimize_route(
    db: Session,
    route_id: str,
    current_user: User,
    payload: Optional[CollectorRouteOptimizeRequest] = None,
) -> CollectorRouteOut:
    route = _get_route_or_404(db, route_id, lock=True)
    _require_route_owner(route, current_user)
    if route.status not in ACTIVE_ROUTE_STATUSES:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Cannot optimize a route in '{route.status}' state.",
        )

    origin_lat, origin_lng = _resolve_origin(
        db,
        current_user,
        payload.origin_latitude if payload else None,
        payload.origin_longitude if payload else None,
        existing_route=route,
    )
    route.origin_latitude = origin_lat
    route.origin_longitude = origin_lng

    stops = db.scalars(
        with_row_lock(
            select(CollectorRouteStop)
            .where(CollectorRouteStop.route_id == route.id)
            .order_by(CollectorRouteStop.sequence_order.asc()),
            db,
        )
    ).all()
    if stops:
        pickup_map, listing_map = _load_pickups_and_listings(db, [s.pickup_id for s in stops])
        origin = (origin_lat, origin_lng) if origin_lat is not None and origin_lng is not None else None
        nodes = _build_stop_nodes(stops, pickup_map, listing_map)
        plan = _optimizer.optimize(nodes, origin=origin)
        _apply_plan_to_route(db, route, stops, plan)

    notify_user(
        db,
        user_id=current_user.id,
        event_type="route.updated",
        title="Collection route optimized",
        body=f"Route '{route.title}' optimized ({route.distance_label}).",
        category="route",
        resource_type="collector_route",
        resource_id=route.id,
        dedup_key=f"route.optimized:{route.id}:{len(stops)}:{route.estimated_distance_km}",
    )
    db.commit()
    db.refresh(route)
    return _serialize_route(db, route)


def recalculate_route(
    db: Session,
    route_id: str,
    current_user: User,
) -> CollectorRouteOut:
    route = _get_route_or_404(db, route_id, lock=True)
    _require_route_owner(route, current_user)
    if route.status not in ACTIVE_ROUTE_STATUSES:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Cannot recalculate a route in '{route.status}' state.",
        )

    stops = db.scalars(
        with_row_lock(
            select(CollectorRouteStop)
            .where(CollectorRouteStop.route_id == route.id)
            .order_by(CollectorRouteStop.sequence_order.asc()),
            db,
        )
    ).all()
    if stops:
        pickup_map, listing_map = _load_pickups_and_listings(db, [s.pickup_id for s in stops])
        origin = (
            (float(route.origin_latitude), float(route.origin_longitude))
            if is_valid_coordinate_pair(route.origin_latitude, route.origin_longitude)
            else None
        )
        nodes = _build_stop_nodes(stops, pickup_map, listing_map)
        plan = recalculate_sequence(nodes, origin=origin, mode=route.optimization_mode)
        _apply_plan_to_route(db, route, stops, plan)

    db.commit()
    db.refresh(route)
    return _serialize_route(db, route)


def _get_stop_with_route(
    db: Session, route_id: str, stop_id: str, current_user: User
) -> Tuple[CollectorRoute, CollectorRouteStop]:
    route = _get_route_or_404(db, route_id, lock=True)
    _require_route_owner(route, current_user)
    if route.status not in ACTIVE_ROUTE_STATUSES:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Cannot update stops for a route in '{route.status}' state.",
        )
    stop = db.scalar(
        with_row_lock(
            select(CollectorRouteStop).where(
                CollectorRouteStop.id == stop_id,
                CollectorRouteStop.route_id == route.id,
            ),
            db,
        )
    )
    if stop is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Route stop not found on this route.",
        )
    return route, stop


def update_stop_status(
    db: Session,
    route_id: str,
    stop_id: str,
    target_status: str,
    current_user: User,
    payload: Optional[CollectorRouteStopActionRequest] = None,
) -> CollectorRouteOut:
    route, stop = _get_stop_with_route(db, route_id, stop_id, current_user)
    if stop.status in {"completed", "skipped"}:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Stop is already '{stop.status}' and cannot transition to '{target_status}'.",
        )
    now = _utcnow()
    if payload and payload.notes:
        stop.notes = payload.notes.strip()

    pickup = db.get(PickupRequest, stop.pickup_id)
    if target_status == "arrived":
        stop.status = "arrived"
        stop.arrived_at = stop.arrived_at or now
        if pickup is not None:
            notify_user(
                db,
                user_id=pickup.household_id,
                event_type="trip.arrived",
                title="Collector arrived for pickup",
                body="Your assigned collector has arrived at your pickup stop.",
                category="pickup",
                resource_type="pickup_request",
                resource_id=pickup.id,
                priority="high",
                dedup_key=f"route.stop_arrived:{stop.id}",
            )
    elif target_status == "completed":
        stop.status = "completed"
        stop.completed_at = now
        if pickup is not None:
            notify_user(
                db,
                user_id=pickup.household_id,
                event_type="route.stop_completed",
                title="Pickup stop completed",
                body="Your pickup stop on the collector's route was marked completed.",
                category="pickup",
                resource_type="pickup_request",
                resource_id=pickup.id,
                priority="normal",
                dedup_key=f"route.stop_completed:{stop.id}",
            )
    elif target_status == "skipped":
        stop.status = "skipped"
        stop.skipped_at = now

    db.commit()
    db.refresh(route)
    return _serialize_route(db, route)


def complete_or_cancel_route(
    db: Session,
    route_id: str,
    target_status: str,
    current_user: User,
) -> CollectorRouteOut:
    route = _get_route_or_404(db, route_id, lock=True)
    _require_route_owner(route, current_user)
    if route.status in {"completed", "cancelled"}:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Route is already '{route.status}'.",
        )
    now = _utcnow()
    if target_status == "completed":
        route.status = "completed"
        route.completed_at = now
    else:
        route.status = "cancelled"
        route.cancelled_at = now

    # Stop any live/paused trip bound to this route cleanly
    linked_trips = db.scalars(
        with_row_lock(
            select(CollectorTrip).where(
                CollectorTrip.route_id == route.id,
                CollectorTrip.status.in_(ACTIVE_OR_PAUSED_TRIP_STATUSES),
            ),
            db,
        )
    ).all()
    for t in linked_trips:
        t.status = "completed" if target_status == "completed" else "stopped"
        if target_status == "completed":
            t.completed_at = now
        else:
            t.stopped_at = now
        # Stop exposing live location immediately
        t.last_latitude = None
        t.last_longitude = None

    notify_user(
        db,
        user_id=current_user.id,
        event_type=f"route.{target_status}",
        title=f"Collection route {target_status}",
        body=f"Route '{route.title}' marked {target_status}.",
        category="route",
        resource_type="collector_route",
        resource_id=route.id,
        dedup_key=f"route.{target_status}:{route.id}",
    )
    db.commit()
    db.refresh(route)
    return _serialize_route(db, route)


# ------------------------- Active Trip GPS Management -------------------------


def _trip_points_count(db: Session, trip_id: str) -> int:
    return int(
        db.query(TripLocationPoint)
        .filter(TripLocationPoint.trip_id == trip_id)
        .count()
    )


def _serialize_trip(db: Session, trip: CollectorTrip) -> TripOut:
    return TripOut(
        id=trip.id,
        collector_user_id=trip.collector_user_id,
        route_id=trip.route_id,
        status=trip.status,
        started_at=trip.started_at,
        paused_at=trip.paused_at,
        stopped_at=trip.stopped_at,
        completed_at=trip.completed_at,
        last_latitude=(
            float(trip.last_latitude)
            if trip.status == "active" and trip.last_latitude is not None
            else None
        ),
        last_longitude=(
            float(trip.last_longitude)
            if trip.status == "active" and trip.last_longitude is not None
            else None
        ),
        last_accuracy_m=trip.last_accuracy_m if trip.status == "active" else None,
        last_ping_at=trip.last_ping_at,
        points_retained_count=_trip_points_count(db, trip.id),
    )


def _build_trip_progress(db: Session, trip: CollectorTrip) -> TripProgressOut:
    route_out = _serialize_route(db, _get_route_or_404(db, trip.route_id)) if trip.route_id else None
    stops = route_out.stops if route_out else []
    completed = sum(1 for s in stops if s.status == "completed")
    skipped = sum(1 for s in stops if s.status == "skipped")
    active_pending = [s for s in stops if s.status in ("pending", "arrived")]
    current_stop = active_pending[0] if active_pending else None
    next_stop = active_pending[1] if len(active_pending) > 1 else None
    return TripProgressOut(
        trip_id=trip.id,
        collector_user_id=trip.collector_user_id,
        status=trip.status,
        route_id=trip.route_id,
        route_status=route_out.status if route_out else None,
        total_stops=len(stops),
        completed_stops=completed,
        skipped_stops=skipped,
        pending_stops=len(active_pending),
        current_stop=current_stop,
        next_stop=next_stop,
        estimated_distance_km=route_out.estimated_distance_km if route_out else None,
        distance_label=route_out.distance_label if route_out else None,
        points_retained_count=_trip_points_count(db, trip.id),
        last_ping_at=trip.last_ping_at,
    )


def start_trip(
    db: Session,
    current_user: User,
    payload: TripStartRequest,
) -> CurrentTripResponse:
    existing_live = db.scalar(
        with_row_lock(
            select(CollectorTrip).where(
                CollectorTrip.collector_user_id == current_user.id,
                CollectorTrip.status.in_(ACTIVE_OR_PAUSED_TRIP_STATUSES),
            ),
            db,
        )
    )
    if existing_live is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="You already have an active or paused trip. Stop or complete it before starting another.",
        )

    route: Optional[CollectorRoute] = None
    if payload.route_id:
        route = _get_route_or_404(db, payload.route_id, lock=True)
        _require_route_owner(route, current_user)
        if route.status not in ACTIVE_ROUTE_STATUSES:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Cannot start a trip for a route in '{route.status}' state.",
            )
        route.status = "active"

    now = _utcnow()
    trip = CollectorTrip(
        collector_user_id=current_user.id,
        route_id=route.id if route else None,
        status="active",
        started_at=now,
    )
    db.add(trip)
    db.flush()

    if route is not None:
        stops = db.scalars(
            select(CollectorRouteStop).where(
                CollectorRouteStop.route_id == route.id,
                CollectorRouteStop.status.in_(("pending", "arrived")),
            )
        ).all()
        pickup_map, _ = _load_pickups_and_listings(db, [s.pickup_id for s in stops])
        for s in stops:
            pickup = pickup_map.get(s.pickup_id)
            if pickup is not None:
                notify_user(
                    db,
                    user_id=pickup.household_id,
                    event_type="trip.started",
                    title="Collector started route trip",
                    body="Your assigned collector started an active collection trip.",
                    category="pickup",
                    resource_type="pickup_request",
                    resource_id=pickup.id,
                    priority="normal",
                    dedup_key=f"trip.started:{trip.id}:{pickup.id}",
                )

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="trip.started",
            resource_type="collector_trip",
            resource_id=trip.id,
            detail=f"route_id={trip.route_id or 'none'}",
        )
    )
    db.commit()
    db.refresh(trip)
    route_out = _serialize_route(db, route) if route else None
    return CurrentTripResponse(
        has_active_trip=True,
        trip=_serialize_trip(db, trip),
        route=route_out,
        progress=_build_trip_progress(db, trip),
    )


def transition_trip(
    db: Session,
    trip_id: str,
    action: str,
    current_user: User,
) -> TripOut:
    trip = _get_trip_or_404(db, trip_id, lock=True)
    _require_trip_owner(trip, current_user)
    now = _utcnow()

    if action == "pause":
        if trip.status != "active":
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Only active trips can be paused (current: '{trip.status}').",
            )
        trip.status = "paused"
        trip.paused_at = now
    elif action == "resume":
        if trip.status != "paused":
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Only paused trips can be resumed (current: '{trip.status}').",
            )
        trip.status = "active"
    elif action in {"stop", "complete"}:
        if trip.status in {"stopped", "completed"}:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Trip is already '{trip.status}'.",
            )
        trip.status = "stopped" if action == "stop" else "completed"
        if action == "stop":
            trip.stopped_at = now
        else:
            trip.completed_at = now
        # Immediately stop exposing live location
        trip.last_latitude = None
        trip.last_longitude = None
        trip.last_accuracy_m = None

        if trip.route_id:
            route = db.get(CollectorRoute, trip.route_id)
            if route is not None and route.status in ACTIVE_ROUTE_STATUSES and action == "complete":
                route.status = "completed"
                route.completed_at = now

            stops = db.scalars(
                select(CollectorRouteStop).where(CollectorRouteStop.route_id == trip.route_id)
            ).all()
            pickup_map, _ = _load_pickups_and_listings(db, [s.pickup_id for s in stops])
            for s in stops:
                pickup = pickup_map.get(s.pickup_id)
                if pickup is not None and s.status in ("pending", "arrived"):
                    ev_type = "trip.completed" if action == "complete" else "trip.cancelled"
                    title = "Collector trip completed" if action == "complete" else "Collector trip stopped"
                    body = (
                        "Collector completed the active collection trip."
                        if action == "complete"
                        else "Collector stopped the active trip; live location sharing ended."
                    )
                    notify_user(
                        db,
                        user_id=pickup.household_id,
                        event_type=ev_type,
                        title=title,
                        body=body,
                        category="pickup",
                        resource_type="pickup_request",
                        resource_id=pickup.id,
                        dedup_key=f"{ev_type}:{trip.id}:{pickup.id}",
                    )

    db.commit()
    db.refresh(trip)
    return _serialize_trip(db, trip)


def _prune_trip_history(db: Session, trip: CollectorTrip, now: datetime) -> None:
    """Enforces bounded GPS history count per trip and retention age window."""
    cutoff = now - timedelta(hours=settings.TRIP_GPS_RETENTION_HOURS)
    db.query(TripLocationPoint).filter(
        TripLocationPoint.collector_user_id == trip.collector_user_id,
        TripLocationPoint.recorded_at < cutoff,
    ).delete(synchronize_session=False)

    max_pts = settings.TRIP_GPS_MAX_POINTS_PER_TRIP
    excess_ids = db.scalars(
        select(TripLocationPoint.id)
        .where(TripLocationPoint.trip_id == trip.id)
        .order_by(TripLocationPoint.recorded_at.desc())
        .offset(max_pts)
    ).all()
    if excess_ids:
        db.query(TripLocationPoint).filter(
            TripLocationPoint.id.in_(list(excess_ids))
        ).delete(synchronize_session=False)


def record_gps_ping(
    db: Session,
    trip_id: str,
    current_user: User,
    payload: TripGpsPingRequest,
) -> TripOut:
    trip = _get_trip_or_404(db, trip_id, lock=True)
    _require_trip_owner(trip, current_user)
    if trip.status != "active":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"GPS pings are accepted only while trip is active (current: '{trip.status}').",
        )

    try:
        lat, lng = normalize_coordinate_pair(payload.latitude, payload.longitude)
    except ValueError as exc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=str(exc),
        ) from exc

    now = _utcnow()
    recorded_at = payload.recorded_at or now
    if recorded_at.tzinfo is None:
        recorded_at = recorded_at.replace(tzinfo=timezone.utc)
    if recorded_at > now + timedelta(minutes=5):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="GPS recorded_at timestamp cannot be significantly in the future.",
        )

    point = TripLocationPoint(
        trip_id=trip.id,
        collector_user_id=current_user.id,
        latitude=lat,  # type: ignore[arg-type]
        longitude=lng,  # type: ignore[arg-type]
        accuracy_m=payload.accuracy_m,
        recorded_at=recorded_at,
    )
    db.add(point)
    trip.last_latitude = lat
    trip.last_longitude = lng
    trip.last_accuracy_m = payload.accuracy_m
    trip.last_ping_at = now
    db.flush()

    _prune_trip_history(db, trip, now)

    # Emit meaningful approaching notification ONLY when near an assigned pending stop
    if trip.route_id:
        pending_stops = db.scalars(
            select(CollectorRouteStop).where(
                CollectorRouteStop.route_id == trip.route_id,
                CollectorRouteStop.status == "pending",
            )
        ).all()
        pickup_map, listing_map = _load_pickups_and_listings(
            db, [s.pickup_id for s in pending_stops]
        )
        for stop in pending_stops:
            p = pickup_map.get(stop.pickup_id)
            lst = listing_map.get(p.listing_id) if p else None
            if p is None or lst is None:
                continue
            if not is_valid_coordinate_pair(lst.latitude, lst.longitude):
                continue
            dist_km = haversine_km(lat, lng, lst.latitude, lst.longitude)
            if dist_km is not None and dist_km <= settings.TRIP_APPROACHING_THRESHOLD_KM:
                notify_user(
                    db,
                    user_id=p.household_id,
                    event_type="trip.approaching",
                    title="Collector approaching pickup area",
                    body="Your assigned collector is approaching your neighborhood for pickup.",
                    category="pickup",
                    resource_type="pickup_request",
                    resource_id=p.id,
                    priority="high",
                    dedup_key=f"trip.approaching:{trip.id}:{p.id}",
                )

    db.commit()
    db.refresh(trip)
    return _serialize_trip(db, trip)


def get_current_trip(db: Session, current_user: User) -> CurrentTripResponse:
    trip = db.scalar(
        select(CollectorTrip)
        .where(
            CollectorTrip.collector_user_id == current_user.id,
            CollectorTrip.status.in_(ACTIVE_OR_PAUSED_TRIP_STATUSES),
        )
        .order_by(CollectorTrip.started_at.desc())
    )
    if trip is None:
        return CurrentTripResponse(has_active_trip=False)

    route_out = (
        _serialize_route(db, _get_route_or_404(db, trip.route_id))
        if trip.route_id
        else None
    )
    return CurrentTripResponse(
        has_active_trip=True,
        trip=_serialize_trip(db, trip),
        route=route_out,
        progress=_build_trip_progress(db, trip),
    )


def get_trip_progress(
    db: Session,
    trip_id: str,
    current_user: User,
) -> TripProgressOut:
    trip = _get_trip_or_404(db, trip_id)
    is_admin = current_user.role == UserRole.admin.value
    if not is_admin and trip.collector_user_id != current_user.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You are not authorized to inspect this trip's progress.",
        )
    if is_admin:
        db.add(
            AuditLog(
                actor_user_id=current_user.id,
                action="admin.trip_progress_viewed",
                resource_type="collector_trip",
                resource_id=trip.id,
            )
        )
        db.commit()
    return _build_trip_progress(db, trip)


def get_household_pickup_tracking(
    db: Session,
    pickup_id: str,
    current_user: User,
) -> HouseholdPickupTrackingOut:
    if current_user.role == UserRole.recycler.value:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Recyclers are not permitted to access household pickup tracking.",
        )

    pickup = db.get(PickupRequest, pickup_id)
    if pickup is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Pickup request not found.",
        )
    is_admin = current_user.role == UserRole.admin.value
    if not is_admin and pickup.household_id != current_user.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You can only view tracking status for your own pickup requests.",
        )

    if pickup.status == PickupStatus.completed.value:
        return HouseholdPickupTrackingOut(
            pickup_id=pickup.id,
            pickup_status=pickup.status,
            tracking_status="completed",
            tracking_active=False,
            last_updated_at=pickup.completed_at or pickup.updated_at,
        )

    if not pickup.kabadiwala_id:
        return HouseholdPickupTrackingOut(
            pickup_id=pickup.id,
            pickup_status=pickup.status,
            tracking_status="not_started",
            tracking_active=False,
            last_updated_at=pickup.updated_at,
        )

    # Locate the stop on a route owned by the assigned collector
    stop_row = db.execute(
        select(CollectorRouteStop, CollectorRoute)
        .join(CollectorRoute, CollectorRouteStop.route_id == CollectorRoute.id)
        .where(
            CollectorRouteStop.pickup_id == pickup.id,
            CollectorRoute.collector_user_id == pickup.kabadiwala_id,
        )
        .order_by(CollectorRoute.created_at.desc())
    ).first()

    stop: Optional[CollectorRouteStop] = stop_row[0] if stop_row else None
    route: Optional[CollectorRoute] = stop_row[1] if stop_row else None

    if stop is not None and stop.status == "completed":
        return HouseholdPickupTrackingOut(
            pickup_id=pickup.id,
            pickup_status=pickup.status,
            tracking_status="completed",
            tracking_active=False,
            stop_sequence=stop.sequence_order,
            last_updated_at=stop.completed_at or stop.updated_at,
        )
    if stop is not None and stop.status == "arrived":
        return HouseholdPickupTrackingOut(
            pickup_id=pickup.id,
            pickup_status=pickup.status,
            tracking_status="arrived",
            tracking_active=True,
            stop_sequence=stop.sequence_order,
            last_updated_at=stop.arrived_at or stop.updated_at,
        )

    trip_query = select(CollectorTrip).where(
        CollectorTrip.collector_user_id == pickup.kabadiwala_id
    )
    if route is not None:
        trip_query = trip_query.where(CollectorTrip.route_id == route.id)
    trip = db.scalar(trip_query.order_by(CollectorTrip.started_at.desc()))

    if trip is None:
        return HouseholdPickupTrackingOut(
            pickup_id=pickup.id,
            pickup_status=pickup.status,
            tracking_status="en_route"
            if pickup.status == PickupStatus.in_progress.value
            else "not_started",
            tracking_active=pickup.status == PickupStatus.in_progress.value,
            stop_sequence=stop.sequence_order if stop else None,
            last_updated_at=pickup.updated_at,
        )

    if trip.status == "paused":
        return HouseholdPickupTrackingOut(
            pickup_id=pickup.id,
            pickup_status=pickup.status,
            tracking_status="paused",
            tracking_active=False,
            stop_sequence=stop.sequence_order if stop else None,
            last_updated_at=trip.paused_at or trip.updated_at,
        )
    if trip.status in {"stopped", "completed"}:
        return HouseholdPickupTrackingOut(
            pickup_id=pickup.id,
            pickup_status=pickup.status,
            tracking_status=trip.status,
            tracking_active=False,
            stop_sequence=stop.sequence_order if stop else None,
            last_updated_at=trip.stopped_at or trip.completed_at or trip.updated_at,
        )

    # Trip is active: return ONLY server-coarsened coordinates & coarse distance (never exact collector coords!)
    approx_lat, approx_lng = (
        coarsen_coordinates(trip.last_latitude, trip.last_longitude)
        if is_valid_coordinate_pair(trip.last_latitude, trip.last_longitude)
        else (None, None)
    )
    listing = db.get(WasteListing, pickup.listing_id)
    approx_dist: Optional[float] = None
    tracking_status = "en_route"
    if (
        listing is not None
        and is_valid_coordinate_pair(trip.last_latitude, trip.last_longitude)
        and is_valid_coordinate_pair(listing.latitude, listing.longitude)
    ):
        raw_dist = haversine_km(
            trip.last_latitude, trip.last_longitude, listing.latitude, listing.longitude
        )
        if raw_dist is not None:
            approx_dist = round(raw_dist, 1)
            if raw_dist <= settings.TRIP_APPROACHING_THRESHOLD_KM:
                tracking_status = "approaching"

    return HouseholdPickupTrackingOut(
        pickup_id=pickup.id,
        pickup_status=pickup.status,
        tracking_status=tracking_status,
        tracking_active=True,
        approx_latitude=approx_lat,
        approx_longitude=approx_lng,
        approx_distance_km=approx_dist,
        location_precision="approximate_area" if approx_lat is not None else "unavailable",
        stop_sequence=stop.sequence_order if stop else None,
        last_updated_at=trip.last_ping_at or trip.started_at,
    )


def get_admin_trips_overview(db: Session, admin_user: User) -> AdminTripsOverviewOut:
    live_trips = db.scalars(
        select(CollectorTrip)
        .where(CollectorTrip.status.in_(ACTIVE_OR_PAUSED_TRIP_STATUSES))
        .order_by(CollectorTrip.started_at.desc())
    ).all()

    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="admin.active_trips_overview",
            resource_type="collector_trip",
            detail=f"count={len(live_trips)}",
        )
    )
    db.commit()

    collector_ids = [t.collector_user_id for t in live_trips]
    users = (
        {
            u.id: u.full_name
            for u in db.scalars(select(User).where(User.id.in_(collector_ids))).all()
        }
        if collector_ids
        else {}
    )
    route_ids = [t.route_id for t in live_trips if t.route_id]
    routes = (
        {
            r.id: r
            for r in db.scalars(
                select(CollectorRoute).where(CollectorRoute.id.in_(route_ids))
            ).all()
        }
        if route_ids
        else {}
    )

    summaries: List[AdminActiveTripSummaryOut] = []
    active_count = 0
    paused_count = 0
    for t in live_trips:
        if t.status == "active":
            active_count += 1
        elif t.status == "paused":
            paused_count += 1
        route = routes.get(t.route_id) if t.route_id else None
        stops = (
            db.scalars(
                select(CollectorRouteStop).where(CollectorRouteStop.route_id == route.id)
            ).all()
            if route
            else []
        )
        completed = sum(1 for s in stops if s.status == "completed")
        pending = sum(1 for s in stops if s.status in ("pending", "arrived"))
        summaries.append(
            AdminActiveTripSummaryOut(
                trip_id=t.id,
                collector_user_id=t.collector_user_id,
                collector_name=users.get(t.collector_user_id, "Collector"),
                status=t.status,
                route_id=t.route_id,
                route_title=route.title if route else None,
                total_stops=len(stops),
                completed_stops=completed,
                pending_stops=pending,
                started_at=t.started_at,
                last_ping_at=t.last_ping_at,
            )
        )

    return AdminTripsOverviewOut(
        active_trip_count=active_count,
        paused_trip_count=paused_count,
        total_active_or_paused=len(summaries),
        trips=summaries,
    )
