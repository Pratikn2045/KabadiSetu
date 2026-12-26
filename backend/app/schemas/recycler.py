"""Pydantic schemas for Recycler Profiles and Material Intake Batches."""

from __future__ import annotations

import json
import math
from datetime import datetime
from typing import List, Optional

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

VALID_BATCH_STAGES = {
    "received",
    "quality_inspected",
    "sorting",
    "processed",
    "recycled_recovered",
    "dispatched",
    "rejected_disposed",
}


class RecyclerProfileUpsertRequest(BaseModel):
    """Payload to create or update a Recycler facility profile."""

    facility_name: str = Field(..., min_length=2, max_length=160)
    city: Optional[str] = Field(default=None, max_length=100)
    area: Optional[str] = Field(default=None, max_length=120)
    address_line: Optional[str] = Field(default=None, max_length=255)
    saved_location_id: Optional[str] = Field(default=None, max_length=36)
    latitude: Optional[float] = Field(default=None, ge=-90.0, le=90.0)
    longitude: Optional[float] = Field(default=None, ge=-180.0, le=180.0)
    accepted_categories: List[str] = Field(default_factory=list)
    operating_hours: Optional[str] = Field(default=None, max_length=100)
    doorstep_pickup: bool = True
    license_number: Optional[str] = Field(default=None, max_length=80)

    @model_validator(mode="after")
    def _validate_coordinates(self) -> "RecyclerProfileUpsertRequest":
        if (self.latitude is None) != (self.longitude is None):
            raise ValueError("Both latitude and longitude must be provided together.")
        if self.latitude is not None and not (
            math.isfinite(self.latitude) and math.isfinite(self.longitude)  # type: ignore[arg-type]
        ):
            raise ValueError("Coordinates must be finite numbers.")
        return self


VALID_VERIFICATION_STATUSES = {
    "submitted",
    "pending",
    "verified",
    "rejected",
    "resubmitted",
    "suspended",
}


class RecyclerVerifyRequest(BaseModel):
    """Admin verification approval/rejection/suspension payload."""

    is_verified: Optional[bool] = None
    verification_status: Optional[str] = None
    admin_remarks: Optional[str] = Field(default=None, max_length=1000)

    @field_validator("verification_status")
    @classmethod
    def _validate_ver_status(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return None
        cleaned = v.strip().lower()
        if cleaned not in VALID_VERIFICATION_STATUSES:
            raise ValueError(
                "verification_status must be submitted, pending, verified, rejected, resubmitted, or suspended."
            )
        return cleaned


class RecyclerProfileOut(BaseModel):
    """Serialized recycler directory record."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    user_id: str
    facility_name: str
    city: Optional[str] = None
    area: Optional[str] = None
    address_line: Optional[str] = None
    latitude: Optional[float] = None
    longitude: Optional[float] = None
    distance_km: Optional[float] = None
    accepted_categories: List[str] = Field(default_factory=list)
    operating_hours: Optional[str] = None
    doorstep_pickup: bool
    license_number: Optional[str] = None
    is_verified: bool
    verification_status: str = "pending"
    admin_remarks: Optional[str] = None
    has_evidence: bool = False
    submitted_at: Optional[datetime] = None
    reviewed_at: Optional[datetime] = None
    created_at: datetime
    updated_at: datetime

    @classmethod
    def from_orm_row(
        cls,
        row,
        *,
        include_private: bool = False,
        distance_km: Optional[float] = None,
    ) -> "RecyclerProfileOut":
        try:
            cats = json.loads(row.accepted_categories_json or "[]")
            if not isinstance(cats, list):
                cats = []
        except Exception:
            cats = []
        ver_status = getattr(row, "verification_status", None) or (
            "verified" if row.is_verified else "pending"
        )
        return cls(
            id=row.id,
            user_id=row.user_id,
            facility_name=row.facility_name,
            city=row.city,
            area=row.area,
            address_line=row.address_line if include_private else None,
            latitude=float(row.latitude) if getattr(row, "latitude", None) is not None else None,
            longitude=float(row.longitude) if getattr(row, "longitude", None) is not None else None,
            distance_km=distance_km,
            accepted_categories=[str(c) for c in cats],
            operating_hours=row.operating_hours,
            doorstep_pickup=row.doorstep_pickup,
            license_number=row.license_number if include_private else None,
            is_verified=row.is_verified,
            verification_status=ver_status,
            admin_remarks=getattr(row, "admin_remarks", None) if include_private else None,
            has_evidence=bool(getattr(row, "evidence_path", None)) if include_private else False,
            submitted_at=getattr(row, "submitted_at", None),
            reviewed_at=getattr(row, "reviewed_at", None),
            created_at=row.created_at,
            updated_at=row.updated_at,
        )


class RecyclerBatchCreateRequest(BaseModel):
    """Payload to record material intake at a recycling facility."""

    material_category: str = Field(..., min_length=2, max_length=64)
    intake_weight_kg: float = Field(..., gt=0, le=100000)
    pickup_id: Optional[str] = Field(default=None, max_length=36)
    notes: Optional[str] = Field(default=None, max_length=1000)


class RecyclerBatchStageRequest(BaseModel):
    """Update batch processing stage."""

    processing_stage: str
    notes: Optional[str] = Field(default=None, max_length=1000)

    @field_validator("processing_stage")
    @classmethod
    def _validate_stage(cls, v: str) -> str:
        cleaned = v.strip().lower()
        if cleaned not in VALID_BATCH_STAGES:
            raise ValueError(
                "processing_stage must be received, sorting, processed, or dispatched."
            )
        return cleaned


class RecyclerBatchOut(BaseModel):
    """Serialized recycler material batch."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    recycler_user_id: str
    pickup_id: Optional[str] = None
    transaction_id: Optional[str] = None
    material_category: str
    intake_weight_kg: float
    processing_stage: str
    notes: Optional[str] = None
    created_at: datetime
    updated_at: datetime
