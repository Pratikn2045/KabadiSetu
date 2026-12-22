"""Pydantic v2 schemas for idempotent offline voice business synchronization (Phase 4)."""

from __future__ import annotations

from datetime import date, datetime
from decimal import Decimal
from typing import List, Literal, Optional

from pydantic import BaseModel, Field

from app.schemas.collector_business import CollectorDashboardOut, PaymentMode


VoiceOperationType = Literal["collection", "purchase", "sale", "expense", "income"]
VoiceLanguageCode = Literal["en", "hi", "mr"]


class VoiceSyncOperationIn(BaseModel):
    """Structured business command queued locally and synced idempotently."""

    client_operation_id: str = Field(..., min_length=6, max_length=64)
    operation_type: VoiceOperationType
    language: VoiceLanguageCode = "en"
    client_created_at: datetime
    entry_date: Optional[date] = None
    material_category: Optional[str] = Field(default=None, min_length=2, max_length=64)
    quantity: Optional[Decimal] = Field(default=None, gt=Decimal("0"), le=Decimal("100000"))
    unit: str = Field(default="kg", min_length=1, max_length=16)
    rate_per_unit: Optional[Decimal] = Field(default=None, ge=Decimal("0"), le=Decimal("100000"))
    amount: Optional[Decimal] = Field(default=None, gt=Decimal("0"), le=Decimal("10000000"))
    amount_paid: Optional[Decimal] = Field(default=None, ge=Decimal("0"), le=Decimal("10000000"))
    payment_mode: PaymentMode = "cash"
    category: Optional[str] = Field(default=None, min_length=2, max_length=48)
    contact_id: Optional[str] = Field(default=None, max_length=36)
    contact_name: Optional[str] = Field(default=None, max_length=120)
    notes: Optional[str] = Field(default=None, max_length=1000)


class VoiceSyncBatchRequest(BaseModel):
    operations: List[VoiceSyncOperationIn] = Field(..., min_length=1, max_length=50)


class VoiceSyncOperationResultOut(BaseModel):
    client_operation_id: str
    operation_type: str
    status: Literal["synced", "already_synced", "failed"]
    reused_existing: bool = False
    resource_type: Optional[str] = None
    resource_id: Optional[str] = None
    summary: Optional[str] = None
    error_detail: Optional[str] = None


class VoiceSyncBatchResponse(BaseModel):
    processed_count: int
    synced_count: int
    already_synced_count: int
    failed_count: int
    results: List[VoiceSyncOperationResultOut] = Field(default_factory=list)
    dashboard: Optional[CollectorDashboardOut] = None
