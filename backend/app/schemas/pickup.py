"""Pydantic schemas for Kabadiwala pickup lifecycle, handover verification, and settlements."""

from __future__ import annotations

from datetime import datetime
from typing import List, Optional

from pydantic import BaseModel, ConfigDict, Field


class PickupCreateRequest(BaseModel):
    """Household request to schedule a pickup for an open waste listing."""

    listing_id: str = Field(..., min_length=1, max_length=36)
    scheduled_window: Optional[str] = Field(default=None, max_length=100)
    pickup_notes: Optional[str] = Field(default=None, max_length=1000)


class PickupAssignRequest(BaseModel):
    """Assigns a pickup to a collector (or claims if called by collector)."""

    kabadiwala_id: Optional[str] = Field(default=None, max_length=36)
    notes: Optional[str] = Field(default=None, max_length=500)


class PickupScheduleRequest(BaseModel):
    """Confirms scheduled date/time window for an accepted pickup."""

    scheduled_for: str = Field(..., min_length=3, max_length=100)
    notes: Optional[str] = Field(default=None, max_length=500)


class PickupRejectRequest(BaseModel):
    """Collector rejection payload releasing the listing back to open state."""

    reason: Optional[str] = Field(default=None, max_length=500)


class PickupConfirmHandoverRequest(BaseModel):
    """Household confirmation finalizing physical handover and payment."""

    notes: Optional[str] = Field(default=None, max_length=500)


class PickupCompleteRequest(BaseModel):
    """Kabadiwala completion & verified weighing settlement payload."""

    actual_weight_kg: float = Field(..., gt=0, le=50000)
    rate_per_kg: float = Field(..., ge=0, le=100000)
    collector_notes: Optional[str] = Field(default=None, max_length=1000)
    payment_status: str = Field(default="recorded", max_length=32)


class PickupStatusHistoryOut(BaseModel):
    """Immutable audit record of a pickup state transition."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    from_status: Optional[str] = None
    to_status: str
    actor_user_id: Optional[str] = None
    notes: Optional[str] = None
    created_at: datetime


class TransactionOut(BaseModel):
    """Serialized settlement transaction record."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    pickup_id: str
    listing_id: str
    payer_user_id: Optional[str] = None
    payee_user_id: Optional[str] = None
    material_category: str
    verified_weight_kg: float
    rate_per_kg: float
    total_amount_inr: float
    payment_status: str
    payment_mode: Optional[str] = None
    reference_code: Optional[str] = None
    external_payment_reference: Optional[str] = None
    gateway_order_reference: Optional[str] = None
    payment_initiated_at: Optional[datetime] = None
    payment_verified_at: Optional[datetime] = None
    created_at: datetime


class PickupOut(BaseModel):
    """Serialized pickup lifecycle object with timestamps, handover status, and history."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    listing_id: str
    household_id: str
    kabadiwala_id: Optional[str] = None
    listing_title: Optional[str] = None
    listing_category: Optional[str] = None
    scheduled_window: Optional[str] = None
    scheduled_for: Optional[str] = None
    pickup_notes: Optional[str] = None
    status: str
    actual_weight_kg: Optional[float] = None
    agreed_rate_per_kg: Optional[float] = None
    total_payout_inr: Optional[float] = None
    collector_notes: Optional[str] = None
    household_handover_confirmed: bool = False
    collector_handover_confirmed: bool = False
    last_actor_user_id: Optional[str] = None
    assigned_at: Optional[datetime] = None
    accepted_at: Optional[datetime] = None
    scheduled_at: Optional[datetime] = None
    started_at: Optional[datetime] = None
    collected_at: Optional[datetime] = None
    handover_confirmed_at: Optional[datetime] = None
    created_at: datetime
    updated_at: datetime
    completed_at: Optional[datetime] = None
    transaction: Optional[TransactionOut] = None
    status_history: List[PickupStatusHistoryOut] = Field(default_factory=list)

    @classmethod
    def from_orm_pickup(cls, pickup) -> "PickupOut":
        return cls(
            id=pickup.id,
            listing_id=pickup.listing_id,
            household_id=pickup.household_id,
            kabadiwala_id=pickup.kabadiwala_id,
            listing_title=pickup.listing.title if pickup.listing else None,
            listing_category=pickup.listing.category if pickup.listing else None,
            scheduled_window=pickup.scheduled_window,
            scheduled_for=pickup.scheduled_for,
            pickup_notes=pickup.pickup_notes,
            status=pickup.status,
            actual_weight_kg=pickup.actual_weight_kg,
            agreed_rate_per_kg=pickup.agreed_rate_per_kg,
            total_payout_inr=pickup.total_payout_inr,
            collector_notes=pickup.collector_notes,
            household_handover_confirmed=pickup.household_handover_confirmed,
            collector_handover_confirmed=pickup.collector_handover_confirmed,
            last_actor_user_id=pickup.last_actor_user_id,
            assigned_at=pickup.assigned_at,
            accepted_at=pickup.accepted_at,
            scheduled_at=pickup.scheduled_at,
            started_at=pickup.started_at,
            collected_at=pickup.collected_at,
            handover_confirmed_at=pickup.handover_confirmed_at,
            created_at=pickup.created_at,
            updated_at=pickup.updated_at,
            completed_at=pickup.completed_at,
            transaction=TransactionOut.model_validate(pickup.transaction)
            if pickup.transaction
            else None,
            status_history=[
                PickupStatusHistoryOut.model_validate(h)
                for h in (pickup.status_history or [])
            ],
        )
