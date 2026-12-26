"""Service layer for Advanced ScrapDNA Digital Material Passports & Traceability (Phase 5)."""

from __future__ import annotations

import hashlib
import hmac
import io
import uuid
from collections import defaultdict
from datetime import datetime, timedelta, timezone
from decimal import Decimal, ROUND_HALF_UP
from pathlib import Path
from typing import Dict, Iterable, List, Optional, Tuple

from fastapi import HTTPException, UploadFile, status
from PIL import Image, UnidentifiedImageError
from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from app.core.config import BACKEND_ROOT, settings
from app.db.session import with_row_lock
from app.models.auction import AuctionAward, ScrapAuction
from app.models.collector_business import CollectorInventoryItem
from app.models.collector_pooling import PoolContribution, ScrapPool
from app.models.listing import WasteListing
from app.models.pickup import PickupRequest
from app.models.recycler import RecyclerBatch
from app.models.scrap_dna import (
    ScrapDnaEvent,
    ScrapDnaEvidence,
    ScrapDnaPassport,
    ScrapDnaProvenanceLink,
)
from app.models.user import AuditLog, User, UserRole
from app.schemas.scrap_dna import (
    PublicScrapDnaEventOut,
    PublicScrapDnaOut,
    ScrapDnaAdminAuditRequest,
    ScrapDnaCreateRequest,
    ScrapDnaEventCreateRequest,
    ScrapDnaEventOut,
    ScrapDnaEvidenceOut,
    ScrapDnaFromSourceRequest,
    ScrapDnaPassportOut,
    ScrapDnaProcessingRequest,
    ScrapDnaProvenanceOut,
    ScrapDnaTransferRequest,
    VALID_EVIDENCE_TYPES,
)
from app.services.collector_business_service import ZERO_QTY, quantize_qty

EVIDENCE_UPLOAD_DIR = BACKEND_ROOT / "uploads" / "scrap_dna"
ALLOWED_IMAGE_FORMATS = {
    "JPEG": (".jpg", "image/jpeg"),
    "PNG": (".png", "image/png"),
    "WEBP": (".webp", "image/webp"),
}
MAX_EVIDENCE_BYTES = 5 * 1024 * 1024
PCT_QUANT = Decimal("0.01")

PROCESSING_TO_PASSPORT_STAGE = {
    "received": "received_by_recycler",
    "quality_inspected": "received_by_recycler",
    "sorting": "processed",
    "processed": "processed",
    "recycled_recovered": "recycled_recovered",
    "rejected_disposed": "rejected_disposed",
}


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def normalize_code(raw: str) -> str:
    cleaned = raw.strip().upper()
    if cleaned.startswith("KABADISETU://SCRAPDNA/"):
        cleaned = cleaned.split("/")[-1]
    return cleaned


def compute_passport_hmac(
    passport_code: str, material_category: str, weight_kg: float
) -> str:
    """Preserves legacy Phase 3 HMAC-SHA256 signature verification."""
    msg = f"{passport_code}|{material_category}|{weight_kg:.3f}".encode("utf-8")
    return hmac.new(settings.SECRET_KEY.encode("utf-8"), msg, hashlib.sha256).hexdigest()


def compute_event_hash(
    *,
    passport_id: str,
    sequence_no: int,
    event_type: str,
    stage: str,
    recorded_quantity: Optional[Decimal],
    actor_user_id: Optional[str],
    prev_event_hash: Optional[str],
) -> str:
    qty_str = f"{quantize_qty(recorded_quantity):.3f}" if recorded_quantity is not None else "-"
    msg = (
        f"{passport_id}|{sequence_no}|{event_type}|{stage}|{qty_str}|"
        f"{actor_user_id or '-'}|{prev_event_hash or 'GENESIS'}"
    ).encode("utf-8")
    return hmac.new(settings.SECRET_KEY.encode("utf-8"), msg, hashlib.sha256).hexdigest()


def is_expired(passport: ScrapDnaPassport) -> bool:
    if passport.expires_at is None:
        return False
    exp = passport.expires_at
    if exp.tzinfo is None:
        exp = exp.replace(tzinfo=timezone.utc)
    return exp <= _utcnow()


def signature_valid(passport: ScrapDnaPassport) -> bool:
    if not passport.integrity_hash:
        return True
    expected = compute_passport_hmac(
        passport.passport_code,
        passport.material_category,
        passport.weight_kg,
    )
    return hmac.compare_digest(passport.integrity_hash, expected)


def event_chain_valid(passport: ScrapDnaPassport) -> bool:
    events = sorted(
        passport.events or [],
        key=lambda e: (e.sequence_no or 0, e.created_at),
    )
    prev_hash: Optional[str] = None
    for idx, ev in enumerate(events, start=1):
        # Legacy events without event_hash preserve pre-Phase-5 compatibility cleanly
        if ev.event_hash is None:
            continue
        if (ev.prev_event_hash or None) != prev_hash:
            return False
        expected = compute_event_hash(
            passport_id=passport.id,
            sequence_no=ev.sequence_no or idx,
            event_type=ev.event_type or "custody_checkpoint",
            stage=ev.stage,
            recorded_quantity=ev.recorded_quantity,
            actor_user_id=ev.actor_user_id,
            prev_event_hash=ev.prev_event_hash,
        )
        if not hmac.compare_digest(ev.event_hash, expected):
            return False
        prev_hash = ev.event_hash
    return True


def _user_map(db: Session, user_ids: Iterable[str]) -> Dict[str, User]:
    ids = {uid for uid in user_ids if uid}
    if not ids:
        return {}
    rows = db.scalars(select(User).where(User.id.in_(ids))).all()
    return {row.id: row for row in rows}


