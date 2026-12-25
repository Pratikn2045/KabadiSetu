"""Kabadiwala listing offers, acceptance/assignment, and negotiation endpoints."""

from __future__ import annotations

from datetime import datetime, timezone
from typing import List, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session

from app.core.security import get_current_user, require_roles
from app.db.session import get_db, with_row_lock
from app.models.listing import ListingStatus, WasteListing
from app.models.offer import OfferStatus, PickupOffer
from app.models.pickup import PickupRequest, PickupStatus, PickupStatusHistory
from app.models.user import AuditLog, User, UserRole
from app.schemas.offer import OfferCreateRequest, PickupOfferOut
from app.services.notification_service import notify_user

router = APIRouter()


def _serialize_offer(offer: PickupOffer) -> PickupOfferOut:
    return PickupOfferOut(
        id=offer.id,
        listing_id=offer.listing_id,
        kabadiwala_id=offer.kabadiwala_id,
        kabadiwala_name=offer.kabadiwala.full_name if offer.kabadiwala else None,
        listing_title=offer.listing.title if offer.listing else None,
        offered_rate_per_kg=offer.offered_rate_per_kg,
        estimated_total_inr=offer.estimated_total_inr,
        proposed_pickup_window=offer.proposed_pickup_window,
        message=offer.message,
        status=offer.status,
        pickup_id=offer.pickup_id,
        created_at=offer.created_at,
        updated_at=offer.updated_at,
    )


@router.post("", response_model=PickupOfferOut, status_code=status.HTTP_201_CREATED)
def submit_offer(
    payload: OfferCreateRequest,
    current_user: User = Depends(
        require_roles(UserRole.kabadiwala.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> PickupOfferOut:
    """Submits a Kabadiwala rate offer on an open household waste listing."""
    listing = (
        db.query(WasteListing)
        .filter(WasteListing.id == payload.listing_id)
        .first()
    )
    if listing is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Waste listing not found.",
        )

    if listing.status != ListingStatus.open.value:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Offers can only be submitted on 'open' listings (current: '{listing.status}').",
        )

    existing_pending = (
        db.query(PickupOffer)
        .filter(
            PickupOffer.listing_id == listing.id,
            PickupOffer.kabadiwala_id == current_user.id,
            PickupOffer.status == OfferStatus.pending.value,
        )
        .first()
    )
    if existing_pending is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="You already have a pending offer on this listing.",
        )

    estimated_total = round(
        listing.estimated_weight_kg * payload.offered_rate_per_kg, 2
    )
    offer = PickupOffer(
        listing_id=listing.id,
        kabadiwala_id=current_user.id,
        offered_rate_per_kg=payload.offered_rate_per_kg,
        estimated_total_inr=estimated_total,
        proposed_pickup_window=(
            payload.proposed_pickup_window or listing.preferred_time_slot
        ),
        message=payload.message,
        status=OfferStatus.pending.value,
    )
    db.add(offer)
    db.flush()
    notify_user(
        db,
        user_id=listing.household_id,
        event_type="offer.submitted",
        title="New collector offer received",
        body=f"A collector offered INR {payload.offered_rate_per_kg}/kg for '{listing.title}' (est. INR {estimated_total}).",
        category="offer",
        resource_type="pickup_offer",
        resource_id=offer.id,
        priority="normal",
        dedup_key=f"offer.submitted:{offer.id}",
    )
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="offer.submitted",
            resource_type="pickup_offer",
            resource_id=offer.id,
            detail=f"listing_id={listing.id};rate={payload.offered_rate_per_kg}",
        )
    )
    db.commit()
    db.refresh(offer)
    return _serialize_offer(offer)


@router.get("", response_model=List[PickupOfferOut])
def list_offers(
    listing_id: Optional[str] = Query(default=None),
    status_filter: Optional[str] = Query(default=None, alias="status"),
    limit: int = Query(default=50, ge=1, le=200),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[PickupOfferOut]:
    """Returns role-scoped offers (own offers for Kabadiwala; listing offers for Household)."""
    query = db.query(PickupOffer)

    if current_user.role == UserRole.kabadiwala.value:
        query = query.filter(PickupOffer.kabadiwala_id == current_user.id)
    elif current_user.role == UserRole.household.value:
        query = query.join(WasteListing, PickupOffer.listing_id == WasteListing.id).filter(
            WasteListing.household_id == current_user.id
        )
    elif current_user.role != UserRole.admin.value:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only household owners, kabadiwalas, or admins can inspect pickup offers.",
        )

    if listing_id:
        query = query.filter(PickupOffer.listing_id == listing_id)
    if status_filter:
        query = query.filter(PickupOffer.status == status_filter.strip().lower())

    rows = query.order_by(PickupOffer.created_at.desc()).limit(limit).all()
    return [_serialize_offer(row) for row in rows]


def _get_offer_or_404(db: Session, offer_id: str) -> PickupOffer:
    offer = db.query(PickupOffer).filter(PickupOffer.id == offer_id).first()
    if offer is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Pickup offer not found.",
        )
    return offer


