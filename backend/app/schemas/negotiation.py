"""Pydantic schemas for Smart Negotiation & Net-Return Optimization (Phase 6)."""

from __future__ import annotations

from datetime import datetime
from decimal import Decimal
from typing import List, Literal, Optional

from pydantic import BaseModel, Field, field_validator


class BuyerQuoteInput(BaseModel):
    """Explicit buyer/mandi/kabadiwala price quote provided by user for honest comparison."""

    buyer_name: str = Field(..., min_length=2, max_length=120)
    offered_rate_per_kg: Decimal = Field(..., gt=0, le=Decimal("100000"))
    doorstep_pickup: bool = False
    extra_deduction_inr: Decimal = Field(default=Decimal("0.00"), ge=0)
    notes: Optional[str] = Field(default=None, max_length=300)


class NegotiationRecommendRequest(BaseModel):
    """Input parameters for offer comparison, counteroffer range, and channel net-return analysis."""

    material_category: str = Field(..., min_length=2, max_length=64)
    quantity: Decimal = Field(..., gt=0, le=Decimal("100000"))
    unit: Literal["kg", "ton"] = "kg"
    grade: Optional[str] = Field(default=None, max_length=64)
    quality: Literal["clean", "mixed", "contaminated", "graded"] = "clean"
    city: Optional[str] = Field(default=None, max_length=100)
    seller_context: Literal[
        "household",
        "collector_inventory",
        "collective_pool",
        "auction",
    ] = "household"

    # Optional linked domain records (validated for ownership & sealed-bid privacy)
    waste_listing_id: Optional[str] = None
    collector_inventory_item_id: Optional[str] = None
    scrap_pool_id: Optional[str] = None
    auction_id: Optional[str] = None

    # Explicit operational expenses for individual sale
    transport_cost: Decimal = Field(default=Decimal("0.00"), ge=0)
    labor_cost: Decimal = Field(default=Decimal("0.00"), ge=0)
    handling_sorting_cost: Decimal = Field(default=Decimal("0.00"), ge=0)
    platform_charge: Decimal = Field(default=Decimal("0.00"), ge=0)
    other_expenses: Decimal = Field(default=Decimal("0.00"), ge=0)
    contamination_deduction_pct: Decimal = Field(default=Decimal("0.00"), ge=0, le=Decimal("90"))

    # Explicit additional costs when evaluating collective pooling & auction channels
    pool_transport_cost: Decimal = Field(default=Decimal("0.00"), ge=0)
    pool_handling_cost: Decimal = Field(default=Decimal("0.00"), ge=0)
    pool_operational_fee: Decimal = Field(default=Decimal("0.00"), ge=0)
    expected_pool_rate_bonus_per_kg: Decimal = Field(default=Decimal("0.00"), ge=0)

    manual_benchmark_rate_per_kg: Optional[Decimal] = Field(
        default=None, gt=0, le=Decimal("100000")
    )
    custom_offers: List[BuyerQuoteInput] = Field(default_factory=list, max_length=20)

    @field_validator("material_category")
    @classmethod
    def _clean_cat(cls, v: str) -> str:
        return v.strip().lower()


class OfferNetComparisonOut(BaseModel):
    option_id: str
    buyer_name: str
    offer_source: str  # auction_bid | pickup_offer | buyer_quote | verified_recycler_benchmark
    doorstep_pickup: bool
    offered_rate_per_kg: Decimal
    quantity_kg: Decimal
    gross_amount: Decimal
    quality_deduction: Decimal
    transport_and_expenses: Decimal
    estimated_net_return: Decimal
    net_return_per_kg: Decimal
    difference_vs_best: Decimal
    is_best_option: bool = False
    is_indicative_only: bool = False
    notes: Optional[str] = None


class ChannelNetReturnOut(BaseModel):
    channel: Literal["sell_individually", "collective_pooling", "auction_marketplace"]
    channel_label: str
    eligible: bool = True
    eligibility_reason: Optional[str] = None
    reference_id: Optional[str] = None
    reference_label: Optional[str] = None
    rate_used_per_kg: Optional[Decimal] = None
    quantity_kg: Decimal
    gross_amount: Decimal
    quality_deductions: Decimal
    total_expenses: Decimal
    estimated_net_return: Decimal
    net_return_per_kg: Decimal
    difference_vs_best: Decimal
    is_recommended: bool = False
    explanation: str


class NegotiationRangeOut(BaseModel):
    benchmark_rate_per_kg: Optional[Decimal] = None
    benchmark_source: Optional[str] = None
    benchmark_is_indicative: bool = False
    benchmark_last_updated: Optional[datetime] = None
    break_even_per_kg: Decimal
    best_offered_rate_per_kg: Optional[Decimal] = None
    recommended_min_acceptable_per_kg: Optional[Decimal] = None
    recommended_target_per_kg: Optional[Decimal] = None
    recommended_stretch_per_kg: Optional[Decimal] = None
    accept_vs_counter_impact_inr: Optional[Decimal] = None
    accept_vs_reject_summary: str
    reasons: List[str] = Field(default_factory=list)


class NegotiationRecommendResponse(BaseModel):
    advisory_only: bool = True
    material_category: str
    quantity_kg: Decimal
    grade: Optional[str] = None
    quality: str
    best_net_option_label: Optional[str] = None
    best_estimated_net_return: Optional[Decimal] = None
    offer_comparisons: List[OfferNetComparisonOut] = Field(default_factory=list)
    channel_comparisons: List[ChannelNetReturnOut] = Field(default_factory=list)
    negotiation: NegotiationRangeOut
    disclaimer: str
