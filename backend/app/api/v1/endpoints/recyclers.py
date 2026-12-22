"""Recycler directory, admin verification, and facility inventory batch APIs."""

from __future__ import annotations

import json
from typing import List, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.security import require_roles
from app.db.session import get_db, with_row_lock
from app.models.pickup import PickupRequest, PickupStatus, TransactionRecord
from app.models.recycler import RecyclerBatch, RecyclerProfile
from app.models.user import AuditLog, User, UserRole
from app.schemas.recycler import (
    RecyclerBatchCreateRequest,
    RecyclerBatchOut,
    RecyclerBatchStageRequest,
    RecyclerProfileOut,
    RecyclerProfileUpsertRequest,
    RecyclerVerifyRequest,
)

router = APIRouter()


@router.get("", response_model=List[RecyclerProfileOut])
def list_recyclers(
    verified_only: bool = Query(default=False),
    city: Optional[str] = Query(default=None),
    category: Optional[str] = Query(default=None),
    db: Session = Depends(get_db),
) -> List[RecyclerProfileOut]:
    """Lists real registered recycler facilities from DB (never returns mock recyclers)."""
    query = db.query(RecyclerProfile)
    if verified_only:
        query = query.filter(RecyclerProfile.is_verified.is_(True))
    if city:
        query = query.filter(RecyclerProfile.city.ilike(f"%{city.strip()}%"))

    rows = query.order_by(RecyclerProfile.is_verified.desc(), RecyclerProfile.facility_name.asc()).all()
    results = [RecyclerProfileOut.from_orm_row(r) for r in rows]
    if category:
        cat_lower = category.strip().lower()
        results = [
            r
            for r in results
            if any(cat_lower in c.lower() for c in r.accepted_categories)
        ]
    return results


@router.get("/me", response_model=RecyclerProfileOut)
def get_my_recycler_profile(
    current_user: User = Depends(
        require_roles(UserRole.recycler.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> RecyclerProfileOut:
    """Returns the authenticated recycler's registered facility profile."""
    profile = (
        db.query(RecyclerProfile)
        .filter(RecyclerProfile.user_id == current_user.id)
        .first()
    )
    if profile is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Recycler facility profile has not been configured yet.",
        )
    return RecyclerProfileOut.from_orm_row(profile)


@router.put("/me", response_model=RecyclerProfileOut)
def upsert_my_recycler_profile(
    payload: RecyclerProfileUpsertRequest,
    current_user: User = Depends(
        require_roles(UserRole.recycler.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> RecyclerProfileOut:
    """Creates or updates the authenticated recycler's facility profile."""
    profile = (
        db.query(RecyclerProfile)
        .filter(RecyclerProfile.user_id == current_user.id)
        .first()
    )
    cats_json = json.dumps([c.strip() for c in payload.accepted_categories if c.strip()])
    if profile is None:
        profile = RecyclerProfile(
            user_id=current_user.id,
            facility_name=payload.facility_name.strip(),
            city=payload.city or current_user.city,
            area=payload.area or current_user.area,
            address_line=payload.address_line,
            accepted_categories_json=cats_json,
            operating_hours=payload.operating_hours,
            doorstep_pickup=payload.doorstep_pickup,
            license_number=payload.license_number,
            is_verified=False,
        )
        db.add(profile)
        action = "recycler.profile_created"
    else:
        profile.facility_name = payload.facility_name.strip()
        profile.city = payload.city
        profile.area = payload.area
        profile.address_line = payload.address_line
        profile.accepted_categories_json = cats_json
        profile.operating_hours = payload.operating_hours
        profile.doorstep_pickup = payload.doorstep_pickup
        profile.license_number = payload.license_number
        action = "recycler.profile_updated"

    db.flush()
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action=action,
            resource_type="recycler_profile",
            resource_id=profile.id,
        )
    )
    db.commit()
    db.refresh(profile)
    return RecyclerProfileOut.from_orm_row(profile)


@router.post("/{recycler_id}/verify", response_model=RecyclerProfileOut)
def verify_recycler(
    recycler_id: str,
    payload: RecyclerVerifyRequest,
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> RecyclerProfileOut:
    """Sets official verification status on a recycler profile (Admin role only)."""
    profile = (
        db.query(RecyclerProfile)
        .filter(RecyclerProfile.id == recycler_id)
        .first()
    )
    if profile is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Recycler profile not found.",
        )

    profile.is_verified = payload.is_verified
    owner = db.query(User).filter(User.id == profile.user_id).first()
    if owner is not None:
        owner.is_verified = payload.is_verified

    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="recycler.verified" if payload.is_verified else "recycler.unverified",
            resource_type="recycler_profile",
            resource_id=profile.id,
        )
    )
    db.commit()
    db.refresh(profile)
    return RecyclerProfileOut.from_orm_row(profile)


@router.post("/batches", response_model=RecyclerBatchOut, status_code=status.HTTP_201_CREATED)
def create_recycler_batch(
    payload: RecyclerBatchCreateRequest,
    current_user: User = Depends(
        require_roles(UserRole.recycler.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> RecyclerBatchOut:
    """Records material batch intake linked cleanly to verified pickups & transactions."""
    linked_transaction_id: Optional[str] = None

    if payload.pickup_id:
        pickup = with_row_lock(
            db.query(PickupRequest).filter(PickupRequest.id == payload.pickup_id), db
        ).first()
        if pickup is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Referenced pickup request not found.",
            )
        if pickup.status not in {
            PickupStatus.collected.value,
            PickupStatus.completed.value,
        }:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Cannot record intake batch for pickup in '{pickup.status}' state.",
            )

        existing_batch = (
            db.query(RecyclerBatch)
            .filter(RecyclerBatch.pickup_id == pickup.id)
            .first()
        )
        if existing_batch is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="A recycler intake batch already exists for this pickup.",
            )

        if (
            pickup.actual_weight_kg is not None
            and payload.intake_weight_kg > pickup.actual_weight_kg
        ):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=(
                    f"Intake weight ({payload.intake_weight_kg} kg) cannot exceed "
                    f"verified pickup weight ({pickup.actual_weight_kg} kg)."
                ),
            )

        tx = (
            db.query(TransactionRecord)
            .filter(TransactionRecord.pickup_id == pickup.id)
            .first()
        )
        if tx is not None:
            linked_transaction_id = tx.id

    batch = RecyclerBatch(
        recycler_user_id=current_user.id,
        pickup_id=payload.pickup_id,
        transaction_id=linked_transaction_id,
        material_category=payload.material_category.strip(),
        intake_weight_kg=payload.intake_weight_kg,
        processing_stage="received",
        notes=payload.notes,
    )
    db.add(batch)
    db.flush()
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="recycler.batch_created",
            resource_type="recycler_batch",
            resource_id=batch.id,
            detail=(
                f"weight_kg={payload.intake_weight_kg};"
                f"pickup_id={payload.pickup_id};tx_id={linked_transaction_id}"
            ),
        )
    )
    try:
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="A recycler intake batch already exists for this pickup.",
        ) from exc
    db.refresh(batch)
    return RecyclerBatchOut.model_validate(batch)


