"""Pydantic schemas for Collector Livelihood & Business Management (Phase 1)."""

from __future__ import annotations

from datetime import date, datetime
from decimal import Decimal
from typing import Dict, List, Literal, Optional

from pydantic import BaseModel, ConfigDict, Field, field_validator

ContactType = Literal["supplier", "buyer", "both"]
AcquisitionSource = Literal["pickup", "direct_purchase", "opening_stock"]
LedgerEntryType = Literal["purchase", "sale"]
PaymentMode = Literal["cash", "upi", "bank_transfer", "credit"]
CashbookKind = Literal["income", "expense"]


def _clean_optional(val: Optional[str]) -> Optional[str]:
    if val is None:
        return None
    cleaned = val.strip()
    return cleaned or None


class CollectorContactCreate(BaseModel):
    """Create a recurring scrap supplier (household/shop) or buyer (mandi/recycler)."""

    name: str = Field(..., min_length=2, max_length=120)
    contact_type: ContactType = "supplier"
    phone: Optional[str] = Field(default=None, max_length=32)
    email: Optional[str] = Field(default=None, max_length=255)
    city: Optional[str] = Field(default=None, max_length=100)
    area: Optional[str] = Field(default=None, max_length=120)
    address: Optional[str] = Field(default=None, max_length=255)
    notes: Optional[str] = Field(default=None, max_length=1000)

    @field_validator("name")
    @classmethod
    def _clean_name(cls, v: str) -> str:
        cleaned = v.strip()
        if len(cleaned) < 2:
            raise ValueError("Contact name must be at least 2 characters.")
        return cleaned

    @field_validator("phone", "email", "city", "area", "address", "notes")
    @classmethod
    def _trim_optional(cls, v: Optional[str]) -> Optional[str]:
        return _clean_optional(v)


class CollectorContactUpdate(BaseModel):
    """Update customer or buyer profile details."""

    name: Optional[str] = Field(default=None, min_length=2, max_length=120)
    contact_type: Optional[ContactType] = None
    phone: Optional[str] = Field(default=None, max_length=32)
    email: Optional[str] = Field(default=None, max_length=255)
    city: Optional[str] = Field(default=None, max_length=100)
    area: Optional[str] = Field(default=None, max_length=120)
    address: Optional[str] = Field(default=None, max_length=255)
    notes: Optional[str] = Field(default=None, max_length=1000)
    is_active: Optional[bool] = None

    @field_validator("name", "phone", "email", "city", "area", "address", "notes")
    @classmethod
    def _trim_optional(cls, v: Optional[str]) -> Optional[str]:
        return _clean_optional(v)


class CollectorContactOut(BaseModel):
    """Contact record enriched with computed Decimal balances and transaction count."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    collector_user_id: str
    name: str
    contact_type: str
    phone: Optional[str] = None
    email: Optional[str] = None
    city: Optional[str] = None
    area: Optional[str] = None
    address: Optional[str] = None
    notes: Optional[str] = None
    linked_user_id: Optional[str] = None
    is_active: bool
    transaction_count: int = 0
    total_purchases_amount: Decimal = Decimal("0.00")
    total_sales_amount: Decimal = Decimal("0.00")
    receivable_balance: Decimal = Decimal("0.00")
    payable_balance: Decimal = Decimal("0.00")
    net_balance: Decimal = Decimal("0.00")
    created_at: datetime
    updated_at: datetime


class CollectorInventoryCreate(BaseModel):
    """Manually add opening stock or direct purchase inventory."""

    material_category: str = Field(..., min_length=2, max_length=64)
    quantity: Decimal = Field(..., gt=Decimal("0"), le=Decimal("100000"))
    unit: str = Field(default="kg", min_length=1, max_length=16)
    acquisition_source: Literal["direct_purchase", "opening_stock"] = "opening_stock"
    contact_id: Optional[str] = Field(default=None, max_length=36)
    rate_per_unit: Optional[Decimal] = Field(default=None, ge=Decimal("0"), le=Decimal("100000"))
    amount_paid: Optional[Decimal] = Field(default=None, ge=Decimal("0"))
    payment_mode: PaymentMode = "cash"
    acquired_at: Optional[datetime] = None
    notes: Optional[str] = Field(default=None, max_length=1000)

    @field_validator("material_category", "unit")
    @classmethod
    def _clean_text(cls, v: str) -> str:
        return v.strip()


class CollectorInventoryOut(BaseModel):
    """Serialized collector stock lot."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    collector_user_id: str
    material_category: str
    unit: str
    initial_quantity: Decimal
    available_quantity: Decimal
    acquisition_source: str
    pickup_id: Optional[str] = None
    contact_id: Optional[str] = None
    contact_name: Optional[str] = None
    acquired_at: datetime
    notes: Optional[str] = None
    created_at: datetime
    updated_at: datetime


class CollectorInventorySummaryItem(BaseModel):
    """Aggregated available stock per material and unit."""

    material_category: str
    unit: str
    available_quantity: Decimal
    initial_quantity: Decimal
    lot_count: int


