"""Unified Complaint & Dispute Centre service with strict participant derivation, evidence validation, and payment safety."""

from __future__ import annotations

import hashlib
import io
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Dict, List, Optional, Set, Tuple

from fastapi import HTTPException, status
from PIL import Image
from sqlalchemy import desc, or_, select
from sqlalchemy.orm import Session

from app.core.config import BACKEND_ROOT
from app.db.session import with_row_lock
from app.models.auction import (
    AuctionAward,
    AuctionContributorPayout,
    ScrapAuction,
)
from app.models.dispute import DisputeCase, DisputeEvent, DisputeEvidence
from app.models.listing import WasteListing
from app.models.payment import DigitalReceipt, PaymentGatewayOrder
from app.models.pickup import PickupRequest, TransactionRecord
from app.models.recycler import RecyclerBatch, RecyclerProfile
from app.models.user import AuditLog, User, UserRole
from app.schemas.dispute import (
    AdminDisputeOverviewOut,
    DisputeAdminActionRequest,
    DisputeAdminAssignRequest,
    DisputeAdminNoteRequest,
    DisputeCreateRequest,
    DisputeEventOut,
    DisputeEvidenceOut,
    DisputeOut,
    DisputePaymentContextOut,
    DisputeResponseCreateRequest,
)
from app.services.notification_service import notify_user

DISPUTE_EVIDENCE_DIR = BACKEND_ROOT / "uploads" / "dispute_evidence"
MAX_EVIDENCE_BYTES = 5 * 1024 * 1024  # 5 MB
TERMINAL_DISPUTE_STATUSES = {"resolved", "rejected", "closed"}

IMAGE_MIME_BY_FORMAT = {
    "JPEG": (".jpg", "image/jpeg"),
    "PNG": (".png", "image/png"),
    "WEBP": (".webp", "image/webp"),
}


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _user_name(db: Session, user_id: Optional[str]) -> Optional[str]:
    if not user_id:
        return None
    u = db.get(User, user_id)
    return u.full_name if u else None


def _derive_subject_participants(
    db: Session,
    *,
    subject_type: str,
    subject_id: Optional[str],
    caller: User,
) -> Tuple[Optional[str], Set[str], Optional[str]]:
    """
    Strictly validates subject ownership/participation and derives counterparty server-side.
    Returns: (against_user_id, authorized_participant_ids, normalized_subject_id)
    """
    uid = caller.id
    is_admin = caller.role == UserRole.admin.value

    if subject_type == "account_platform":
        return None, {uid}, subject_id

    if not subject_id or not subject_id.strip():
        raise HTTPException(
            status_code=400,
            detail=f"subject_id is required for '{subject_type}' disputes.",
        )
    sid = subject_id.strip()

    if subject_type == "pickup":
        pickup = db.get(PickupRequest, sid)
        if not pickup:
            raise HTTPException(status_code=404, detail="Pickup request not found.")
        participants = {p for p in (pickup.household_id, pickup.kabadiwala_id) if p}
        if not is_admin and uid not in participants:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the pickup Household, assigned Collector, or Admin may open a pickup dispute.",
            )
        against = (
            pickup.kabadiwala_id
            if uid == pickup.household_id
            else pickup.household_id
        )
        return against, participants, pickup.id

    if subject_type == "transaction":
        tx = db.get(TransactionRecord, sid)
        if tx is None:
            # Allow passing a PaymentGatewayOrder ID or order_reference cleanly
            order = (
                db.query(PaymentGatewayOrder)
                .filter(
                    or_(
                        PaymentGatewayOrder.id == sid,
                        PaymentGatewayOrder.order_reference == sid,
                    )
                )
                .first()
            )
            if not order:
                raise HTTPException(
                    status_code=404, detail="Transaction or payment order not found."
                )
            participants = {p for p in (order.payer_user_id, order.payee_user_id) if p}
            if not is_admin and uid not in participants:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="Only transaction payer, payee, or Admin may open a payment dispute.",
                )
            against = (
                order.payee_user_id
                if uid == order.payer_user_id
                else order.payer_user_id
            )
            return against, participants, order.transaction_id or order.id

        participants = {p for p in (tx.payer_user_id, tx.payee_user_id) if p}
        if not is_admin and uid not in participants:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the transaction payer, payee, or Admin may open this dispute.",
            )
        against = tx.payee_user_id if uid == tx.payer_user_id else tx.payer_user_id
        return against, participants, tx.id

    if subject_type == "listing":
        listing = db.get(WasteListing, sid)
        if not listing:
            raise HTTPException(status_code=404, detail="Waste listing not found.")
        participants = {
            p for p in (listing.household_id, listing.assigned_kabadiwala_id) if p
        }
        if not is_admin and uid not in participants:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the listing owner, assigned Collector, or Admin may open a listing dispute.",
            )
        against = (
            listing.assigned_kabadiwala_id
            if uid == listing.household_id
            else listing.household_id
        )
        return against, participants, listing.id

    if subject_type == "auction_award":
        award = db.get(AuctionAward, sid)
        if not award:
            award = (
                db.query(AuctionAward)
                .filter(AuctionAward.auction_id == sid)
                .first()
            )
        if not award:
            raise HTTPException(status_code=404, detail="Auction award not found.")
        contrib_ids = {
            row[0]
            for row in db.query(AuctionContributorPayout.collector_user_id)
            .filter(AuctionContributorPayout.award_id == award.id)
            .all()
        }
        participants = {award.seller_user_id, award.recycler_user_id} | contrib_ids
        if not is_admin and uid not in participants:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the awarded Recycler, Seller, contributing Collector, or Admin may open an auction dispute.",
            )
        against = (
            award.seller_user_id
            if uid == award.recycler_user_id
            else award.recycler_user_id
        )
        return against, participants, award.id

    if subject_type == "material_batch":
        batch = db.get(RecyclerBatch, sid)
        if not batch:
            raise HTTPException(status_code=404, detail="Material batch not found.")
        recycler_uid = batch.recycler_user_id
        collector_uid: Optional[str] = None
        if batch.pickup_id:
            pickup = db.get(PickupRequest, batch.pickup_id)
            collector_uid = pickup.kabadiwala_id if pickup else None
        if not collector_uid and batch.transaction_id:
            tx = db.get(TransactionRecord, batch.transaction_id)
            collector_uid = tx.payer_user_id if tx else None
        if not collector_uid and batch.auction_id:
            auction = db.get(ScrapAuction, batch.auction_id)
            collector_uid = auction.seller_user_id if auction else None
        participants = {p for p in (recycler_uid, collector_uid) if p}
        if not is_admin and uid not in participants:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only the receiving Recycler facility, linked Collector, or Admin may dispute this batch.",
            )
        against = collector_uid if uid == recycler_uid else recycler_uid
        return against, participants, batch.id

    raise HTTPException(status_code=400, detail="Unsupported dispute subject_type.")


