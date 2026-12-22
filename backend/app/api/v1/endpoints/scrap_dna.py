"""QR-based ScrapDNA Digital Material Passport, Traceability & Evidence Endpoints (Phase 5)."""

from __future__ import annotations

from typing import List, Optional

from fastapi import (
    APIRouter,
    Depends,
    File,
    Form,
    HTTPException,
    Query,
    UploadFile,
    status,
)
from fastapi.responses import FileResponse
from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from app.core.security import get_current_user, require_roles
from app.db.session import get_db, with_row_lock
from app.models.scrap_dna import ScrapDnaPassport, ScrapDnaProvenanceLink
from app.models.user import AuditLog, User, UserRole
from app.schemas.scrap_dna import (
    PublicScrapDnaOut,
    ScrapDnaAdminAuditRequest,
    ScrapDnaCreateRequest,
    ScrapDnaEventCreateRequest,
    ScrapDnaFromSourceRequest,
    ScrapDnaPassportOut,
    ScrapDnaProcessingRequest,
    ScrapDnaTransferRequest,
)
from app.services import scrap_dna_service

router = APIRouter()


@router.post("", response_model=ScrapDnaPassportOut, status_code=status.HTTP_201_CREATED)
def issue_scrap_dna_passport(
    payload: ScrapDnaCreateRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ScrapDnaPassportOut:
    """Issues a unique HMAC-signed ScrapDNA QR passport with genesis hash-linked event."""
    return scrap_dna_service.issue_manual_passport(db, current_user, payload)


@router.post(
    "/from-source",
    response_model=ScrapDnaPassportOut,
    status_code=status.HTTP_201_CREATED,
)
def issue_or_sync_from_source(
    payload: ScrapDnaFromSourceRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ScrapDnaPassportOut:
    """Creates or idempotently synchronizes a ScrapDNA passport from a real listing, pickup, lot, pool, auction, or batch."""
    return scrap_dna_service.create_or_sync_from_source(db, current_user, payload)


@router.get("", response_model=List[ScrapDnaPassportOut])
def list_my_passports(
    limit: int = Query(default=50, ge=1, le=200),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[ScrapDnaPassportOut]:
    """Lists ScrapDNA passports held, created, or contributed to by the authenticated user."""
    query = db.query(ScrapDnaPassport)
    if current_user.role != UserRole.admin.value:
        contrib_passport_ids = select(ScrapDnaProvenanceLink.child_passport_id).where(
            ScrapDnaProvenanceLink.contributor_user_id == current_user.id
        )
        query = query.filter(
            or_(
                ScrapDnaPassport.created_by_user_id == current_user.id,
                ScrapDnaPassport.current_custodian_id == current_user.id,
                ScrapDnaPassport.household_user_id == current_user.id,
                ScrapDnaPassport.collector_user_id == current_user.id,
                ScrapDnaPassport.recycler_user_id == current_user.id,
                ScrapDnaPassport.id.in_(contrib_passport_ids),
            )
        )
    rows = query.order_by(ScrapDnaPassport.created_at.desc()).limit(limit).all()
    return [scrap_dna_service.serialize_auth_passport(db, r) for r in rows]


@router.get("/public/{passport_code}", response_model=PublicScrapDnaOut)
def get_public_passport_verification(
    passport_code: str,
    db: Session = Depends(get_db),
) -> PublicScrapDnaOut:
    """Privacy-safe public QR verification returning non-PII traceability & integrity fields only."""
    normalized = scrap_dna_service.normalize_code(passport_code)
    passport = (
        db.query(ScrapDnaPassport)
        .filter(ScrapDnaPassport.passport_code == normalized)
        .first()
    )
    if passport is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"ScrapDNA passport '{normalized}' not found.",
        )
    return scrap_dna_service.serialize_public_passport(passport)


@router.get("/{passport_code}", response_model=ScrapDnaPassportOut)
def get_passport_by_code(
    passport_code: str,
    db: Session = Depends(get_db),
) -> ScrapDnaPassportOut:
    """Retrieves a ScrapDNA passport by code/QR URI."""
    normalized = scrap_dna_service.normalize_code(passport_code)
    passport = (
        db.query(ScrapDnaPassport)
        .filter(ScrapDnaPassport.passport_code == normalized)
        .first()
    )
    if passport is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"ScrapDNA passport '{normalized}' not found.",
        )
    return scrap_dna_service.serialize_auth_passport(db, passport)


def _assert_custody_authority(
    db: Session, passport: ScrapDnaPassport, current_user: User
) -> None:
    if scrap_dna_service.is_expired(passport):
        raise HTTPException(
            status_code=status.HTTP_410_GONE,
            detail="This ScrapDNA passport has expired and can no longer be modified.",
        )
    if not scrap_dna_service.signature_valid(passport) or not scrap_dna_service.event_chain_valid(
        passport
    ):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Passport integrity verification failed.",
        )

    can_mutate = (
        current_user.role == UserRole.admin.value
        or scrap_dna_service._is_authorized_stakeholder(db, passport, current_user)
        or current_user.role in {UserRole.kabadiwala.value, UserRole.recycler.value}
    )
    if not can_mutate:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You are not authorized to record custody transitions on this passport.",
        )


