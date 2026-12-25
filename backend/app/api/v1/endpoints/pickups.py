"""Full pickup state machine, handover verification, weighing, and settlement APIs."""

from __future__ import annotations

import uuid
from datetime import datetime, timezone
from typing import List, Optional

from fastapi import APIRouter, Body, Depends, HTTPException, Query, status
from sqlalchemy import or_
from sqlalchemy.orm import Session

from app.core.security import get_current_user, require_roles
from app.db.session import get_db, with_row_lock
from app.models.listing import ListingStatus, WasteListing
from app.models.pickup import (
    PickupRequest,
    PickupStatus,
    PickupStatusHistory,
    TransactionRecord,
)
from app.models.recycler import RecyclerBatch
from app.models.user import AuditLog, User, UserRole
from app.schemas.pickup import (
    PickupAssignRequest,
    PickupCompleteRequest,
    PickupConfirmHandoverRequest,
    PickupCreateRequest,
    PickupOut,
    PickupRejectRequest,
    PickupScheduleRequest,
    TransactionOut,
)
from app.services.notification_service import notify_user

router = APIRouter()

TERMINAL_PICKUP_STATUSES = {
    PickupStatus.completed.value,
    PickupStatus.cancelled.value,
    PickupStatus.rejected.value,
}

CANCELLABLE_PICKUP_STATUSES = {
    PickupStatus.requested.value,
    PickupStatus.assigned.value,
    PickupStatus.accepted.value,
    PickupStatus.scheduled.value,
}


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _record_transition(
    db: Session,
    pickup: PickupRequest,
    *,
    to_status: str,
    actor_user_id: str,
    notes: Optional[str] = None,
) -> None:
    prev_status = pickup.status
    pickup.status = to_status
    pickup.last_actor_user_id = actor_user_id
    now = _utcnow()

    if to_status == PickupStatus.assigned.value:
        pickup.assigned_at = now
    elif to_status == PickupStatus.accepted.value:
        pickup.accepted_at = now
    elif to_status == PickupStatus.scheduled.value:
        pickup.scheduled_at = now
    elif to_status == PickupStatus.in_progress.value:
        pickup.started_at = now
    elif to_status == PickupStatus.collected.value:
        pickup.collected_at = now
    elif to_status == PickupStatus.completed.value:
        pickup.completed_at = now
        pickup.handover_confirmed_at = now

    db.add(
        PickupStatusHistory(
            pickup_id=pickup.id,
            from_status=prev_status,
            to_status=to_status,
            actor_user_id=actor_user_id,
            notes=notes,
        )
    )


def _get_pickup_or_404(
    db: Session, pickup_id: str, *, for_update: bool = False
) -> PickupRequest:
    query = db.query(PickupRequest).filter(PickupRequest.id == pickup_id)
    if for_update:
        query = with_row_lock(query, db)
    pickup = query.first()
    if pickup is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Pickup request not found.",
        )
    return pickup


@router.post("", response_model=PickupOut, status_code=status.HTTP_201_CREATED)
def create_pickup_request(
    payload: PickupCreateRequest,
    current_user: User = Depends(
        require_roles(UserRole.household.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> PickupOut:
    """Requests a pickup for an open household listing."""
    listing = (
        db.query(WasteListing)
        .filter(WasteListing.id == payload.listing_id)
        .first()
    )
    if listing is None:
        raise HTTPException(status_code=404, detail="Waste listing not found.")

    if (
        listing.household_id != current_user.id
        and current_user.role != UserRole.admin.value
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the listing owner can schedule a pickup for this listing.",
        )

    if listing.status != ListingStatus.open.value:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Pickups can only be requested for 'open' listings (current: '{listing.status}').",
        )

    active_pickup = (
        db.query(PickupRequest)
        .filter(
            PickupRequest.listing_id == listing.id,
            PickupRequest.status.notin_(list(TERMINAL_PICKUP_STATUSES)),
        )
        .first()
    )
    if active_pickup is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An active pickup request already exists for this listing.",
        )

    pickup = PickupRequest(
        listing_id=listing.id,
        household_id=listing.household_id,
        scheduled_window=payload.scheduled_window or listing.preferred_time_slot,
        pickup_notes=payload.pickup_notes,
        status=PickupStatus.requested.value,
        last_actor_user_id=current_user.id,
    )
    db.add(pickup)
    db.flush()
    db.add(
        PickupStatusHistory(
            pickup_id=pickup.id,
            from_status=None,
            to_status=PickupStatus.requested.value,
            actor_user_id=current_user.id,
            notes=payload.pickup_notes,
        )
    )
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="pickup.requested",
            resource_type="pickup_request",
            resource_id=pickup.id,
            detail=f"listing_id={listing.id}",
        )
    )
    db.commit()
    db.refresh(pickup)
    return PickupOut.from_orm_pickup(pickup)