def _append_event(
    db: Session,
    passport: ScrapDnaPassport,
    *,
    event_type: str,
    stage: str,
    actor_user: Optional[User],
    previous_custodian_id: Optional[str] = None,
    next_custodian_id: Optional[str] = None,
    recorded_quantity: Optional[Decimal] = None,
    related_resource_type: Optional[str] = None,
    related_resource_id: Optional[str] = None,
    verification_status: str = "verified",
    client_event_id: Optional[str] = None,
    location: Optional[str] = None,
    notes: Optional[str] = None,
    created_at: Optional[datetime] = None,
) -> Tuple[ScrapDnaEvent, bool]:
    """Append an idempotent hash-linked ScrapDNA event. Returns (event, created)."""
    if client_event_id:
        existing = db.scalar(
            select(ScrapDnaEvent).where(
                ScrapDnaEvent.passport_id == passport.id,
                ScrapDnaEvent.client_event_id == client_event_id,
            )
        )
        if existing is not None:
            return existing, False

    last_ev = db.scalar(
        select(ScrapDnaEvent)
        .where(ScrapDnaEvent.passport_id == passport.id)
        .order_by(ScrapDnaEvent.sequence_no.desc(), ScrapDnaEvent.created_at.desc())
    )
    next_seq = (last_ev.sequence_no + 1) if last_ev and last_ev.sequence_no else 1
    prev_hash = last_ev.event_hash if last_ev else None

    actor_id = actor_user.id if actor_user else None
    actor_role = actor_user.role if actor_user else None
    ev_hash = compute_event_hash(
        passport_id=passport.id,
        sequence_no=next_seq,
        event_type=event_type,
        stage=stage,
        recorded_quantity=recorded_quantity,
        actor_user_id=actor_id,
        prev_event_hash=prev_hash,
    )

    ev = ScrapDnaEvent(
        passport_id=passport.id,
        sequence_no=next_seq,
        event_type=event_type,
        actor_user_id=actor_id,
        actor_role=actor_role,
        previous_custodian_id=previous_custodian_id,
        next_custodian_id=next_custodian_id,
        stage=stage,
        recorded_quantity=quantize_qty(recorded_quantity)
        if recorded_quantity is not None
        else None,
        related_resource_type=related_resource_type,
        related_resource_id=related_resource_id,
        verification_status=verification_status,
        client_event_id=client_event_id,
        location=location,
        notes=notes,
        prev_event_hash=prev_hash,
        event_hash=ev_hash,
        created_at=created_at or _utcnow(),
    )
    db.add(ev)
    db.flush()
    return ev, True


def _is_authorized_stakeholder(
    db: Session, passport: ScrapDnaPassport, user: User
) -> bool:
    if user.role == UserRole.admin.value:
        return True
    if user.id in {
        passport.created_by_user_id,
        passport.current_custodian_id,
        passport.household_user_id,
        passport.collector_user_id,
        passport.recycler_user_id,
    }:
        return True
    contrib_match = db.scalar(
        select(ScrapDnaProvenanceLink.id).where(
            ScrapDnaProvenanceLink.child_passport_id == passport.id,
            ScrapDnaProvenanceLink.contributor_user_id == user.id,
        )
    )
    return contrib_match is not None


def serialize_auth_passport(
    db: Session, passport: ScrapDnaPassport
) -> ScrapDnaPassportOut:
    events = sorted(
        passport.events or [],
        key=lambda e: (e.sequence_no or 0, e.created_at),
    )
    links = passport.provenance_links or []
    evidences = passport.evidences or []

    uids = {
        passport.current_custodian_id,
        *[e.actor_user_id for e in events if e.actor_user_id],
        *[l.contributor_user_id for l in links],
    }
    users = _user_map(db, [u for u in uids if u])

    auction_payment_status: Optional[str] = None
    auction_code: Optional[str] = None
    declared_vs_received_diff_kg: Optional[Decimal] = None

    if passport.auction_id:
        auction = db.get(ScrapAuction, passport.auction_id)
        if auction:
            auction_code = auction.auction_code
    if passport.auction_award_id:
        award = db.get(AuctionAward, passport.auction_award_id)
        if award:
            auction_payment_status = award.payment_status
            if award.measured_weight_kg is not None:
                declared_kg = quantize_qty(
                    passport.initial_quantity
                    if passport.initial_quantity is not None
                    else Decimal(str(passport.weight_kg))
                )
                declared_vs_received_diff_kg = quantize_qty(
                    Decimal(award.measured_weight_kg) - declared_kg
                )
    elif passport.batch_id:
        batch = db.get(RecyclerBatch, passport.batch_id)
        if batch and batch.declared_weight_kg is not None:
            declared_vs_received_diff_kg = quantize_qty(
                Decimal(str(batch.intake_weight_kg))
                - Decimal(str(batch.declared_weight_kg))
            )

    return ScrapDnaPassportOut(
        id=passport.id,
        passport_code=passport.passport_code,
        qr_payload=passport.qr_payload,
        source_type=passport.source_type,
        listing_id=passport.listing_id,
        pickup_id=passport.pickup_id,
        collector_inventory_item_id=passport.collector_inventory_item_id,
        collector_group_id=passport.collector_group_id,
        scrap_pool_id=passport.scrap_pool_id,
        auction_id=passport.auction_id,
        auction_award_id=passport.auction_award_id,
        batch_id=passport.batch_id,
        household_user_id=passport.household_user_id,
        collector_user_id=passport.collector_user_id,
        recycler_user_id=passport.recycler_user_id,
        material_category=passport.material_category,
        material_grade=passport.material_grade,
        quality=passport.quality,
        weight_kg=passport.weight_kg,
        initial_quantity=quantize_qty(passport.initial_quantity)
        if passport.initial_quantity is not None
        else quantize_qty(Decimal(str(passport.weight_kg))),
        current_quantity=quantize_qty(passport.current_quantity)
        if passport.current_quantity is not None
        else quantize_qty(Decimal(str(passport.weight_kg))),
        unit=passport.unit,
        origin_city=passport.origin_city,
        created_by_user_id=passport.created_by_user_id,
        current_custodian_id=passport.current_custodian_id,
        current_custodian_name=users.get(passport.current_custodian_id).full_name
        if passport.current_custodian_id and users.get(passport.current_custodian_id)
        else None,
        current_stage=passport.current_stage,
        verification_status=passport.verification_status,
        processing_status=passport.processing_status,
        processing_claim_level=passport.processing_claim_level,
        auction_payment_status=auction_payment_status,
        auction_code=auction_code,
        declared_vs_received_diff_kg=declared_vs_received_diff_kg,
        expires_at=passport.expires_at,
        is_expired=is_expired(passport),
        signature_valid=signature_valid(passport),
        event_chain_valid=event_chain_valid(passport),
        created_at=passport.created_at,
        updated_at=passport.updated_at,
        events=[
            ScrapDnaEventOut(
                id=e.id,
                passport_id=e.passport_id,
                sequence_no=e.sequence_no,
                event_type=e.event_type,
                actor_user_id=e.actor_user_id,
                actor_name=users.get(e.actor_user_id).full_name
                if e.actor_user_id and users.get(e.actor_user_id)
                else None,
                actor_role=e.actor_role,
                previous_custodian_id=e.previous_custodian_id,
                next_custodian_id=e.next_custodian_id,
                stage=e.stage,
                recorded_quantity=quantize_qty(e.recorded_quantity)
                if e.recorded_quantity is not None
                else None,
                related_resource_type=e.related_resource_type,
                related_resource_id=e.related_resource_id,
                verification_status=e.verification_status,
                location=e.location,
                notes=e.notes,
                prev_event_hash=e.prev_event_hash,
                event_hash=e.event_hash,
                created_at=e.created_at,
            )
            for e in events
        ],
        provenance_links=[
            ScrapDnaProvenanceOut(
                id=l.id,
                child_passport_id=l.child_passport_id,
                parent_passport_id=l.parent_passport_id,
                scrap_pool_id=l.scrap_pool_id,
                pool_contribution_id=l.pool_contribution_id,
                collector_inventory_item_id=l.collector_inventory_item_id,
                contributor_user_id=l.contributor_user_id,
                contributor_name=users.get(l.contributor_user_id).full_name
                if users.get(l.contributor_user_id)
                else None,
                contributed_quantity=quantize_qty(l.contributed_quantity),
                unit=l.unit,
                share_percentage=l.share_percentage,
                created_at=l.created_at,
            )
            for l in links
        ],
        evidences=[
            ScrapDnaEvidenceOut(
                id=ev.id,
                passport_id=ev.passport_id,
                event_id=ev.event_id,
                uploaded_by_user_id=ev.uploaded_by_user_id,
                uploaded_by_role=ev.uploaded_by_role,
                evidence_type=ev.evidence_type,
                title=ev.title,
                content_type=ev.content_type,
                file_size_bytes=ev.file_size_bytes,
                sha256_digest=ev.sha256_digest,
                is_private=ev.is_private,
                file_url=f"/api/v1/scrap-dna/{passport.passport_code}/evidence/{ev.id}/file",
                notes=ev.notes,
                created_at=ev.created_at,
            )
            for ev in evidences
        ],
    )