class CollectorLedgerCreate(BaseModel):
    """Record a scrap purchase or scrap sale with Decimal precision."""

    entry_type: LedgerEntryType
    material_category: str = Field(..., min_length=2, max_length=64)
    quantity: Decimal = Field(..., gt=Decimal("0"), le=Decimal("100000"))
    unit: str = Field(default="kg", min_length=1, max_length=16)
    rate_per_unit: Decimal = Field(..., ge=Decimal("0"), le=Decimal("100000"))
    amount_paid: Optional[Decimal] = Field(default=None, ge=Decimal("0"))
    payment_mode: PaymentMode = "cash"
    contact_id: Optional[str] = Field(default=None, max_length=36)
    inventory_item_id: Optional[str] = Field(default=None, max_length=36)
    entry_date: Optional[date] = None
    notes: Optional[str] = Field(default=None, max_length=1000)

    @field_validator("material_category", "unit")
    @classmethod
    def _clean_text(cls, v: str) -> str:
        return v.strip()


class CollectorLedgerPaymentCreate(BaseModel):
    """Record a partial or full payment settlement on an existing ledger entry."""

    amount: Decimal = Field(..., gt=Decimal("0"), le=Decimal("10000000"))
    payment_mode: PaymentMode = "cash"
    notes: Optional[str] = Field(default=None, max_length=500)


class CollectorLedgerOut(BaseModel):
    """Serialized purchase/sale ledger entry with computed due balance."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    collector_user_id: str
    entry_type: str
    contact_id: Optional[str] = None
    contact_name: Optional[str] = None
    pickup_id: Optional[str] = None
    transaction_id: Optional[str] = None
    inventory_item_id: Optional[str] = None
    material_category: str
    quantity: Decimal
    unit: str
    rate_per_unit: Decimal
    total_amount: Decimal
    amount_paid: Decimal
    balance_due: Decimal
    payment_mode: str
    entry_date: date
    notes: Optional[str] = None
    created_at: datetime
    updated_at: datetime


class CollectorContactDetailOut(BaseModel):
    """Contact profile plus full transaction history."""

    contact: CollectorContactOut
    transactions: List[CollectorLedgerOut] = Field(default_factory=list)


class CollectorCashbookCreate(BaseModel):
    """Record daily operating expense or non-scrap operating income."""

    kind: CashbookKind
    category: str = Field(..., min_length=2, max_length=48)
    amount: Decimal = Field(..., gt=Decimal("0"), le=Decimal("10000000"))
    entry_date: Optional[date] = None
    description: Optional[str] = Field(default=None, max_length=1000)
    contact_id: Optional[str] = Field(default=None, max_length=36)

    @field_validator("category")
    @classmethod
    def _clean_category(cls, v: str) -> str:
        return v.strip().lower()


class CollectorCashbookOut(BaseModel):
    """Serialized daily cashbook entry."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    collector_user_id: str
    kind: str
    category: str
    amount: Decimal
    entry_date: date
    description: Optional[str] = None
    contact_id: Optional[str] = None
    contact_name: Optional[str] = None
    created_at: datetime
    updated_at: datetime


class CollectorTransactionHistoryItem(BaseModel):
    """Unified filterable history row spanning ledger entries and daily cashbook items."""

    id: str
    source_type: Literal["ledger_purchase", "ledger_sale", "cashbook_income", "cashbook_expense"]
    entry_date: date
    material_category: Optional[str] = None
    contact_id: Optional[str] = None
    contact_name: Optional[str] = None
    pickup_id: Optional[str] = None
    transaction_id: Optional[str] = None
    quantity: Optional[Decimal] = None
    unit: Optional[str] = None
    rate_per_unit: Optional[Decimal] = None
    total_amount: Decimal
    amount_paid: Decimal
    balance_due: Decimal
    category_or_mode: str
    notes: Optional[str] = None
    created_at: datetime


class PickupSyncResultOut(BaseModel):
    """Summary of idempotent pickup/transaction synchronization."""

    inventory_lots_created: int = 0
    ledger_entries_created: int = 0
    ledger_entries_updated: int = 0


class CollectorDashboardOut(BaseModel):
    """Honest, PostgreSQL-backed Collector Business Dashboard summary."""

    collected_quantity_kg: Decimal
    sold_quantity_kg: Decimal
    available_inventory_kg: Decimal
    sales_revenue_inr: Decimal
    other_income_inr: Decimal
    total_revenue_inr: Decimal
    purchase_cost_inr: Decimal
    operating_expenses_inr: Decimal
    total_expenses_inr: Decimal
    net_profit_inr: Decimal
    receivable_balance_inr: Decimal
    payable_balance_inr: Decimal
    contacts_count: int
    inventory_lots_count: int
    ledger_entries_count: int
    cashbook_entries_count: int
    sync_summary: PickupSyncResultOut
    inventory_by_material: List[CollectorInventorySummaryItem] = Field(default_factory=list)
    expense_by_category: Dict[str, Decimal] = Field(default_factory=dict)
    recent_transactions: List[CollectorTransactionHistoryItem] = Field(default_factory=list)