def _authorized_case_viewers(db: Session, case: DisputeCase) -> Set[str]:
    viewers: Set[str] = {case.opened_by_user_id}
    if case.against_user_id:
        viewers.add(case.against_user_id)
    if case.awaiting_user_id:
        viewers.add(case.awaiting_user_id)
    if case.subject_type == "auction_award" and case.subject_id:
        contrib_ids = {
            row[0]
            for row in db.query(AuctionContributorPayout.collector_user_id)
            .filter(AuctionContributorPayout.award_id == case.subject_id)
            .all()
        }
        viewers |= contrib_ids
    return viewers


def _authorize_case_access(
    db: Session, case: DisputeCase, current_user: User
) -> Set[str]:
    viewers = _authorized_case_viewers(db, case)
    if current_user.role != UserRole.admin.value and current_user.id not in viewers:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You are not an authorized participant in this dispute case.",
        )
    return viewers


def _build_payment_context(
    db: Session, case: DisputeCase
) -> Optional[DisputePaymentContextOut]:
    """Read-only Phase C payment & receipt snapshot for payment/transaction/auction disputes."""
    if not case.subject_id:
        return None
    tx: Optional[TransactionRecord] = None
    order: Optional[PaymentGatewayOrder] = None
    receipt_codes: List[str] = []

    if case.subject_type == "transaction":
        tx = db.get(TransactionRecord, case.subject_id)
        if tx:
            order = (
                db.query(PaymentGatewayOrder)
                .filter(PaymentGatewayOrder.transaction_id == tx.id)
                .order_by(desc(PaymentGatewayOrder.created_at))
                .first()
            )
            receipt_codes = [
                r[0]
                for r in db.query(DigitalReceipt.receipt_code)
                .filter(DigitalReceipt.transaction_id == tx.id)
                .all()
            ]
        else:
            order = db.get(PaymentGatewayOrder, case.subject_id)
    elif case.subject_type == "pickup":
        tx = (
            db.query(TransactionRecord)
            .filter(TransactionRecord.pickup_id == case.subject_id)
            .first()
        )
        if tx:
            order = (
                db.query(PaymentGatewayOrder)
                .filter(PaymentGatewayOrder.transaction_id == tx.id)
                .order_by(desc(PaymentGatewayOrder.created_at))
                .first()
            )
            receipt_codes = [
                r[0]
                for r in db.query(DigitalReceipt.receipt_code)
                .filter(DigitalReceipt.pickup_id == case.subject_id)
                .all()
            ]
    elif case.subject_type == "auction_award":
        order = (
            db.query(PaymentGatewayOrder)
            .filter(PaymentGatewayOrder.auction_award_id == case.subject_id)
            .order_by(desc(PaymentGatewayOrder.created_at))
            .first()
        )
        receipt_codes = [
            r[0]
            for r in db.query(DigitalReceipt.receipt_code)
            .filter(DigitalReceipt.auction_award_id == case.subject_id)
            .all()
        ]
    else:
        return None

    if not tx and not order and not receipt_codes:
        return None

    return DisputePaymentContextOut(
        transaction_reference=(tx.reference_code or tx.id) if tx else None,
        payment_status=tx.payment_status if tx else None,
        payment_mode=tx.payment_mode if tx else (order.payment_method if order else None),
        gateway_order_reference=order.order_reference if order else (tx.gateway_order_reference if tx else None),
        order_status=order.payment_status if order else None,
        order_amount_inr=float(order.amount_inr) if order else (float(tx.total_amount_inr) if tx else None),
        receipt_codes=receipt_codes,
    )


