"""Pydantic v2 schemas for Individual and Collective Scrap Auctions (Phase 3)."""

from __future__ import annotations

from datetime import datetime
from decimal import Decimal
from typing import List, Literal, Optional

from pydantic import BaseModel, ConfigDict, Field, model_validator


AuctionKindLiteral = Literal["individual", "collective"]
AuctionQualityLiteral = Literal["clean", "mixed", "graded"]
AuctionStatusLiteral = Literal[
    "draft",
    "open",
    "closed",
    "awarded",
    "in_settlement",
    "settled",
    "no_award",
    "cancelled",
]
FulfillmentStatusLiteral = Literal[
    "awarded",
    "pickup_scheduled",
    "dispatched",
    "weighed_and_received",
    "completed",
    "disputed",
]
PaymentStatusLiteral = Literal["unpaid", "partial", "paid"]
PaymentChannelLiteral = Literal[
    "manual_cash",
    "manual_upi",
    "manual_bank_transfer",
    "verified_gateway_reference",
]
PayoutStatusLiteral = Literal[
    "pending_settlement",
    "ready_for_distribution",
    "partially_paid",
    "paid",
]


class AuctionCreateRequest(BaseModel):
    auction_kind: AuctionKindLiteral = "individual"
    waste_listing_id: Optional[str] = None
    collector_inventory_item_id: Optional[str] = None
    scrap_pool_id: Optional[str] = None
    title: Optional[str] = Field(default=None, max_length=180)
    description: Optional[str] = Field(default=None, max_length=2000)
    material_category: Optional[str] = Field(default=None, max_length=64)
    material_grade: Optional[str] = Field(default=None, max_length=64)
    quality: AuctionQualityLiteral = "clean"
    quantity: Optional[Decimal] = Field(default=None, gt=0)
    unit: Literal["kg", "ton"] = "kg"
    reserve_price_total: Decimal = Field(..., ge=0)
    city: Optional[str] = Field(default=None, max_length=100)
    area: Optional[str] = Field(default=None, max_length=120)
    allowed_cities: List[str] = Field(default_factory=list)
    starts_at: Optional[datetime] = None
    closes_at: datetime
    allow_bid_revision: bool = True
    authorization_confirmed: bool = True
    open_immediately: bool = True

    @model_validator(mode="after")
    def validate_source_exclusivity(self) -> "AuctionCreateRequest":
        sources = [
            bool(self.waste_listing_id),
            bool(self.collector_inventory_item_id),
            bool(self.scrap_pool_id),
        ]
        if sum(sources) > 1:
            raise ValueError(
                "Specify at most one source among waste_listing_id, collector_inventory_item_id, or scrap_pool_id."
            )
        if self.auction_kind == "collective" and not self.scrap_pool_id:
            raise ValueError("Collective auctions require a completed scrap_pool_id.")
        if self.auction_kind == "individual" and self.scrap_pool_id:
            raise ValueError("Use auction_kind='collective' when listing a scrap pool.")
        return self


class EligibleListingSourceOut(BaseModel):
    id: str
    title: str
    category: str
    estimated_weight_kg: Decimal
    condition: str
    city: str
    area: Optional[str] = None
    image_url: Optional[str] = None


class EligibleInventorySourceOut(BaseModel):
    id: str
    material_category: str
    available_quantity: Decimal
    unit: str
    source_type: str
    notes: Optional[str] = None


class EligiblePoolSourceOut(BaseModel):
    id: str
    group_id: str
    group_name: str
    title: str
    material_category: str
    material_grade: Optional[str] = None
    accepted_quality: str
    completed_quantity: Decimal
    unit: str
    city: Optional[str] = None
    area: Optional[str] = None
    contributor_count: int
    all_contributors_approved: bool


class AuctionEligibleSourcesOut(BaseModel):
    listings: List[EligibleListingSourceOut] = Field(default_factory=list)
    inventory_items: List[EligibleInventorySourceOut] = Field(default_factory=list)
    completed_pools: List[EligiblePoolSourceOut] = Field(default_factory=list)


class AuctionCancelRequest(BaseModel):
    reason: str = Field(..., min_length=3, max_length=500)


class AuctionCloseRequest(BaseModel):
    note: Optional[str] = Field(default=None, max_length=500)


class AuctionBidSubmitRequest(BaseModel):
    bid_amount_total: Decimal = Field(..., gt=0)
    conditions_note: Optional[str] = Field(default=None, max_length=1000)
    pickup_window: Optional[str] = Field(default=None, max_length=120)


class AuctionBidOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    auction_id: str
    recycler_user_id: str
    recycler_profile_id: Optional[str] = None
    recycler_name: Optional[str] = None
    facility_name: Optional[str] = None
    facility_city: Optional[str] = None
    facility_verified: Optional[bool] = None
    doorstep_pickup: Optional[bool] = None
    bid_amount_total: Decimal
    bid_rate_per_unit: Decimal
    conditions_note: Optional[str] = None
    pickup_window: Optional[str] = None
    revision_number: int
    status: str
    rank: Optional[int] = None
    is_tied_top: bool = False
    is_tied_with_another: bool = False
    submitted_at: datetime
    updated_at: datetime
    decided_at: Optional[datetime] = None
    decision_note: Optional[str] = None


class AuctionBidHistoryOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    bid_id: str
    auction_id: str
    recycler_user_id: str
    revision_number: int
    bid_amount_total: Decimal
    bid_rate_per_unit: Decimal
    conditions_note: Optional[str] = None
    action: str
    created_at: datetime


class AuctionAwardRequest(BaseModel):
    winning_bid_id: str
    selection_note: Optional[str] = Field(default=None, max_length=500)


