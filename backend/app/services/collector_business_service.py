"""Business logic and exact Decimal accounting for Collector Business Management."""

from __future__ import annotations

from collections import defaultdict
from datetime import date, datetime, timezone
from decimal import Decimal, ROUND_HALF_UP
from typing import Dict, List, Optional, Tuple

from fastapi import HTTPException, status
from sqlalchemy import func
from sqlalchemy.orm import Session

from app.db.session import with_row_lock
from app.models.collector_business import (
    CollectorCashbookEntry,
    CollectorContact,
    CollectorInventoryItem,
    CollectorLedgerEntry,
)
from app.models.pickup import PickupRequest, PickupStatus, TransactionRecord
from app.models.user import AuditLog, User
from app.schemas.collector_business import (
    CollectorCashbookCreate,
    CollectorCashbookOut,
    CollectorContactCreate,
    CollectorContactOut,
    CollectorContactUpdate,
    CollectorDashboardOut,
    CollectorInventoryCreate,
    CollectorInventoryOut,
    CollectorInventorySummaryItem,
    CollectorLedgerCreate,
    CollectorLedgerOut,
    CollectorLedgerPaymentCreate,
    CollectorTransactionHistoryItem,
    PickupSyncResultOut,
)

MONEY_QUANT = Decimal("0.01")
QTY_QUANT = Decimal("0.001")
ZERO_MONEY = Decimal("0.00")
ZERO_QTY = Decimal("0.000")


def quantize_money(value: Decimal | float | int | str) -> Decimal:
    return Decimal(str(value)).quantize(MONEY_QUANT, rounding=ROUND_HALF_UP)


def quantize_qty(value: Decimal | float | int | str) -> Decimal:
    return Decimal(str(value)).quantize(QTY_QUANT, rounding=ROUND_HALF_UP)


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _normalize_material(raw: str) -> str:
    return " ".join(raw.strip().split())


def _require_owned_contact(
    db: Session, collector_user_id: str, contact_id: str
) -> CollectorContact:
    contact = (
        db.query(CollectorContact)
        .filter(
            CollectorContact.id == contact_id,
            CollectorContact.collector_user_id == collector_user_id,
        )
        .first()
    )
    if contact is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Customer/buyer contact not found.",
        )
    return contact


def _get_or_create_household_contact(
    db: Session, collector_user_id: str, household_id: str
) -> Optional[CollectorContact]:
    existing = (
        db.query(CollectorContact)
        .filter(
            CollectorContact.collector_user_id == collector_user_id,
            CollectorContact.linked_user_id == household_id,
        )
        .first()
    )
    if existing is not None:
        return existing

    household = db.query(User).filter(User.id == household_id).first()
    if household is None:
        return None

    contact = CollectorContact(
        collector_user_id=collector_user_id,
        name=household.full_name,
        contact_type="supplier",
        phone=household.phone,
        email=household.email,
        city=household.city,
        area=household.area,
        linked_user_id=household.id,
        notes="Auto-linked from platform pickup.",
    )
    db.add(contact)
    db.flush()
    return contact