def serialize_public_passport(passport: ScrapDnaPassport) -> PublicScrapDnaOut:
    """Zero-PII public QR verification view."""
    events = sorted(
        passport.events or [],
        key=lambda e: (e.sequence_no or 0, e.created_at),
    )
    contributors = {l.contributor_user_id for l in (passport.provenance_links or [])}
    return PublicScrapDnaOut(
        passport_code=passport.passport_code,
        qr_payload=passport.qr_payload,
        source_type=passport.source_type,
        material_category=passport.material_category,
        material_grade=passport.material_grade,
        quality=passport.quality,
        weight_kg=passport.weight_kg,
        unit=passport.unit,
        origin_city=passport.origin_city,
        current_stage=passport.current_stage,
        verification_status=passport.verification_status,
        processing_status=passport.processing_status,
        processing_claim_level=passport.processing_claim_level,
        evidence_count=len(passport.evidences or []),
        contributor_count=len(contributors),
        expires_at=passport.expires_at,
        is_expired=is_expired(passport),
        signature_valid=signature_valid(passport),
        event_chain_valid=event_chain_valid(passport),
        created_at=passport.created_at,
        events=[PublicScrapDnaEventOut.model_validate(e) for e in events],
    )


def issue_manual_passport(
    db: Session,
    current_user: User,
    payload: ScrapDnaCreateRequest,
) -> ScrapDnaPassportOut:
    """Issues a standalone or explicitly linked ScrapDNA QR passport (no duplicate sources)."""
    if payload.listing_id:
        existing = db.scalar(
            select(ScrapDnaPassport).where(ScrapDnaPassport.listing_id == payload.listing_id)
        )
        if existing:
            raise HTTPException(status_code=409, detail="A ScrapDNA passport already exists for this listing.")
    if payload.pickup_id:
        existing = db.scalar(
            select(ScrapDnaPassport).where(ScrapDnaPassport.pickup_id == payload.pickup_id)
        )
        if existing:
            raise HTTPException(status_code=409, detail="A ScrapDNA passport already exists for this pickup.")

    passport_code = f"SDNA-{uuid.uuid4().hex[:10].upper()}"
    qr_payload = f"kabadisetu://scrapdna/{passport_code}"
    category = payload.material_category.strip()
    expires_at = _utcnow() + timedelta(days=payload.expires_in_days)
    digest = compute_passport_hmac(passport_code, category, payload.weight_kg)
    qty = quantize_qty(Decimal(str(payload.weight_kg)))

    passport = ScrapDnaPassport(
        passport_code=passport_code,
        qr_payload=qr_payload,
        source_type="pickup" if payload.pickup_id else ("listing" if payload.listing_id else "manual"),
        listing_id=payload.listing_id,
        pickup_id=payload.pickup_id,
        batch_id=payload.batch_id,
        household_user_id=current_user.id if current_user.role == UserRole.household.value else None,
        collector_user_id=current_user.id if current_user.role == UserRole.kabadiwala.value else None,
        recycler_user_id=current_user.id if current_user.role == UserRole.recycler.value else None,
        material_category=category,
        material_grade=payload.material_grade,
        quality=payload.quality,
        weight_kg=payload.weight_kg,
        initial_quantity=qty,
        current_quantity=qty,
        unit=payload.unit,
        origin_city=payload.origin_city or current_user.city,
        created_by_user_id=current_user.id,
        current_custodian_id=current_user.id,
        current_stage=payload.initial_stage,
        verification_status="unverified",
        expires_at=expires_at,
        integrity_hash=digest,
    )
    db.add(passport)
    db.flush()

    _append_event(
        db,
        passport,
        event_type="passport_issued",
        stage=payload.initial_stage,
        actor_user=current_user,
        next_custodian_id=current_user.id,
        recorded_quantity=qty,
        verification_status="declared",
        location=payload.location or current_user.area or current_user.city,
        notes=payload.notes or "Passport initialized.",
    )
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="scrap_dna.issued",
            resource_type="scrap_dna_passport",
            resource_id=passport.id,
            detail=f"code={passport_code}",
        )
    )
    db.commit()
    db.refresh(passport)
    return serialize_auth_passport(db, passport)


