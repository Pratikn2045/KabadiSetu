"""Service layer for idempotent synchronization of offline voice business operations."""

from __future__ import annotations

import json
from datetime import datetime, timezone
from decimal import Decimal
from typing import List, Optional

from fastapi import HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db.session import with_row_lock
from app.models.collector_business import CollectorContact
from app.models.voice_sync import CollectorVoiceSyncOp
from app.schemas.collector_business import (
    CollectorCashbookCreate,
    CollectorInventoryCreate,
    CollectorLedgerCreate,
)
from app.schemas.voice_sync import (
    VoiceSyncBatchRequest,
    VoiceSyncBatchResponse,
    VoiceSyncOperationIn,
    VoiceSyncOperationResultOut,
)
from app.services.collector_business_service import (
    build_collector_dashboard,
    create_cashbook_entry,
    create_inventory_item,
    create_ledger_entry,
    quantize_money,
    quantize_qty,
)


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _resolve_contact_id(
    db: Session,
    collector_user_id: str,
    contact_id: Optional[str],
    contact_name: Optional[str],
) -> Optional[str]:
    if contact_id:
        return contact_id
    if not contact_name or not contact_name.strip():
        return None
    cleaned = contact_name.strip()
    matches = db.scalars(
        select(CollectorContact).where(
            CollectorContact.collector_user_id == collector_user_id,
            CollectorContact.is_active.is_(True),
            CollectorContact.name.ilike(f"%{cleaned}%"),
        )
    ).all()
    if len(matches) == 1:
        return matches[0].id
    if len(matches) > 1:
        exact = [m for m in matches if m.name.strip().lower() == cleaned.lower()]
        if len(exact) == 1:
            return exact[0].id
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Multiple customers/buyers match '{cleaned}'. Please select the specific contact.",
        )
    raise HTTPException(
        status_code=status.HTTP_404_NOT_FOUND,
        detail=f"Customer/buyer '{cleaned}' was not found in your contacts.",
    )


def _execute_single_operation(
    db: Session,
    collector_user_id: str,
    op: VoiceSyncOperationIn,
) -> tuple[str, str, str]:
    """Execute one structured operation against Phase 1 business services."""
    resolved_contact_id = _resolve_contact_id(
        db, collector_user_id, op.contact_id, op.contact_name
    )
    entry_date = op.entry_date or op.client_created_at.date()

    if op.operation_type == "collection":
        if not op.material_category or op.quantity is None:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Collection requires material_category and positive quantity.",
            )
        lot = create_inventory_item(
            db,
            collector_user_id,
            CollectorInventoryCreate(
                material_category=op.material_category,
                quantity=quantize_qty(op.quantity),
                unit=op.unit,
                acquisition_source="direct_purchase",
                contact_id=resolved_contact_id,
                acquired_at=op.client_created_at,
                notes=op.notes or "Voice assistant collection",
            ),
            commit=False,
        )
        summary = f"{lot.initial_quantity} {lot.unit} {lot.material_category} collection"
        return "inventory_item", lot.id, summary

    if op.operation_type in ("purchase", "sale"):
        if not op.material_category or op.quantity is None:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"{op.operation_type.title()} requires material_category and quantity.",
            )
        qty = quantize_qty(op.quantity)
        if op.rate_per_unit is not None:
            rate = quantize_money(op.rate_per_unit)
        elif op.amount is not None:
            rate = quantize_money(Decimal(op.amount) / qty)
        else:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"{op.operation_type.title()} requires rate_per_unit or total amount before syncing.",
            )
        ledger = create_ledger_entry(
            db,
            collector_user_id,
            CollectorLedgerCreate(
                entry_type=op.operation_type,
                material_category=op.material_category,
                quantity=qty,
                unit=op.unit,
                rate_per_unit=rate,
                amount_paid=op.amount_paid,
                payment_mode=op.payment_mode,
                contact_id=resolved_contact_id,
                entry_date=entry_date,
                notes=op.notes or f"Voice assistant {op.operation_type}",
            ),
            commit=False,
        )
        summary = (
            f"{ledger.entry_type.title()} {ledger.quantity} {ledger.unit} "
            f"{ledger.material_category} (Rs {ledger.total_amount})"
        )
        return "ledger_entry", ledger.id, summary

    if op.operation_type in ("expense", "income"):
        if op.amount is None:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"{op.operation_type.title()} requires a positive amount.",
            )
        cb = create_cashbook_entry(
            db,
            collector_user_id,
            CollectorCashbookCreate(
                kind=op.operation_type,
                category=op.category
                or ("transport" if op.operation_type == "expense" else "other_income"),
                amount=quantize_money(op.amount),
                entry_date=entry_date,
                description=op.notes or f"Voice assistant {op.operation_type}",
                contact_id=resolved_contact_id,
            ),
            commit=False,
        )
        summary = f"{cb.kind.title()} {cb.category}: Rs {cb.amount}"
        return "cashbook_entry", cb.id, summary

    raise HTTPException(
        status_code=status.HTTP_400_BAD_REQUEST,
        detail=f"Unsupported operation_type '{op.operation_type}'.",
    )