def sync_collector_pickups(db: Session, collector_user_id: str) -> PickupSyncResultOut:
    """Idempotently syncs verified collected/completed pickups and transactions without double-counting."""
    pickups = (
        db.query(PickupRequest)
        .filter(
            PickupRequest.kabadiwala_id == collector_user_id,
            PickupRequest.status.in_(
                [PickupStatus.collected.value, PickupStatus.completed.value]
            ),
            PickupRequest.actual_weight_kg.isnot(None),
        )
        .order_by(PickupRequest.created_at.asc())
        .all()
    )

    lots_created = 0
    ledger_created = 0
    ledger_updated = 0

    for pickup in pickups:
        weight = quantize_qty(pickup.actual_weight_kg or 0)
        if weight <= ZERO_QTY:
            continue

        contact = _get_or_create_household_contact(
            db, collector_user_id, pickup.household_id
        )
        material_name = (
            pickup.listing.category
            if pickup.listing and pickup.listing.category
            else (pickup.transaction.material_category if pickup.transaction else "Mixed")
        )
        acquired_ts = pickup.collected_at or pickup.completed_at or pickup.updated_at

        inv = (
            db.query(CollectorInventoryItem)
            .filter(CollectorInventoryItem.pickup_id == pickup.id)
            .first()
        )
        if inv is None:
            inv = CollectorInventoryItem(
                collector_user_id=collector_user_id,
                material_category=_normalize_material(material_name),
                unit="kg",
                initial_quantity=weight,
                available_quantity=weight,
                acquisition_source="pickup",
                pickup_id=pickup.id,
                contact_id=contact.id if contact else None,
                acquired_at=acquired_ts,
                notes=f"Synced from pickup {pickup.id[:8]}",
            )
            db.add(inv)
            db.flush()
            lots_created += 1

        tx: Optional[TransactionRecord] = pickup.transaction
        if tx is not None:
            tx_total = quantize_money(tx.total_amount_inr)
            tx_rate = quantize_money(tx.rate_per_kg)
            tx_qty = quantize_qty(tx.verified_weight_kg)
            expected_paid = (
                tx_total
                if (
                    tx.payment_status == "confirmed"
                    or pickup.status == PickupStatus.completed.value
                )
                else ZERO_MONEY
            )

            existing_entry = (
                db.query(CollectorLedgerEntry)
                .filter(CollectorLedgerEntry.transaction_id == tx.id)
                .first()
            )
            if existing_entry is None:
                entry = CollectorLedgerEntry(
                    collector_user_id=collector_user_id,
                    entry_type="purchase",
                    contact_id=contact.id if contact else None,
                    pickup_id=pickup.id,
                    transaction_id=tx.id,
                    inventory_item_id=inv.id,
                    material_category=_normalize_material(tx.material_category),
                    quantity=tx_qty,
                    unit="kg",
                    rate_per_unit=tx_rate,
                    total_amount=tx_total,
                    amount_paid=expected_paid,
                    payment_mode="cash" if expected_paid > ZERO_MONEY else "credit",
                    entry_date=(tx.created_at or acquired_ts).date(),
                    notes=f"Platform pickup settlement ({tx.reference_code or tx.id[:8]})",
                )
                db.add(entry)
                ledger_created += 1
            elif (
                expected_paid > quantize_money(existing_entry.amount_paid)
                and existing_entry.collector_user_id == collector_user_id
            ):
                existing_entry.amount_paid = expected_paid
                if existing_entry.payment_mode == "credit":
                    existing_entry.payment_mode = "cash"
                ledger_updated += 1

    if lots_created or ledger_created or ledger_updated:
        db.commit()

    return PickupSyncResultOut(
        inventory_lots_created=lots_created,
        ledger_entries_created=ledger_created,
        ledger_entries_updated=ledger_updated,
    )


def _serialize_ledger(entry: CollectorLedgerEntry) -> CollectorLedgerOut:
    total = quantize_money(entry.total_amount)
    paid = quantize_money(entry.amount_paid)
    return CollectorLedgerOut(
        id=entry.id,
        collector_user_id=entry.collector_user_id,
        entry_type=entry.entry_type,
        contact_id=entry.contact_id,
        contact_name=entry.contact.name if entry.contact else None,
        pickup_id=entry.pickup_id,
        transaction_id=entry.transaction_id,
        inventory_item_id=entry.inventory_item_id,
        material_category=entry.material_category,
        quantity=quantize_qty(entry.quantity),
        unit=entry.unit,
        rate_per_unit=quantize_money(entry.rate_per_unit),
        total_amount=total,
        amount_paid=paid,
        balance_due=quantize_money(total - paid),
        payment_mode=entry.payment_mode,
        entry_date=entry.entry_date,
        notes=entry.notes,
        created_at=entry.created_at,
        updated_at=entry.updated_at,
    )


def _serialize_inventory(item: CollectorInventoryItem) -> CollectorInventoryOut:
    return CollectorInventoryOut(
        id=item.id,
        collector_user_id=item.collector_user_id,
        material_category=item.material_category,
        unit=item.unit,
        initial_quantity=quantize_qty(item.initial_quantity),
        available_quantity=quantize_qty(item.available_quantity),
        acquisition_source=item.acquisition_source,
        pickup_id=item.pickup_id,
        contact_id=item.contact_id,
        contact_name=item.contact.name if item.contact else None,
        acquired_at=item.acquired_at,
        notes=item.notes,
        created_at=item.created_at,
        updated_at=item.updated_at,
    )


