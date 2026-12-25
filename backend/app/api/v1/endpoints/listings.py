"""Household waste listings CRUD API endpoints with server-side RBAC."""

from __future__ import annotations

import io
from pathlib import Path
from typing import List, Optional

from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile, status
from fastapi.responses import FileResponse
from PIL import Image, UnidentifiedImageError
from sqlalchemy.orm import Session

from app.core.config import BACKEND_ROOT, settings
from app.core.security import (
    get_current_user,
    get_optional_current_user,
    require_roles,
)
from app.db.session import get_db
from app.models.listing import ListingStatus, VisionScan, WasteListing
from app.models.location import SavedLocation
from app.models.pickup import PickupRequest, PickupStatus
from app.models.user import AuditLog, User, UserRole
from app.schemas.listing import (
    ListingCreateRequest,
    ListingUpdateRequest,
    WasteListingOut,
)
from app.services.geo_service import (
    get_user_default_coordinates,
    haversine_km,
    normalize_coordinate_pair,
)

router = APIRouter()
LISTING_UPLOAD_DIR = BACKEND_ROOT / "uploads" / "listings"
ALLOWED_LISTING_FORMATS = {"JPEG": ".jpg", "PNG": ".png", "WEBP": ".webp"}


@router.post(
    "",
    response_model=WasteListingOut,
    status_code=status.HTTP_201_CREATED,
)
def create_listing(
    payload: ListingCreateRequest,
    current_user: User = Depends(
        require_roles(UserRole.household.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> WasteListingOut:
    """Creates a household waste listing persisted in the database."""
    if payload.ai_scan_id:
        scan = (
            db.query(VisionScan)
            .filter(VisionScan.id == payload.ai_scan_id)
            .first()
        )
        if scan is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Referenced AI scan record was not found.",
            )

    listing_city = payload.city or current_user.city
    listing_area = payload.area or current_user.area
    listing_address = payload.address_line
    lat: Optional[float] = None
    lng: Optional[float] = None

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
        listing_city = payload.city or saved.city or current_user.city
        listing_area = payload.area or saved.area or current_user.area
        listing_address = payload.address_line or saved.address_line
    elif payload.latitude is not None or payload.longitude is not None:
        try:
            lat, lng = normalize_coordinate_pair(payload.latitude, payload.longitude)
        except ValueError as exc:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail=str(exc),
            ) from exc

    listing = WasteListing(
        household_id=current_user.id,
        title=payload.title,
        category=payload.category,
        estimated_weight_kg=payload.estimated_weight_kg,
        condition=payload.condition,
        description=payload.description,
        city=listing_city,
        area=listing_area,
        address_line=listing_address,
        latitude=lat,
        longitude=lng,
        preferred_time_slot=payload.preferred_time_slot,
        status=payload.status,
        ai_scan_id=payload.ai_scan_id,
    )
    db.add(listing)
    db.flush()
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="listing.created",
            resource_type="waste_listing",
            resource_id=listing.id,
            detail=f"category={listing.category};weight={listing.estimated_weight_kg}",
        )
    )
    db.commit()
    db.refresh(listing)
    return WasteListingOut.from_orm_listing(listing)


@router.get("", response_model=List[WasteListingOut])
def list_listings(
    status_filter: Optional[str] = Query(default=None, alias="status"),
    category: Optional[str] = Query(default=None),
    city: Optional[str] = Query(default=None),
    mine: bool = Query(default=False),
    sort_by: Optional[str] = Query(default=None),
    max_distance_km: Optional[float] = Query(default=None, gt=0, le=20000),
    origin_lat: Optional[float] = Query(default=None, ge=-90.0, le=90.0),
    origin_lng: Optional[float] = Query(default=None, ge=-180.0, le=180.0),
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[WasteListingOut]:
    """Returns role-scoped waste listings (no fabricated mock listings)."""
    query = db.query(WasteListing)

    if current_user.role == UserRole.recycler.value:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=(
                "Recyclers procure via Collector-mediated auctions rather than "
                "browsing direct household waste listings."
            ),
        )

    try:
        ref_lat, ref_lng = normalize_coordinate_pair(origin_lat, origin_lng)
    except ValueError as exc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=str(exc),
        ) from exc
    if ref_lat is None or ref_lng is None:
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

    if current_user.role == UserRole.household.value or mine:
        query = query.filter(WasteListing.household_id == current_user.id)
    elif current_user.role == UserRole.kabadiwala.value:
        query = query.filter(
            (WasteListing.status == ListingStatus.open.value)
            | (WasteListing.assigned_kabadiwala_id == current_user.id)
        )

    if status_filter:
        query = query.filter(WasteListing.status == status_filter.strip().lower())
    if category:
        query = query.filter(WasteListing.category == category.strip())
    if city:
        query = query.filter(WasteListing.city.ilike(f"%{city.strip()}%"))

    if sort_by == "distance" or max_distance_km is not None:
        all_rows = query.order_by(WasteListing.created_at.desc()).all()
        paired = []
        for item in all_rows:
            dist = (
                haversine_km(ref_lat, ref_lng, item.latitude, item.longitude)
                if has_origin
                else None
            )
            if max_distance_km is not None and (dist is None or dist > max_distance_km):
                continue
            paired.append((item, dist))
        if sort_by == "distance":
            paired.sort(
                key=lambda entry: (
                    entry[1] is None,
                    entry[1] if entry[1] is not None else 0.0,
                    -entry[0].created_at.timestamp(),
                )
            )
        sliced = paired[offset : offset + limit]
        return [
            WasteListingOut.from_orm_listing(
                item,
                include_private_address=(
                    current_user.role == UserRole.admin.value
                    or item.household_id == current_user.id
                    or item.assigned_kabadiwala_id == current_user.id
                ),
                distance_km=dist,
            )
            for item, dist in sliced
        ]

    rows = (
        query.order_by(WasteListing.created_at.desc())
        .offset(offset)
        .limit(limit)
        .all()
    )
    return [
        WasteListingOut.from_orm_listing(
            item,
            include_private_address=(
                current_user.role == UserRole.admin.value
                or item.household_id == current_user.id
                or item.assigned_kabadiwala_id == current_user.id
            ),
            distance_km=(
                haversine_km(ref_lat, ref_lng, item.latitude, item.longitude)
                if has_origin
                else None
            ),
        )
        for item in rows
    ]