def create_or_sync_from_source(
    db: Session,
    current_user: User,
    payload: ScrapDnaFromSourceRequest,
) -> ScrapDnaPassportOut:
    """Create or idempotently synchronize a real ScrapDNA passport from an ecosystem workflow entity."""
    src_type = payload.source_type
    src_id = payload.source_id

    if src_type == "collective_pool":
        pool = db.scalar(
            with_row_lock(select(ScrapPool).where(ScrapPool.id == src_id), db)
        )
        if not pool:
            raise HTTPException(status_code=404, detail="Scrap pool not found.")
        contribs = db.scalars(
            select(PoolContribution).where(
                PoolContribution.pool_id == pool.id,
                PoolContribution.status.in_(("accepted", "reserved", "completed")),
            )
        ).all()
        if not contribs:
            raise HTTPException(status_code=409, detail="Pool has no accepted/completed contributions to trace.")

        existing = db.scalar(
            with_row_lock(
                select(ScrapDnaPassport).where(ScrapDnaPassport.scrap_pool_id == pool.id),
                db,
            )
        )
        if existing:
            _sync_linked_auction_and_batch(db, existing, current_user)
            db.commit()
            db.refresh(existing)
            return serialize_auth_passport(db, existing)

        total_qty = quantize_qty(sum((Decimal(c.quantity) for c in contribs), ZERO_QTY))
        weight_kg = float(total_qty * Decimal("1000") if pool.unit == "ton" else total_qty)
        code = f"SDNA-{uuid.uuid4().hex[:10].upper()}"
        digest = compute_passport_hmac(code, pool.material_category, weight_kg)

        passport = ScrapDnaPassport(
            passport_code=code,
            qr_payload=f"kabadisetu://scrapdna/{code}",
            source_type="collective_pool",
            collector_group_id=pool.group_id,
            scrap_pool_id=pool.id,
            collector_user_id=pool.created_by_user_id,
            material_category=pool.material_category,
            material_grade=pool.material_grade,
            quality=pool.accepted_quality if pool.accepted_quality in ("clean", "mixed", "graded") else "clean",
            weight_kg=weight_kg,
            initial_quantity=total_qty,
            current_quantity=total_qty,
            unit=pool.unit,
            origin_city=pool.city or current_user.city,
            created_by_user_id=current_user.id,
            current_custodian_id=pool.created_by_user_id,
            current_stage="pooled",
            verification_status="custody_verified" if pool.status == "completed" else "unverified",
            expires_at=_utcnow() + timedelta(days=payload.expires_in_days),
            integrity_hash=digest,
        )
        db.add(passport)
        db.flush()

        _append_event(
            db,
            passport,
            event_type="collective_pool_created",
            stage="pooled",
            actor_user=current_user,
            next_custodian_id=pool.created_by_user_id,
            recorded_quantity=total_qty,
            related_resource_type="scrap_pool",
            related_resource_id=pool.id,
            verification_status="verified" if pool.status == "completed" else "declared",
            client_event_id=f"pool-init-{pool.id}",
            location=pool.city,
            notes=f"Collective pool '{pool.title}' passport created ({pool.status}).",
        )

        # Preserve individual contributor provenance links + parent lot passport references
        qty_by_contrib = contribs
        for c in qty_by_contrib:
            share_pct = (
                (Decimal(c.quantity) / total_qty) * Decimal("100")
            ).quantize(PCT_QUANT, rounding=ROUND_HALF_UP)
            parent_pp = None
            if c.inventory_item_id:
                parent_pp = db.scalar(
                    select(ScrapDnaPassport.id).where(
                        ScrapDnaPassport.collector_inventory_item_id == c.inventory_item_id
                    )
                )
            db.add(
                ScrapDnaProvenanceLink(
                    child_passport_id=passport.id,
                    parent_passport_id=parent_pp,
                    scrap_pool_id=pool.id,
                    pool_contribution_id=c.id,
                    collector_inventory_item_id=c.inventory_item_id,
                    contributor_user_id=c.collector_user_id,
                    contributed_quantity=quantize_qty(c.quantity),
                    unit=c.unit,
                    share_percentage=share_pct,
                )
            )

        _sync_linked_auction_and_batch(db, passport, current_user)
        db.commit()
        db.refresh(passport)
        return serialize_auth_passport(db, passport)

    if src_type == "auction":
        auction = db.scalar(
            with_row_lock(select(ScrapAuction).where(ScrapAuction.id == src_id), db)
        )
        if not auction:
            raise HTTPException(status_code=404, detail="Auction not found.")

        if auction.scrap_pool_id:
            # Reuse collective pool provenance seamlessly so pool & collective auction share 1 unified passport!
            existing_pool_pp = db.scalar(
                select(ScrapDnaPassport).where(
                    ScrapDnaPassport.scrap_pool_id == auction.scrap_pool_id
                )
            )
            if existing_pool_pp is None:
                create_or_sync_from_source(
                    db,
                    current_user,
                    ScrapDnaFromSourceRequest(
                        source_type="collective_pool",
                        source_id=auction.scrap_pool_id,
                        expires_in_days=payload.expires_in_days,
                    ),
                )
                existing_pool_pp = db.scalar(
                    select(ScrapDnaPassport).where(
                        ScrapDnaPassport.scrap_pool_id == auction.scrap_pool_id
                    )
                )
            if existing_pool_pp:
                existing_pool_pp.auction_id = auction.id
                _sync_linked_auction_and_batch(db, existing_pool_pp, current_user)
                db.commit()
                db.refresh(existing_pool_pp)
                return serialize_auth_passport(db, existing_pool_pp)

        existing = db.scalar(
            select(ScrapDnaPassport).where(ScrapDnaPassport.auction_id == auction.id)
        )
        if existing:
            _sync_linked_auction_and_batch(db, existing, current_user)
            db.commit()
            db.refresh(existing)
            return serialize_auth_passport(db, existing)

        weight_kg = float(
            Decimal(auction.quantity) * Decimal("1000")
            if auction.unit == "ton"
            else auction.quantity
        )
        code = f"SDNA-{uuid.uuid4().hex[:10].upper()}"
        digest = compute_passport_hmac(code, auction.material_category, weight_kg)
        passport = ScrapDnaPassport(
            passport_code=code,
            qr_payload=f"kabadisetu://scrapdna/{code}",
            source_type="auction",
            listing_id=auction.waste_listing_id,
            collector_inventory_item_id=auction.collector_inventory_item_id,
            collector_group_id=auction.collector_group_id,
            scrap_pool_id=auction.scrap_pool_id,
            auction_id=auction.id,
            household_user_id=auction.seller_user_id
            if auction.waste_listing_id
            else None,
            collector_user_id=auction.seller_user_id
            if auction.collector_inventory_item_id
            else None,
            material_category=auction.material_category,
            material_grade=auction.material_grade,
            quality=auction.quality,
            weight_kg=weight_kg,
            initial_quantity=quantize_qty(auction.quantity),
            current_quantity=quantize_qty(auction.quantity),
            unit=auction.unit,
            origin_city=auction.city,
            created_by_user_id=current_user.id,
            current_custodian_id=auction.seller_user_id,
            current_stage="auctioned",
            verification_status="unverified",
            expires_at=_utcnow() + timedelta(days=payload.expires_in_days),
            integrity_hash=digest,
        )
        db.add(passport)
        db.flush()
        _append_event(
            db,
            passport,
            event_type="auction_listed",
            stage="auctioned",
            actor_user=current_user,
            next_custodian_id=auction.seller_user_id,
            recorded_quantity=quantize_qty(auction.quantity),
            related_resource_type="scrap_auction",
            related_resource_id=auction.id,
            verification_status="verified",
            client_event_id=f"auction-init-{auction.id}",
            location=auction.city,
            notes=f"Linked to auction {auction.auction_code}.",
        )
        _sync_linked_auction_and_batch(db, passport, current_user)
        db.commit()
        db.refresh(passport)
        return serialize_auth_passport(db, passport)

    if src_type == "listing":
        listing = db.get(WasteListing, src_id)
        if not listing:
            raise HTTPException(status_code=404, detail="Waste listing not found.")
        existing = db.scalar(
            select(ScrapDnaPassport).where(ScrapDnaPassport.listing_id == listing.id)
        )
        if existing:
            return serialize_auth_passport(db, existing)
        code = f"SDNA-{uuid.uuid4().hex[:10].upper()}"
        digest = compute_passport_hmac(code, listing.category, listing.estimated_weight_kg)
        qty = quantize_qty(Decimal(str(listing.estimated_weight_kg)))
        passport = ScrapDnaPassport(
            passport_code=code,
            qr_payload=f"kabadisetu://scrapdna/{code}",
            source_type="listing",
            listing_id=listing.id,
            household_user_id=listing.household_id,
            material_category=listing.category,
            quality=listing.condition if listing.condition in ("clean", "mixed", "graded") else "clean",
            weight_kg=listing.estimated_weight_kg,
            initial_quantity=qty,
            current_quantity=qty,
            unit="kg",
            origin_city=listing.city,
            created_by_user_id=current_user.id,
            current_custodian_id=listing.household_id,
            current_stage="listed",
            verification_status="unverified",
            expires_at=_utcnow() + timedelta(days=payload.expires_in_days),
            integrity_hash=digest,
        )
        db.add(passport)
        db.flush()
        _append_event(
            db,
            passport,
            event_type="listing_created",
            stage="listed",
            actor_user=current_user,
            next_custodian_id=listing.household_id,
            recorded_quantity=qty,
            related_resource_type="waste_listing",
            related_resource_id=listing.id,
            verification_status="declared",
            client_event_id=f"listing-init-{listing.id}",
            location=listing.city,
            notes=f"Created from household listing '{listing.title}'.",
        )
        db.commit()
        db.refresh(passport)
        return serialize_auth_passport(db, passport)

    if src_type == "pickup":
        pickup = db.get(PickupRequest, src_id)
        if not pickup:
            raise HTTPException(status_code=404, detail="Pickup request not found.")
        existing = db.scalar(
            select(ScrapDnaPassport).where(ScrapDnaPassport.pickup_id == pickup.id)
        )
        if existing:
            return serialize_auth_passport(db, existing)
        listing = db.get(WasteListing, pickup.listing_id)
        weight_kg = pickup.actual_weight_kg or (listing.estimated_weight_kg if listing else 1.0)
        cat = listing.category if listing else "plastic"
        code = f"SDNA-{uuid.uuid4().hex[:10].upper()}"
        digest = compute_passport_hmac(code, cat, weight_kg)
        qty = quantize_qty(Decimal(str(weight_kg)))
        custodian = pickup.kabadiwala_id or pickup.household_id
        stage = "collected" if pickup.status in ("collected", "completed") else "listed"
        passport = ScrapDnaPassport(
            passport_code=code,
            qr_payload=f"kabadisetu://scrapdna/{code}",
            source_type="pickup",
            listing_id=pickup.listing_id,
            pickup_id=pickup.id,
            household_user_id=pickup.household_id,
            collector_user_id=pickup.kabadiwala_id,
            material_category=cat,
            weight_kg=weight_kg,
            initial_quantity=qty,
            current_quantity=qty,
            unit="kg",
            origin_city=listing.city if listing else None,
            created_by_user_id=current_user.id,
            current_custodian_id=custodian,
            current_stage=stage,
            verification_status="custody_verified"
            if pickup.household_handover_confirmed and pickup.collector_handover_confirmed
            else "unverified",
            expires_at=_utcnow() + timedelta(days=payload.expires_in_days),
            integrity_hash=digest,
        )
        db.add(passport)
        db.flush()
        _append_event(
            db,
            passport,
            event_type="pickup_linked",
            stage=stage,
            actor_user=current_user,
            previous_custodian_id=pickup.household_id,
            next_custodian_id=custodian,
            recorded_quantity=qty,
            related_resource_type="pickup_request",
            related_resource_id=pickup.id,
            verification_status="verified" if stage == "collected" else "declared",
            client_event_id=f"pickup-init-{pickup.id}",
            location=listing.city if listing else None,
            notes=f"Linked to pickup status={pickup.status}.",
        )
        db.commit()
        db.refresh(passport)
        return serialize_auth_passport(db, passport)

    if src_type == "inventory_lot":
        lot = db.get(CollectorInventoryItem, src_id)
        if not lot:
            raise HTTPException(status_code=404, detail="Collector inventory lot not found.")
        existing = db.scalar(
            select(ScrapDnaPassport).where(
                ScrapDnaPassport.collector_inventory_item_id == lot.id
            )
        )
        if existing:
            return serialize_auth_passport(db, existing)
        qty = quantize_qty(lot.initial_quantity)
        weight_kg = float(qty * Decimal("1000") if lot.unit == "ton" else qty)
        code = f"SDNA-{uuid.uuid4().hex[:10].upper()}"
        digest = compute_passport_hmac(code, lot.material_category, weight_kg)
        passport = ScrapDnaPassport(
            passport_code=code,
            qr_payload=f"kabadisetu://scrapdna/{code}",
            source_type="inventory_lot",
            collector_inventory_item_id=lot.id,
            collector_user_id=lot.collector_user_id,
            material_category=lot.material_category,
            weight_kg=weight_kg,
            initial_quantity=qty,
            current_quantity=quantize_qty(lot.available_quantity),
            unit=lot.unit,
            origin_city=current_user.city,
            created_by_user_id=current_user.id,
            current_custodian_id=lot.collector_user_id,
            current_stage="collected",
            verification_status="custody_verified",
            expires_at=_utcnow() + timedelta(days=payload.expires_in_days),
            integrity_hash=digest,
        )
        db.add(passport)
        db.flush()
        _append_event(
            db,
            passport,
            event_type="inventory_recorded",
            stage="collected",
            actor_user=current_user,
            next_custodian_id=lot.collector_user_id,
            recorded_quantity=qty,
            related_resource_type="collector_inventory_item",
            related_resource_id=lot.id,
            verification_status="verified",
            client_event_id=f"lot-init-{lot.id}",
            notes=f"Collector inventory lot ({lot.acquisition_source}).",
        )
        db.commit()
        db.refresh(passport)
        return serialize_auth_passport(db, passport)

    # recycler_batch
    batch = db.get(RecyclerBatch, src_id)
    if not batch:
        raise HTTPException(status_code=404, detail="Recycler batch not found.")
    if batch.passport_id:
        pp = db.get(ScrapDnaPassport, batch.passport_id)
        if pp:
            return serialize_auth_passport(db, pp)
    qty = quantize_qty(Decimal(str(batch.intake_weight_kg)))
    code = f"SDNA-{uuid.uuid4().hex[:10].upper()}"
    digest = compute_passport_hmac(code, batch.material_category, batch.intake_weight_kg)
    passport = ScrapDnaPassport(
        passport_code=code,
        qr_payload=f"kabadisetu://scrapdna/{code}",
        source_type="recycler_batch",
        pickup_id=batch.pickup_id,
        auction_id=batch.auction_id,
        batch_id=batch.id,
        recycler_user_id=batch.recycler_user_id,
        material_category=batch.material_category,
        weight_kg=batch.intake_weight_kg,
        initial_quantity=qty,
        current_quantity=qty,
        unit="kg",
        created_by_user_id=current_user.id,
        current_custodian_id=batch.recycler_user_id,
        current_stage=PROCESSING_TO_PASSPORT_STAGE.get(
            batch.processing_stage, "received_by_recycler"
        ),
        processing_status=batch.processing_stage
        if batch.processing_stage in PROCESSING_TO_PASSPORT_STAGE
        else "received",
        processing_claim_level=batch.processing_claim_level,
        expires_at=_utcnow() + timedelta(days=payload.expires_in_days),
        integrity_hash=digest,
    )
    db.add(passport)
    db.flush()
    batch.passport_id = passport.id
    _append_event(
        db,
        passport,
        event_type="recycler_received",
        stage=passport.current_stage,
        actor_user=current_user,
        next_custodian_id=batch.recycler_user_id,
        recorded_quantity=qty,
        related_resource_type="recycler_batch",
        related_resource_id=batch.id,
        verification_status="verified",
        client_event_id=f"batch-init-{batch.id}",
        notes=batch.notes or "Created from recycler facility batch.",
    )
    db.commit()
    db.refresh(passport)
    return serialize_auth_passport(db, passport)


