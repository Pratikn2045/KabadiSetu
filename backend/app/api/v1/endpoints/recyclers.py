"""Recycler directory, admin verification, and facility inventory batch APIs."""

from __future__ import annotations

import io
import json
from datetime import datetime, timezone
from pathlib import Path
from typing import List, Optional

from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile, status
from fastapi.responses import FileResponse
from PIL import Image, UnidentifiedImageError
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.config import BACKEND_ROOT, settings
from app.core.security import get_current_user, get_optional_current_user, require_roles
from app.db.session import get_db, with_row_lock
from app.models.location import SavedLocation
from app.models.pickup import PickupRequest, PickupStatus, TransactionRecord
from app.models.recycler import RecyclerBatch, RecyclerProfile
from app.models.user import AuditLog, User, UserRole
from app.services.geo_service import (
    get_user_default_coordinates,
    haversine_km,
    normalize_coordinate_pair,
)
from app.services.notification_service import notify_user
from app.schemas.recycler import (
    RecyclerBatchCreateRequest,
    RecyclerBatchOut,
    RecyclerBatchStageRequest,
    RecyclerProfileOut,
    RecyclerProfileUpsertRequest,
    RecyclerVerifyRequest,
)

router = APIRouter()
EVIDENCE_UPLOAD_DIR = BACKEND_ROOT / "uploads" / "recycler_evidence"
ALLOWED_EVIDENCE_IMAGES = {
    "JPEG": (".jpg", "image/jpeg"),
    "PNG": (".png", "image/png"),
    "WEBP": (".webp", "image/webp"),
}


@router.get("", response_model=List[RecyclerProfileOut])
def list_recyclers(
    verified_only: bool = Query(default=False),
    city: Optional[str] = Query(default=None),
    category: Optional[str] = Query(default=None),
    sort_by: Optional[str] = Query(default=None),
    max_distance_km: Optional[float] = Query(default=None, gt=0, le=20000),
    origin_lat: Optional[float] = Query(default=None, ge=-90.0, le=90.0),
    origin_lng: Optional[float] = Query(default=None, ge=-180.0, le=180.0),
    current_user: Optional[User] = Depends(get_optional_current_user),
    db: Session = Depends(get_db),
) -> List[RecyclerProfileOut]:
    """Lists real registered recycler facilities from DB (never returns mock recyclers)."""
    try:
        ref_lat, ref_lng = normalize_coordinate_pair(origin_lat, origin_lng)
    except ValueError as exc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=str(exc),
        ) from exc
    if (ref_lat is None or ref_lng is None) and current_user is not None:
        ref_lat, ref_lng = get_user_default_coordinates(db, current_user.id)

    has_origin = ref_lat is not None and ref_lng is not None
    if max_distance_km is not None and not has_origin:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=(
                "Origin coordinates or a default saved location are required "
                "for distance radius filtering."
            ),
        )

    query = db.query(RecyclerProfile)
    if verified_only:
        query = query.filter(RecyclerProfile.is_verified.is_(True))
    if city:
        query = query.filter(RecyclerProfile.city.ilike(f"%{city.strip()}%"))

    rows = query.order_by(RecyclerProfile.is_verified.desc(), RecyclerProfile.facility_name.asc()).all()
    is_admin = current_user is not None and current_user.role == UserRole.admin.value
    results = []
    for r in rows:
        dist = (
            haversine_km(ref_lat, ref_lng, r.latitude, r.longitude)
            if has_origin
            else None
        )
        if max_distance_km is not None and (dist is None or dist > max_distance_km):
            continue
        results.append(
            RecyclerProfileOut.from_orm_row(
                r,
                include_private=is_admin
                or (current_user is not None and r.user_id == current_user.id),
                distance_km=dist,
            )
        )
    if category:
        cat_lower = category.strip().lower()
        results = [
            r
            for r in results
            if any(cat_lower in c.lower() for c in r.accepted_categories)
        ]
    if sort_by == "distance":
        results.sort(
            key=lambda item: (
                item.distance_km is None,
                item.distance_km if item.distance_km is not None else 0.0,
                not item.is_verified,
                item.facility_name.lower(),
            )
        )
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
    return RecyclerProfileOut.from_orm_row(profile, include_private=True)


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
    now = datetime.now(timezone.utc)
    cats_json = json.dumps([c.strip() for c in payload.accepted_categories if c.strip()])
    lat: Optional[float] = None
    lng: Optional[float] = None
    resolved_city = payload.city
    resolved_area = payload.area
    resolved_address = payload.address_line

    if payload.saved_location_id:
        saved = (
            db.query(SavedLocation)
            .filter(SavedLocation.id == payload.saved_location_id)
            .first()
        )
        if saved is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Referenced saved location was not found.",
            )
        if saved.user_id != current_user.id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="You cannot use another user's saved location.",
            )
        lat = float(saved.latitude)
        lng = float(saved.longitude)
        resolved_city = resolved_city or saved.city
        resolved_area = resolved_area or saved.area
        resolved_address = resolved_address or saved.address_line
    elif payload.latitude is not None or payload.longitude is not None:
        try:
            lat, lng = normalize_coordinate_pair(payload.latitude, payload.longitude)
        except ValueError as exc:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail=str(exc),
            ) from exc

    if profile is None:
        profile = RecyclerProfile(
            user_id=current_user.id,
            facility_name=payload.facility_name.strip(),
            city=resolved_city or current_user.city,
            area=resolved_area or current_user.area,
            address_line=resolved_address,
            latitude=lat,
            longitude=lng,
            accepted_categories_json=cats_json,
            operating_hours=payload.operating_hours,
            doorstep_pickup=payload.doorstep_pickup,
            license_number=payload.license_number,
            is_verified=False,
            verification_status="submitted",
            submitted_at=now,
        )
        db.add(profile)
        action = "recycler.profile_created"
    else:
        profile.facility_name = payload.facility_name.strip()
        profile.city = resolved_city
        profile.area = resolved_area
        profile.address_line = resolved_address
        if (
            payload.saved_location_id is not None
            or payload.latitude is not None
            or payload.longitude is not None
        ):
            profile.latitude = lat
            profile.longitude = lng
        profile.accepted_categories_json = cats_json
        profile.operating_hours = payload.operating_hours
        profile.doorstep_pickup = payload.doorstep_pickup
        profile.license_number = payload.license_number
        if profile.verification_status == "rejected":
            profile.verification_status = "resubmitted"
            profile.is_verified = False
            profile.submitted_at = now
        elif not profile.verification_status:
            profile.verification_status = "verified" if profile.is_verified else "submitted"
            profile.submitted_at = profile.submitted_at or now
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
    return RecyclerProfileOut.from_orm_row(profile, include_private=True)