def sync_voice_operations(
    db: Session,
    collector_user_id: str,
    payload: VoiceSyncBatchRequest,
) -> VoiceSyncBatchResponse:
    """Process queued collector voice operations sequentially with per-operation idempotency."""
    ordered_ops = sorted(payload.operations, key=lambda o: o.client_created_at)
    results: List[VoiceSyncOperationResultOut] = []
    synced_count = 0
    already_synced_count = 0
    failed_count = 0

    for op in ordered_ops:
        existing = db.scalar(
            with_row_lock(
                select(CollectorVoiceSyncOp).where(
                    CollectorVoiceSyncOp.collector_user_id == collector_user_id,
                    CollectorVoiceSyncOp.client_operation_id == op.client_operation_id,
                ),
                db,
            )
        )
        if existing is not None and existing.sync_status == "synced":
            already_synced_count += 1
            results.append(
                VoiceSyncOperationResultOut(
                    client_operation_id=op.client_operation_id,
                    operation_type=op.operation_type,
                    status="already_synced",
                    reused_existing=True,
                    resource_type=existing.result_resource_type,
                    resource_id=existing.result_resource_id,
                    summary=existing.result_summary,
                )
            )
            continue

        try:
            with db.begin_nested():
                res_type, res_id, summary = _execute_single_operation(
                    db, collector_user_id, op
                )
                sync_row = CollectorVoiceSyncOp(
                    collector_user_id=collector_user_id,
                    client_operation_id=op.client_operation_id,
                    operation_type=op.operation_type,
                    language=op.language,
                    payload_json=json.dumps(op.model_dump(mode="json")),
                    client_created_at=op.client_created_at,
                    sync_status="synced",
                    result_resource_type=res_type,
                    result_resource_id=res_id,
                    result_summary=summary,
                    synced_at=_utcnow(),
                )
                db.add(sync_row)
                db.flush()
            synced_count += 1
            results.append(
                VoiceSyncOperationResultOut(
                    client_operation_id=op.client_operation_id,
                    operation_type=op.operation_type,
                    status="synced",
                    reused_existing=False,
                    resource_type=res_type,
                    resource_id=res_id,
                    summary=summary,
                )
            )
        except HTTPException as exc:
            failed_count += 1
            results.append(
                VoiceSyncOperationResultOut(
                    client_operation_id=op.client_operation_id,
                    operation_type=op.operation_type,
                    status="failed",
                    reused_existing=False,
                    error_detail=str(exc.detail),
                )
            )
        except Exception as exc:
            failed_count += 1
            results.append(
                VoiceSyncOperationResultOut(
                    client_operation_id=op.client_operation_id,
                    operation_type=op.operation_type,
                    status="failed",
                    reused_existing=False,
                    error_detail=str(exc),
                )
            )

    db.commit()
    dashboard = build_collector_dashboard(db, collector_user_id, auto_sync=False)
    return VoiceSyncBatchResponse(
        processed_count=len(results),
        synced_count=synced_count,
        already_synced_count=already_synced_count,
        failed_count=failed_count,
        results=results,
        dashboard=dashboard,
    )