def _sync_linked_auction_and_batch(
    db: Session,
    passport: ScrapDnaPassport,
    actor_user: Optional[User],
) -> None:
    """Sync genuinely recorded auction award and recycler batch intake onto a linked passport."""
    auction: Optional[ScrapAuction] = None
    if passport.auction_id:
        auction = db.get(ScrapAuction, passport.auction_id)
    elif passport.scrap_pool_id:
        auction = db.scalar(
            select(ScrapAuction).where(
                ScrapAuction.scrap_pool_id == passport.scrap_pool_id,
                ScrapAuction.status.in_(("open", "closed", "awarded", "in_settlement", "settled")),
            )
        )
        if auction:
            passport.auction_id = auction.id

    if not auction:
        return

    _append_event(
        db,
        passport,
        event_type="auction_listed",
        stage="auctioned",
        actor_user=actor_user,
        recorded_quantity=quantize_qty(auction.quantity),
        related_resource_type="scrap_auction",
        related_resource_id=auction.id,
        verification_status="verified",
        client_event_id=f"auction-listed-{auction.id}",
        location=auction.city,
        notes=f"Listed in {auction.auction_kind} auction {auction.auction_code}.",
    )
    if passport.current_stage in ("listed", "collected", "pooled"):
        passport.current_stage = "auctioned"

    award = db.scalar(select(AuctionAward).where(AuctionAward.auction_id == auction.id))
    if not award:
        return

    winner = db.get(User, award.recycler_user_id)
    winner_is_collector = winner is not None and winner.role == UserRole.kabadiwala.value
    passport.auction_award_id = award.id
    if winner_is_collector:
        passport.collector_user_id = award.recycler_user_id
    else:
        passport.recycler_user_id = award.recycler_user_id
    _append_event(
        db,
        passport,
        event_type="auction_awarded",
        stage="auctioned",
        actor_user=actor_user,
        previous_custodian_id=award.seller_user_id,
        next_custodian_id=award.recycler_user_id,
        recorded_quantity=quantize_qty(award.awarded_quantity),
        related_resource_type="auction_award",
        related_resource_id=award.id,
        verification_status="verified",
        client_event_id=f"auction-award-{award.id}",
        notes=(
            f"Awarded to winning {'collector' if winner_is_collector else 'recycler'} "
            f"(payment status: {award.payment_status})."
        ),
    )

    if award.recycler_batch_id:
        batch = db.get(RecyclerBatch, award.recycler_batch_id)
        if batch:
            passport.batch_id = batch.id
            batch.auction_id = auction.id
            batch.passport_id = passport.id
            if batch.declared_weight_kg is None:
                batch.declared_weight_kg = passport.weight_kg
            passport.current_custodian_id = award.recycler_user_id
            passport.current_quantity = quantize_qty(
                award.measured_weight_kg
                if award.measured_weight_kg is not None
                else Decimal(str(batch.intake_weight_kg))
            )
            passport.processing_status = (
                batch.processing_stage
                if batch.processing_stage in PROCESSING_TO_PASSPORT_STAGE
                else "received"
            )
            passport.processing_claim_level = batch.processing_claim_level
            passport.current_stage = PROCESSING_TO_PASSPORT_STAGE.get(
                batch.processing_stage, "received_by_recycler"
            )
            _append_event(
                db,
                passport,
                event_type="recycler_received",
                stage="received_by_recycler",
                actor_user=actor_user,
                previous_custodian_id=award.seller_user_id,
                next_custodian_id=award.recycler_user_id,
                recorded_quantity=passport.current_quantity,
                related_resource_type="recycler_batch",
                related_resource_id=batch.id,
                verification_status="verified",
                client_event_id=f"batch-intake-{batch.id}",
                notes=f"Weighed & received at facility ({batch.intake_weight_kg:.3f} kg).",
            )