def _serialize_case(
    db: Session,
    case: DisputeCase,
    *,
    viewer: User,
) -> DisputeOut:
    is_admin = viewer.role == UserRole.admin.value
    visible_events = [
        DisputeEventOut(
            id=ev.id,
            dispute_id=ev.dispute_id,
            actor_user_id=ev.actor_user_id,
            actor_name=_user_name(db, ev.actor_user_id),
            actor_role=ev.actor_role,
            event_type=ev.event_type,
            message=ev.message,
            is_internal_admin_only=bool(ev.is_internal_admin_only),
            evidence_id=ev.evidence_id,
            created_at=ev.created_at,
        )
        for ev in (case.events or [])
        if is_admin or not ev.is_internal_admin_only
    ]
    evidence_out = [
        DisputeEvidenceOut(
            id=e.id,
            dispute_id=e.dispute_id,
            uploaded_by_user_id=e.uploaded_by_user_id,
            evidence_kind=e.evidence_kind,
            original_filename=e.original_filename,
            content_type=e.content_type,
            file_size_bytes=e.file_size_bytes,
            sha256_hash=e.sha256_hash,
            linked_receipt_code=e.linked_receipt_code,
            linked_payment_order_ref=e.linked_payment_order_ref,
            caption=e.caption,
            download_url=f"/api/v1/disputes/{case.id}/evidence/{e.id}",
            created_at=e.created_at,
        )
        for e in (case.evidence_items or [])
    ]

    return DisputeOut(
        id=case.id,
        case_reference=case.case_reference,
        opened_by_user_id=case.opened_by_user_id,
        opened_by_name=_user_name(db, case.opened_by_user_id),
        opened_by_role=case.opened_by_role,
        against_user_id=case.against_user_id,
        against_user_name=_user_name(db, case.against_user_id),
        subject_type=case.subject_type,
        subject_id=case.subject_id,
        dispute_category=case.dispute_category,
        title=case.title,
        description=case.description,
        priority=case.priority,
        status=case.status,
        awaiting_user_id=case.awaiting_user_id,
        assigned_admin_id=case.assigned_admin_id if is_admin else None,
        admin_decision_code=case.admin_decision_code,
        resolution_summary=case.resolution_summary,
        resolved_at=case.resolved_at,
        closed_at=case.closed_at,
        created_at=case.created_at,
        updated_at=case.updated_at,
        payment_context=_build_payment_context(db, case),
        events=visible_events,
        evidence_items=evidence_out,
    )


