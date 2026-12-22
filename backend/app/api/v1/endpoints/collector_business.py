"""Collector Livelihood & Business Management API endpoints (Phase 1)."""

from __future__ import annotations

from datetime import date
from typing import List, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session

from app.core.security import require_roles
from app.db.session import get_db
from app.models.collector_business import CollectorInventoryItem
from app.models.user import User, UserRole
from app.schemas.collector_business import (
    CollectorCashbookCreate,
    CollectorCashbookOut,
    CollectorContactCreate,
    CollectorContactDetailOut,
    CollectorContactOut,
    CollectorContactUpdate,
    CollectorDashboardOut,
    CollectorInventoryCreate,
    CollectorInventoryOut,
    CollectorLedgerCreate,
    CollectorLedgerOut,
    CollectorLedgerPaymentCreate,
    CollectorTransactionHistoryItem,
    PickupSyncResultOut,
)
from app.schemas.voice_sync import VoiceSyncBatchRequest, VoiceSyncBatchResponse
from app.services.collector_business_service import (
    _serialize_inventory,
    build_collector_dashboard,
    create_cashbook_entry,
    create_contact,
    create_inventory_item,
    create_ledger_entry,
    list_contacts_with_balances,
    query_cashbook_entries,
    query_ledger_entries,
    query_unified_history,
    record_ledger_payment,
    sync_collector_pickups,
    update_contact,
)
from app.services.voice_sync_service import sync_voice_operations

router = APIRouter()

_COLLECTOR_ROLES = require_roles(UserRole.kabadiwala.value, UserRole.admin.value)


@router.get("/dashboard", response_model=CollectorDashboardOut)
def get_collector_business_dashboard(
    auto_sync: bool = Query(default=True),
    current_user: User = Depends(_COLLECTOR_ROLES),
    db: Session = Depends(get_db),
) -> CollectorDashboardOut:
    """Returns verified Collector Business metrics, stock breakdown, and recent activity."""
    return build_collector_dashboard(db, current_user.id, auto_sync=auto_sync)


@router.post("/sync-pickups", response_model=PickupSyncResultOut)
def trigger_pickup_sync(
    current_user: User = Depends(_COLLECTOR_ROLES),
    db: Session = Depends(get_db),
) -> PickupSyncResultOut:
    """Idempotently imports collected/completed platform pickups into inventory & ledger."""
    return sync_collector_pickups(db, current_user.id)


@router.get("/contacts", response_model=List[CollectorContactOut])
def list_contacts(
    contact_type: Optional[str] = Query(default=None),
    q: Optional[str] = Query(default=None),
    current_user: User = Depends(_COLLECTOR_ROLES),
    db: Session = Depends(get_db),
) -> List[CollectorContactOut]:
    """Lists collector customers & buyers with computed outstanding balances."""
    return list_contacts_with_balances(
        db, current_user.id, contact_type=contact_type, q=q
    )


@router.post(
    "/contacts",
    response_model=CollectorContactOut,
    status_code=status.HTTP_201_CREATED,
)
def add_contact(
    payload: CollectorContactCreate,
    current_user: User = Depends(_COLLECTOR_ROLES),
    db: Session = Depends(get_db),
) -> CollectorContactOut:
    """Creates a new customer or buyer contact owned by the collector."""
    return create_contact(db, current_user.id, payload)


@router.patch("/contacts/{contact_id}", response_model=CollectorContactOut)
def patch_contact(
    contact_id: str,
    payload: CollectorContactUpdate,
    current_user: User = Depends(_COLLECTOR_ROLES),
    db: Session = Depends(get_db),
) -> CollectorContactOut:
    """Updates an owned customer/buyer contact."""
    return update_contact(db, current_user.id, contact_id, payload)


@router.get(
    "/contacts/{contact_id}/transactions",
    response_model=CollectorContactDetailOut,
)
def get_contact_transactions(
    contact_id: str,
    current_user: User = Depends(_COLLECTOR_ROLES),
    db: Session = Depends(get_db),
) -> CollectorContactDetailOut:
    """Returns contact summary, computed balance, and linked ledger transactions."""
    contacts = list_contacts_with_balances(db, current_user.id)
    contact = next((c for c in contacts if c.id == contact_id), None)
    if contact is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Customer/buyer contact not found.",
        )
    txs = query_ledger_entries(db, current_user.id, contact_id=contact_id, limit=200)
    return CollectorContactDetailOut(contact=contact, transactions=txs)


@router.get("/inventory", response_model=List[CollectorInventoryOut])
def list_inventory(
    material: Optional[str] = Query(default=None),
    available_only: bool = Query(default=False),
    current_user: User = Depends(_COLLECTOR_ROLES),
    db: Session = Depends(get_db),
) -> List[CollectorInventoryOut]:
    """Lists collector-owned inventory stock lots."""
    query = db.query(CollectorInventoryItem).filter(
        CollectorInventoryItem.collector_user_id == current_user.id
    )
    if material and material.strip():
        query = query.filter(
            CollectorInventoryItem.material_category.ilike(f"%{material.strip()}%")
        )
    if available_only:
        query = query.filter(CollectorInventoryItem.available_quantity > 0)
    rows = query.order_by(CollectorInventoryItem.acquired_at.desc()).all()
    return [_serialize_inventory(r) for r in rows]