def sync_passports_for_auction_award(
    db: Session,
    auction: ScrapAuction,
    actor_user: Optional[User],
) -> None:
    """Non-intrusive hook called after auction award or facility intake to keep existing passports current."""
    candidates = db.scalars(
        select(ScrapDnaPassport).where(
            or_(
                ScrapDnaPassport.auction_id == auction.id,
                ScrapDnaPassport.scrap_pool_id == auction.scrap_pool_id
                if auction.scrap_pool_id
                else ScrapDnaPassport.id == "__none__",
                ScrapDnaPassport.listing_id == auction.waste_listing_id
                if auction.waste_listing_id
                else ScrapDnaPassport.id == "__none__",
                ScrapDnaPassport.collector_inventory_item_id
                == auction.collector_inventory_item_id
                if auction.collector_inventory_item_id
                else ScrapDnaPassport.id == "__none__",
            )
        )
    ).all()
    for pp in candidates:
        pp.auction_id = auction.id
        _sync_linked_auction_and_batch(db, pp, actor_user)


async def upload_evidence(
    db: Session,
    passport_code: str,
    current_user: User,
    *,
    evidence_type: str,
    title: str,
    notes: Optional[str],
    event_id: Optional[str],
    file: UploadFile,
) -> ScrapDnaPassportOut:
    """Store validated photo or PDF evidence privately against a ScrapDNA passport."""
    cleaned_type = evidence_type.strip().lower()
    if cleaned_type not in VALID_EVIDENCE_TYPES:
        raise HTTPException(
            status_code=400,
            detail=f"Unsupported evidence_type '{evidence_type}'.",
        )

    passport = db.scalar(
        with_row_lock(
            select(ScrapDnaPassport).where(
                ScrapDnaPassport.passport_code == normalize_code(passport_code)
            ),
            db,
        )
    )
    if not passport:
        raise HTTPException(status_code=404, detail="ScrapDNA passport not found.")
    if is_expired(passport):
        raise HTTPException(status_code=410, detail="Cannot attach evidence to an expired passport.")
    if not _is_authorized_stakeholder(db, passport, current_user) and current_user.role not in (
        UserRole.kabadiwala.value,
        UserRole.recycler.value,
    ):
        raise HTTPException(status_code=403, detail="Not authorized to upload evidence to this passport.")

    raw_bytes = await file.read()
    if not raw_bytes or len(raw_bytes) > MAX_EVIDENCE_BYTES:
        raise HTTPException(
            status_code=400,
            detail="Evidence file must be non-empty and under 5 MB.",
        )

    ext: str
    content_type: str
    if raw_bytes.startswith(b"%PDF-"):
        ext = ".pdf"
        content_type = "application/pdf"
    else:
        try:
            img = Image.open(io.BytesIO(raw_bytes))
            img.verify()
            fmt = (img.format or "").upper()
        except (UnidentifiedImageError, OSError):
            raise HTTPException(
                status_code=400,
                detail="Evidence must be a valid JPEG, PNG, WEBP image or PDF document.",
            )
        if fmt not in ALLOWED_IMAGE_FORMATS:
            raise HTTPException(
                status_code=400,
                detail="Supported evidence image formats are JPEG, PNG, and WEBP.",
            )
        ext, content_type = ALLOWED_IMAGE_FORMATS[fmt]

    sha256_digest = hashlib.sha256(raw_bytes).hexdigest()
    target_dir = EVIDENCE_UPLOAD_DIR / passport.id
    target_dir.mkdir(parents=True, exist_ok=True)
    ev_id = str(uuid.uuid4())
    rel_path = f"scrap_dna/{passport.id}/{ev_id}{ext}"
    (target_dir / f"{ev_id}{ext}").write_bytes(raw_bytes)

    ev_record = ScrapDnaEvidence(
        id=ev_id,
        passport_id=passport.id,
        event_id=event_id,
        uploaded_by_user_id=current_user.id,
        uploaded_by_role=current_user.role,
        evidence_type=cleaned_type,
        title=title.strip() or cleaned_type.replace("_", " ").title(),
        file_path=rel_path,
        content_type=content_type,
        file_size_bytes=len(raw_bytes),
        sha256_digest=sha256_digest,
        is_private=True,
        notes=notes.strip() if notes else None,
    )
    db.add(ev_record)
    if passport.verification_status == "unverified":
        passport.verification_status = "evidence_attached"

    _append_event(
        db,
        passport,
        event_type="evidence_uploaded",
        stage=passport.current_stage,
        actor_user=current_user,
        recorded_quantity=passport.current_quantity,
        related_resource_type="scrap_dna_evidence",
        related_resource_id=ev_id,
        verification_status="evidence_backed",
        client_event_id=f"ev-{ev_id}",
        notes=f"Attached {cleaned_type}: {ev_record.title}",
    )
    db.commit()
    db.refresh(passport)
    return serialize_auth_passport(db, passport)