def _serialize_cashbook(entry: CollectorCashbookEntry) -> CollectorCashbookOut:
    return CollectorCashbookOut(
        id=entry.id,
        collector_user_id=entry.collector_user_id,
        kind=entry.kind,
        category=entry.category,
        amount=quantize_money(entry.amount),
        entry_date=entry.entry_date,
        description=entry.description,
        contact_id=entry.contact_id,
        contact_name=entry.contact.name if entry.contact else None,
        created_at=entry.created_at,
        updated_at=entry.updated_at,
    )


def list_contacts_with_balances(
    db: Session,
    collector_user_id: str,
    *,
    contact_type: Optional[str] = None,
    q: Optional[str] = None,
) -> List[CollectorContactOut]:
    query = db.query(CollectorContact).filter(
        CollectorContact.collector_user_id == collector_user_id
    )
    if contact_type:
        query = query.filter(CollectorContact.contact_type == contact_type.strip().lower())
    if q and q.strip():
        pat = f"%{q.strip()}%"
        query = query.filter(
            CollectorContact.name.ilike(pat) | CollectorContact.phone.ilike(pat)
        )
    contacts = query.order_by(CollectorContact.name.asc()).all()

    ledger_rows = (
        db.query(CollectorLedgerEntry)
        .filter(
            CollectorLedgerEntry.collector_user_id == collector_user_id,
            CollectorLedgerEntry.contact_id.isnot(None),
        )
        .all()
    )
    agg: Dict[str, Dict[str, Decimal | int]] = {}
    for row in ledger_rows:
        cid = row.contact_id
        if not cid:
            continue
        bucket = agg.setdefault(
            cid,
            {
                "count": 0,
                "purchases": ZERO_MONEY,
                "sales": ZERO_MONEY,
                "receivable": ZERO_MONEY,
                "payable": ZERO_MONEY,
            },
        )
        bucket["count"] = int(bucket["count"]) + 1
        total = quantize_money(row.total_amount)
        paid = quantize_money(row.amount_paid)
        due = quantize_money(total - paid)
        if row.entry_type == "sale":
            bucket["sales"] = quantize_money(Decimal(bucket["sales"]) + total)
            bucket["receivable"] = quantize_money(Decimal(bucket["receivable"]) + due)
        else:
            bucket["purchases"] = quantize_money(Decimal(bucket["purchases"]) + total)
            bucket["payable"] = quantize_money(Decimal(bucket["payable"]) + due)

    result: List[CollectorContactOut] = []
    for c in contacts:
        stats = agg.get(c.id)
        purchases = Decimal(stats["purchases"]) if stats else ZERO_MONEY
        sales = Decimal(stats["sales"]) if stats else ZERO_MONEY
        receivable = Decimal(stats["receivable"]) if stats else ZERO_MONEY
        payable = Decimal(stats["payable"]) if stats else ZERO_MONEY
        result.append(
            CollectorContactOut(
                id=c.id,
                collector_user_id=c.collector_user_id,
                name=c.name,
                contact_type=c.contact_type,
                phone=c.phone,
                email=c.email,
                city=c.city,
                area=c.area,
                address=c.address,
                notes=c.notes,
                linked_user_id=c.linked_user_id,
                is_active=c.is_active,
                transaction_count=int(stats["count"]) if stats else 0,
                total_purchases_amount=purchases,
                total_sales_amount=sales,
                receivable_balance=receivable,
                payable_balance=payable,
                net_balance=quantize_money(receivable - payable),
                created_at=c.created_at,
                updated_at=c.updated_at,
            )
        )
    return result


def create_contact(
    db: Session, collector_user_id: str, payload: CollectorContactCreate
) -> CollectorContactOut:
    contact = CollectorContact(
        collector_user_id=collector_user_id,
        name=payload.name,
        contact_type=payload.contact_type,
        phone=payload.phone,
        email=payload.email,
        city=payload.city,
        area=payload.area,
        address=payload.address,
        notes=payload.notes,
    )
    db.add(contact)
    db.flush()
    db.add(
        AuditLog(
            actor_user_id=collector_user_id,
            action="collector.contact_created",
            resource_type="collector_contact",
            resource_id=contact.id,
            detail=f"type={contact.contact_type}",
        )
    )
    db.commit()
    db.refresh(contact)
    return next(
        c
        for c in list_contacts_with_balances(db, collector_user_id)
        if c.id == contact.id
    )