def create_dispute(
    db: Session,
    current_user: User,
    payload: DisputeCreateRequest,
) -> DisputeOut:
    against_uid, participants, norm_subject_id = _derive_subject_participants(
        db,
        subject_type=payload.subject_type,
        subject_id=payload.subject_id,
        caller=current_user,
    )
    now = _utcnow()
    case_ref = f"KS-DSP-{uuid.uuid4().hex[:8].upper()}"

    case = DisputeCase(
        case_reference=case_ref,
        opened_by_user_id=current_user.id,
        opened_by_role=current_user.role,
        against_user_id=against_uid,
        subject_type=payload.subject_type,
        subject_id=norm_subject_id,
        dispute_category=payload.dispute_category.strip().lower(),
        title=payload.title.strip(),
        description=payload.description.strip(),
        priority=payload.priority,
        status="open",
        created_at=now,
        updated_at=now,
    )
    db.add(case)
    db.flush()

    db.add(
        DisputeEvent(
            dispute_id=case.id,
            actor_user_id=current_user.id,
            actor_role=current_user.role,
            event_type="opened",
            message=payload.description.strip(),
            is_internal_admin_only=False,
            created_at=now,
        )
    )

    notify_user(
        db,
        user_id=current_user.id,
        event_type="dispute.submitted",
        title=f"Dispute submitted ({case_ref})",
        body=f"Your complaint '{case.title}' has been logged for review.",
        category="dispute",
        resource_type="dispute_case",
        resource_id=case.id,
        priority="normal",
        dedup_key=f"dispute.submitted:{case.id}:{current_user.id}",
    )
    for party_id in participants:
        if party_id != current_user.id:
            notify_user(
                db,
                user_id=party_id,
                event_type="dispute.submitted",
                title=f"Dispute opened ({case_ref})",
                body=f"A dispute case ({case.dispute_category}) has been opened requiring attention.",
                category="dispute",
                resource_type="dispute_case",
                resource_id=case.id,
                priority="high",
                dedup_key=f"dispute.submitted:{case.id}:{party_id}",
            )

    # Notify active Admin governance users without leaking evidence/addresses
    admin_ids = [
        row[0]
        for row in db.query(User.id)
        .filter(User.role == UserRole.admin.value, User.is_active.is_(True))
        .all()
    ]
    for adm_id in admin_ids:
        if adm_id != current_user.id:
            notify_user(
                db,
                user_id=adm_id,
                event_type="dispute.submitted",
                title=f"New dispute queue item ({case_ref})",
                body=f"New {case.subject_type} complaint ({case.dispute_category}) submitted.",
                category="dispute",
                resource_type="dispute_case",
                resource_id=case.id,
                priority="high",
                dedup_key=f"dispute.submitted:{case.id}:admin:{adm_id}",
            )

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="dispute.opened",
            resource_type="dispute_case",
            resource_id=case_ref,
            detail=f"subject={payload.subject_type};category={case.dispute_category}",
        )
    )
    db.commit()
    db.refresh(case)
    return _serialize_case(db, case, viewer=current_user)


def list_my_disputes(
    db: Session,
    current_user: User,
    *,
    status_filter: Optional[str] = None,
    category: Optional[str] = None,
    limit: int = 100,
) -> List[DisputeOut]:
    query = db.query(DisputeCase)
    if current_user.role != UserRole.admin.value:
        contrib_award_ids = [
            row[0]
            for row in db.query(AuctionContributorPayout.award_id)
            .filter(AuctionContributorPayout.collector_user_id == current_user.id)
            .all()
        ]
        filters = [
            DisputeCase.opened_by_user_id == current_user.id,
            DisputeCase.against_user_id == current_user.id,
            DisputeCase.awaiting_user_id == current_user.id,
        ]
        if contrib_award_ids:
            filters.append(
                (DisputeCase.subject_type == "auction_award")
                & (DisputeCase.subject_id.in_(contrib_award_ids))
            )
        query = query.filter(or_(*filters))

    if status_filter and status_filter.strip():
        query = query.filter(DisputeCase.status == status_filter.strip().lower())
    if category and category.strip():
        query = query.filter(DisputeCase.dispute_category == category.strip().lower())

    rows = (
        query.order_by(desc(DisputeCase.updated_at))
        .limit(min(max(limit, 1), 200))
        .all()
    )
    return [_serialize_case(db, row, viewer=current_user) for row in rows]


def get_dispute_detail(
    db: Session, dispute_id: str, current_user: User
) -> DisputeOut:
    case = db.get(DisputeCase, dispute_id)
    if not case:
        raise HTTPException(status_code=404, detail="Dispute case not found.")
    _authorize_case_access(db, case, current_user)
    return _serialize_case(db, case, viewer=current_user)


