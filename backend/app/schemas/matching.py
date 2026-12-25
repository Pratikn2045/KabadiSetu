"""Pydantic schemas for transparent explainable Recycler Matching."""

from __future__ import annotations

from typing import List, Optional

from pydantic import BaseModel, Field


class MatchingRequest(BaseModel):
    """Request payload for POST /api/v1/matching."""

    listing_id: str = Field(..., min_length=1, max_length=36)
    include_ineligible: bool = False
    max_results: int = Field(default=10, ge=1, le=50)


class MatchedRecyclerOut(BaseModel):
    """Single real recycler facility with deterministic suitability score & reasons."""

    recycler_id: str
    facility_name: str
    city: Optional[str] = None
    area: Optional[str] = None
    latitude: Optional[float] = None
    longitude: Optional[float] = None
    distance_km: Optional[float] = None
    accepted_categories: List[str] = Field(default_factory=list)
    operating_hours: Optional[str] = None
    doorstep_pickup: bool
    is_verified: bool
    suitability_score: int = Field(..., ge=0, le=100)
    eligible: bool
    match_reasons: List[str] = Field(default_factory=list)


class MatchingResponse(BaseModel):
    """Ranked recycler matches with explicit distance availability disclosure."""

    listing_id: str
    listing_category: str
    listing_city: Optional[str] = None
    geolocation_available: bool = False
    distance_note: str
    matches: List[MatchedRecyclerOut] = Field(default_factory=list)