def update_contact(
    db: Session,
    collector_user_id: str,
    contact_id: str,
    payload: CollectorContactUpdate,
) -> CollectorContactOut:
    contact = _require_owned_contact(db, collector_user_id, contact_id)
    for field in ("name", "contact_type", "phone", "email", "city", "area", "address", "notes", "is_active"):
        val = getattr(payload, field)
        if val is not None:
            setattr(contact, field, val)
    db.add(
        AuditLog(
            actor_user_id=collector_user_id,
            action="collector.contact_updated",
            resource_type="collector_contact",
            resource_id=contact.id,
        )
    )
    db.commit()
    return next(
        c
        for c in list_contacts_with_balances(db, collector_user_id)
        if c.id == contact.id
    )


def create_inventory_item(
    db: Session,
    collector_user_id: str,
    payload: CollectorInventoryCreate,
    *,
    commit: bool = True,
) -> CollectorInventoryOut:
    if payload.contact_id:
        _require_owned_contact(db, collector_user_id, payload.contact_id)

    qty = quantize_qty(payload.quantity)
    material = _normalize_material(payload.material_category)
    unit = payload.unit.strip().lower()
    acquired_at = payload.acquired_at or _utcnow()

    item = CollectorInventoryItem(
        collector_user_id=collector_user_id,
        material_category=material,
        unit=unit,
        initial_quantity=qty,
        available_quantity=qty,
        acquisition_source=payload.acquisition_source,
        contact_id=payload.contact_id,
        acquired_at=acquired_at,
        notes=payload.notes,
    )
    db.add(item)
    db.flush()

    if payload.acquisition_source == "direct_purchase" and payload.rate_per_unit is not None:
        rate = quantize_money(payload.rate_per_unit)
        total = quantize_money(qty * rate)
        paid = (
            quantize_money(payload.amount_paid)
            if payload.amount_paid is not None
            else (ZERO_MONEY if payload.payment_mode == "credit" else total)
        )
        if paid > total:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="amount_paid cannot exceed computed total_amount.",
            )
        db.add(
            CollectorLedgerEntry(
                collector_user_id=collector_user_id,
                entry_type="purchase",
                contact_id=payload.contact_id,
                inventory_item_id=item.id,
                material_category=material,
                quantity=qty,
                unit=unit,
                rate_per_unit=rate,
                total_amount=total,
                amount_paid=paid,
                payment_mode=payload.payment_mode,
                entry_date=acquired_at.date(),
                notes=payload.notes or "Direct scrap purchase",
            )
        )

    db.add(
        AuditLog(
            actor_user_id=collector_user_id,
            action="collector.inventory_added",
            resource_type="collector_inventory_item",
            resource_id=item.id,
            detail=f"material={material};qty={qty}{unit}",
        )
    )
    if commit:
        db.commit()
    else:
        db.flush()
    db.refresh(item)
    return _serialize_inventory(item)