@router.get("", response_model=List[PickupOut])
def list_pickups(
    status_filter: Optional[str] = Query(default=None, alias="status"),
    limit: int = Query(default=50, ge=1, le=200),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[PickupOut]:
    """Returns pickup requests scoped by server-side role."""
    query = db.query(PickupRequest)
    if current_user.role == UserRole.household.value:
        query = query.filter(PickupRequest.household_id == current_user.id)
    elif current_user.role == UserRole.kabadiwala.value:
        query = query.filter(
            or_(
                PickupRequest.status == PickupStatus.requested.value,
                PickupRequest.kabadiwala_id == current_user.id,
            )
        )
    elif current_user.role == UserRole.recycler.value:
        linked_pickup_ids = db.query(RecyclerBatch.pickup_id).filter(
            RecyclerBatch.recycler_user_id == current_user.id,
            RecyclerBatch.pickup_id.isnot(None),
        )
        query = query.filter(PickupRequest.id.in_(linked_pickup_ids))

    if status_filter:
        query = query.filter(PickupRequest.status == status_filter.strip().lower())

    rows = query.order_by(PickupRequest.created_at.desc()).limit(limit).all()
    return [PickupOut.from_orm_pickup(row) for row in rows]


@router.get("/transactions", response_model=List[TransactionOut])
def list_transactions(
    limit: int = Query(default=50, ge=1, le=200),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[TransactionOut]:
    """Returns real persisted settlement transactions visible to the caller."""
    query = db.query(TransactionRecord)
    if current_user.role == UserRole.recycler.value:
        linked_tx_ids = db.query(RecyclerBatch.transaction_id).filter(
            RecyclerBatch.recycler_user_id == current_user.id,
            RecyclerBatch.transaction_id.isnot(None),
        )
        query = query.filter(
            or_(
                TransactionRecord.payer_user_id == current_user.id,
                TransactionRecord.payee_user_id == current_user.id,
                TransactionRecord.id.in_(linked_tx_ids),
            )
        )
    elif current_user.role != UserRole.admin.value:
        query = query.filter(
            or_(
                TransactionRecord.payer_user_id == current_user.id,
                TransactionRecord.payee_user_id == current_user.id,
            )
        )
    rows = query.order_by(TransactionRecord.created_at.desc()).limit(limit).all()
    return [TransactionOut.model_validate(r) for r in rows]


@router.post("/{pickup_id}/assign", response_model=PickupOut)
def assign_pickup(
    pickup_id: str,
    payload: PickupAssignRequest = Body(default=PickupAssignRequest()),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> PickupOut:
    """Transitions requested -> assigned (by household/admin or self-claiming collector)."""
    pickup = _get_pickup_or_404(db, pickup_id, for_update=True)
    if pickup.status != PickupStatus.requested.value:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Pickup can only be assigned from 'requested' state (current: '{pickup.status}').",
        )

    is_owner = pickup.household_id == current_user.id
    is_admin = current_user.role == UserRole.admin.value
    is_collector = current_user.role == UserRole.kabadiwala.value

    if not (is_owner or is_admin or is_collector):
        raise HTTPException(status_code=403, detail="Not authorized to assign pickup.")

    target_collector_id = payload.kabadiwala_id or (
        current_user.id if is_collector else None
    )
    if not target_collector_id:
        raise HTTPException(
            status_code=422,
            detail="kabadiwala_id is required when household/admin assigns pickup.",
        )

    collector = db.query(User).filter(User.id == target_collector_id).first()
    if collector is None or not collector.is_active or collector.role not in {
        UserRole.kabadiwala.value,
        UserRole.admin.value,
    }:
        raise HTTPException(
            status_code=404,
            detail="Assigned collector user was not found or is ineligible.",
        )

    pickup.kabadiwala_id = collector.id
    _record_transition(
        db,
        pickup,
        to_status=PickupStatus.assigned.value,
        actor_user_id=current_user.id,
        notes=payload.notes,
    )

    listing = db.query(WasteListing).filter(WasteListing.id == pickup.listing_id).first()
    if listing is not None:
        listing.status = ListingStatus.assigned.value
        listing.assigned_kabadiwala_id = collector.id

    notify_user(
        db,
        user_id=collector.id,
        event_type="pickup.assigned",
        title="Pickup assigned to you",
        body=f"You have been assigned pickup for '{listing.title if listing else 'scrap listing'}'. View pickup details for collection coordinates.",
        category="pickup",
        resource_type="pickup_request",
        resource_id=pickup.id,
        priority="high",
        dedup_key=f"pickup.assigned:collector:{pickup.id}:{collector.id}",
    )
    if current_user.id != pickup.household_id:
        notify_user(
            db,
            user_id=pickup.household_id,
            event_type="pickup.assigned",
            title="Collector assigned to your pickup",
            body=f"{collector.full_name} has been assigned to your pickup request.",
            category="pickup",
            resource_type="pickup_request",
            resource_id=pickup.id,
            priority="normal",
            dedup_key=f"pickup.assigned:household:{pickup.id}:{collector.id}",
        )

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="pickup.assigned",
            resource_type="pickup_request",
            resource_id=pickup.id,
            detail=f"kabadiwala_id={collector.id}",
        )
    )
    db.commit()
    db.refresh(pickup)
    return PickupOut.from_orm_pickup(pickup)