@router.get("/{listing_id}", response_model=WasteListingOut)
def get_listing(
    listing_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> WasteListingOut:
    """Retrieves a specific waste listing respecting ownership and role scope."""
    listing = db.query(WasteListing).filter(WasteListing.id == listing_id).first()
    if listing is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Waste listing not found.",
        )

    if current_user.role == UserRole.recycler.value:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=(
                "Direct household waste listings are restricted to households, "
                "assigned collectors, and admins."
            ),
        )

    is_owner = listing.household_id == current_user.id
    is_assigned = listing.assigned_kabadiwala_id == current_user.id
    can_view_open = (
        current_user.role == UserRole.kabadiwala.value
        and listing.status != ListingStatus.draft.value
    )
    is_admin = current_user.role == UserRole.admin.value

    if not (is_owner or is_assigned or can_view_open or is_admin):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You do not have permission to view this listing.",
        )

    return WasteListingOut.from_orm_listing(
        listing,
        include_private_address=(is_owner or is_assigned or is_admin),
    )


@router.patch("/{listing_id}", response_model=WasteListingOut)
def update_listing(
    listing_id: str,
    payload: ListingUpdateRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> WasteListingOut:
    """Updates editable fields of an open/draft listing owned by the caller."""
    listing = db.query(WasteListing).filter(WasteListing.id == listing_id).first()
    if listing is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Waste listing not found.",
        )

    if (
        listing.household_id != current_user.id
        and current_user.role != UserRole.admin.value
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the listing owner can modify this waste listing.",
        )

    if listing.status not in {
        ListingStatus.draft.value,
        ListingStatus.open.value,
    }:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Cannot modify a listing in '{listing.status}' state.",
        )

    update_data = payload.model_dump(exclude_unset=True)
    saved_location_id = update_data.pop("saved_location_id", None)
    if saved_location_id:
        saved = (
            db.query(SavedLocation)
            .filter(SavedLocation.id == saved_location_id)
            .first()
        )
        if saved is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Referenced saved location was not found.",
            )
        if saved.user_id != current_user.id and current_user.role != UserRole.admin.value:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="You cannot use another user's saved location.",
            )
        update_data["latitude"] = float(saved.latitude)
        update_data["longitude"] = float(saved.longitude)
        update_data.setdefault("city", saved.city)
        update_data.setdefault("area", saved.area)
        update_data.setdefault("address_line", saved.address_line)
    elif "latitude" in update_data or "longitude" in update_data:
        try:
            norm_lat, norm_lng = normalize_coordinate_pair(
                update_data.get("latitude"),
                update_data.get("longitude"),
            )
        except ValueError as exc:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail=str(exc),
            ) from exc
        update_data["latitude"] = norm_lat
        update_data["longitude"] = norm_lng

    new_status = update_data.get("status")
    if new_status in {ListingStatus.draft.value, ListingStatus.cancelled.value}:
        active_pickup = (
            db.query(PickupRequest)
            .filter(
                PickupRequest.listing_id == listing.id,
                PickupRequest.status.notin_(
                    [PickupStatus.cancelled.value, PickupStatus.rejected.value]
                ),
            )
            .first()
        )
        if active_pickup is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Cannot unpublish or cancel a listing with an active pickup request.",
            )

    for key, value in update_data.items():
        setattr(listing, key, value)

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="listing.updated",
            resource_type="waste_listing",
            resource_id=listing.id,
            detail=f"status={listing.status}",
        )
    )
    db.commit()
    db.refresh(listing)
    return WasteListingOut.from_orm_listing(listing)