@router.post("/me/evidence", response_model=RecyclerProfileOut)
async def upload_recycler_verification_evidence(
    file: UploadFile = File(...),
    current_user: User = Depends(
        require_roles(UserRole.recycler.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> RecyclerProfileOut:
    """Uploads private facility license/authorization evidence for Admin verification."""
    profile = (
        db.query(RecyclerProfile)
        .filter(RecyclerProfile.user_id == current_user.id)
        .first()
    )
    if profile is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Create your recycler facility profile before uploading verification evidence.",
        )

    max_bytes = settings.VISION_MAX_IMAGE_BYTES
    raw_bytes = await file.read(max_bytes + 1)
    if not raw_bytes:
        raise HTTPException(status_code=400, detail="Verification document file is empty.")
    if len(raw_bytes) > max_bytes:
        raise HTTPException(
            status_code=status.HTTP_413_CONTENT_TOO_LARGE,
            detail=f"Evidence file exceeds {max_bytes // (1024 * 1024)} MB limit.",
        )

    if raw_bytes.startswith(b"%PDF-"):
        ext = ".pdf"
        mime_type = "application/pdf"
    else:
        try:
            with Image.open(io.BytesIO(raw_bytes)) as img:
                fmt = (img.format or "").upper()
                img.verify()
        except (UnidentifiedImageError, OSError, ValueError) as exc:
            raise HTTPException(
                status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
                detail="Unsupported verification file. Upload PDF, JPEG, PNG, or WEBP.",
            ) from exc
        if fmt not in ALLOWED_EVIDENCE_IMAGES:
            raise HTTPException(
                status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
                detail="Unsupported verification file. Upload PDF, JPEG, PNG, or WEBP.",
            )
        ext, mime_type = ALLOWED_EVIDENCE_IMAGES[fmt]

    EVIDENCE_UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
    target = EVIDENCE_UPLOAD_DIR / f"{profile.id}{ext}"
    target.write_bytes(raw_bytes)

    rel_path = str(target.relative_to(BACKEND_ROOT)).replace("\\", "/")
    profile.evidence_path = rel_path
    profile.evidence_mime = mime_type
    profile.submitted_at = datetime.now(timezone.utc)
    if profile.verification_status == "rejected":
        profile.verification_status = "resubmitted"
        profile.is_verified = False
    elif profile.verification_status in (None, "", "pending"):
        profile.verification_status = "submitted"

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="recycler.evidence_uploaded",
            resource_type="recycler_profile",
            resource_id=profile.id,
            detail=f"mime={mime_type}",
        )
    )
    db.commit()
    db.refresh(profile)
    return RecyclerProfileOut.from_orm_row(profile, include_private=True)


