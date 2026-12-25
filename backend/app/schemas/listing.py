"""Pydantic schemas for household waste listings and persisted AI scans."""

from __future__ import annotations

from datetime import datetime
from decimal import Decimal
import math
from typing import Optional

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

from app.services.geo_service import coarsen_coordinates, is_valid_coordinate_pair

VALID_CONDITIONS = {"clean", "mixed", "contaminated"}
VALID_CREATE_STATUSES = {"draft", "open"}
VALID_UPDATE_STATUSES = {"draft", "open", "cancelled"}


class ListingCreateRequest(BaseModel):
    """Payload to create a new household recyclable scrap listing."""

    title: str = Field(..., min_length=3, max_length=160)
    category: str = Field(..., min_length=2, max_length=64)
    estimated_weight_kg: float = Field(..., gt=0, le=5000)
    condition: str = Field(default="clean")
    description: Optional[str] = Field(default=None, max_length=1000)
    city: Optional[str] = Field(default=None, max_length=100)
    area: Optional[str] = Field(default=None, max_length=120)
    address_line: Optional[str] = Field(default=None, max_length=255)
    saved_location_id: Optional[str] = Field(default=None, max_length=36)
    latitude: Optional[float] = Field(default=None, ge=-90.0, le=90.0)
    longitude: Optional[float] = Field(default=None, ge=-180.0, le=180.0)
    preferred_time_slot: Optional[str] = Field(default=None, max_length=64)
    status: str = Field(default="open")
    ai_scan_id: Optional[str] = Field(default=None, max_length=36)

    @model_validator(mode="after")
    def _validate_coordinates(self) -> "ListingCreateRequest":
        if (self.latitude is None) != (self.longitude is None):
            raise ValueError("Both latitude and longitude must be provided together.")
        if self.latitude is not None and not (
            math.isfinite(self.latitude) and math.isfinite(self.longitude)  # type: ignore[arg-type]
        ):
            raise ValueError("Coordinates must be finite numbers.")
        return self

    @field_validator("title", "category")
    @classmethod
    def _clean_required(cls, v: str) -> str:
        cleaned = v.strip()
        if not cleaned:
            raise ValueError("Field cannot be blank.")
        return cleaned

    @field_validator("condition")
    @classmethod
    def _validate_condition(cls, v: str) -> str:
        cleaned = v.strip().lower()
        if cleaned not in VALID_CONDITIONS:
            raise ValueError("Condition must be one of: clean, mixed, contaminated.")
        return cleaned

    @field_validator("status")
    @classmethod
    def _validate_status(cls, v: str) -> str:
        cleaned = v.strip().lower()
        if cleaned not in VALID_CREATE_STATUSES:
            raise ValueError("New listing status must be 'draft' or 'open'.")
        return cleaned