@router.post(
    "/inventory",
    response_model=CollectorInventoryOut,
    status_code=status.HTTP_201_CREATED,
)
def add_inventory(
    payload: CollectorInventoryCreate,
    current_user: User = Depends(_COLLECTOR_ROLES),
    db: Session = Depends(get_db),
) -> CollectorInventoryOut:
    """Adds opening stock or a direct purchase lot into collector inventory."""
    return create_inventory_item(db, current_user.id, payload)


@router.get("/ledger", response_model=List[CollectorLedgerOut])
def list_ledger(
    entry_type: Optional[str] = Query(default=None),
    material: Optional[str] = Query(default=None),
    contact_id: Optional[str] = Query(default=None),
    start_date: Optional[date] = Query(default=None),
    end_date: Optional[date] = Query(default=None),
    outstanding_only: bool = Query(default=False),
    limit: int = Query(default=100, ge=1, le=500),
    current_user: User = Depends(_COLLECTOR_ROLES),
    db: Session = Depends(get_db),
) -> List[CollectorLedgerOut]:
    """Lists filterable purchase and sale ledger entries."""
    return query_ledger_entries(
        db,
        current_user.id,
        entry_type=entry_type,
        material=material,
        contact_id=contact_id,
        start_date=start_date,
        end_date=end_date,
        outstanding_only=outstanding_only,
        limit=limit,
    )


@router.post(
    "/ledger",
    response_model=CollectorLedgerOut,
    status_code=status.HTTP_201_CREATED,
)
def add_ledger_entry(
    payload: CollectorLedgerCreate,
    current_user: User = Depends(_COLLECTOR_ROLES),
    db: Session = Depends(get_db),
) -> CollectorLedgerOut:
    """Records a purchase (adds stock) or sale (atomically deducts stock)."""
    return create_ledger_entry(db, current_user.id, payload)


@router.post(
    "/ledger/{entry_id}/payments",
    response_model=CollectorLedgerOut,
)
def settle_ledger_payment(
    entry_id: str,
    payload: CollectorLedgerPaymentCreate,
    current_user: User = Depends(_COLLECTOR_ROLES),
    db: Session = Depends(get_db),
) -> CollectorLedgerOut:
    """Records a partial or final settlement payment against an unpaid ledger entry."""
    return record_ledger_payment(db, current_user.id, entry_id, payload)


@router.get("/cashbook", response_model=List[CollectorCashbookOut])
def list_cashbook(
    kind: Optional[str] = Query(default=None),
    category: Optional[str] = Query(default=None),
    start_date: Optional[date] = Query(default=None),
    end_date: Optional[date] = Query(default=None),
    limit: int = Query(default=100, ge=1, le=500),
    current_user: User = Depends(_COLLECTOR_ROLES),
    db: Session = Depends(get_db),
) -> List[CollectorCashbookOut]:
    """Lists daily operating income and expense entries."""
    return query_cashbook_entries(
        db,
        current_user.id,
        kind=kind,
        category=category,
        start_date=start_date,
        end_date=end_date,
        limit=limit,
    )


@router.post(
    "/cashbook",
    response_model=CollectorCashbookOut,
    status_code=status.HTTP_201_CREATED,
)
def add_cashbook_entry(
    payload: CollectorCashbookCreate,
    current_user: User = Depends(_COLLECTOR_ROLES),
    db: Session = Depends(get_db),
) -> CollectorCashbookOut:
    """Records a daily operating expense or non-scrap income item."""
    return create_cashbook_entry(db, current_user.id, payload)


@router.get("/transactions", response_model=List[CollectorTransactionHistoryItem])
def list_unified_transactions(
    start_date: Optional[date] = Query(default=None),
    end_date: Optional[date] = Query(default=None),
    material: Optional[str] = Query(default=None),
    contact_id: Optional[str] = Query(default=None),
    source_type: Optional[str] = Query(default=None),
    limit: int = Query(default=100, ge=1, le=500),
    current_user: User = Depends(_COLLECTOR_ROLES),
    db: Session = Depends(get_db),
) -> List[CollectorTransactionHistoryItem]:
    """Unified filterable transaction history across ledger and cashbook entries."""
    return query_unified_history(
        db,
        current_user.id,
        start_date=start_date,
        end_date=end_date,
        material=material,
        contact_id=contact_id,
        source_type=source_type,
        limit=limit,
    )


@router.post("/voice-sync", response_model=VoiceSyncBatchResponse)
def sync_offline_voice_operations(
    payload: VoiceSyncBatchRequest,
    current_user: User = Depends(_COLLECTOR_ROLES),
    db: Session = Depends(get_db),
) -> VoiceSyncBatchResponse:
    """Idempotently synchronizes locally queued offline voice operations in chronological order."""
    return sync_voice_operations(db, current_user.id, payload)