def add_participant_response(
    db: Session,
    dispute_id: str,
    current_user: User,
    payload: DisputeResponseCreateRequest,
) -> DisputeOut:
    now = _utcnow()
    case = db.scalar(
        with_row_lock(select(DisputeCase).where(DisputeCase.id == dispute_id), db)
    )
    if not case:
        raise HTTPException(status_code=404, detail="Dispute case not found.")
    viewers = _authorize_case_access(db, case, current_user)
    if case.status in {"rejected", "closed"}:
        raise HTTPException(
            status_code=409,
            detail=f"Cannot add participant messages to a '{case.status}' dispute.",
        )

    ev = DisputeEvent(
        dispute_id=case.id,
        actor_user_id=current_user.id,
        actor_role=current_user.role,
        event_type="participant_response",
        message=payload.message.strip(),
        is_internal_admin_only=False,
        created_at=now,
    )
    db.add(ev)
    if case.status == "awaiting_party" and (
        case.awaiting_user_id == current_user.id or current_user.role == UserRole.admin.value
    ):
        case.status = "under_review"
        case.awaiting_user_id = None
    case.updated_at = now
    db.flush()

    recipients = set(viewers)
    if case.assigned_admin_id:
        recipients.add(case.assigned_admin_id)
    recipients.discard(current_user.id)

    for uid in recipients:
        notify_user(
            db,
            user_id=uid,
            event_type="dispute.response",
            title=f"New response on {case.case_reference}",
            body=f"A case participant added a response to dispute {case.case_reference}.",
            category="dispute",
            resource_type="dispute_case",
            resource_id=case.id,
            priority="normal",
            dedup_key=f"dispute.response:{ev.id}:{uid}",
        )

    db.commit()
    db.refresh(case)
    return _serialize_case(db, case, viewer=current_user)


def _validate_evidence_payload(
    *,
    filename: str,
    raw_bytes: bytes,
    reported_content_type: Optional[str],
) -> Tuple[str, str]:
    if not raw_bytes:
        raise HTTPException(status_code=400, detail="Uploaded evidence file is empty.")
    if len(raw_bytes) > MAX_EVIDENCE_BYTES:
        raise HTTPException(
            status_code=400,
            detail="Evidence attachment exceeds 5 MB size limit.",
        )

    lower_name = (filename or "evidence").strip().lower()
    ctype = (reported_content_type or "").strip().lower()

    # Check PDF signature
    if raw_bytes.startswith(b"%PDF-"):
        return ".pdf", "application/pdf"

    # Reject executable or disallowed binary signatures explicitly
    if lower_name.endswith((".exe", ".bat", ".sh", ".ps1", ".js", ".html", ".htm")):
        raise HTTPException(
            status_code=400,
            detail="Disallowed file type for dispute evidence.",
        )

    # Check image using Pillow magic-byte verification
    try:
        with Image.open(io.BytesIO(raw_bytes)) as img:
            fmt = (img.format or "").upper()
            img.verify()
        if fmt not in IMAGE_MIME_BY_FORMAT:
            raise HTTPException(
                status_code=400,
                detail="Only JPEG, PNG, WEBP images, PDFs, or plain text notes are supported.",
            )
        return IMAGE_MIME_BY_FORMAT[fmt]
    except HTTPException:
        raise
    except Exception:
        pass

    # Plain-text payment/chat proof note fallback
    if lower_name.endswith(".txt") or ctype == "text/plain":
        try:
            raw_bytes.decode("utf-8")
            return ".txt", "text/plain"
        except UnicodeDecodeError as exc:
            raise HTTPException(
                status_code=400,
                detail="Invalid text encoding for .txt evidence file.",
            ) from exc

    raise HTTPException(
        status_code=400,
        detail="Unsupported or corrupted evidence file. Upload valid JPEG, PNG, WEBP, PDF, or TXT proof.",
    )