def get_evidence_file(
    db: Session,
    passport_code: str,
    evidence_id: str,
    current_user: User,
) -> Tuple[Path, str]:
    passport = db.scalar(
        select(ScrapDnaPassport).where(
            ScrapDnaPassport.passport_code == normalize_code(passport_code)
        )
    )
    if not passport:
        raise HTTPException(status_code=404, detail="ScrapDNA passport not found.")
    if not _is_authorized_stakeholder(db, passport, current_user):
        raise HTTPException(
            status_code=403,
            detail="Private ScrapDNA evidence can only be accessed by authorized lifecycle stakeholders or admins.",
        )
    ev = db.scalar(
        select(ScrapDnaEvidence).where(
            ScrapDnaEvidence.id == evidence_id,
            ScrapDnaEvidence.passport_id == passport.id,
        )
    )
    if not ev:
        raise HTTPException(status_code=404, detail="Evidence item not found.")

    uploads_root = BACKEND_ROOT / "uploads"
    candidate = (uploads_root / ev.file_path).resolve()
    if not str(candidate).startswith(str(uploads_root.resolve())) or not candidate.is_file():
        raise HTTPException(status_code=404, detail="Evidence file missing on server.")
    return candidate, ev.content_type


def record_processing_stage(
    db: Session,
    passport_code: str,
    current_user: User,
    payload: ScrapDnaProcessingRequest,
) -> ScrapDnaPassportOut:
    """Record genuine recycler processing confirmation, strictly guarding independent certification."""
    if current_user.role not in (UserRole.recycler.value, UserRole.admin.value):
        raise HTTPException(
            status_code=403,
            detail="Only verified recyclers or admins can record processing stages.",
        )
    if (
        payload.claim_level == "independently_certified"
        and current_user.role != UserRole.admin.value
    ):
        raise HTTPException(
            status_code=403,
            detail="Only an administrator/auditor may mark a processing claim as independently_certified.",
        )

    passport = db.scalar(
        with_row_lock(
            select(ScrapDnaPassport).where(
                ScrapDnaPassport.passport_code == normalize_code(passport_code)
            ),
            db,
        )
    )
    if not passport:
        raise HTTPException(status_code=404, detail="ScrapDNA passport not found.")
    if is_expired(passport):
        raise HTTPException(status_code=410, detail="Passport has expired.")
    if not signature_valid(passport) or not event_chain_valid(passport):
        raise HTTPException(status_code=409, detail="Passport cryptographic integrity verification failed.")
    if (
        current_user.role != UserRole.admin.value
        and passport.current_custodian_id != current_user.id
        and passport.recycler_user_id != current_user.id
    ):
        raise HTTPException(
            status_code=403,
            detail="Only the holding/assigned recycler or an admin may update processing status.",
        )

    prev_custodian = passport.current_custodian_id
    passport.processing_status = payload.processing_status
    passport.processing_claim_level = payload.claim_level
    passport.recycler_user_id = passport.recycler_user_id or current_user.id
    passport.current_custodian_id = current_user.id
    passport.current_stage = PROCESSING_TO_PASSPORT_STAGE.get(
        payload.processing_status, passport.current_stage
    )
    if payload.measured_weight_kg is not None:
        passport.current_quantity = quantize_qty(payload.measured_weight_kg)

    if passport.batch_id:
        batch = db.get(RecyclerBatch, passport.batch_id)
        if batch:
            batch.processing_stage = payload.processing_status
            batch.processing_claim_level = payload.claim_level
            if payload.measured_weight_kg is not None:
                batch.intake_weight_kg = float(payload.measured_weight_kg)

    _append_event(
        db,
        passport,
        event_type="processing_updated",
        stage=passport.current_stage,
        actor_user=current_user,
        previous_custodian_id=prev_custodian,
        next_custodian_id=current_user.id,
        recorded_quantity=passport.current_quantity,
        related_resource_type="recycler_batch" if passport.batch_id else None,
        related_resource_id=passport.batch_id,
        verification_status="audited"
        if payload.claim_level == "independently_certified"
        else "verified",
        client_event_id=payload.client_event_id,
        location=payload.location or current_user.city,
        notes=payload.notes
        or f"Processing stage '{payload.processing_status}' ({payload.claim_level}).",
    )
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="scrap_dna.processing_updated",
            resource_type="scrap_dna_passport",
            resource_id=passport.id,
            detail=f"processing={payload.processing_status};claim={payload.claim_level}",
        )
    )
    db.commit()
    db.refresh(passport)
    return serialize_auth_passport(db, passport)