@router.post("/{pickup_id}/accept", response_model=PickupOut)
def accept_pickup(
    pickup_id: str,
    current_user: User = Depends(
        require_roles(UserRole.kabadiwala.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> PickupOut:
    """Collector accepts an assigned (or claims & accepts an open requested) pickup."""
    pickup = _get_pickup_or_404(db, pickup_id, for_update=True)

    if pickup.status == PickupStatus.requested.value:
        pickup.kabadiwala_id = current_user.id
        _record_transition(
            db,
            pickup,
            to_status=PickupStatus.assigned.value,
            actor_user_id=current_user.id,
            notes="Claimed by collector",
        )
    elif pickup.status == PickupStatus.assigned.value:
        if (
            pickup.kabadiwala_id != current_user.id
            and current_user.role != UserRole.admin.value
        ):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the assigned collector can accept this pickup.",
            )
    else:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Pickup cannot be accepted in '{pickup.status}' state.",
        )

    _record_transition(
        db,
        pickup,
        to_status=PickupStatus.accepted.value,
        actor_user_id=current_user.id,
    )

    listing = db.query(WasteListing).filter(WasteListing.id == pickup.listing_id).first()
    if listing is not None:
        listing.status = ListingStatus.assigned.value
        listing.assigned_kabadiwala_id = pickup.kabadiwala_id

    notify_user(
        db,
        user_id=pickup.household_id,
        event_type="pickup.accepted",
        title="Pickup accepted by collector",
        body=f"Collector accepted your pickup request for '{listing.title if listing else 'your listing'}'.",
        category="pickup",
        resource_type="pickup_request",
        resource_id=pickup.id,
        priority="normal",
        dedup_key=f"pickup.accepted:{pickup.id}",
    )

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="pickup.accepted",
            resource_type="pickup_request",
            resource_id=pickup.id,
        )
    )
    db.commit()
    db.refresh(pickup)
    return PickupOut.from_orm_pickup(pickup)


