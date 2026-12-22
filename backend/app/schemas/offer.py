"""Pydantic schemas for Kabadiwala offers on open waste listings."""

from __future__ import annotations

from datetime import datetime
from typing import Optional

from pydantic import BaseModel, ConfigDict, Field


class OfferCreateRequest(BaseModel):
    """Kabadiwala offer payload against an open household listing."""

    listing_id: str = Field(..., min_length=1, max_length=36)
    offered_rate_per_kg: float = Field(..., gt=0, le=100000)
    proposed_pickup_window: Optional[str] = Field(default=None, max_length=100)
    message: Optional[str] = Field(default=None, max_length=1000)


class PickupOfferOut(BaseModel):
    """Serialized offer record including safe collector & listing context."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    listing_id: str
    kabadiwala_id: str
    kabadiwala_name: Optional[str] = None
    listing_title: Optional[str] = None
    offered_rate_per_kg: float
    estimated_total_inr: float
    proposed_pickup_window: Optional[str] = None
    message: Optional[str] = None
    status: str
    pickup_id: Optional[str] = None
    created_at: datetime
    updated_at: datetime