def _deduct_inventory_for_sale(
    db: Session,
    *,
    collector_user_id: str,
    material: str,
    unit: str,
    qty_needed: Decimal,
    specific_item_id: Optional[str],
) -> Optional[str]:
    """Atomically deducts available collector stock using row locking (FIFO when lot unspecified)."""
    if specific_item_id:
        lot = with_row_lock(
            db.query(CollectorInventoryItem).filter(
                CollectorInventoryItem.id == specific_item_id,
                CollectorInventoryItem.collector_user_id == collector_user_id,
            ),
            db,
        ).first()
        if lot is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Referenced inventory item not found.",
            )
        if lot.material_category.lower() != material.lower() or lot.unit.lower() != unit.lower():
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Sale material/unit does not match the selected inventory lot.",
            )
        avail = quantize_qty(lot.available_quantity)
        if avail < qty_needed:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Insufficient inventory in selected lot (available: {avail} {unit}).",
            )
        lot.available_quantity = quantize_qty(avail - qty_needed)
        return lot.id

    lots = with_row_lock(
        db.query(CollectorInventoryItem)
        .filter(
            CollectorInventoryItem.collector_user_id == collector_user_id,
            func.lower(CollectorInventoryItem.material_category) == material.lower(),
            func.lower(CollectorInventoryItem.unit) == unit.lower(),
            CollectorInventoryItem.available_quantity > 0,
        )
        .order_by(CollectorInventoryItem.acquired_at.asc()),
        db,
    ).all()

    total_available = sum((quantize_qty(l.available_quantity) for l in lots), ZERO_QTY)
    if total_available < qty_needed:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=(
                f"Insufficient '{material}' inventory for sale "
                f"(requested {qty_needed} {unit}, available {total_available} {unit})."
            ),
        )

    remaining = qty_needed
    primary_lot_id: Optional[str] = None
    for lot in lots:
        if remaining <= ZERO_QTY:
            break
        if primary_lot_id is None:
            primary_lot_id = lot.id
        avail = quantize_qty(lot.available_quantity)
        take = min(avail, remaining)
        lot.available_quantity = quantize_qty(avail - take)
        remaining = quantize_qty(remaining - take)
    return primary_lot_id


def create_ledger_entry(
    db: Session,
    collector_user_id: str,
    payload: CollectorLedgerCreate,
    *,
    commit: bool = True,
) -> CollectorLedgerOut:
    if payload.contact_id:
        _require_owned_contact(db, collector_user_id, payload.contact_id)

    qty = quantize_qty(payload.quantity)
    rate = quantize_money(payload.rate_per_unit)
    total = quantize_money(qty * rate)
    paid = (
        quantize_money(payload.amount_paid)
        if payload.amount_paid is not None
        else (ZERO_MONEY if payload.payment_mode == "credit" else total)
    )
    if paid > total:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"amount_paid ({paid}) cannot exceed total_amount ({total}).",
        )

    material = _normalize_material(payload.material_category)
    unit = payload.unit.strip().lower()
    entry_date = payload.entry_date or _utcnow().date()

    inventory_item_id = payload.inventory_item_id
    if payload.entry_type == "sale":
        inventory_item_id = _deduct_inventory_for_sale(
            db,
            collector_user_id=collector_user_id,
            material=material,
            unit=unit,
            qty_needed=qty,
            specific_item_id=payload.inventory_item_id,
        )
    else:
        inv = CollectorInventoryItem(
            collector_user_id=collector_user_id,
            material_category=material,
            unit=unit,
            initial_quantity=qty,
            available_quantity=qty,
            acquisition_source="direct_purchase",
            contact_id=payload.contact_id,
            acquired_at=_utcnow(),
            notes=payload.notes or "Direct purchase ledger entry",
        )
        db.add(inv)
        db.flush()
        inventory_item_id = inv.id

    entry = CollectorLedgerEntry(
        collector_user_id=collector_user_id,
        entry_type=payload.entry_type,
        contact_id=payload.contact_id,
        inventory_item_id=inventory_item_id,
        material_category=material,
        quantity=qty,
        unit=unit,
        rate_per_unit=rate,
        total_amount=total,
        amount_paid=paid,
        payment_mode=payload.payment_mode,
        entry_date=entry_date,
        notes=payload.notes,
    )
    db.add(entry)
    db.flush()
    db.add(
        AuditLog(
            actor_user_id=collector_user_id,
            action=f"collector.ledger_{payload.entry_type}",
            resource_type="collector_ledger_entry",
            resource_id=entry.id,
            detail=f"material={material};qty={qty}{unit};total={total};paid={paid}",
        )
    )
    if commit:
        db.commit()
    else:
        db.flush()
    db.refresh(entry)
    return _serialize_ledger(entry)