def upload_evidence(
    db: Session,
    *,
    dispute_id: str,
    current_user: User,
    evidence_kind: str,
    original_filename: str,
    raw_bytes: bytes,
    reported_content_type: Optional[str],
    linked_receipt_code: Optional[str] = None,
    linked_payment_order_ref: Optional[str] = None,
    caption: Optional[str] = None,
) -> DisputeEvidenceOut:
    now = _utcnow()
    case = db.scalar(
        with_row_lock(select(DisputeCase).where(DisputeCase.id == dispute_id), db)
    )
    if not case:
        raise HTTPException(status_code=404, detail="Dispute case not found.")
    viewers = _authorize_case_access(db, case, current_user)
    if case.status in {"rejected", "closed"}:
        raise HTTPException(
            status_code=409,
            detail=f"Cannot attach new evidence to a '{case.status}' dispute.",
        )

    if evidence_kind not in {"image", "payment_proof", "receipt", "document"}:
        raise HTTPException(status_code=400, detail="Invalid evidence_kind.")

    ext, clean_ctype = _validate_evidence_payload(
        filename=original_filename,
        raw_bytes=raw_bytes,
        reported_content_type=reported_content_type,
    )
    sha = hashlib.sha256(raw_bytes).hexdigest()
    ev_id = str(uuid.uuid4())
    rel_path = f"{case.id}/{ev_id}{ext}"
    target_dir = DISPUTE_EVIDENCE_DIR / case.id
    target_dir.mkdir(parents=True, exist_ok=True)
    (DISPUTE_EVIDENCE_DIR / rel_path).write_bytes(raw_bytes)

    row = DisputeEvidence(
        id=ev_id,
        dispute_id=case.id,
        uploaded_by_user_id=current_user.id,
        evidence_kind=evidence_kind,
        original_filename=(original_filename or f"evidence{ext}")[:200],
        stored_rel_path=rel_path,
        content_type=clean_ctype,
        file_size_bytes=len(raw_bytes),
        sha256_hash=sha,
        linked_receipt_code=linked_receipt_code.strip()
        if linked_receipt_code and linked_receipt_code.strip()
        else None,
        linked_payment_order_ref=linked_payment_order_ref.strip()
        if linked_payment_order_ref and linked_payment_order_ref.strip()
        else None,
        caption=caption.strip() if caption and caption.strip() else None,
        created_at=now,
    )
    db.add(row)
    db.add(
        DisputeEvent(
            dispute_id=case.id,
            actor_user_id=current_user.id,
            actor_role=current_user.role,
            event_type="evidence_added",
            message=f"Attached {evidence_kind} evidence: {row.original_filename}"
            + (f" ({row.caption})" if row.caption else ""),
            is_internal_admin_only=False,
            evidence_id=row.id,
            created_at=now,
        )
    )
    case.updated_at = now

    recipients = set(viewers)
    if case.assigned_admin_id:
        recipients.add(case.assigned_admin_id)
    recipients.discard(current_user.id)
    for uid in recipients:
        notify_user(
            db,
            user_id=uid,
            event_type="dispute.evidence_added",
            title=f"Evidence uploaded ({case.case_reference})",
            body=f"New {evidence_kind} attachment uploaded to dispute {case.case_reference}.",
            category="dispute",
            resource_type="dispute_case",
            resource_id=case.id,
            priority="normal",
            dedup_key=f"dispute.evidence:{row.id}:{uid}",
        )

    db.commit()
    db.refresh(row)
    return DisputeEvidenceOut(
        id=row.id,
        dispute_id=row.dispute_id,
        uploaded_by_user_id=row.uploaded_by_user_id,
        evidence_kind=row.evidence_kind,
        original_filename=row.original_filename,
        content_type=row.content_type,
        file_size_bytes=row.file_size_bytes,
        sha256_hash=row.sha256_hash,
        linked_receipt_code=row.linked_receipt_code,
        linked_payment_order_ref=row.linked_payment_order_ref,
        caption=row.caption,
        download_url=f"/api/v1/disputes/{case.id}/evidence/{row.id}",
        created_at=row.created_at,
    )


def get_authorized_evidence_file(
    db: Session,
    *,
    dispute_id: str,
    evidence_id: str,
    current_user: User,
) -> Tuple[Path, str, str]:
    case = db.get(DisputeCase, dispute_id)
    if not case:
        raise HTTPException(status_code=404, detail="Dispute case not found.")
    _authorize_case_access(db, case, current_user)

    ev = db.get(DisputeEvidence, evidence_id)
    if not ev or ev.dispute_id != case.id:
        raise HTTPException(status_code=404, detail="Evidence item not found.")

    file_path = (DISPUTE_EVIDENCE_DIR / ev.stored_rel_path).resolve()
    base_dir = DISPUTE_EVIDENCE_DIR.resolve()
    if base_dir not in file_path.parents or not file_path.is_file():
        raise HTTPException(status_code=404, detail="Stored evidence file unavailable.")
    return file_path, ev.content_type, ev.original_filename