@router.post("/{passport_code}/events", response_model=ScrapDnaPassportOut)
def append_custody_event(
    passport_code: str,
    payload: ScrapDnaEventCreateRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ScrapDnaPassportOut:
    """Appends an idempotent hash-linked chain-of-custody checkpoint event."""
    normalized = scrap_dna_service.normalize_code(passport_code)
    passport = with_row_lock(
        db.query(ScrapDnaPassport).filter(ScrapDnaPassport.passport_code == normalized),
        db,
    ).first()
    if passport is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"ScrapDNA passport '{normalized}' not found.",
        )

    _assert_custody_authority(db, passport, current_user)

    prev_custodian = passport.current_custodian_id
    passport.current_stage = payload.stage
    passport.current_custodian_id = current_user.id
    if payload.recorded_quantity is not None:
        passport.current_quantity = payload.recorded_quantity

    _, created = scrap_dna_service._append_event(
        db,
        passport,
        event_type=payload.event_type or "custody_checkpoint",
        stage=payload.stage,
        actor_user=current_user,
        previous_custodian_id=prev_custodian,
        next_custodian_id=current_user.id,
        recorded_quantity=payload.recorded_quantity or passport.current_quantity,
        verification_status="verified",
        client_event_id=payload.client_event_id,
        location=payload.location or current_user.area or current_user.city,
        notes=payload.notes,
    )
    if created:
        db.add(
            AuditLog(
                actor_user_id=current_user.id,
                action="scrap_dna.event_recorded",
                resource_type="scrap_dna_passport",
                resource_id=passport.id,
                detail=f"stage={payload.stage}",
            )
        )
    db.commit()
    db.refresh(passport)
    return scrap_dna_service.serialize_auth_passport(db, passport)


@router.post("/{passport_code}/transfer", response_model=ScrapDnaPassportOut)
def transfer_passport_custody(
    passport_code: str,
    payload: ScrapDnaTransferRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ScrapDnaPassportOut:
    """Transfers custody of a non-expired passport to a verified recipient user."""
    normalized = scrap_dna_service.normalize_code(passport_code)
    passport = with_row_lock(
        db.query(ScrapDnaPassport).filter(ScrapDnaPassport.passport_code == normalized),
        db,
    ).first()
    if passport is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"ScrapDNA passport '{normalized}' not found.",
        )

    if scrap_dna_service.is_expired(passport):
        raise HTTPException(
            status_code=status.HTTP_410_GONE,
            detail="Cannot transfer custody of an expired ScrapDNA passport.",
        )
    if not scrap_dna_service.signature_valid(passport) or not scrap_dna_service.event_chain_valid(
        passport
    ):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Passport cryptographic integrity verification failed.",
        )

    is_holder_or_admin = (
        current_user.role == UserRole.admin.value
        or current_user.id == passport.current_custodian_id
        or current_user.id == passport.created_by_user_id
    )
    if not is_holder_or_admin:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the current custodian or issuer can transfer custody.",
        )

    recipient = db.query(User).filter(User.id == payload.to_custodian_id).first()
    if recipient is None or not recipient.is_active:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Target recipient account not found or inactive.",
        )

    prev_custodian = passport.current_custodian_id
    passport.current_custodian_id = recipient.id
    passport.current_stage = payload.stage
    if payload.recorded_quantity is not None:
        passport.current_quantity = payload.recorded_quantity
    if passport.verification_status == "unverified":
        passport.verification_status = "custody_verified"

    scrap_dna_service._append_event(
        db,
        passport,
        event_type="custody_transferred",
        stage=payload.stage,
        actor_user=current_user,
        previous_custodian_id=prev_custodian,
        next_custodian_id=recipient.id,
        recorded_quantity=payload.recorded_quantity or passport.current_quantity,
        verification_status="verified",
        client_event_id=payload.client_event_id,
        location=payload.location or recipient.area or recipient.city,
        notes=payload.notes or f"Custody transferred to {recipient.role}",
    )
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="scrap_dna.custody_transferred",
            resource_type="scrap_dna_passport",
            resource_id=passport.id,
            detail=f"to={recipient.id};stage={payload.stage}",
        )
    )
    db.commit()
    db.refresh(passport)
    return scrap_dna_service.serialize_auth_passport(db, passport)


@router.post("/{passport_code}/evidence", response_model=ScrapDnaPassportOut)
async def upload_passport_evidence(
    passport_code: str,
    evidence_type: str = Form(...),
    title: str = Form(...),
    notes: Optional[str] = Form(default=None),
    event_id: Optional[str] = Form(default=None),
    file: UploadFile = File(...),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ScrapDnaPassportOut:
    """Attaches validated photo or PDF evidence to a ScrapDNA passport."""
    return await scrap_dna_service.upload_evidence(
        db,
        passport_code,
        current_user,
        evidence_type=evidence_type,
        title=title,
        notes=notes,
        event_id=event_id,
        file=file,
    )


@router.get("/{passport_code}/evidence/{evidence_id}/file")
def download_passport_evidence(
    passport_code: str,
    evidence_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Serves private evidence files strictly to authorized lifecycle stakeholders."""
    path, media_type = scrap_dna_service.get_evidence_file(
        db, passport_code, evidence_id, current_user
    )
    return FileResponse(path=str(path), media_type=media_type)


@router.post("/{passport_code}/processing", response_model=ScrapDnaPassportOut)
def update_passport_processing(
    passport_code: str,
    payload: ScrapDnaProcessingRequest,
    current_user: User = Depends(
        require_roles(UserRole.recycler.value, UserRole.admin.value)
    ),
    db: Session = Depends(get_db),
) -> ScrapDnaPassportOut:
    """Records recycler processing status while distinguishing declared vs certified claims."""
    return scrap_dna_service.record_processing_stage(
        db, passport_code, current_user, payload
    )


@router.post("/{passport_code}/admin-audit", response_model=ScrapDnaPassportOut)
def admin_audit_passport(
    passport_code: str,
    payload: ScrapDnaAdminAuditRequest,
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> ScrapDnaPassportOut:
    """Admin-only independent verification or audit correction entry."""
    return scrap_dna_service.record_admin_audit(db, passport_code, admin_user, payload)