def record_admin_audit(
    db: Session,
    passport_code: str,
    admin_user: User,
    payload: ScrapDnaAdminAuditRequest,
) -> ScrapDnaPassportOut:
    """Admin-only independent verification / correction event."""
    if admin_user.role != UserRole.admin.value:
        raise HTTPException(status_code=403, detail="Admin privileges required.")
    passport = db.scalar(
        with_row_lock(
            select(ScrapDnaPassport).where(
                ScrapDnaPassport.passport_code == normalize_code(passport_code)
            ),
            db,
        )
    )
    if not passport:
        raise HTTPException(status_code=404, detail="ScrapDNA passport not found.")

    passport.verification_status = payload.verification_status
    if payload.processing_claim_level is not None:
        passport.processing_claim_level = payload.processing_claim_level

    _append_event(
        db,
        passport,
        event_type="admin_correction",
        stage=passport.current_stage,
        actor_user=admin_user,
        recorded_quantity=passport.current_quantity,
        verification_status="audited"
        if payload.verification_status == "independently_audited"
        else "verified",
        location=admin_user.city,
        notes=payload.notes,
    )
    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="scrap_dna.admin_audit",
            resource_type="scrap_dna_passport",
            resource_id=passport.id,
            detail=f"verification={payload.verification_status}",
        )
    )
    db.commit()
    db.refresh(passport)
    return serialize_auth_passport(db, passport)
