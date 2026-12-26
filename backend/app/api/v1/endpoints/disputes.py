"""Unified Complaint & Dispute Centre API (/api/v1/disputes)."""

from __future__ import annotations

from datetime import datetime
from typing import List, Optional

from fastapi import APIRouter, Depends, File, Form, Query, UploadFile
from fastapi.responses import FileResponse
from sqlalchemy.orm import Session

from app.core.security import get_current_user, require_roles
from app.db.session import get_db
from app.models.user import User, UserRole
from app.schemas.dispute import (
    AdminDisputeOverviewOut,
    DisputeAdminActionRequest,
    DisputeAdminAssignRequest,
    DisputeAdminNoteRequest,
    DisputeCreateRequest,
    DisputeEvidenceOut,
    DisputeOut,
    DisputeResponseCreateRequest,
)
from app.services import dispute_service

router = APIRouter()
AdminOnlyDep = Depends(require_roles(UserRole.admin.value))


@router.get("", response_model=List[DisputeOut])
def list_my_disputes(
    status_filter: Optional[str] = Query(default=None),
    category: Optional[str] = Query(default=None),
    limit: int = Query(default=100, ge=1, le=200),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[DisputeOut]:
    """Lists disputes opened by, against, or involving the authenticated caller."""
    return dispute_service.list_my_disputes(
        db,
        current_user,
        status_filter=status_filter,
        category=category,
        limit=limit,
    )


@router.post("", response_model=DisputeOut, status_code=201)
def create_dispute(
    payload: DisputeCreateRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> DisputeOut:
    """Opens a dispute with strict server-side participant derivation."""
    return dispute_service.create_dispute(db, current_user, payload)


@router.get("/admin/overview", response_model=AdminDisputeOverviewOut)
def admin_disputes_overview(
    status_filter: Optional[str] = Query(default=None),
    category: Optional[str] = Query(default=None),
    opened_by_role: Optional[str] = Query(default=None),
    q: Optional[str] = Query(default=None),
    date_from: Optional[datetime] = Query(default=None),
    date_to: Optional[datetime] = Query(default=None),
    limit: int = Query(default=100, ge=1, le=200),
    admin_user: User = AdminOnlyDep,
    db: Session = Depends(get_db),
) -> AdminDisputeOverviewOut:
    """Audited Admin queue search and filtering across dispute cases."""
    return dispute_service.admin_list_disputes(
        db,
        admin_user,
        status_filter=status_filter,
        category=category,
        opened_by_role=opened_by_role,
        q=q,
        date_from=date_from,
        date_to=date_to,
        limit=limit,
    )


@router.get("/{dispute_id}", response_model=DisputeOut)
def get_dispute_detail(
    dispute_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> DisputeOut:
    """Fetches a dispute case with participant-scoped event timeline."""
    return dispute_service.get_dispute_detail(db, dispute_id, current_user)


@router.post("/{dispute_id}/responses", response_model=DisputeOut)
def add_participant_response(
    dispute_id: str,
    payload: DisputeResponseCreateRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> DisputeOut:
    """Appends an immutable participant response to the dispute timeline."""
    return dispute_service.add_participant_response(
        db, dispute_id, current_user, payload
    )


@router.post("/{dispute_id}/evidence", response_model=DisputeEvidenceOut, status_code=201)
async def upload_dispute_evidence(
    dispute_id: str,
    evidence_kind: str = Form(default="image"),
    caption: Optional[str] = Form(default=None),
    linked_receipt_code: Optional[str] = Form(default=None),
    linked_payment_order_ref: Optional[str] = Form(default=None),
    file: UploadFile = File(...),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> DisputeEvidenceOut:
    """Validates magic bytes/file size and persists protected dispute evidence."""
    raw = await file.read()
    return dispute_service.upload_evidence(
        db,
        dispute_id=dispute_id,
        current_user=current_user,
        evidence_kind=evidence_kind,
        original_filename=file.filename or "evidence.bin",
        raw_bytes=raw,
        reported_content_type=file.content_type,
        linked_receipt_code=linked_receipt_code,
        linked_payment_order_ref=linked_payment_order_ref,
        caption=caption,
    )


@router.get("/{dispute_id}/evidence/{evidence_id}")
def download_dispute_evidence(
    dispute_id: str,
    evidence_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> FileResponse:
    """Authorizes participant/Admin download of private evidence files (never public static)."""
    file_path, media_type, orig_name = dispute_service.get_authorized_evidence_file(
        db, dispute_id=dispute_id, evidence_id=evidence_id, current_user=current_user
    )
    return FileResponse(
        path=file_path,
        media_type=media_type,
        filename=orig_name,
    )


@router.post("/{dispute_id}/admin/assign", response_model=DisputeOut)
def admin_assign_case(
    dispute_id: str,
    payload: DisputeAdminAssignRequest,
    admin_user: User = AdminOnlyDep,
    db: Session = Depends(get_db),
) -> DisputeOut:
    """Assigns or reassigns a dispute case to an active Admin handler."""
    return dispute_service.admin_assign_dispute(
        db, dispute_id, admin_user, payload
    )


@router.post("/{dispute_id}/admin/notes", response_model=DisputeOut)
def admin_internal_note(
    dispute_id: str,
    payload: DisputeAdminNoteRequest,
    admin_user: User = AdminOnlyDep,
    db: Session = Depends(get_db),
) -> DisputeOut:
    """Records an internal Admin-only investigation note hidden from non-admins."""
    return dispute_service.admin_add_internal_note(
        db, dispute_id, admin_user, payload
    )


@router.post("/{dispute_id}/admin/action", response_model=DisputeOut)
def admin_case_action(
    dispute_id: str,
    payload: DisputeAdminActionRequest,
    admin_user: User = AdminOnlyDep,
    db: Session = Depends(get_db),
) -> DisputeOut:
    """Applies Admin status transition, awaiting-party request, resolution, rejection, or closure."""
    return dispute_service.admin_apply_action(
        db, dispute_id, admin_user, payload
    )