def record_ledger_payment(
    db: Session,
    collector_user_id: str,
    entry_id: str,
    payload: CollectorLedgerPaymentCreate,
    *,
    commit: bool = True,
) -> CollectorLedgerOut:
    entry = with_row_lock(
        db.query(CollectorLedgerEntry).filter(
            CollectorLedgerEntry.id == entry_id,
            CollectorLedgerEntry.collector_user_id == collector_user_id,
        ),
        db,
    ).first()
    if entry is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Ledger entry not found.",
        )

    total = quantize_money(entry.total_amount)
    paid = quantize_money(entry.amount_paid)
    remaining = quantize_money(total - paid)
    if remaining <= ZERO_MONEY:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="This ledger entry is already fully settled.",
        )

    payment_amt = quantize_money(payload.amount)
    if payment_amt > remaining:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Payment ({payment_amt}) exceeds remaining balance ({remaining}).",
        )

    entry.amount_paid = quantize_money(paid + payment_amt)
    if entry.payment_mode == "credit":
        entry.payment_mode = payload.payment_mode
    if payload.notes:
        entry.notes = (
            f"{entry.notes} | Payment: {payload.notes}"
            if entry.notes
            else f"Payment: {payload.notes}"
        )

    db.add(
        AuditLog(
            actor_user_id=collector_user_id,
            action="collector.ledger_payment_recorded",
            resource_type="collector_ledger_entry",
            resource_id=entry.id,
            detail=f"amount={payment_amt};new_paid={entry.amount_paid}",
        )
    )
    if commit:
        db.commit()
    else:
        db.flush()
    db.refresh(entry)
    return _serialize_ledger(entry)


def create_cashbook_entry(
    db: Session,
    collector_user_id: str,
    payload: CollectorCashbookCreate,
    *,
    commit: bool = True,
) -> CollectorCashbookOut:
    if payload.kind == "income" and payload.category in {"scrap_sale", "sale"}:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Record scrap sales in the Collection & Sales Ledger to avoid double-counting revenue.",
        )
    if payload.contact_id:
        _require_owned_contact(db, collector_user_id, payload.contact_id)

    entry = CollectorCashbookEntry(
        collector_user_id=collector_user_id,
        kind=payload.kind,
        category=payload.category,
        amount=quantize_money(payload.amount),
        entry_date=payload.entry_date or _utcnow().date(),
        description=payload.description,
        contact_id=payload.contact_id,
    )
    db.add(entry)
    db.flush()
    db.add(
        AuditLog(
            actor_user_id=collector_user_id,
            action=f"collector.cashbook_{payload.kind}",
            resource_type="collector_cashbook_entry",
            resource_id=entry.id,
            detail=f"category={entry.category};amount={entry.amount}",
        )
    )
    if commit:
        db.commit()
    else:
        db.flush()
    db.refresh(entry)
    return _serialize_cashbook(entry)


def query_ledger_entries(
    db: Session,
    collector_user_id: str,
    *,
    entry_type: Optional[str] = None,
    material: Optional[str] = None,
    contact_id: Optional[str] = None,
    start_date: Optional[date] = None,
    end_date: Optional[date] = None,
    outstanding_only: bool = False,
    limit: int = 100,
) -> List[CollectorLedgerOut]:
    query = db.query(CollectorLedgerEntry).filter(
        CollectorLedgerEntry.collector_user_id == collector_user_id
    )
    if entry_type:
        query = query.filter(CollectorLedgerEntry.entry_type == entry_type.strip().lower())
    if material and material.strip():
        query = query.filter(
            CollectorLedgerEntry.material_category.ilike(f"%{material.strip()}%")
        )
    if contact_id:
        query = query.filter(CollectorLedgerEntry.contact_id == contact_id)
    if start_date:
        query = query.filter(CollectorLedgerEntry.entry_date >= start_date)
    if end_date:
        query = query.filter(CollectorLedgerEntry.entry_date <= end_date)
    if outstanding_only:
        query = query.filter(
            CollectorLedgerEntry.amount_paid < CollectorLedgerEntry.total_amount
        )

    rows = (
        query.order_by(
            CollectorLedgerEntry.entry_date.desc(),
            CollectorLedgerEntry.created_at.desc(),
        )
        .limit(limit)
        .all()
    )
    return [_serialize_ledger(r) for r in rows]


