"""Pydantic schemas for Recycler Profiles and Material Intake Batches."""

from __future__ import annotations

import json
from datetime import datetime
from typing import List, Optional

from pydantic import BaseModel, ConfigDict, Field, field_validator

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
    accepted_categories: List[str] = Field(default_factory=list)
    operating_hours: Optional[str] = Field(default=None, max_length=100)
    doorstep_pickup: bool = True
    license_number: Optional[str] = Field(default=None, max_length=80)


class RecyclerVerifyRequest(BaseModel):
    """Admin verification toggle payload."""

    is_verified: bool = True


class RecyclerProfileOut(BaseModel):
    """Serialized recycler directory record."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    user_id: str
    facility_name: str
    city: Optional[str] = None
    area: Optional[str] = None
    address_line: Optional[str] = None
    accepted_categories: List[str] = Field(default_factory=list)
    operating_hours: Optional[str] = None
    doorstep_pickup: bool
    license_number: Optional[str] = None
    is_verified: bool
    created_at: datetime
    updated_at: datetime

    @classmethod
    def from_orm_row(cls, row) -> "RecyclerProfileOut":
        try:
            cats = json.loads(row.accepted_categories_json or "[]")
            if not isinstance(cats, list):
                cats = []
        except Exception:
            cats = []
        return cls(
            id=row.id,
            user_id=row.user_id,
            facility_name=row.facility_name,
            city=row.city,
            area=row.area,
            address_line=row.address_line,
            accepted_categories=[str(c) for c in cats],
            operating_hours=row.operating_hours,
            doorstep_pickup=row.doorstep_pickup,
            license_number=row.license_number,
            is_verified=row.is_verified,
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