@router.post("/{pickup_id}/reject", response_model=PickupOut)
def reject_pickup(
    pickup_id: str,
    payload: PickupRejectRequest = Body(default=PickupRejectRequest()),
    current_user: User = Depends(
        require_roles(UserRole.kabadiwala.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> PickupOut:
    """Assigned collector rejects a pickup before starting; re-opens the listing."""
    pickup = _get_pickup_or_404(db, pickup_id)
    if (
        pickup.kabadiwala_id != current_user.id
        and current_user.role != UserRole.admin.value
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the assigned collector can reject this pickup.",
        )

    if pickup.status not in {
        PickupStatus.assigned.value,
        PickupStatus.accepted.value,
        PickupStatus.scheduled.value,
    }:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Pickup cannot be rejected from '{pickup.status}' state.",
        )

    _record_transition(
        db,
        pickup,
        to_status=PickupStatus.rejected.value,
        actor_user_id=current_user.id,
        notes=payload.reason,
    )
    listing = db.query(WasteListing).filter(WasteListing.id == pickup.listing_id).first()
    if listing is not None and listing.status == ListingStatus.assigned.value:
        listing.status = ListingStatus.open.value
        listing.assigned_kabadiwala_id = None

    notify_user(
        db,
        user_id=pickup.household_id,
        event_type="pickup.rejected",
        title="Collector declined pickup",
        body="The assigned collector declined the pickup; your listing is open again.",
        category="pickup",
        resource_type="pickup_request",
        resource_id=pickup.id,
        priority="normal",
        dedup_key=f"pickup.rejected:{pickup.id}",
    )

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="pickup.rejected",
            resource_type="pickup_request",
            resource_id=pickup.id,
            detail=payload.reason,
        )
    )
    db.commit()
    db.refresh(pickup)
    return PickupOut.from_orm_pickup(pickup)


@router.post("/{pickup_id}/schedule", response_model=PickupOut)
def schedule_pickup(
    pickup_id: str,
    payload: PickupScheduleRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> PickupOut:
    """Transitions accepted -> scheduled with a confirmed date/time slot."""
    pickup = _get_pickup_or_404(db, pickup_id)
    if pickup.status != PickupStatus.accepted.value:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Pickup must be 'accepted' before scheduling (current: '{pickup.status}').",
        )

    if (
        current_user.id not in {pickup.kabadiwala_id, pickup.household_id}
        and current_user.role != UserRole.admin.value
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only pickup participants can confirm the schedule.",
        )

    pickup.scheduled_for = payload.scheduled_for.strip()
    _record_transition(
        db,
        pickup,
        to_status=PickupStatus.scheduled.value,
        actor_user_id=current_user.id,
        notes=payload.notes or f"Scheduled for {pickup.scheduled_for}",
    )
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="pickup.scheduled",
            resource_type="pickup_request",
            resource_id=pickup.id,
            detail=pickup.scheduled_for,
        )
    )
    db.commit()
    db.refresh(pickup)
    return PickupOut.from_orm_pickup(pickup)


@router.post("/{pickup_id}/start", response_model=PickupOut)
def start_pickup(
    pickup_id: str,
    current_user: User = Depends(
        require_roles(UserRole.kabadiwala.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> PickupOut:
    """Collector marks pickup as in_progress from assigned, accepted, or scheduled."""
    pickup = _get_pickup_or_404(db, pickup_id)
    if (
        pickup.kabadiwala_id != current_user.id
        and current_user.role != UserRole.admin.value
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the assigned Kabadiwala can start this pickup.",
        )
    if pickup.status not in {
        PickupStatus.assigned.value,
        PickupStatus.accepted.value,
        PickupStatus.scheduled.value,
    }:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Pickup cannot transition to in_progress from '{pickup.status}'.",
        )

    _record_transition(
        db,
        pickup,
        to_status=PickupStatus.in_progress.value,
        actor_user_id=current_user.id,
    )
    notify_user(
        db,
        user_id=pickup.household_id,
        event_type="pickup.started",
        title="Collector started pickup trip",
        body="Your assigned collector has started the pickup.",
        category="pickup",
        resource_type="pickup_request",
        resource_id=pickup.id,
        priority="high",
        dedup_key=f"pickup.started:{pickup.id}",
    )
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="pickup.started",
            resource_type="pickup_request",
            resource_id=pickup.id,
        )
    )
    db.commit()
    db.refresh(pickup)
    return PickupOut.from_orm_pickup(pickup)