def query_cashbook_entries(
    db: Session,
    collector_user_id: str,
    *,
    kind: Optional[str] = None,
    category: Optional[str] = None,
    start_date: Optional[date] = None,
    end_date: Optional[date] = None,
    limit: int = 100,
) -> List[CollectorCashbookOut]:
    query = db.query(CollectorCashbookEntry).filter(
        CollectorCashbookEntry.collector_user_id == collector_user_id
    )
    if kind:
        query = query.filter(CollectorCashbookEntry.kind == kind.strip().lower())
    if category and category.strip():
        query = query.filter(
            CollectorCashbookEntry.category.ilike(f"%{category.strip()}%")
        )
    if start_date:
        query = query.filter(CollectorCashbookEntry.entry_date >= start_date)
    if end_date:
        query = query.filter(CollectorCashbookEntry.entry_date <= end_date)

    rows = (
        query.order_by(
            CollectorCashbookEntry.entry_date.desc(),
            CollectorCashbookEntry.created_at.desc(),
        )
        .limit(limit)
        .all()
    )
    return [_serialize_cashbook(r) for r in rows]


def query_unified_history(
    db: Session,
    collector_user_id: str,
    *,
    start_date: Optional[date] = None,
    end_date: Optional[date] = None,
    material: Optional[str] = None,
    contact_id: Optional[str] = None,
    source_type: Optional[str] = None,
    limit: int = 100,
) -> List[CollectorTransactionHistoryItem]:
    items: List[CollectorTransactionHistoryItem] = []

    include_ledger = source_type in (None, "ledger_purchase", "ledger_sale")
    include_cashbook = (
        not material
        and not contact_id
        and source_type in (None, "cashbook_income", "cashbook_expense")
    )

    if include_ledger:
        entry_type_filter = None
        if source_type == "ledger_purchase":
            entry_type_filter = "purchase"
        elif source_type == "ledger_sale":
            entry_type_filter = "sale"

        ledger_rows = query_ledger_entries(
            db,
            collector_user_id,
            entry_type=entry_type_filter,
            material=material,
            contact_id=contact_id,
            start_date=start_date,
            end_date=end_date,
            limit=limit,
        )
        for row in ledger_rows:
            items.append(
                CollectorTransactionHistoryItem(
                    id=row.id,
                    source_type=(
                        "ledger_sale" if row.entry_type == "sale" else "ledger_purchase"
                    ),
                    entry_date=row.entry_date,
                    material_category=row.material_category,
                    contact_id=row.contact_id,
                    contact_name=row.contact_name,
                    pickup_id=row.pickup_id,
                    transaction_id=row.transaction_id,
                    quantity=row.quantity,
                    unit=row.unit,
                    rate_per_unit=row.rate_per_unit,
                    total_amount=row.total_amount,
                    amount_paid=row.amount_paid,
                    balance_due=row.balance_due,
                    category_or_mode=row.payment_mode,
                    notes=row.notes,
                    created_at=row.created_at,
                )
            )

    if include_cashbook:
        kind_filter = None
        if source_type == "cashbook_income":
            kind_filter = "income"
        elif source_type == "cashbook_expense":
            kind_filter = "expense"

        cb_rows = query_cashbook_entries(
            db,
            collector_user_id,
            kind=kind_filter,
            start_date=start_date,
            end_date=end_date,
            limit=limit,
        )
        for row in cb_rows:
            items.append(
                CollectorTransactionHistoryItem(
                    id=row.id,
                    source_type=(
                        "cashbook_income" if row.kind == "income" else "cashbook_expense"
                    ),
                    entry_date=row.entry_date,
                    contact_id=row.contact_id,
                    contact_name=row.contact_name,
                    total_amount=row.amount,
                    amount_paid=row.amount,
                    balance_due=ZERO_MONEY,
                    category_or_mode=row.category,
                    notes=row.description,
                    created_at=row.created_at,
                )
            )

    items.sort(key=lambda x: (x.entry_date, x.created_at), reverse=True)
    return items[:limit]


