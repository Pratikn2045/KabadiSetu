"""User-owned Saved Locations API (/api/v1/locations)."""

from __future__ import annotations

from typing import List

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.core.security import require_roles
from app.db.session import get_db
from app.models.location import SavedLocation
from app.models.user import User, UserRole
from app.schemas.location import (
    SavedLocationCreateRequest,
    SavedLocationOut,
    SavedLocationUpdateRequest,
)
from app.services.geo_service import normalize_coordinate_pair

router = APIRouter()

ALLOWED_LOCATION_ROLES = (
    UserRole.household.value,
    UserRole.kabadiwala.value,
    UserRole.recycler.value,
)


def _get_owned_location(
    db: Session,
    location_id: str,
    current_user: User,
) -> SavedLocation:
    row = db.query(SavedLocation).filter(SavedLocation.id == location_id).first()
    if row is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Saved location not found.",
        )
    if row.user_id != current_user.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You are not authorized to access this saved location.",
        )
    return row


@router.get("", response_model=List[SavedLocationOut])
def list_saved_locations(
    current_user: User = Depends(require_roles(*ALLOWED_LOCATION_ROLES)),
    db: Session = Depends(get_db),
) -> List[SavedLocationOut]:
    """Lists only the authenticated user's saved locations."""
    rows = (
        db.query(SavedLocation)
        .filter(SavedLocation.user_id == current_user.id)
        .order_by(SavedLocation.is_default.desc(), SavedLocation.updated_at.desc())
        .all()
    )
    return [SavedLocationOut.model_validate(r) for r in rows]


@router.post("", response_model=SavedLocationOut, status_code=status.HTTP_201_CREATED)
def create_saved_location(
    payload: SavedLocationCreateRequest,
    current_user: User = Depends(require_roles(*ALLOWED_LOCATION_ROLES)),
    db: Session = Depends(get_db),
) -> SavedLocationOut:
    """Creates a new saved location owned by the authenticated user."""
    try:
        lat, lng = normalize_coordinate_pair(payload.latitude, payload.longitude)
    except ValueError as exc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=str(exc),
        ) from exc

    if payload.is_default:
        db.query(SavedLocation).filter(
            SavedLocation.user_id == current_user.id,
            SavedLocation.is_default.is_(True),
        ).update({SavedLocation.is_default: False}, synchronize_session=False)

    row = SavedLocation(
        user_id=current_user.id,
        label=payload.label,
        address_line=payload.address_line.strip() if payload.address_line else None,
        area=payload.area.strip() if payload.area else None,
        city=payload.city.strip() if payload.city else None,
        latitude=lat,  # type: ignore[arg-type]
        longitude=lng,  # type: ignore[arg-type]
        is_default=payload.is_default,
    )
    db.add(row)
    db.commit()
    db.refresh(row)
    return SavedLocationOut.model_validate(row)


@router.patch("/{location_id}", response_model=SavedLocationOut)
def update_saved_location(
    location_id: str,
    payload: SavedLocationUpdateRequest,
    current_user: User = Depends(require_roles(*ALLOWED_LOCATION_ROLES)),
    db: Session = Depends(get_db),
) -> SavedLocationOut:
    """Updates an owned saved location."""
    row = _get_owned_location(db, location_id, current_user)
    updates = payload.model_dump(exclude_unset=True)

    next_lat = updates.get("latitude", row.latitude)
    next_lng = updates.get("longitude", row.longitude)
    if "latitude" in updates or "longitude" in updates:
        try:
            norm_lat, norm_lng = normalize_coordinate_pair(next_lat, next_lng)
        except ValueError as exc:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail=str(exc),
            ) from exc
        if norm_lat is None or norm_lng is None:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="Latitude and longitude cannot be cleared on a saved location.",
            )
        row.latitude = norm_lat
        row.longitude = norm_lng

    if "label" in updates and updates["label"] is not None:
        row.label = updates["label"]
    if "address_line" in updates:
        row.address_line = (
            updates["address_line"].strip() if updates["address_line"] else None
        )
    if "area" in updates:
        row.area = updates["area"].strip() if updates["area"] else None
    if "city" in updates:
        row.city = updates["city"].strip() if updates["city"] else None

    if updates.get("is_default") is True:
        db.query(SavedLocation).filter(
            SavedLocation.user_id == current_user.id,
            SavedLocation.id != row.id,
            SavedLocation.is_default.is_(True),
        ).update({SavedLocation.is_default: False}, synchronize_session=False)
        row.is_default = True
    elif updates.get("is_default") is False:
        row.is_default = False

    db.commit()
    db.refresh(row)
    return SavedLocationOut.model_validate(row)


@router.delete("/{location_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_saved_location(
    location_id: str,
    current_user: User = Depends(require_roles(*ALLOWED_LOCATION_ROLES)),
    db: Session = Depends(get_db),
) -> None:
    """Deletes an owned saved location."""
    row = _get_owned_location(db, location_id, current_user)
    db.delete(row)
    db.commit()


@router.post("/{location_id}/default", response_model=SavedLocationOut)
def set_default_saved_location(
    location_id: str,
    current_user: User = Depends(require_roles(*ALLOWED_LOCATION_ROLES)),
    db: Session = Depends(get_db),
) -> SavedLocationOut:
    """Marks one owned saved location as default and unmarks others atomically."""
    row = _get_owned_location(db, location_id, current_user)
    db.query(SavedLocation).filter(
        SavedLocation.user_id == current_user.id,
        SavedLocation.id != row.id,
        SavedLocation.is_default.is_(True),
    ).update({SavedLocation.is_default: False}, synchronize_session=False)
    row.is_default = True
    db.commit()
    db.refresh(row)
    return SavedLocationOut.model_validate(row)