@router.get("/batches", response_model=List[RecyclerBatchOut])
def list_recycler_batches(
    current_user: User = Depends(
        require_roles(UserRole.recycler.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> List[RecyclerBatchOut]:
    """Lists inventory batches belonging to the authenticated recycler (or all for admin)."""
    query = db.query(RecyclerBatch)
    if current_user.role != UserRole.admin.value:
        query = query.filter(RecyclerBatch.recycler_user_id == current_user.id)
    rows = query.order_by(RecyclerBatch.created_at.desc()).all()
    return [RecyclerBatchOut.model_validate(r) for r in rows]


@router.patch("/batches/{batch_id}", response_model=RecyclerBatchOut)
def update_recycler_batch_stage(
    batch_id: str,
    payload: RecyclerBatchStageRequest,
    current_user: User = Depends(
        require_roles(UserRole.recycler.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> RecyclerBatchOut:
    """Updates processing stage of a recycler batch owned by caller."""
    batch = db.query(RecyclerBatch).filter(RecyclerBatch.id == batch_id).first()
    if batch is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Recycler batch not found.",
        )
    if (
        batch.recycler_user_id != current_user.id
        and current_user.role != UserRole.admin.value
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You cannot modify another facility's batch.",
        )

    batch.processing_stage = payload.processing_stage
    if payload.notes is not None:
        batch.notes = payload.notes

    if batch.passport_id:
        from app.models.scrap_dna import ScrapDnaPassport
        from app.services import scrap_dna_service

        passport = db.get(ScrapDnaPassport, batch.passport_id)
        if passport:
            passport.processing_status = (
                payload.processing_stage
                if payload.processing_stage in scrap_dna_service.PROCESSING_TO_PASSPORT_STAGE
                else passport.processing_status
            )
            passport.current_stage = scrap_dna_service.PROCESSING_TO_PASSPORT_STAGE.get(
                payload.processing_stage, passport.current_stage
            )
            scrap_dna_service._append_event(
                db,
                passport,
                event_type="processing_updated",
                stage=passport.current_stage,
                actor_user=current_user,
                recorded_quantity=passport.current_quantity,
                related_resource_type="recycler_batch",
                related_resource_id=batch.id,
                verification_status="verified",
                notes=payload.notes or f"Batch processing stage -> {payload.processing_stage}",
            )

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="recycler.batch_stage_updated",
            resource_type="recycler_batch",
            resource_id=batch.id,
            detail=f"stage={batch.processing_stage}",
        )
    )
    try:
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="A recycler intake batch already exists for this pickup.",
        ) from exc
    db.refresh(batch)
    return RecyclerBatchOut.model_validate(batch)