@router.get("/{recycler_id}/evidence")
def get_recycler_verification_evidence(
    recycler_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Serves private facility verification document ONLY to the owning recycler or an admin."""
    profile = db.query(RecyclerProfile).filter(RecyclerProfile.id == recycler_id).first()
    if profile is None or not profile.evidence_path:
        raise HTTPException(status_code=404, detail="Verification evidence not found.")

    if (
        current_user.role != UserRole.admin.value
        and profile.user_id != current_user.id
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the facility owner or an admin may access private verification documents.",
        )

    full_path = (BACKEND_ROOT / profile.evidence_path).resolve()
    if (
        not str(full_path).startswith(str(BACKEND_ROOT.resolve()))
        or not full_path.is_file()
    ):
        raise HTTPException(status_code=404, detail="Verification evidence file missing.")
    return FileResponse(
        path=str(full_path),
        media_type=profile.evidence_mime or "application/octet-stream",
    )


@router.post("/{recycler_id}/verify", response_model=RecyclerProfileOut)
def verify_recycler(
    recycler_id: str,
    payload: RecyclerVerifyRequest,
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> RecyclerProfileOut:
    """Sets official verification status and remarks on a recycler profile (Admin role only)."""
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

    if payload.verification_status is not None:
        next_status = payload.verification_status
    elif payload.is_verified is not None:
        next_status = "verified" if payload.is_verified else "rejected"
    else:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Provide verification_status or is_verified.",
        )

    if next_status in {"rejected", "suspended"} and (not payload.admin_remarks or not payload.admin_remarks.strip()):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Admin remarks are required when rejecting or suspending a recycler facility.",
        )

    now = datetime.now(timezone.utc)
    next_verified = next_status == "verified"
    profile.verification_status = next_status
    profile.is_verified = next_verified
    if payload.admin_remarks is not None:
        profile.admin_remarks = payload.admin_remarks
    profile.reviewed_by_user_id = admin_user.id
    profile.reviewed_at = now

    owner = db.query(User).filter(User.id == profile.user_id).first()
    if owner is not None:
        owner.is_verified = next_verified

    if next_status in {"verified", "rejected", "suspended"}:
        if next_verified:
            title = "Recycler facility verified"
            body = f"'{profile.facility_name}' has been verified by Admin and is now eligible for verified directory discovery and auctions."
        else:
            reason_note = (
                f" Remarks: {payload.admin_remarks.strip()}"
                if payload.admin_remarks and payload.admin_remarks.strip()
                else ""
            )
            title = "Recycler verification update"
            body = f"Verification status for '{profile.facility_name}' is now {next_status}.{reason_note}"
        notify_user(
            db,
            user_id=profile.user_id,
            event_type=f"recycler.verification_{next_status}",
            title=title,
            body=body,
            category="verification",
            resource_type="recycler_profile",
            resource_id=profile.id,
            priority="high",
            dedup_key=f"recycler.verify:{profile.id}:{next_status}:{now.isoformat()}",
        )

    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="recycler.verified" if next_verified else f"recycler.{next_status}",
            resource_type="recycler_profile",
            resource_id=profile.id,
            detail=(
                f"status={next_status};"
                f"remarks={(payload.admin_remarks or '')[:160]}"
            ),
        )
    )
    db.commit()
    db.refresh(profile)
    return RecyclerProfileOut.from_orm_row(profile, include_private=True)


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