@router.delete("/{listing_id}", response_model=WasteListingOut)
def cancel_listing(
    listing_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> WasteListingOut:
    """Cancels an open or draft listing (owner or admin only)."""
    listing = db.query(WasteListing).filter(WasteListing.id == listing_id).first()
    if listing is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Waste listing not found.",
        )

    if (
        listing.household_id != current_user.id
        and current_user.role != UserRole.admin.value
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the listing owner can cancel this waste listing.",
        )

    if listing.status not in {
        ListingStatus.draft.value,
        ListingStatus.open.value,
    }:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Cannot cancel a listing already in '{listing.status}' state.",
        )

    active_pickup = (
        db.query(PickupRequest)
        .filter(
            PickupRequest.listing_id == listing.id,
            PickupRequest.status.notin_(
                [PickupStatus.cancelled.value, PickupStatus.rejected.value]
            ),
        )
        .first()
    )
    if active_pickup is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Cannot cancel a listing with an active pickup request.",
        )

    listing.status = ListingStatus.cancelled.value
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="listing.cancelled",
            resource_type="waste_listing",
            resource_id=listing.id,
        )
    )
    db.commit()
    db.refresh(listing)
    return WasteListingOut.from_orm_listing(listing)


@router.post("/{listing_id}/image", response_model=WasteListingOut)
async def upload_listing_image(
    listing_id: str,
    file: UploadFile = File(...),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> WasteListingOut:
    """Validates and attaches a real household waste photo to a draft or open listing."""
    listing = db.query(WasteListing).filter(WasteListing.id == listing_id).first()
    if listing is None:
        raise HTTPException(status_code=404, detail="Waste listing not found.")
    if (
        listing.household_id != current_user.id
        and current_user.role != UserRole.admin.value
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the listing owner can attach a photo.",
        )
    if listing.status not in {ListingStatus.draft.value, ListingStatus.open.value}:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Cannot update photo for listing in '{listing.status}' state.",
        )

    max_bytes = settings.VISION_MAX_IMAGE_BYTES
    image_bytes = await file.read(max_bytes + 1)
    if not image_bytes:
        raise HTTPException(status_code=400, detail="Uploaded image file is empty.")
    if len(image_bytes) > max_bytes:
        raise HTTPException(
            status_code=status.HTTP_413_CONTENT_TOO_LARGE,
            detail=f"Image exceeds {max_bytes // (1024 * 1024)} MB limit.",
        )

    try:
        with Image.open(io.BytesIO(image_bytes)) as img:
            fmt = (img.format or "").upper()
            img.verify()
    except (UnidentifiedImageError, OSError, ValueError) as exc:
        raise HTTPException(
            status_code=400,
            detail="Uploaded file is not a valid readable image.",
        ) from exc

    if fmt not in ALLOWED_LISTING_FORMATS:
        raise HTTPException(
            status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            detail="Unsupported image format. Upload JPEG, PNG, or WEBP.",
        )

    ext = ALLOWED_LISTING_FORMATS[fmt]
    LISTING_UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
    target_path = LISTING_UPLOAD_DIR / f"{listing.id}{ext}"
    target_path.write_bytes(image_bytes)

    rel_path = str(target_path.relative_to(BACKEND_ROOT)).replace("\\", "/")
    listing.image_path = rel_path
    listing.image_content_type = f"image/{'jpeg' if fmt == 'JPEG' else fmt.lower()}"
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="listing.image_uploaded",
            resource_type="waste_listing",
            resource_id=listing.id,
            detail=rel_path,
        )
    )
    db.commit()
    db.refresh(listing)
    return WasteListingOut.from_orm_listing(listing)


@router.get("/{listing_id}/image")
def get_listing_image(
    listing_id: str,
    current_user: User | None = Depends(get_optional_current_user),
    db: Session = Depends(get_db),
):
    """Serves the persisted waste photo attached to a listing."""
    if current_user is not None and current_user.role == UserRole.recycler.value:
        raise HTTPException(
            status_code=403,
            detail="Recyclers cannot inspect direct household listing photos.",
        )
    listing = db.query(WasteListing).filter(WasteListing.id == listing_id).first()
    if listing is None or not listing.image_path:
        raise HTTPException(status_code=404, detail="Listing image not found.")
    if listing.status == ListingStatus.draft.value and (
        current_user is None
        or (
            current_user.id != listing.household_id
            and current_user.role != UserRole.admin.value
        )
    ):
        raise HTTPException(status_code=403, detail="Draft listing image is private.")
    full_path = (BACKEND_ROOT / listing.image_path).resolve()
    if not str(full_path).startswith(str(BACKEND_ROOT.resolve())) or not full_path.is_file():
        raise HTTPException(status_code=404, detail="Listing image file missing.")
    return FileResponse(
        path=str(full_path),
        media_type=listing.image_content_type or "image/jpeg",
    )
