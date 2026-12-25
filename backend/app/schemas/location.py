"""Pydantic schemas for user-owned Saved Locations."""

from __future__ import annotations

import math
from datetime import datetime
from typing import Optional

from pydantic import BaseModel, ConfigDict, Field, field_validator


def _validate_finite(value: Optional[float], label: str) -> Optional[float]:
    if value is None:
        return None
    if not math.isfinite(value):
        raise ValueError(f"{label} must be a finite number.")
    return round(float(value), 6)


class SavedLocationCreateRequest(BaseModel):
    """Payload to create a user-owned saved location."""

    label: str = Field(..., min_length=1, max_length=80)
    address_line: Optional[str] = Field(default=None, max_length=255)
    area: Optional[str] = Field(default=None, max_length=120)
    city: Optional[str] = Field(default=None, max_length=100)
    latitude: float = Field(..., ge=-90.0, le=90.0)
    longitude: float = Field(..., ge=-180.0, le=180.0)
    is_default: bool = False

    @field_validator("label")
    @classmethod
    def _clean_label(cls, v: str) -> str:
        cleaned = v.strip()
        if not cleaned:
            raise ValueError("Location label cannot be empty.")
        return cleaned

    @field_validator("latitude")
    @classmethod
    def _check_lat(cls, v: float) -> float:
        res = _validate_finite(v, "Latitude")
        assert res is not None
        return res

    @field_validator("longitude")
    @classmethod
    def _check_lng(cls, v: float) -> float:
        res = _validate_finite(v, "Longitude")
        assert res is not None
        return res


class SavedLocationUpdateRequest(BaseModel):
    """Payload to update a user-owned saved location."""

    label: Optional[str] = Field(default=None, min_length=1, max_length=80)
    address_line: Optional[str] = Field(default=None, max_length=255)
    area: Optional[str] = Field(default=None, max_length=120)
    city: Optional[str] = Field(default=None, max_length=100)
    latitude: Optional[float] = Field(default=None, ge=-90.0, le=90.0)
    longitude: Optional[float] = Field(default=None, ge=-180.0, le=180.0)
    is_default: Optional[bool] = None

    @field_validator("label")
    @classmethod
    def _clean_label(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return None
        cleaned = v.strip()
        if not cleaned:
            raise ValueError("Location label cannot be empty.")
        return cleaned

    @field_validator("latitude")
    @classmethod
    def _check_lat(cls, v: Optional[float]) -> Optional[float]:
        return _validate_finite(v, "Latitude")

    @field_validator("longitude")
    @classmethod
    def _check_lng(cls, v: Optional[float]) -> Optional[float]:
        return _validate_finite(v, "Longitude")


class SavedLocationOut(BaseModel):
    """Serialized saved location returned only to its authenticated owner."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    user_id: str
    label: str
    address_line: Optional[str] = None
    area: Optional[str] = None
    city: Optional[str] = None
    latitude: float
    longitude: float
    is_default: bool
    created_at: datetime
    updated_at: datetime