def _perform_collection(
    *,
    pickup_id: str,
    payload: PickupCompleteRequest,
    current_user: User,
    db: Session,
) -> PickupOut:
    pickup = _get_pickup_or_404(db, pickup_id, for_update=True)
    if (
        pickup.kabadiwala_id != current_user.id
        and current_user.role != UserRole.admin.value
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the assigned Kabadiwala can record weight and collect this pickup.",
        )

    if pickup.status in {
        PickupStatus.collected.value,
        PickupStatus.completed.value,
        PickupStatus.cancelled.value,
        PickupStatus.rejected.value,
    }:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Duplicate collection blocked: pickup is already '{pickup.status}'.",
        )

    if pickup.status not in {
        PickupStatus.assigned.value,
        PickupStatus.accepted.value,
        PickupStatus.scheduled.value,
        PickupStatus.in_progress.value,
    }:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Pickup cannot be collected from '{pickup.status}' state.",
        )

    existing_tx = (
        db.query(TransactionRecord)
        .filter(TransactionRecord.pickup_id == pickup.id)
        .first()
    )
    if existing_tx is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="A transaction record already exists for this pickup.",
        )

    listing = db.query(WasteListing).filter(WasteListing.id == pickup.listing_id).first()
    total_payout = round(payload.actual_weight_kg * payload.rate_per_kg, 2)

    pickup.actual_weight_kg = payload.actual_weight_kg
    pickup.agreed_rate_per_kg = payload.rate_per_kg
    pickup.total_payout_inr = total_payout
    pickup.collector_notes = payload.collector_notes
    pickup.collector_handover_confirmed = True

    _record_transition(
        db,
        pickup,
        to_status=PickupStatus.collected.value,
        actor_user_id=current_user.id,
        notes=f"Measured {payload.actual_weight_kg} kg @ {payload.rate_per_kg}/kg",
    )

    if listing is not None:
        listing.status = ListingStatus.picked_up.value

    tx = TransactionRecord(
        pickup_id=pickup.id,
        listing_id=pickup.listing_id,
        payer_user_id=pickup.kabadiwala_id or current_user.id,
        payee_user_id=pickup.household_id,
        material_category=listing.category if listing else "Mixed",
        verified_weight_kg=payload.actual_weight_kg,
        rate_per_kg=payload.rate_per_kg,
        total_amount_inr=total_payout,
        payment_status=payload.payment_status,
        reference_code=f"KS-TX-{uuid.uuid4().hex[:10].upper()}",
    )
    db.add(tx)
    notify_user(
        db,
        user_id=pickup.household_id,
        event_type="pickup.collected",
        title="Scrap weighed and collected",
        body=f"Collector recorded {payload.actual_weight_kg} kg (INR {total_payout}). Please verify and confirm handover.",
        category="pickup",
        resource_type="pickup_request",
        resource_id=pickup.id,
        priority="high",
        dedup_key=f"pickup.collected:{pickup.id}",
    )
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="pickup.collected",
            resource_type="pickup_request",
            resource_id=pickup.id,
            detail=f"weight_kg={payload.actual_weight_kg};amount_inr={total_payout}",
        )
    )
    db.commit()
    db.refresh(pickup)
    return PickupOut.from_orm_pickup(pickup)


