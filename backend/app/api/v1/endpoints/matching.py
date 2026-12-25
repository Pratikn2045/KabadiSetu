"""Explainable Recycler Matching API built strictly on verified DB recycler records."""

from __future__ import annotations

import json
from typing import List

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session

from app.core.security import get_current_user
from app.db.session import get_db
from app.models.listing import ListingStatus, WasteListing
from app.models.recycler import RecyclerProfile
from app.models.user import User, UserRole
from app.schemas.matching import (
    MatchedRecyclerOut,
    MatchingRequest,
    MatchingResponse,
)
from app.services.geo_service import haversine_km

router = APIRouter()

DISTANCE_UNAVAILABLE_NOTE = (
    "Geolocation coordinates are not stored on profiles or listings; "
    "distance-based ranking is unavailable."
)
DISTANCE_AVAILABLE_NOTE = (
    "Real great-circle (Haversine) distances in km computed from stored coordinates."
)


def _category_matches(listing_category: str, accepted_categories: List[str]) -> bool:
    needle = listing_category.strip().lower()
    if not needle:
        return False
    for accepted in accepted_categories:
        cand = accepted.strip().lower()
        if not cand:
            continue
        if needle == cand or needle in cand or cand in needle:
            return True
    return False


def _score_recycler(listing: WasteListing, profile: RecyclerProfile) -> MatchedRecyclerOut:
    try:
        raw_cats = json.loads(profile.accepted_categories_json or "[]")
        accepted = [str(c) for c in raw_cats] if isinstance(raw_cats, list) else []
    except Exception:
        accepted = []

    reasons: List[str] = []
    score = 0

    if not profile.is_verified:
        reasons.append("Ineligible: recycler facility is not admin-verified.")
        return MatchedRecyclerOut(
            recycler_id=profile.id,
            facility_name=profile.facility_name,
            city=profile.city,
            area=profile.area,
            latitude=float(profile.latitude) if getattr(profile, "latitude", None) is not None else None,
            longitude=float(profile.longitude) if getattr(profile, "longitude", None) is not None else None,
            distance_km=haversine_km(
                getattr(listing, "latitude", None),
                getattr(listing, "longitude", None),
                getattr(profile, "latitude", None),
                getattr(profile, "longitude", None),
            ),
            accepted_categories=accepted,
            operating_hours=profile.operating_hours,
            doorstep_pickup=profile.doorstep_pickup,
            is_verified=profile.is_verified,
            suitability_score=0,
            eligible=False,
            match_reasons=reasons,
        )

    score += 40
    reasons.append("Admin-verified recycling facility (+40)")

    material_match = _category_matches(listing.category, accepted)
    if material_match:
        score += 35
        reasons.append(f"Accepts '{listing.category}' category (+35)")
    else:
        reasons.append(f"Ineligible: does not accept '{listing.category}' (+0)")

    if (
        listing.city
        and profile.city
        and listing.city.strip().lower() == profile.city.strip().lower()
    ):
        score += 15
        reasons.append(f"Operates in {profile.city} (+15)")
    elif listing.city and profile.city:
        reasons.append(
            f"City mismatch (listing: {listing.city}, facility: {profile.city}) (+0)"
        )

    if (
        listing.area
        and profile.area
        and listing.area.strip().lower() == profile.area.strip().lower()
    ):
        score += 10
        reasons.append(f"Serves local area {profile.area} (+10)")

    dist_km = haversine_km(
        getattr(listing, "latitude", None),
        getattr(listing, "longitude", None),
        getattr(profile, "latitude", None),
        getattr(profile, "longitude", None),
    )
    if dist_km is not None:
        if dist_km <= 5.0:
            score += 10
            reasons.append(f"Within {dist_km} km Haversine distance (+10)")
        elif dist_km <= 15.0:
            score += 6
            reasons.append(f"Within {dist_km} km Haversine distance (+6)")
        elif dist_km <= 30.0:
            score += 3
            reasons.append(f"Within {dist_km} km Haversine distance (+3)")
        else:
            reasons.append(f"{dist_km} km Haversine distance (+0)")

    if profile.doorstep_pickup:
        score = min(100, score + 5)
        reasons.append("Supports doorstep pickup (+5)")

    score = min(100, score)
    eligible = profile.is_verified and material_match
    return MatchedRecyclerOut(
        recycler_id=profile.id,
        facility_name=profile.facility_name,
        city=profile.city,
        area=profile.area,
        latitude=float(profile.latitude) if getattr(profile, "latitude", None) is not None else None,
        longitude=float(profile.longitude) if getattr(profile, "longitude", None) is not None else None,
        distance_km=dist_km,
        accepted_categories=accepted,
        operating_hours=profile.operating_hours,
        doorstep_pickup=profile.doorstep_pickup,
        is_verified=profile.is_verified,
        suitability_score=score if eligible else 0,
        eligible=eligible,
        match_reasons=reasons,
    )


def _run_matching(
    *,
    listing_id: str,
    include_ineligible: bool,
    max_results: int,
    current_user: User,
    db: Session,
) -> MatchingResponse:
    listing = db.query(WasteListing).filter(WasteListing.id == listing_id).first()
    if listing is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Waste listing not found.",
        )

    is_owner = listing.household_id == current_user.id
    is_assigned = listing.assigned_kabadiwala_id == current_user.id
    can_view_open = current_user.role in {
        UserRole.kabadiwala.value,
        UserRole.recycler.value,
    } and listing.status != ListingStatus.draft.value
    is_admin = current_user.role == UserRole.admin.value

    if not (is_owner or is_assigned or can_view_open or is_admin):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You are not authorized to run recycler matching for this listing.",
        )

    profiles_query = db.query(RecyclerProfile)
    if not include_ineligible:
        profiles_query = profiles_query.filter(RecyclerProfile.is_verified.is_(True))

    # Prefer verified+city rows first using the composite index
    profiles = (
        profiles_query.order_by(
            RecyclerProfile.is_verified.desc(),
            RecyclerProfile.city.asc(),
            RecyclerProfile.facility_name.asc(),
        ).all()
    )

    scored = [_score_recycler(listing, p) for p in profiles]
    if not include_ineligible:
        scored = [m for m in scored if m.eligible]

    scored.sort(
        key=lambda m: (m.eligible, m.suitability_score, m.facility_name),
        reverse=True,
    )
    top_matches = scored[:max_results]
    geo_available = any(m.distance_km is not None for m in top_matches)
    return MatchingResponse(
        listing_id=listing.id,
        listing_category=listing.category,
        listing_city=listing.city,
        geolocation_available=geo_available,
        distance_note=(
            DISTANCE_AVAILABLE_NOTE if geo_available else DISTANCE_UNAVAILABLE_NOTE
        ),
        matches=top_matches,
    )


@router.get("/listings/{listing_id}", response_model=MatchingResponse)
def match_recyclers_for_listing(
    listing_id: str,
    include_ineligible: bool = Query(default=False),
    max_results: int = Query(default=10, ge=1, le=50),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> MatchingResponse:
    """Matches a waste listing against real verified recyclers with transparent scoring."""
    return _run_matching(
        listing_id=listing_id,
        include_ineligible=include_ineligible,
        max_results=max_results,
        current_user=current_user,
        db=db,
    )


@router.post("", response_model=MatchingResponse)
def match_recyclers(
    payload: MatchingRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> MatchingResponse:
    """POST variant for matching a listing against real verified recyclers."""
    return _run_matching(
        listing_id=payload.listing_id,
        include_ineligible=payload.include_ineligible,
        max_results=payload.max_results,
        current_user=current_user,
        db=db,
    )