class ListingUpdateRequest(BaseModel):
    """Editable household listing fields while draft or open."""

    title: Optional[str] = Field(default=None, min_length=3, max_length=160)
    category: Optional[str] = Field(default=None, min_length=2, max_length=64)
    estimated_weight_kg: Optional[float] = Field(default=None, gt=0, le=5000)
    condition: Optional[str] = Field(default=None)
    description: Optional[str] = Field(default=None, max_length=1000)
    city: Optional[str] = Field(default=None, max_length=100)
    area: Optional[str] = Field(default=None, max_length=120)
    address_line: Optional[str] = Field(default=None, max_length=255)
    saved_location_id: Optional[str] = Field(default=None, max_length=36)
    latitude: Optional[float] = Field(default=None, ge=-90.0, le=90.0)
    longitude: Optional[float] = Field(default=None, ge=-180.0, le=180.0)
    preferred_time_slot: Optional[str] = Field(default=None, max_length=64)
    status: Optional[str] = Field(default=None)

    @model_validator(mode="after")
    def _validate_coordinates(self) -> "ListingUpdateRequest":
        if (self.latitude is None) != (self.longitude is None):
            raise ValueError("Both latitude and longitude must be provided together.")
        if self.latitude is not None and not (
            math.isfinite(self.latitude) and math.isfinite(self.longitude)  # type: ignore[arg-type]
        ):
            raise ValueError("Coordinates must be finite numbers.")
        return self

    @field_validator("condition")
    @classmethod
    def _validate_condition(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return None
        cleaned = v.strip().lower()
        if cleaned not in VALID_CONDITIONS:
            raise ValueError("Condition must be one of: clean, mixed, contaminated.")
        return cleaned

    @field_validator("status")
    @classmethod
    def _validate_status(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return None
        cleaned = v.strip().lower()
        if cleaned not in VALID_UPDATE_STATUSES:
            raise ValueError("Status can only be updated to draft, open, or cancelled.")
        return cleaned


class WasteListingOut(BaseModel):
    """Serialized household waste listing."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    household_id: str
    title: str
    category: str
    estimated_weight_kg: float
    condition: str
    description: Optional[str] = None
    city: Optional[str] = None
    area: Optional[str] = None
    address_line: Optional[str] = None
    latitude: Optional[float] = None
    longitude: Optional[float] = None
    approx_latitude: Optional[float] = None
    approx_longitude: Optional[float] = None
    location_precision: str = "none"
    distance_km: Optional[float] = None
    preferred_time_slot: Optional[str] = None
    status: str
    assigned_kabadiwala_id: Optional[str] = None
    ai_scan_id: Optional[str] = None
    image_url: Optional[str] = None
    created_at: datetime
    updated_at: datetime

    @classmethod
    def from_orm_listing(
        cls,
        row,
        *,
        include_private_address: bool = True,
        distance_km: Optional[float] = None,
    ) -> "WasteListingOut":
        raw_lat = getattr(row, "latitude", None)
        raw_lng = getattr(row, "longitude", None)
        has_coords = is_valid_coordinate_pair(raw_lat, raw_lng)
        coarse_lat, coarse_lng = (
            coarsen_coordinates(raw_lat, raw_lng) if has_coords else (None, None)
        )
        exact_lat = float(raw_lat) if (has_coords and include_private_address) else None
        exact_lng = float(raw_lng) if (has_coords and include_private_address) else None
        if has_coords:
            precision = "exact" if include_private_address else "approximate_area"
        else:
            precision = "none"
        exposed_distance = (
            None
            if distance_km is None
            else (round(distance_km, 2) if include_private_address else round(distance_km, 1))
        )
        return cls(
            id=row.id,
            household_id=row.household_id,
            title=row.title,
            category=row.category,
            estimated_weight_kg=row.estimated_weight_kg,
            condition=row.condition,
            description=row.description,
            city=row.city,
            area=row.area,
            address_line=row.address_line if include_private_address else None,
            latitude=exact_lat,
            longitude=exact_lng,
            approx_latitude=coarse_lat,
            approx_longitude=coarse_lng,
            location_precision=precision,
            distance_km=exposed_distance,
            preferred_time_slot=row.preferred_time_slot,
            status=row.status,
            assigned_kabadiwala_id=row.assigned_kabadiwala_id,
            ai_scan_id=row.ai_scan_id,
            image_url=f"/api/v1/listings/{row.id}/image" if getattr(row, "image_path", None) else None,
            created_at=row.created_at,
            updated_at=row.updated_at,
        )


class VisionScanOut(BaseModel):
    """Persisted vision inference scan summary."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    user_id: Optional[str] = None
    filename: str
    content_type: Optional[str] = None
    image_width: int
    image_height: int
    model_version: str
    model_classes_json: Optional[str] = None
    detections_json: str
    detection_count: int
    primary_category: Optional[str] = None
    top_confidence: Optional[float] = None
    confidence_tier: str = "none"
    recognition_status: str = "unknown_unconfirmed"
    confirmed_category: Optional[str] = None
    material_grade: Optional[str] = None
    declared_quality: Optional[str] = None
    declared_weight_kg: Optional[Decimal] = None
    weight_verified: bool = False
    is_manually_corrected: bool = False
    confirmed_at: Optional[datetime] = None
    correction_notes: Optional[str] = None
    has_stored_image: bool = False
    created_at: datetime