@router.post("/{pickup_id}/collect", response_model=PickupOut)
def collect_pickup(
    pickup_id: str,
    payload: PickupCompleteRequest,
    current_user: User = Depends(
        require_roles(UserRole.kabadiwala.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> PickupOut:
    """Records verified measured weight & payout, moving pickup -> collected."""
    return _perform_collection(
        pickup_id=pickup_id, payload=payload, current_user=current_user, db=db
    )


@router.post("/{pickup_id}/complete", response_model=PickupOut)
def complete_pickup(
    pickup_id: str,
    payload: PickupCompleteRequest,
    current_user: User = Depends(
        require_roles(UserRole.kabadiwala.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> PickupOut:
    """Collector weighing & collection endpoint (transitions to collected awaiting household handover)."""
    return _perform_collection(
        pickup_id=pickup_id, payload=payload, current_user=current_user, db=db
    )


@router.post("/{pickup_id}/confirm-handover", response_model=PickupOut)
def confirm_household_handover(
    pickup_id: str,
    payload: PickupConfirmHandoverRequest = Body(default=PickupConfirmHandoverRequest()),
    current_user: User = Depends(
        require_roles(UserRole.household.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> PickupOut:
    """Household verifies scrap handover & settlement receipt, finalizing collected -> completed."""
    pickup = _get_pickup_or_404(db, pickup_id, for_update=True)
    if (
        pickup.household_id != current_user.id
        and current_user.role != UserRole.admin.value
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the household owner can confirm pickup handover.",
        )

    if pickup.status == PickupStatus.completed.value:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Handover has already been confirmed for this pickup.",
        )

    if pickup.status != PickupStatus.collected.value or not pickup.collector_handover_confirmed:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Pickup must be 'collected' with verified weight before confirming handover (current: '{pickup.status}').",
        )

    pickup.household_handover_confirmed = True
    _record_transition(
        db,
        pickup,
        to_status=PickupStatus.completed.value,
        actor_user_id=current_user.id,
        notes=payload.notes or "Household confirmed handover and payout.",
    )

    listing = db.query(WasteListing).filter(WasteListing.id == pickup.listing_id).first()
    if listing is not None:
        listing.status = ListingStatus.completed.value

    if pickup.transaction is not None:
        pickup.transaction.payment_status = "confirmed"

    notify_user(
        db,
        user_id=pickup.household_id,
        event_type="pickup.completed",
        title="Pickup and handover completed",
        body="Handover confirmation recorded and settlement status finalized.",
        category="pickup",
        resource_type="pickup_request",
        resource_id=pickup.id,
        priority="normal",
        dedup_key=f"pickup.completed:household:{pickup.id}",
    )
    if pickup.kabadiwala_id:
        notify_user(
            db,
            user_id=pickup.kabadiwala_id,
            event_type="pickup.completed",
            title="Household confirmed handover",
            body="Household confirmed scrap handover and settlement completion.",
            category="pickup",
            resource_type="pickup_request",
            resource_id=pickup.id,
            priority="normal",
            dedup_key=f"pickup.completed:collector:{pickup.id}",
        )

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="pickup.handover_confirmed",
            resource_type="pickup_request",
            resource_id=pickup.id,
        )
    )
    db.commit()
    db.refresh(pickup)
    return PickupOut.from_orm_pickup(pickup)


@router.post("/{pickup_id}/cancel", response_model=PickupOut)
def cancel_pickup(
    pickup_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> PickupOut:
    """Cancels an incomplete pickup request before in_progress/collection and re-opens the listing."""
    pickup = _get_pickup_or_404(db, pickup_id)
    is_owner = pickup.household_id == current_user.id
    is_assigned = pickup.kabadiwala_id == current_user.id
    is_admin = current_user.role == UserRole.admin.value

    if not (is_owner or is_assigned or is_admin):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You are not authorized to cancel this pickup.",
        )

    if pickup.status not in CANCELLABLE_PICKUP_STATUSES and not is_admin:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Pickup cannot be cancelled once '{pickup.status}' has begun.",
        )
    if pickup.status in {
        PickupStatus.collected.value,
        PickupStatus.completed.value,
        PickupStatus.cancelled.value,
        PickupStatus.rejected.value,
    }:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Pickup cannot be cancelled from '{pickup.status}' state.",
        )

    _record_transition(
        db,
        pickup,
        to_status=PickupStatus.cancelled.value,
        actor_user_id=current_user.id,
    )
    listing = db.query(WasteListing).filter(WasteListing.id == pickup.listing_id).first()
    if listing is not None and listing.status == ListingStatus.assigned.value:
        listing.status = ListingStatus.open.value
        listing.assigned_kabadiwala_id = None

    if current_user.id != pickup.household_id:
        notify_user(
            db,
            user_id=pickup.household_id,
            event_type="pickup.cancelled",
            title="Pickup cancelled",
            body="Your pickup request was cancelled.",
            category="pickup",
            resource_type="pickup_request",
            resource_id=pickup.id,
            priority="normal",
            dedup_key=f"pickup.cancelled:{pickup.household_id}:{pickup.id}",
        )
    if pickup.kabadiwala_id and current_user.id != pickup.kabadiwala_id:
        notify_user(
            db,
            user_id=pickup.kabadiwala_id,
            event_type="pickup.cancelled",
            title="Assigned pickup cancelled",
            body="A pickup assigned to you was cancelled.",
            category="pickup",
            resource_type="pickup_request",
            resource_id=pickup.id,
            priority="normal",
            dedup_key=f"pickup.cancelled:{pickup.kabadiwala_id}:{pickup.id}",
        )

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="pickup.cancelled",
            resource_type="pickup_request",
            resource_id=pickup.id,
        )
    )
    db.commit()
    db.refresh(pickup)
    return PickupOut.from_orm_pickup(pickup)
