"""Pydantic schemas for DB-backed Decimal Scrap Valuation & Market Pricing (Phase 6)."""

from __future__ import annotations

from datetime import datetime
from decimal import Decimal
from typing import List, Literal, Optional

from pydantic import BaseModel, Field, field_validator


class QualityMultiplierSchema(BaseModel):
    """Quality/condition multiplier tier supported for a material price."""

    id: str = Field(..., min_length=1, max_length=32)
    label: str = Field(..., min_length=1, max_length=64)
    multiplier: float = Field(..., gt=0, le=2.5)


class ValuationMaterialOut(BaseModel):
    """Material item returned by GET /api/v1/valuation/rates."""

    id: str
    name: str
    category_id: str
    recyclable: bool
    rate_per_kg: Optional[float] = None
    currency: str = "INR"
    unit: str = "kg"
    grade: Optional[str] = None
    rate_type: Optional[str] = None
    pricing_source: Optional[str] = None
    effective_at: Optional[datetime] = None
    expires_at: Optional[datetime] = None
    expired_rate_hidden: bool = False
    last_updated: Optional[datetime] = None
    quality_multipliers: List[QualityMultiplierSchema] = Field(default_factory=list)


class ValuationRatesResponse(BaseModel):
    """Response payload matching Flutter ValuationService expectations."""

    materials: List[ValuationMaterialOut]
    has_pricing_configured: bool
    city: Optional[str] = None
    message: str


class ValuationCalculateRequest(BaseModel):
    """Calculation payload supporting full Decimal deductions and optional manual rate fallback."""

    material_id: str = Field(..., min_length=1, max_length=64)
    quantity_kg: float = Field(..., gt=0, le=100000)
    unit: Literal["kg", "ton"] = "kg"
    grade: Optional[str] = Field(default=None, max_length=64)
    quality_id: Optional[str] = Field(default=None, max_length=32)
    city: Optional[str] = Field(default=None, max_length=100)
    manual_rate_per_kg: Optional[Decimal] = Field(default=None, gt=0, le=Decimal("100000"))
    contamination_deduction_pct: Decimal = Field(default=Decimal("0.00"), ge=0, le=Decimal("90"))
    contamination_deduction_inr: Decimal = Field(default=Decimal("0.00"), ge=0)
    transport_cost: Decimal = Field(default=Decimal("0.00"), ge=0)
    labor_cost: Decimal = Field(default=Decimal("0.00"), ge=0)
    handling_sorting_cost: Decimal = Field(default=Decimal("0.00"), ge=0)
    platform_charge: Decimal = Field(default=Decimal("0.00"), ge=0)
    other_expenses: Decimal = Field(default=Decimal("0.00"), ge=0)


class ValuationEstimateOut(BaseModel):
    """Transparent Decimal valuation estimate with deductions, net return, and break-even."""

    material_id: str
    material_name: str
    quantity_kg: float
    unit: str = "kg"
    grade: Optional[str] = None
    rate_per_kg: float
    estimated_total: float
    currency: str = "INR"
    pricing_source: str
    rate_type: str = "admin_verified"
    is_indicative_manual: bool = False
    effective_at: Optional[datetime] = None
    expires_at: Optional[datetime] = None
    last_updated: Optional[datetime] = None
    quality_label: Optional[str] = None
    quality_multiplier: Optional[float] = None
    gross_material_value: Decimal = Decimal("0.00")
    quality_adjustment: Decimal = Decimal("0.00")
    contamination_deduction: Decimal = Decimal("0.00")
    total_expenses: Decimal = Decimal("0.00")
    estimated_net_return: Decimal = Decimal("0.00")
    net_return_per_kg: Decimal = Decimal("0.00")
    break_even_selling_price: Decimal = Decimal("0.00")
    break_even_per_kg: Decimal = Decimal("0.00")
    disclaimer: Optional[str] = None


class MarketPriceUpsertRequest(BaseModel):
    """Admin request to publish/update a verified market rate for a material."""

    rate_per_kg: float = Field(..., gt=0, le=100000)
    currency: str = Field(default="INR", min_length=3, max_length=8)
    unit: Literal["kg", "ton"] = "kg"
    grade: Optional[str] = Field(default=None, max_length=64)
    rate_type: Literal["admin_verified", "externally_verified"] = "admin_verified"
    pricing_source: str = Field(..., min_length=3, max_length=160)
    city: Optional[str] = Field(default=None, max_length=100)
    effective_at: Optional[datetime] = None
    expires_at: Optional[datetime] = None
    quality_multipliers: List[QualityMultiplierSchema] = Field(default_factory=list)

    @field_validator("pricing_source")
    @classmethod
    def _clean_source(cls, v: str) -> str:
        cleaned = v.strip()
        if len(cleaned) < 3:
            raise ValueError("pricing_source must identify the real price source.")
        return cleaned

    @field_validator("city")
    @classmethod
    def _clean_city(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return None
        cleaned = v.strip()
        return cleaned or None