class AuctionFulfillmentUpdateRequest(BaseModel):
    fulfillment_status: FulfillmentStatusLiteral
    measured_weight_kg: Optional[Decimal] = Field(default=None, gt=0)
    dispute_note: Optional[str] = Field(default=None, max_length=500)
    notes: Optional[str] = Field(default=None, max_length=500)


class AuctionPaymentRecordRequest(BaseModel):
    amount: Decimal = Field(..., gt=0)
    payment_channel: PaymentChannelLiteral
    reference_code: Optional[str] = Field(default=None, max_length=80)
    is_verified_gateway: bool = False
    notes: Optional[str] = Field(default=None, max_length=500)
    paid_at: Optional[datetime] = None


class AuctionPayoutConfirmRequest(BaseModel):
    amount: Decimal = Field(..., gt=0)
    payment_channel: PaymentChannelLiteral
    payout_reference: Optional[str] = Field(default=None, max_length=80)


class AuctionSettlementPaymentOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    award_id: str
    auction_id: str
    recorded_by_user_id: Optional[str] = None
    recorded_by_name: Optional[str] = None
    amount: Decimal
    payment_channel: str
    reference_code: Optional[str] = None
    is_verified_gateway: bool
    notes: Optional[str] = None
    paid_at: datetime
    created_at: datetime


class AuctionContributorPayoutOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    award_id: str
    auction_id: str
    scrap_pool_id: str
    collector_user_id: str
    collector_name: Optional[str] = None
    contributed_quantity: Decimal
    share_percentage: Decimal
    gross_allocated_amount: Decimal
    paid_amount: Decimal
    outstanding_amount: Decimal
    payout_status: str
    payment_channel: Optional[str] = None
    payout_reference: Optional[str] = None
    confirmed_by_user_id: Optional[str] = None
    paid_at: Optional[datetime] = None
    created_at: datetime
    updated_at: datetime


class AuctionAwardOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    auction_id: str
    winning_bid_id: str
    seller_user_id: str
    seller_name: Optional[str] = None
    recycler_user_id: str
    recycler_name: Optional[str] = None
    facility_name: Optional[str] = None
    awarded_by_user_id: Optional[str] = None
    agreed_amount_total: Decimal
    agreed_rate_per_unit: Decimal
    awarded_quantity: Decimal
    unit: str
    fulfillment_status: str
    measured_weight_kg: Optional[Decimal] = None
    payment_status: str
    total_paid_amount: Decimal
    outstanding_amount: Decimal
    recycler_batch_id: Optional[str] = None
    ledger_synced: bool
    selection_note: Optional[str] = None
    dispute_note: Optional[str] = None
    awarded_at: datetime
    received_at: Optional[datetime] = None
    settled_at: Optional[datetime] = None
    payments: List[AuctionSettlementPaymentOut] = Field(default_factory=list)
    contributor_payouts: List[AuctionContributorPayoutOut] = Field(default_factory=list)


class AuctionAuditEventOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    auction_id: str
    actor_user_id: Optional[str] = None
    actor_name: Optional[str] = None
    event_type: str
    from_status: Optional[str] = None
    to_status: Optional[str] = None
    notes: Optional[str] = None
    created_at: datetime


class ScrapAuctionOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    auction_code: str
    auction_kind: str
    seller_user_id: str
    seller_name: Optional[str] = None
    seller_role: Optional[str] = None
    collector_group_id: Optional[str] = None
    group_name: Optional[str] = None
    scrap_pool_id: Optional[str] = None
    waste_listing_id: Optional[str] = None
    collector_inventory_item_id: Optional[str] = None
    title: str
    description: Optional[str] = None
    material_category: str
    material_grade: Optional[str] = None
    quality: str
    quantity: Decimal
    unit: str
    reserve_price_total: Decimal
    reserve_price_per_unit: Decimal
    city: Optional[str] = None
    area: Optional[str] = None
    allowed_cities: List[str] = Field(default_factory=list)
    image_url: Optional[str] = None
    status: str
    allow_bid_revision: bool
    authorization_confirmed: bool
    lot_locked: bool
    sealed_bids_hidden: bool = True
    bid_count: int = 0
    has_bids: bool = False
    starts_at: datetime
    closes_at: datetime
    closed_at: Optional[datetime] = None
    awarded_at: Optional[datetime] = None
    settled_at: Optional[datetime] = None
    cancelled_at: Optional[datetime] = None
    cancellation_reason: Optional[str] = None
    created_at: datetime
    updated_at: datetime
    my_bid: Optional[AuctionBidOut] = None


class OfferComparisonOut(BaseModel):
    auction_id: str
    auction_code: str
    auction_status: str
    reserve_price_total: Decimal
    quantity: Decimal
    unit: str
    bid_count: int
    has_top_tie: bool
    winner_selected: bool
    bids: List[AuctionBidOut] = Field(default_factory=list)


class ScrapAuctionDetailOut(ScrapAuctionOut):
    bids: List[AuctionBidOut] = Field(default_factory=list)
    my_bid_history: List[AuctionBidHistoryOut] = Field(default_factory=list)
    award: Optional[AuctionAwardOut] = None
    audit_events: List[AuctionAuditEventOut] = Field(default_factory=list)
    has_top_tie: bool = False


class MyAwardsSummaryOut(BaseModel):
    seller_awards: List[AuctionAwardOut] = Field(default_factory=list)
    recycler_awards: List[AuctionAwardOut] = Field(default_factory=list)
    contributor_payouts: List[AuctionContributorPayoutOut] = Field(default_factory=list)