def build_collector_dashboard(
    db: Session, collector_user_id: str, *, auto_sync: bool = True
) -> CollectorDashboardOut:
    sync_summary = (
        sync_collector_pickups(db, collector_user_id)
        if auto_sync
        else PickupSyncResultOut()
    )

    inventory_rows = (
        db.query(CollectorInventoryItem)
        .filter(CollectorInventoryItem.collector_user_id == collector_user_id)
        .all()
    )
    ledger_rows = (
        db.query(CollectorLedgerEntry)
        .filter(CollectorLedgerEntry.collector_user_id == collector_user_id)
        .all()
    )
    cashbook_rows = (
        db.query(CollectorCashbookEntry)
        .filter(CollectorCashbookEntry.collector_user_id == collector_user_id)
        .all()
    )
    contacts_count = (
        db.query(CollectorContact)
        .filter(CollectorContact.collector_user_id == collector_user_id)
        .count()
    )

    collected_kg = ZERO_QTY
    available_kg = ZERO_QTY
    mat_buckets: Dict[Tuple[str, str], Dict[str, Decimal | int]] = {}
    for inv in inventory_rows:
        init_q = quantize_qty(inv.initial_quantity)
        avail_q = quantize_qty(inv.available_quantity)
        if inv.unit.lower() == "kg":
            if inv.acquisition_source in {"pickup", "direct_purchase"}:
                collected_kg = quantize_qty(collected_kg + init_q)
            available_kg = quantize_qty(available_kg + avail_q)
        key = (inv.material_category, inv.unit)
        b = mat_buckets.setdefault(
            key, {"avail": ZERO_QTY, "init": ZERO_QTY, "count": 0}
        )
        b["avail"] = quantize_qty(Decimal(b["avail"]) + avail_q)
        b["init"] = quantize_qty(Decimal(b["init"]) + init_q)
        b["count"] = int(b["count"]) + 1

    sold_kg = ZERO_QTY
    sales_rev = ZERO_MONEY
    purchase_cost = ZERO_MONEY
    receivables = ZERO_MONEY
    payables = ZERO_MONEY

    for row in ledger_rows:
        qty = quantize_qty(row.quantity)
        total = quantize_money(row.total_amount)
        paid = quantize_money(row.amount_paid)
        due = quantize_money(total - paid)
        if row.entry_type == "sale":
            if row.unit.lower() == "kg":
                sold_kg = quantize_qty(sold_kg + qty)
            sales_rev = quantize_money(sales_rev + total)
            receivables = quantize_money(receivables + due)
        else:
            purchase_cost = quantize_money(purchase_cost + total)
            payables = quantize_money(payables + due)

    other_income = ZERO_MONEY
    op_expenses = ZERO_MONEY
    exp_by_cat: Dict[str, Decimal] = defaultdict(lambda: ZERO_MONEY)
    for cb in cashbook_rows:
        amt = quantize_money(cb.amount)
        if cb.kind == "income":
            other_income = quantize_money(other_income + amt)
        else:
            op_expenses = quantize_money(op_expenses + amt)
            exp_by_cat[cb.category] = quantize_money(exp_by_cat[cb.category] + amt)

    total_rev = quantize_money(sales_rev + other_income)
    total_exp = quantize_money(purchase_cost + op_expenses)
    net_profit = quantize_money(total_rev - total_exp)

    inventory_summary = [
        CollectorInventorySummaryItem(
            material_category=mat,
            unit=unit,
            available_quantity=Decimal(vals["avail"]),
            initial_quantity=Decimal(vals["init"]),
            lot_count=int(vals["count"]),
        )
        for (mat, unit), vals in sorted(mat_buckets.items())
    ]

    recent = query_unified_history(db, collector_user_id, limit=10)

    return CollectorDashboardOut(
        collected_quantity_kg=collected_kg,
        sold_quantity_kg=sold_kg,
        available_inventory_kg=available_kg,
        sales_revenue_inr=sales_rev,
        other_income_inr=other_income,
        total_revenue_inr=total_rev,
        purchase_cost_inr=purchase_cost,
        operating_expenses_inr=op_expenses,
        total_expenses_inr=total_exp,
        net_profit_inr=net_profit,
        receivable_balance_inr=receivables,
        payable_balance_inr=payables,
        contacts_count=contacts_count,
        inventory_lots_count=len(inventory_rows),
        ledger_entries_count=len(ledger_rows),
        cashbook_entries_count=len(cashbook_rows),
        sync_summary=sync_summary,
        inventory_by_material=inventory_summary,
        expense_by_category=dict(sorted(exp_by_cat.items())),
        recent_transactions=recent,
    )