def admin_list_disputes(
    db: Session,
    admin_user: User,
    *,
    status_filter: Optional[str] = None,
    category: Optional[str] = None,
    opened_by_role: Optional[str] = None,
    q: Optional[str] = None,
    date_from: Optional[datetime] = None,
    date_to: Optional[datetime] = None,
    limit: int = 100,
) -> AdminDisputeOverviewOut:
    if admin_user.role != UserRole.admin.value:
        raise HTTPException(status_code=403, detail="Admin role required.")

    all_rows = db.query(DisputeCase).order_by(desc(DisputeCase.updated_at)).all()
    filtered = list(all_rows)
    if status_filter and status_filter.strip():
        st = status_filter.strip().lower()
        filtered = [r for r in filtered if r.status == st]
    if category and category.strip():
        cat = category.strip().lower()
        filtered = [r for r in filtered if r.dispute_category == cat]
    if opened_by_role and opened_by_role.strip():
        r_filter = opened_by_role.strip().lower()
        filtered = [r for r in filtered if r.opened_by_role == r_filter]
    if q and q.strip():
        needle = q.strip().lower()
        filtered = [
            r
            for r in filtered
            if needle in r.case_reference.lower()
            or needle in r.title.lower()
            or needle in r.description.lower()
        ]
    if date_from is not None:
        filtered = [r for r in filtered if r.created_at >= date_from]
    if date_to is not None:
        filtered = [r for r in filtered if r.created_at <= date_to]

    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="admin.disputes_queried",
            resource_type="dispute_case",
            resource_id=None,
            detail=f"status={status_filter or 'all'};q={(q or '')[:50]}",
        )
    )
    db.commit()

    return AdminDisputeOverviewOut(
        total_cases=len(all_rows),
        open_count=sum(1 for r in all_rows if r.status == "open"),
        under_review_count=sum(1 for r in all_rows if r.status == "under_review"),
        awaiting_party_count=sum(1 for r in all_rows if r.status == "awaiting_party"),
        resolved_count=sum(1 for r in all_rows if r.status == "resolved"),
        rejected_count=sum(1 for r in all_rows if r.status == "rejected"),
        closed_count=sum(1 for r in all_rows if r.status == "closed"),
        cases=[
            _serialize_case(db, row, viewer=admin_user)
            for row in filtered[: min(max(limit, 1), 200)]
        ],
    )


def admin_assign_dispute(
    db: Session,
    dispute_id: str,
    admin_user: User,
    payload: DisputeAdminAssignRequest,
) -> DisputeOut:
    if admin_user.role != UserRole.admin.value:
        raise HTTPException(status_code=403, detail="Admin role required.")

    now = _utcnow()
    case = db.scalar(
        with_row_lock(select(DisputeCase).where(DisputeCase.id == dispute_id), db)
    )
    if not case:
        raise HTTPException(status_code=404, detail="Dispute case not found.")

    assignee_id = payload.assigned_admin_id or admin_user.id
    assignee = db.get(User, assignee_id)
    if not assignee or assignee.role != UserRole.admin.value or not assignee.is_active:
        raise HTTPException(
            status_code=400, detail="Assigned case handler must be an active Admin."
        )

    case.assigned_admin_id = assignee.id
    if case.status == "open":
        case.status = "under_review"
    case.updated_at = now

    db.add(
        DisputeEvent(
            dispute_id=case.id,
            actor_user_id=admin_user.id,
            actor_role=UserRole.admin.value,
            event_type="admin_assigned",
            message=payload.note or f"Case assigned to admin handler ({assignee.full_name}).",
            is_internal_admin_only=True,
            created_at=now,
        )
    )
    notify_user(
        db,
        user_id=assignee.id,
        event_type="dispute.assigned",
        title=f"Dispute assigned ({case.case_reference})",
        body=f"Case {case.case_reference} has been assigned for governance review.",
        category="dispute",
        resource_type="dispute_case",
        resource_id=case.id,
        priority="normal",
        dedup_key=f"dispute.assigned:{case.id}:{assignee.id}",
    )
    notify_user(
        db,
        user_id=case.opened_by_user_id,
        event_type="dispute.status_changed",
        title=f"Dispute {case.case_reference} under review",
        body=f"Your dispute {case.case_reference} is now under review.",
        category="dispute",
        resource_type="dispute_case",
        resource_id=case.id,
        priority="normal",
        dedup_key=f"dispute.status:{case.id}:under_review",
    )
    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="dispute.admin_assigned",
            resource_type="dispute_case",
            resource_id=case.case_reference,
            detail=f"assigned_to={assignee.id}",
        )
    )
    db.commit()
    db.refresh(case)
    return _serialize_case(db, case, viewer=admin_user)