@router.post("/{offer_id}/accept", response_model=PickupOfferOut)
def accept_offer(
    offer_id: str,
    current_user: User = Depends(
        require_roles(UserRole.household.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> PickupOfferOut:
    """Household accepts a pending offer, assigning listing & creating an assigned PickupRequest."""
    offer = with_row_lock(
        db.query(PickupOffer).filter(PickupOffer.id == offer_id), db
    ).first()
    if offer is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Pickup offer not found.",
        )
    listing = with_row_lock(
        db.query(WasteListing).filter(WasteListing.id == offer.listing_id), db
    ).first()
    if listing is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Associated waste listing not found.",
        )

    if (
        listing.household_id != current_user.id
        and current_user.role != UserRole.admin.value
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the listing owner can accept offers on this listing.",
        )

    if offer.status != OfferStatus.pending.value:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Offer cannot be accepted in '{offer.status}' state.",
        )

    if listing.status != ListingStatus.open.value:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Listing is no longer open (current state: '{listing.status}').",
        )

    existing_active_pickup = (
        db.query(PickupRequest)
        .filter(
            PickupRequest.listing_id == listing.id,
            PickupRequest.status.in_(
                [
                    PickupStatus.assigned.value,
                    PickupStatus.accepted.value,
                    PickupStatus.scheduled.value,
                    PickupStatus.in_progress.value,
                    PickupStatus.collected.value,
                ]
            ),
        )
        .first()
    )
    if existing_active_pickup is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="This listing already has an assigned or collected pickup.",
        )

    # Reject other pending offers on this listing atomically and notify competing collectors
    competing_offers = (
        db.query(PickupOffer)
        .filter(
            PickupOffer.listing_id == listing.id,
            PickupOffer.id != offer.id,
            PickupOffer.status == OfferStatus.pending.value,
        )
        .all()
    )
    for other_offer in competing_offers:
        other_offer.status = OfferStatus.rejected.value
        notify_user(
            db,
            user_id=other_offer.kabadiwala_id,
            event_type="offer.rejected",
            title="Offer not selected",
            body=f"Another offer was accepted for '{listing.title}'.",
            category="offer",
            resource_type="pickup_offer",
            resource_id=other_offer.id,
            priority="normal",
            dedup_key=f"offer.rejected:{other_offer.id}",
        )

    now = datetime.now(timezone.utc)
    pickup = PickupRequest(
        listing_id=listing.id,
        household_id=listing.household_id,
        kabadiwala_id=offer.kabadiwala_id,
        scheduled_window=offer.proposed_pickup_window or listing.preferred_time_slot,
        pickup_notes=offer.message,
        status=PickupStatus.assigned.value,
        agreed_rate_per_kg=offer.offered_rate_per_kg,
        last_actor_user_id=current_user.id,
        assigned_at=now,
    )
    db.add(pickup)
    db.flush()
    db.add(
        PickupStatusHistory(
            pickup_id=pickup.id,
            from_status=None,
            to_status=PickupStatus.assigned.value,
            actor_user_id=current_user.id,
            notes=f"Offer {offer.id} accepted",
        )
    )

    listing.status = ListingStatus.assigned.value
    listing.assigned_kabadiwala_id = offer.kabadiwala_id

    offer.status = OfferStatus.accepted.value
    offer.pickup_id = pickup.id

    notify_user(
        db,
        user_id=offer.kabadiwala_id,
        event_type="offer.accepted",
        title="Your pickup offer was accepted",
        body=f"Your offer for '{listing.title}' was accepted. Pickup assigned.",
        category="offer",
        resource_type="pickup_offer",
        resource_id=offer.id,
        priority="high",
        dedup_key=f"offer.accepted:{offer.id}",
    )
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="offer.accepted",
            resource_type="pickup_offer",
            resource_id=offer.id,
            detail=f"pickup_id={pickup.id};kabadiwala_id={offer.kabadiwala_id}",
        )
    )
    db.commit()
    db.refresh(offer)
    return _serialize_offer(offer)


@router.post("/{offer_id}/reject", response_model=PickupOfferOut)
def reject_offer(
    offer_id: str,
    current_user: User = Depends(
        require_roles(UserRole.household.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> PickupOfferOut:
    """Household owner rejects a pending Kabadiwala offer."""
    offer = _get_offer_or_404(db, offer_id)
    listing = (
        db.query(WasteListing).filter(WasteListing.id == offer.listing_id).first()
    )
    if listing is None or (
        listing.household_id != current_user.id
        and current_user.role != UserRole.admin.value
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the listing owner can reject offers on this listing.",
        )

    if offer.status != OfferStatus.pending.value:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Offer cannot be rejected in '{offer.status}' state.",
        )

    offer.status = OfferStatus.rejected.value
    notify_user(
        db,
        user_id=offer.kabadiwala_id,
        event_type="offer.rejected",
        title="Offer not selected",
        body=f"Your offer for '{listing.title}' was not selected.",
        category="offer",
        resource_type="pickup_offer",
        resource_id=offer.id,
        priority="normal",
        dedup_key=f"offer.rejected:{offer.id}",
    )
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="offer.rejected",
            resource_type="pickup_offer",
            resource_id=offer.id,
        )
    )
    db.commit()
    db.refresh(offer)
    return _serialize_offer(offer)


@router.post("/{offer_id}/withdraw", response_model=PickupOfferOut)
def withdraw_offer(
    offer_id: str,
    current_user: User = Depends(
        require_roles(UserRole.kabadiwala.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> PickupOfferOut:
    """Kabadiwala withdraws their own pending offer."""
    offer = _get_offer_or_404(db, offer_id)
    if (
        offer.kabadiwala_id != current_user.id
        and current_user.role != UserRole.admin.value
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the offering Kabadiwala can withdraw this offer.",
        )

    if offer.status != OfferStatus.pending.value:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Offer cannot be withdrawn in '{offer.status}' state.",
        )

    offer.status = OfferStatus.withdrawn.value
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="offer.withdrawn",
            resource_type="pickup_offer",
            resource_id=offer.id,
        )
    )
    db.commit()
    db.refresh(offer)
    return _serialize_offer(offer)
