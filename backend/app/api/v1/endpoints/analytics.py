"""Real SQL-backed environmental & operational analytics summary (zero fake data)."""

from __future__ import annotations

from datetime import datetime
from typing import List, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field
from sqlalchemy import func
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.security import get_current_user
from app.db.session import get_db
from app.models.listing import ListingStatus, VisionScan, WasteListing
from app.models.pickup import PickupRequest, PickupStatus, TransactionRecord
from app.models.recycler import RecyclerBatch, RecyclerProfile
from app.models.scrap_dna import ScrapDnaPassport
from app.models.user import User, UserRole

router = APIRouter()


class RecentActivityOut(BaseModel):
    """Single real database-backed user activity entry."""

    id: str
    kind: str
    title: str
    status: str
    weight_kg: Optional[float] = None
    amount_inr: Optional[float] = None
    created_at: datetime


class AnalyticsSummaryOut(BaseModel):
    """Real database-derived aggregations scoped by user role."""

    scope: str
    total_listings: int
    open_listings: int
    completed_pickups: int
    total_verified_weight_kg: float
    total_transaction_amount_inr: float
    estimated_co2_saved_kg: float
    co2_factor_kg_per_kg: float
    co2_methodology_note: str
    total_vision_scans: int
    total_scrap_dna_passports: int
    verified_recyclers_count: int
    total_recycler_batches: int
    recent_activities: List[RecentActivityOut] = Field(default_factory=list)


@router.get("/summary", response_model=AnalyticsSummaryOut)
def get_analytics_summary(
    user_id: Optional[str] = Query(default=None),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> AnalyticsSummaryOut:
    """Computes genuine database counts, sums, and user-scoped activity without fake KPIs."""
    is_admin = current_user.role == UserRole.admin.value

    if user_id and user_id != current_user.id and not is_admin:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You are not authorized to inspect another user's private analytics.",
        )

    target_user_id: Optional[str] = user_id
    target_role = current_user.role
    if target_user_id:
        target_user = db.query(User).filter(User.id == target_user_id).first()
        if target_user is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Target user not found.",
            )
        target_role = target_user.role

    use_global_ecosystem = is_admin and target_user_id is None
    effective_uid = target_user_id or current_user.id
    scope = "ecosystem" if use_global_ecosystem else f"user:{target_role}"

    listing_q = db.query(WasteListing)
    pickup_q = db.query(PickupRequest).filter(
        PickupRequest.status.in_(
            [PickupStatus.collected.value, PickupStatus.completed.value]
        )
    )
    tx_q = db.query(TransactionRecord)
    scan_q = db.query(VisionScan)
    dna_q = db.query(ScrapDnaPassport)
    batch_q = db.query(RecyclerBatch)

    batch_count = 0
    if use_global_ecosystem:
        batch_count = batch_q.count()

    if not use_global_ecosystem:
        if target_role == UserRole.household.value:
            listing_q = listing_q.filter(WasteListing.household_id == effective_uid)
            pickup_q = pickup_q.filter(PickupRequest.household_id == effective_uid)
            tx_q = tx_q.filter(TransactionRecord.payee_user_id == effective_uid)
        elif target_role == UserRole.kabadiwala.value:
            listing_q = listing_q.filter(
                WasteListing.assigned_kabadiwala_id == effective_uid
            )
            pickup_q = pickup_q.filter(PickupRequest.kabadiwala_id == effective_uid)
            tx_q = tx_q.filter(TransactionRecord.payer_user_id == effective_uid)
        elif target_role == UserRole.recycler.value:
            batch_q = batch_q.filter(RecyclerBatch.recycler_user_id == effective_uid)
            batch_count = batch_q.count()
            linked_pickup_ids = db.query(RecyclerBatch.pickup_id).filter(
                RecyclerBatch.recycler_user_id == effective_uid,
                RecyclerBatch.pickup_id.isnot(None),
            )
            linked_tx_ids = db.query(RecyclerBatch.transaction_id).filter(
                RecyclerBatch.recycler_user_id == effective_uid,
                RecyclerBatch.transaction_id.isnot(None),
            )
            pickup_q = pickup_q.filter(PickupRequest.id.in_(linked_pickup_ids))
            tx_q = tx_q.filter(TransactionRecord.id.in_(linked_tx_ids))

        scan_q = scan_q.filter(VisionScan.user_id == effective_uid)
        dna_q = dna_q.filter(
            (ScrapDnaPassport.created_by_user_id == effective_uid)
            | (ScrapDnaPassport.current_custodian_id == effective_uid)
            | (ScrapDnaPassport.household_user_id == effective_uid)
        )

    total_listings = listing_q.count()
    open_listings = listing_q.filter(
        WasteListing.status == ListingStatus.open.value
    ).count()
    completed_pickups = pickup_q.count()

    weight_sum = (
        tx_q.with_entities(
            func.coalesce(func.sum(TransactionRecord.verified_weight_kg), 0.0)
        ).scalar()
        or 0.0
    )
    amount_sum = (
        tx_q.with_entities(
            func.coalesce(func.sum(TransactionRecord.total_amount_inr), 0.0)
        ).scalar()
        or 0.0
    )

    verified_recyclers = (
        db.query(RecyclerProfile)
        .filter(RecyclerProfile.is_verified.is_(True))
        .count()
    )

    factor = settings.CO2E_DEFAULT_FACTOR_KG_PER_KG
    verified_weight = round(float(weight_sum), 2)
    estimated_co2 = round(verified_weight * factor, 2)

    # Assemble recent persisted activities strictly from real rows
    activities: List[RecentActivityOut] = []
    for lst in listing_q.order_by(WasteListing.created_at.desc()).limit(5).all():
        activities.append(
            RecentActivityOut(
                id=lst.id,
                kind="listing",
                title=f"Listing: {lst.title}",
                status=lst.status,
                weight_kg=lst.estimated_weight_kg,
                created_at=lst.created_at,
            )
        )
    for tx in tx_q.order_by(TransactionRecord.created_at.desc()).limit(5).all():
        activities.append(
            RecentActivityOut(
                id=tx.id,
                kind="transaction",
                title=f"Settlement: {tx.material_category}",
                status=tx.payment_status,
                weight_kg=tx.verified_weight_kg,
                amount_inr=tx.total_amount_inr,
                created_at=tx.created_at,
            )
        )
    activities.sort(key=lambda a: a.created_at, reverse=True)

    return AnalyticsSummaryOut(
        scope=scope,
        total_listings=total_listings,
        open_listings=open_listings,
        completed_pickups=completed_pickups,
        total_verified_weight_kg=verified_weight,
        total_transaction_amount_inr=round(float(amount_sum), 2),
        estimated_co2_saved_kg=estimated_co2,
        co2_factor_kg_per_kg=factor,
        co2_methodology_note=settings.CO2E_METHODOLOGY_NOTE,
        total_vision_scans=scan_q.count(),
        total_scrap_dna_passports=dna_q.count(),
        verified_recyclers_count=verified_recyclers,
        total_recycler_batches=batch_count,
        recent_activities=activities[:8],
    )