def admin_add_internal_note(
    db: Session,
    dispute_id: str,
    admin_user: User,
    payload: DisputeAdminNoteRequest,
) -> DisputeOut:
    if admin_user.role != UserRole.admin.value:
        raise HTTPException(status_code=403, detail="Admin role required.")

    now = _utcnow()
    case = db.scalar(
        with_row_lock(select(DisputeCase).where(DisputeCase.id == dispute_id), db)
    )
    if not case:
        raise HTTPException(status_code=404, detail="Dispute case not found.")

    db.add(
        DisputeEvent(
            dispute_id=case.id,
            actor_user_id=admin_user.id,
            actor_role=UserRole.admin.value,
            event_type="admin_note",
            message=payload.note.strip(),
            is_internal_admin_only=True,
            created_at=now,
        )
    )
    case.updated_at = now
    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="dispute.internal_note_added",
            resource_type="dispute_case",
            resource_id=case.case_reference,
            detail="Internal governance note recorded.",
        )
    )
    db.commit()
    db.refresh(case)
    return _serialize_case(db, case, viewer=admin_user)


def admin_apply_action(
    db: Session,
    dispute_id: str,
    admin_user: User,
    payload: DisputeAdminActionRequest,
) -> DisputeOut:
    if admin_user.role != UserRole.admin.value:
        raise HTTPException(status_code=403, detail="Admin role required.")

    now = _utcnow()
    case = db.scalar(
        with_row_lock(select(DisputeCase).where(DisputeCase.id == dispute_id), db)
    )
    if not case:
        raise HTTPException(status_code=404, detail="Dispute case not found.")

    prev_status = case.status
    target = payload.status
    if target in {"resolved", "rejected"} and not (
        payload.resolution_summary and payload.resolution_summary.strip()
    ):
        raise HTTPException(
            status_code=400,
            detail=f"resolution_summary is required when marking a dispute '{target}'.",
        )

    case.status = target
    case.updated_at = now
    if case.assigned_admin_id is None:
        case.assigned_admin_id = admin_user.id
    if payload.admin_decision_code:
        case.admin_decision_code = payload.admin_decision_code.strip()
    if payload.resolution_summary and payload.resolution_summary.strip():
        case.resolution_summary = payload.resolution_summary.strip()

    if target == "awaiting_party":
        target_uid = (
            case.against_user_id
            if payload.awaiting_party_role == "against" and case.against_user_id
            else case.opened_by_user_id
        )
        case.awaiting_user_id = target_uid
        msg = (
            payload.request_evidence_note
            or payload.resolution_summary
            or "Additional information or supporting evidence requested by Admin."
        )
        ev_type = "awaiting_party"
    else:
        case.awaiting_user_id = None
        if target in {"resolved", "rejected"}:
            case.resolved_at = now
        if target == "closed":
            case.closed_at = now
        msg = payload.resolution_summary or f"Case status updated to {target}."
        ev_type = target

    ev = DisputeEvent(
        dispute_id=case.id,
        actor_user_id=admin_user.id,
        actor_role=UserRole.admin.value,
        event_type=ev_type,
        message=msg.strip(),
        is_internal_admin_only=False,
        created_at=now,
    )
    db.add(ev)
    db.flush()

    participants = _authorized_case_viewers(db, case)
    if target == "awaiting_party" and case.awaiting_user_id:
        notify_user(
            db,
            user_id=case.awaiting_user_id,
            event_type="dispute.awaiting_party",
            title=f"Action needed on {case.case_reference}",
            body=msg.strip()[:220],
            category="dispute",
            resource_type="dispute_case",
            resource_id=case.id,
            priority="high",
            dedup_key=f"dispute.awaiting:{ev.id}:{case.awaiting_user_id}",
        )
    else:
        evt_name = f"dispute.{target}" if target in {"resolved", "rejected", "closed"} else "dispute.status_changed"
        for uid in participants:
            notify_user(
                db,
                user_id=uid,
                event_type=evt_name,
                title=f"Dispute {case.case_reference}: {target.replace('_', ' ').title()}",
                body=f"Case {case.case_reference} transitioned from {prev_status} to {target}.",
                category="dispute",
                resource_type="dispute_case",
                resource_id=case.id,
                priority="high" if target in {"resolved", "rejected"} else "normal",
                dedup_key=f"{evt_name}:{ev.id}:{uid}",
            )

    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action=f"dispute.{target}",
            resource_type="dispute_case",
            resource_id=case.case_reference,
            detail=f"from={prev_status};to={target};code={case.admin_decision_code or 'none'}",
        )
    )
    db.commit()
    db.refresh(case)
    return _serialize_case(db, case, viewer=admin_user)
