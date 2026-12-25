"""Service layer for Collective Scrap Pooling & Smart Matching (Phase 2)."""

from __future__ import annotations

import json
from collections import defaultdict
from datetime import date, datetime, timezone
from decimal import Decimal, ROUND_HALF_UP
from typing import Dict, Iterable, List, Optional, Tuple

from fastapi import HTTPException, status
from sqlalchemy import and_, func, or_, select
from sqlalchemy.orm import Session

from app.db.session import with_row_lock
from app.models.collector_business import CollectorInventoryItem
from app.models.collector_pooling import (
    CollectorGroup,
    CollectorGroupMember,
    PoolContribution,
    PoolLifecycleEvent,
    ScrapPool,
)
from app.models.user import AuditLog, User, UserRole
from app.schemas.collector_pooling import (
    CollectorGroupCreate,
    CollectorGroupDetailOut,
    CollectorGroupMemberInviteRequest,
    CollectorGroupMemberOut,
    CollectorGroupOut,
    CollectorGroupUpdate,
    CollectorPoolMatchResponse,
    PoolCandidateCollectorOut,
    PoolCollectorMatchResponse,
    PoolContributionCreate,
    PoolContributionOut,
    PoolContributorSummaryOut,
    PoolInventoryBreakdownOut,
    PoolLifecycleEventOut,
    PoolMaterialSummaryOut,
    RecommendedPoolOut,
    ScrapPoolCancelRequest,
    ScrapPoolCompleteRequest,
    ScrapPoolCreate,
    ScrapPoolDetailOut,
    ScrapPoolOut,
)
from app.services.collector_business_service import ZERO_QTY, quantize_qty
from app.services.geo_service import get_user_default_coordinates, haversine_km

PCT_QUANT = Decimal("0.01")
ZERO_PCT = Decimal("0.00")

ACTIVE_POOL_STATUSES = ("draft", "open", "collecting", "ready")
CONTRIBUTION_HOLD_STATUSES = ("proposed", "accepted", "reserved")
CONTRIBUTION_COMMITTED_STATUSES = ("accepted", "reserved", "completed")

DISTANCE_UNAVAILABLE_NOTE = (
    "Geolocation coordinates are unavailable; recommendations match city, area, "
    "compatible material stock, and threshold fit without fabricating distance."
)
DISTANCE_AVAILABLE_NOTE = (
    "Real great-circle (Haversine) distances in km computed from saved default locations."
)


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _quantize_pct(val: Decimal) -> Decimal:
    return val.quantize(PCT_QUANT, rounding=ROUND_HALF_UP)


def _is_admin(user: User) -> bool:
    return user.role == UserRole.admin.value


def _user_map(db: Session, user_ids: Iterable[str]) -> Dict[str, User]:
    ids = {uid for uid in user_ids if uid}
    if not ids:
        return {}
    rows = db.scalars(select(User).where(User.id.in_(ids))).all()
    return {row.id: row for row in rows}


def _record_audit(
    db: Session,
    *,
    actor_user_id: str,
    action: str,
    resource_type: str,
    resource_id: str,
    details: Optional[dict] = None,
) -> None:
    db.add(
        AuditLog(
            actor_user_id=actor_user_id,
            action=action,
            resource_type=resource_type,
            resource_id=resource_id,
            detail=json.dumps(details, default=str) if details is not None else None,
        )
    )


def _record_pool_event(
    db: Session,
    *,
    pool_id: str,
    actor_user_id: Optional[str],
    event_type: str,
    from_status: Optional[str],
    to_status: Optional[str],
    notes: Optional[str] = None,
) -> None:
    db.add(
        PoolLifecycleEvent(
            pool_id=pool_id,
            actor_user_id=actor_user_id,
            event_type=event_type,
            from_status=from_status,
            to_status=to_status,
            notes=notes,
        )
    )


def _get_group_or_404(db: Session, group_id: str) -> CollectorGroup:
    group = db.get(CollectorGroup, group_id)
    if group is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Collector group not found.",
        )
    return group


def _get_pool_or_404(
    db: Session, pool_id: str, *, lock: bool = False
) -> ScrapPool:
    if lock:
        stmt = with_row_lock(select(ScrapPool).where(ScrapPool.id == pool_id), db)
        pool = db.scalars(stmt).first()
    else:
        pool = db.get(ScrapPool, pool_id)
    if pool is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Scrap pool not found.",
        )
    return pool


def _get_membership(
    db: Session, group_id: str, user_id: str
) -> Optional[CollectorGroupMember]:
    return db.scalars(
        select(CollectorGroupMember).where(
            CollectorGroupMember.group_id == group_id,
            CollectorGroupMember.user_id == user_id,
        )
    ).first()


def _is_group_leader(db: Session, group: CollectorGroup, user: User) -> bool:
    if _is_admin(user) or group.leader_user_id == user.id:
        return True
    membership = _get_membership(db, group.id, user.id)
    return (
        membership is not None
        and membership.status == "active"
        and membership.member_role == "leader"
    )


def _require_group_leader(db: Session, group: CollectorGroup, user: User) -> None:
    if not _is_group_leader(db, group, user):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the group leader or an administrator can perform this action.",
        )


def _require_active_group_member(
    db: Session, group_id: str, user: User
) -> Optional[CollectorGroupMember]:
    if _is_admin(user):
        return _get_membership(db, group_id, user.id)
    membership = _get_membership(db, group_id, user.id)
    if membership is None or membership.status != "active":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Active group membership is required to access or contribute to this pool.",
        )
    return membership


def _can_manage_pool(
    db: Session, pool: ScrapPool, group: CollectorGroup, user: User
) -> bool:
    return (
        _is_admin(user)
        or pool.created_by_user_id == user.id
        or _is_group_leader(db, group, user)
    )


def _require_pool_manager(
    db: Session, pool: ScrapPool, group: CollectorGroup, user: User
) -> None:
    if not _can_manage_pool(db, pool, group, user):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the group leader, pool creator, or admin can manage this pool.",
        )


def _build_group_out(
    db: Session, group: CollectorGroup, current_user: User
) -> CollectorGroupOut:
    members = db.scalars(
        select(CollectorGroupMember).where(CollectorGroupMember.group_id == group.id)
    ).all()
    active_members = [m for m in members if m.status == "active"]
    my_member = next((m for m in members if m.user_id == current_user.id), None)
    active_pools = db.scalars(
        select(ScrapPool.id).where(
            ScrapPool.group_id == group.id,
            ScrapPool.status.in_(ACTIVE_POOL_STATUSES),
        )
    ).all()
    leader = db.get(User, group.leader_user_id)
    return CollectorGroupOut(
        id=group.id,
        name=group.name,
        description=group.description,
        leader_user_id=group.leader_user_id,
        leader_name=leader.full_name if leader else "Collector",
        city=group.city,
        area=group.area,
        primary_material=group.primary_material,
        is_active=group.is_active,
        active_member_count=len(active_members),
        active_pool_count=len(active_pools),
        my_membership_status=my_member.status if my_member else None,
        my_member_role=my_member.member_role if my_member else None,
        created_at=group.created_at,
        updated_at=group.updated_at,
    )


def _build_group_detail_out(
    db: Session, group: CollectorGroup, current_user: User
) -> CollectorGroupDetailOut:
    base = _build_group_out(db, group, current_user)
    members = db.scalars(
        select(CollectorGroupMember)
        .where(CollectorGroupMember.group_id == group.id)
        .order_by(CollectorGroupMember.created_at.asc())
    ).all()
    users = _user_map(db, [m.user_id for m in members])
    member_out = []
    for member in members:
        u = users.get(member.user_id)
        member_out.append(
            CollectorGroupMemberOut(
                id=member.id,
                group_id=member.group_id,
                user_id=member.user_id,
                collector_name=u.full_name if u else "Collector",
                collector_city=u.city if u else None,
                collector_area=u.area if u else None,
                member_role=member.member_role,  # type: ignore[arg-type]
                status=member.status,  # type: ignore[arg-type]
                invited_by_user_id=member.invited_by_user_id,
                joined_at=member.joined_at,
                left_at=member.left_at,
                created_at=member.created_at,
            )
        )
    return CollectorGroupDetailOut(**base.model_dump(), members=member_out)


def list_groups(
    db: Session,
    current_user: User,
    *,
    mine_only: bool = False,
    city: Optional[str] = None,
    material: Optional[str] = None,
) -> List[CollectorGroupOut]:
    stmt = select(CollectorGroup).order_by(CollectorGroup.created_at.desc())
    if city:
        stmt = stmt.where(CollectorGroup.city.ilike(f"%{city.strip()}%"))
    if material:
        stmt = stmt.where(
            CollectorGroup.primary_material.ilike(f"%{material.strip()}%")
        )
    groups = db.scalars(stmt).all()
    out: List[CollectorGroupOut] = []
    for group in groups:
        summary = _build_group_out(db, group, current_user)
        if mine_only and summary.my_membership_status not in ("active", "invited"):
            continue
        out.append(summary)
    return out


def create_group(
    db: Session, current_user: User, payload: CollectorGroupCreate
) -> CollectorGroupDetailOut:
    now = _utcnow()
    group = CollectorGroup(
        name=payload.name,
        description=payload.description,
        leader_user_id=current_user.id,
        city=payload.city or current_user.city,
        area=payload.area or current_user.area,
        primary_material=payload.primary_material,
        is_active=True,
    )
    db.add(group)
    db.flush()

    db.add(
        CollectorGroupMember(
            group_id=group.id,
            user_id=current_user.id,
            member_role="leader",
            status="active",
            invited_by_user_id=current_user.id,
            joined_at=now,
        )
    )
    _record_audit(
        db,
        actor_user_id=current_user.id,
        action="collector_group_created",
        resource_type="collector_group",
        resource_id=group.id,
        details={"name": group.name, "city": group.city},
    )
    db.commit()
    db.refresh(group)
    return _build_group_detail_out(db, group, current_user)


def get_group_detail(
    db: Session, current_user: User, group_id: str
) -> CollectorGroupDetailOut:
    group = _get_group_or_404(db, group_id)
    return _build_group_detail_out(db, group, current_user)


def update_group(
    db: Session, current_user: User, group_id: str, payload: CollectorGroupUpdate
) -> CollectorGroupDetailOut:
    group = _get_group_or_404(db, group_id)
    _require_group_leader(db, group, current_user)
    updates = payload.model_dump(exclude_unset=True)
    for field, value in updates.items():
        setattr(group, field, value)
    _record_audit(
        db,
        actor_user_id=current_user.id,
        action="collector_group_updated",
        resource_type="collector_group",
        resource_id=group.id,
        details=updates,
    )
    db.commit()
    db.refresh(group)
    return _build_group_detail_out(db, group, current_user)


def invite_group_member(
    db: Session,
    current_user: User,
    group_id: str,
    payload: CollectorGroupMemberInviteRequest,
) -> CollectorGroupDetailOut:
    group = _get_group_or_404(db, group_id)
    _require_group_leader(db, group, current_user)
    if not group.is_active:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Cannot invite members to an inactive group.",
        )

    target_user: Optional[User] = None
    if payload.collector_user_id:
        target_user = db.get(User, payload.collector_user_id)
    elif payload.email_or_phone:
        identifier = payload.email_or_phone.strip()
        target_user = db.scalars(
            select(User).where(
                or_(User.email == identifier.lower(), User.phone == identifier)
            )
        ).first()

    if target_user is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Target collector account not found.",
        )
    if target_user.role not in (UserRole.kabadiwala.value, UserRole.admin.value):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Only collector accounts can join a collector pooling group.",
        )
    if not target_user.is_active:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Target collector account is inactive.",
        )

    existing = _get_membership(db, group.id, target_user.id)
    if existing is not None:
        if existing.status == "active":
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Collector is already an active member of this group.",
            )
        if existing.status == "invited":
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Collector already has a pending invitation for this group.",
            )
        existing.status = "invited"
        existing.member_role = payload.member_role
        existing.invited_by_user_id = current_user.id
        existing.left_at = None
    else:
        db.add(
            CollectorGroupMember(
                group_id=group.id,
                user_id=target_user.id,
                member_role=payload.member_role,
                status="invited",
                invited_by_user_id=current_user.id,
            )
        )

    _record_audit(
        db,
        actor_user_id=current_user.id,
        action="collector_group_member_invited",
        resource_type="collector_group",
        resource_id=group.id,
        details={"invited_user_id": target_user.id, "role": payload.member_role},
    )
    db.commit()
    return _build_group_detail_out(db, group, current_user)


def accept_group_invite(
    db: Session, current_user: User, group_id: str
) -> CollectorGroupDetailOut:
    group = _get_group_or_404(db, group_id)
    membership = _get_membership(db, group.id, current_user.id)
    if membership is None or membership.status != "invited":
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="No pending group invitation found for your account.",
        )
    if not group.is_active:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="This collector group is inactive.",
        )
    membership.status = "active"
    membership.joined_at = _utcnow()
    membership.left_at = None
    _record_audit(
        db,
        actor_user_id=current_user.id,
        action="collector_group_invite_accepted",
        resource_type="collector_group",
        resource_id=group.id,
    )
    db.commit()
    return _build_group_detail_out(db, group, current_user)


def join_group(
    db: Session, current_user: User, group_id: str
) -> CollectorGroupDetailOut:
    group = _get_group_or_404(db, group_id)
    if not group.is_active:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Cannot join an inactive collector group.",
        )
    existing = _get_membership(db, group.id, current_user.id)
    now = _utcnow()
    if existing is not None:
        if existing.status == "active":
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="You are already an active member of this group.",
            )
        existing.status = "active"
        existing.joined_at = now
        existing.left_at = None
        if group.leader_user_id == current_user.id:
            existing.member_role = "leader"
    else:
        db.add(
            CollectorGroupMember(
                group_id=group.id,
                user_id=current_user.id,
                member_role="member",
                status="active",
                joined_at=now,
            )
        )
    _record_audit(
        db,
        actor_user_id=current_user.id,
        action="collector_group_joined",
        resource_type="collector_group",
        resource_id=group.id,
    )
    db.commit()
    return _build_group_detail_out(db, group, current_user)


def leave_group(
    db: Session, current_user: User, group_id: str
) -> CollectorGroupDetailOut:
    group = _get_group_or_404(db, group_id)
    membership = _get_membership(db, group.id, current_user.id)
    if membership is None or membership.status != "active":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="You are not currently an active member of this group.",
        )

    active_contribs = db.scalars(
        select(PoolContribution)
        .join(ScrapPool, PoolContribution.pool_id == ScrapPool.id)
        .where(
            ScrapPool.group_id == group.id,
            ScrapPool.status.in_(ACTIVE_POOL_STATUSES),
            PoolContribution.collector_user_id == current_user.id,
            PoolContribution.status.in_(CONTRIBUTION_HOLD_STATUSES),
        )
    ).all()
    if active_contribs:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=(
                "Withdraw or settle your active pool contributions in this group "
                "before leaving."
            ),
        )

    if group.leader_user_id == current_user.id:
        active_group_pools = db.scalars(
            select(ScrapPool.id).where(
                ScrapPool.group_id == group.id,
                ScrapPool.status.in_(ACTIVE_POOL_STATUSES),
            )
        ).all()
        if active_group_pools:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Group leader cannot leave while active scrap pools exist in the group.",
            )

    membership.status = "left"
    membership.left_at = _utcnow()
    _record_audit(
        db,
        actor_user_id=current_user.id,
        action="collector_group_left",
        resource_type="collector_group",
        resource_id=group.id,
    )
    db.commit()
    return _build_group_detail_out(db, group, current_user)


def _compute_pool_metrics(
    db: Session, pool: ScrapPool
) -> Tuple[
    PoolInventoryBreakdownOut,
    List[PoolContributionOut],
    List[PoolLifecycleEventOut],
]:
    contributions = db.scalars(
        select(PoolContribution)
        .where(PoolContribution.pool_id == pool.id)
        .order_by(PoolContribution.created_at.asc())
    ).all()
    events = db.scalars(
        select(PoolLifecycleEvent)
        .where(PoolLifecycleEvent.pool_id == pool.id)
        .order_by(PoolLifecycleEvent.created_at.asc())
    ).all()

    users = _user_map(
        db,
        [c.collector_user_id for c in contributions]
        + [e.actor_user_id for e in events if e.actor_user_id],
    )

    proposed_total = ZERO_QTY
    available_total = ZERO_QTY
    reserved_total = ZERO_QTY
    withdrawn_total = ZERO_QTY
    completed_total = ZERO_QTY

    material_buckets: Dict[Tuple[str, Optional[str], str], Dict[str, Decimal]] = defaultdict(
        lambda: {
            "proposed": ZERO_QTY,
            "available": ZERO_QTY,
            "reserved": ZERO_QTY,
            "withdrawn": ZERO_QTY,
            "completed": ZERO_QTY,
        }
    )
    contrib_buckets: Dict[str, Dict[str, object]] = {}

    contrib_outs: List[PoolContributionOut] = []
    for c in contributions:
        qty = quantize_qty(Decimal(c.quantity))
        collector_name = (
            users[c.collector_user_id].full_name
            if c.collector_user_id in users
            else "Collector"
        )
        contrib_outs.append(
            PoolContributionOut(
                id=c.id,
                pool_id=c.pool_id,
                collector_user_id=c.collector_user_id,
                collector_name=collector_name,
                inventory_item_id=c.inventory_item_id,
                material_category=c.material_category,
                material_grade=c.material_grade,
                quality=c.quality,  # type: ignore[arg-type]
                quantity=qty,
                unit=c.unit,
                source_type=c.source_type,  # type: ignore[arg-type]
                location=c.location,
                contribution_date=c.contribution_date,
                consent_confirmed=c.consent_confirmed,
                status=c.status,  # type: ignore[arg-type]
                member_approved_for_commit=c.member_approved_for_commit,
                approved_at=c.approved_at,
                notes=c.notes,
                created_at=c.created_at,
                updated_at=c.updated_at,
            )
        )

        mkey = (c.material_category, c.material_grade, c.unit)
        cb = contrib_buckets.setdefault(
            c.collector_user_id,
            {
                "name": collector_name,
                "proposed": ZERO_QTY,
                "available": ZERO_QTY,
                "reserved": ZERO_QTY,
                "withdrawn": ZERO_QTY,
                "completed": ZERO_QTY,
                "has_active": False,
                "has_committed": False,
                "all_approved": True,
                "latest_approved_at": None,
            },
        )

        if c.status == "proposed":
            proposed_total += qty
            material_buckets[mkey]["proposed"] += qty
            cb["proposed"] = Decimal(cb["proposed"]) + qty  # type: ignore[arg-type]
        elif c.status == "accepted":
            available_total += qty
            material_buckets[mkey]["available"] += qty
            cb["available"] = Decimal(cb["available"]) + qty  # type: ignore[arg-type]
            cb["has_active"] = True
            cb["has_committed"] = True
            if not c.member_approved_for_commit:
                cb["all_approved"] = False
            elif c.approved_at is not None:
                prev_ts = cb["latest_approved_at"]
                if prev_ts is None or c.approved_at > prev_ts:  # type: ignore[operator]
                    cb["latest_approved_at"] = c.approved_at
        elif c.status == "reserved":
            reserved_total += qty
            material_buckets[mkey]["reserved"] += qty
            cb["reserved"] = Decimal(cb["reserved"]) + qty  # type: ignore[arg-type]
            cb["has_active"] = True
            cb["has_committed"] = True
            if not c.member_approved_for_commit:
                cb["all_approved"] = False
            elif c.approved_at is not None:
                prev_ts = cb["latest_approved_at"]
                if prev_ts is None or c.approved_at > prev_ts:  # type: ignore[operator]
                    cb["latest_approved_at"] = c.approved_at
        elif c.status == "withdrawn":
            withdrawn_total += qty
            material_buckets[mkey]["withdrawn"] += qty
            cb["withdrawn"] = Decimal(cb["withdrawn"]) + qty  # type: ignore[arg-type]
        elif c.status == "completed":
            completed_total += qty
            material_buckets[mkey]["completed"] += qty
            cb["completed"] = Decimal(cb["completed"]) + qty  # type: ignore[arg-type]
            cb["has_committed"] = True
            if not c.member_approved_for_commit:
                cb["all_approved"] = False
            elif c.approved_at is not None:
                prev_ts = cb["latest_approved_at"]
                if prev_ts is None or c.approved_at > prev_ts:  # type: ignore[operator]
                    cb["latest_approved_at"] = c.approved_at

    proposed_total = quantize_qty(proposed_total)
    available_total = quantize_qty(available_total)
    reserved_total = quantize_qty(reserved_total)
    withdrawn_total = quantize_qty(withdrawn_total)
    completed_total = quantize_qty(completed_total)
    total_committed = quantize_qty(available_total + reserved_total + completed_total)
    target_qty = quantize_qty(Decimal(pool.target_quantity))
    threshold_qty = quantize_qty(Decimal(pool.min_threshold_quantity))
    remaining_to_target = quantize_qty(max(ZERO_QTY, target_qty - total_committed))

    material_breakdown = [
        PoolMaterialSummaryOut(
            material_category=mkey[0],
            material_grade=mkey[1],
            unit=mkey[2],
            proposed_quantity=quantize_qty(vals["proposed"]),
            available_quantity=quantize_qty(vals["available"]),
            reserved_quantity=quantize_qty(vals["reserved"]),
            withdrawn_quantity=quantize_qty(vals["withdrawn"]),
            completed_quantity=quantize_qty(vals["completed"]),
            total_active_quantity=quantize_qty(
                vals["available"] + vals["reserved"]
            ),
        )
        for mkey, vals in sorted(material_buckets.items())
    ]

    share_denominator = (
        total_committed if total_committed > ZERO_QTY else proposed_total
    )
    contributor_summaries: List[PoolContributorSummaryOut] = []
    for uid, cb in contrib_buckets.items():
        c_prop = quantize_qty(Decimal(cb["proposed"]))  # type: ignore[arg-type]
        c_avail = quantize_qty(Decimal(cb["available"]))  # type: ignore[arg-type]
        c_res = quantize_qty(Decimal(cb["reserved"]))  # type: ignore[arg-type]
        c_with = quantize_qty(Decimal(cb["withdrawn"]))  # type: ignore[arg-type]
        c_comp = quantize_qty(Decimal(cb["completed"]))  # type: ignore[arg-type]
        c_active = quantize_qty(c_avail + c_res)
        c_committed = quantize_qty(c_avail + c_res + c_comp)
        share_num = c_committed if total_committed > ZERO_QTY else c_prop
        share_pct = (
            _quantize_pct((share_num * Decimal("100")) / share_denominator)
            if share_denominator > ZERO_QTY and share_num > ZERO_QTY
            else ZERO_PCT
        )
        contributor_summaries.append(
            PoolContributorSummaryOut(
                collector_user_id=uid,
                collector_name=str(cb["name"]),
                proposed_quantity=c_prop,
                available_quantity=c_avail,
                reserved_quantity=c_res,
                withdrawn_quantity=c_with,
                completed_quantity=c_comp,
                active_quantity=c_active,
                committed_quantity=c_committed,
                share_percentage=share_pct,
                all_active_approved_for_commit=bool(
                    cb["has_committed"] and cb["all_approved"]
                ),
                latest_approved_at=cb["latest_approved_at"],  # type: ignore[arg-type]
            )
        )
    contributor_summaries.sort(
        key=lambda item: item.committed_quantity, reverse=True
    )

    committed_contribs = [
        c for c in contributions if c.status in CONTRIBUTION_COMMITTED_STATUSES
    ]
    all_approved = bool(committed_contribs) and all(
        c.member_approved_for_commit for c in committed_contribs
    )

    breakdown = PoolInventoryBreakdownOut(
        pool_id=pool.id,
        target_quantity=target_qty,
        min_threshold_quantity=threshold_qty,
        proposed_quantity=proposed_total,
        available_quantity=available_total,
        reserved_quantity=reserved_total,
        withdrawn_quantity=withdrawn_total,
        completed_quantity=completed_total,
        total_committed_quantity=total_committed,
        remaining_to_target=remaining_to_target,
        threshold_met=total_committed >= threshold_qty,
        all_contributors_approved_for_commit=all_approved,
        material_breakdown=material_breakdown,
        contributor_attribution=contributor_summaries,
    )

    event_outs = [
        PoolLifecycleEventOut(
            id=ev.id,
            pool_id=ev.pool_id,
            actor_user_id=ev.actor_user_id,
            actor_name=users[ev.actor_user_id].full_name
            if ev.actor_user_id and ev.actor_user_id in users
            else None,
            event_type=ev.event_type,
            from_status=ev.from_status,
            to_status=ev.to_status,
            notes=ev.notes,
            created_at=ev.created_at,
        )
        for ev in events
    ]
    return breakdown, contrib_outs, event_outs


def _build_pool_out(db: Session, pool: ScrapPool) -> ScrapPoolOut:
    group = db.get(CollectorGroup, pool.group_id)
    creator = db.get(User, pool.created_by_user_id)
    breakdown, _, _ = _compute_pool_metrics(db, pool)
    committed_contributors = [
        c
        for c in breakdown.contributor_attribution
        if c.committed_quantity > ZERO_QTY
    ]
    return ScrapPoolOut(
        id=pool.id,
        group_id=pool.group_id,
        group_name=group.name if group else "Collector Group",
        created_by_user_id=pool.created_by_user_id,
        created_by_name=creator.full_name if creator else "Collector",
        title=pool.title,
        material_category=pool.material_category,
        material_grade=pool.material_grade,
        accepted_quality=pool.accepted_quality,  # type: ignore[arg-type]
        unit=pool.unit,
        target_quantity=breakdown.target_quantity,
        min_threshold_quantity=breakdown.min_threshold_quantity,
        city=pool.city,
        area=pool.area,
        status=pool.status,  # type: ignore[arg-type]
        notes=pool.notes,
        completed_reference=pool.completed_reference,
        proposed_quantity=breakdown.proposed_quantity,
        available_quantity=breakdown.available_quantity,
        reserved_quantity=breakdown.reserved_quantity,
        withdrawn_quantity=breakdown.withdrawn_quantity,
        completed_quantity=breakdown.completed_quantity,
        total_committed_quantity=breakdown.total_committed_quantity,
        contributor_count=len(committed_contributors),
        threshold_met=breakdown.threshold_met,
        all_contributors_approved_for_commit=breakdown.all_contributors_approved_for_commit,
        created_at=pool.created_at,
        updated_at=pool.updated_at,
        completed_at=pool.completed_at,
        cancelled_at=pool.cancelled_at,
    )


def _build_pool_detail_out(db: Session, pool: ScrapPool) -> ScrapPoolDetailOut:
    base = _build_pool_out(db, pool)
    breakdown, contrib_outs, event_outs = _compute_pool_metrics(db, pool)
    return ScrapPoolDetailOut(
        **base.model_dump(),
        inventory_breakdown=breakdown,
        contributions=contrib_outs,
        lifecycle_events=event_outs,
    )


def list_pools(
    db: Session,
    current_user: User,
    *,
    group_id: Optional[str] = None,
    status_filter: Optional[str] = None,
    material: Optional[str] = None,
    city: Optional[str] = None,
) -> List[ScrapPoolOut]:
    stmt = select(ScrapPool).order_by(ScrapPool.created_at.desc())
    if group_id:
        stmt = stmt.where(ScrapPool.group_id == group_id)
    if status_filter:
        stmt = stmt.where(ScrapPool.status == status_filter.strip().lower())
    if material:
        stmt = stmt.where(ScrapPool.material_category.ilike(f"%{material.strip()}%"))
    if city:
        stmt = stmt.where(ScrapPool.city.ilike(f"%{city.strip()}%"))

    pools = db.scalars(stmt).all()
    if not _is_admin(current_user) and not group_id:
        # Visible pools: pools in groups where caller is active/invited OR pools open/collecting in discovery.
        member_group_ids = set(
            db.scalars(
                select(CollectorGroupMember.group_id).where(
                    CollectorGroupMember.user_id == current_user.id,
                    CollectorGroupMember.status.in_(("active", "invited")),
                )
            ).all()
        )
        pools = [
            p
            for p in pools
            if p.group_id in member_group_ids or p.status in ("open", "collecting")
        ]

    return [_build_pool_out(db, p) for p in pools]


def create_pool(
    db: Session, current_user: User, payload: ScrapPoolCreate
) -> ScrapPoolDetailOut:
    group = _get_group_or_404(db, payload.group_id)
    _require_active_group_member(db, group.id, current_user)
    if not group.is_active:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Cannot create a scrap pool inside an inactive group.",
        )

    initial_status = "open" if payload.open_immediately else "draft"
    pool = ScrapPool(
        group_id=group.id,
        created_by_user_id=current_user.id,
        title=payload.title,
        material_category=payload.material_category,
        material_grade=payload.material_grade,
        accepted_quality=payload.accepted_quality,
        unit=payload.unit,
        target_quantity=quantize_qty(payload.target_quantity),
        min_threshold_quantity=quantize_qty(payload.min_threshold_quantity),
        city=payload.city or group.city or current_user.city,
        area=payload.area or group.area or current_user.area,
        status=initial_status,
        notes=payload.notes,
    )
    db.add(pool)
    db.flush()

    _record_pool_event(
        db,
        pool_id=pool.id,
        actor_user_id=current_user.id,
        event_type="pool_created",
        from_status=None,
        to_status=initial_status,
        notes=f"Created pool '{pool.title}' for {pool.material_category} ({pool.unit}).",
    )
    _record_audit(
        db,
        actor_user_id=current_user.id,
        action="scrap_pool_created",
        resource_type="scrap_pool",
        resource_id=pool.id,
        details={"group_id": group.id, "material": pool.material_category},
    )
    db.commit()
    db.refresh(pool)
    return _build_pool_detail_out(db, pool)


def get_pool_detail(
    db: Session, current_user: User, pool_id: str
) -> ScrapPoolDetailOut:
    pool = _get_pool_or_404(db, pool_id)
    if not _is_admin(current_user) and pool.status not in ("open", "collecting"):
        membership = _get_membership(db, pool.group_id, current_user.id)
        if membership is None or membership.status not in ("active", "invited"):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Group membership is required to inspect non-open pools.",
            )
    return _build_pool_detail_out(db, pool)


def open_pool(
    db: Session, current_user: User, pool_id: str
) -> ScrapPoolDetailOut:
    pool = _get_pool_or_404(db, pool_id, lock=True)
    group = _get_group_or_404(db, pool.group_id)
    _require_pool_manager(db, pool, group, current_user)
    if pool.status != "draft":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Only draft pools can be opened (current status: {pool.status}).",
        )
    pool.status = "open"
    _record_pool_event(
        db,
        pool_id=pool.id,
        actor_user_id=current_user.id,
        event_type="pool_opened",
        from_status="draft",
        to_status="open",
        notes="Pool opened for collector material contributions.",
    )
    db.commit()
    db.refresh(pool)
    return _build_pool_detail_out(db, pool)


def _validate_material_compatibility(
    pool: ScrapPool, payload: PoolContributionCreate
) -> None:
    if payload.material_category.lower() != pool.material_category.lower():
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=(
                f"Incompatible material '{payload.material_category}'; "
                f"pool requires '{pool.material_category}'."
            ),
        )
    if payload.unit.lower() != pool.unit.lower():
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=(
                f"Incompatible unit '{payload.unit}'; pool requires '{pool.unit}'."
            ),
        )
    if pool.material_grade:
        if (
            not payload.material_grade
            or payload.material_grade.lower() != pool.material_grade.lower()
        ):
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail=(
                    f"Incompatible grade; pool requires '{pool.material_grade}'."
                ),
            )
    if (
        pool.accepted_quality != "any"
        and payload.quality.lower() != pool.accepted_quality.lower()
    ):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=(
                f"Incompatible quality '{payload.quality}'; "
                f"pool accepts only '{pool.accepted_quality}'."
            ),
        )


def _reserve_inventory_lot_for_contribution(
    db: Session,
    *,
    collector_user_id: str,
    pool: ScrapPool,
    payload: PoolContributionCreate,
    qty: Decimal,
) -> Optional[CollectorInventoryItem]:
    if payload.inventory_item_id:
        lot_stmt = with_row_lock(
            select(CollectorInventoryItem).where(
                CollectorInventoryItem.id == payload.inventory_item_id,
                CollectorInventoryItem.collector_user_id == collector_user_id,
            ),
            db,
        )
        lot = db.scalars(lot_stmt).first()
        if lot is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Referenced collector inventory lot not found.",
            )
        if lot.material_category.lower() != pool.material_category.lower():
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail=(
                    f"Inventory lot material '{lot.material_category}' does not match "
                    f"pool material '{pool.material_category}'."
                ),
            )
        if lot.unit.lower() != pool.unit.lower():
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail=f"Inventory lot unit '{lot.unit}' does not match pool unit '{pool.unit}'.",
            )
        available = quantize_qty(Decimal(lot.available_quantity))
        if available < qty:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=(
                    f"Insufficient available quantity in inventory lot: "
                    f"{available} {lot.unit} available, {qty} {pool.unit} requested."
                ),
            )
        lot.available_quantity = quantize_qty(available - qty)
        return lot

    if payload.source_type == "inventory_lot":
        candidate_stmt = with_row_lock(
            select(CollectorInventoryItem)
            .where(
                CollectorInventoryItem.collector_user_id == collector_user_id,
                func.lower(CollectorInventoryItem.material_category)
                == pool.material_category.lower(),
                func.lower(CollectorInventoryItem.unit) == pool.unit.lower(),
                CollectorInventoryItem.available_quantity >= qty,
            )
            .order_by(CollectorInventoryItem.acquired_at.asc()),
            db,
        )
        lot = db.scalars(candidate_stmt).first()
        if lot is None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=(
                    f"No single available inventory lot has at least {qty} {pool.unit} "
                    f"of {pool.material_category}."
                ),
            )
        lot.available_quantity = quantize_qty(Decimal(lot.available_quantity) - qty)
        return lot

    return None


def _restore_inventory_lot_if_linked(
    db: Session, contribution: PoolContribution
) -> None:
    if not contribution.inventory_item_id:
        return
    lot_stmt = with_row_lock(
        select(CollectorInventoryItem).where(
            CollectorInventoryItem.id == contribution.inventory_item_id
        ),
        db,
    )
    lot = db.scalars(lot_stmt).first()
    if lot is not None:
        lot.available_quantity = quantize_qty(
            Decimal(lot.available_quantity) + Decimal(contribution.quantity)
        )


def propose_contribution(
    db: Session,
    current_user: User,
    pool_id: str,
    payload: PoolContributionCreate,
) -> ScrapPoolDetailOut:
    pool = _get_pool_or_404(db, pool_id, lock=True)
    _require_active_group_member(db, pool.group_id, current_user)
    if pool.status not in ("open", "collecting"):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Contributions cannot be proposed when pool is '{pool.status}'.",
        )
    if not payload.consent_confirmed:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Explicit collector consent is required before pooling materials.",
        )

    _validate_material_compatibility(pool, payload)
    qty = quantize_qty(payload.quantity)
    if qty <= ZERO_QTY:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Contribution quantity must be greater than zero.",
        )

    lot = _reserve_inventory_lot_for_contribution(
        db,
        collector_user_id=current_user.id,
        pool=pool,
        payload=payload,
        qty=qty,
    )

    contrib = PoolContribution(
        pool_id=pool.id,
        collector_user_id=current_user.id,
        inventory_item_id=lot.id if lot else None,
        material_category=pool.material_category,
        material_grade=payload.material_grade or pool.material_grade,
        quality=payload.quality,
        quantity=qty,
        unit=pool.unit,
        source_type=payload.source_type,
        location=payload.location or current_user.area or current_user.city,
        contribution_date=payload.contribution_date or date.today(),
        consent_confirmed=True,
        status="proposed",
        member_approved_for_commit=False,
        notes=payload.notes,
    )
    db.add(contrib)
    db.flush()

    _record_pool_event(
        db,
        pool_id=pool.id,
        actor_user_id=current_user.id,
        event_type="contribution_proposed",
        from_status=pool.status,
        to_status=pool.status,
        notes=(
            f"Proposed {qty} {pool.unit} of {pool.material_category} "
            f"(source: {payload.source_type})."
        ),
    )
    _record_audit(
        db,
        actor_user_id=current_user.id,
        action="pool_contribution_proposed",
        resource_type="pool_contribution",
        resource_id=contrib.id,
        details={
            "pool_id": pool.id,
            "quantity": str(qty),
            "inventory_item_id": lot.id if lot else None,
        },
    )
    db.commit()
    db.refresh(pool)
    return _build_pool_detail_out(db, pool)


def _get_contribution_or_404(
    db: Session, pool_id: str, contribution_id: str, *, lock: bool = False
) -> PoolContribution:
    stmt = select(PoolContribution).where(
        PoolContribution.id == contribution_id,
        PoolContribution.pool_id == pool_id,
    )
    if lock:
        stmt = with_row_lock(stmt, db)
    contrib = db.scalars(stmt).first()
    if contrib is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Pool contribution not found.",
        )
    return contrib


def accept_contribution(
    db: Session, current_user: User, pool_id: str, contribution_id: str
) -> ScrapPoolDetailOut:
    pool = _get_pool_or_404(db, pool_id, lock=True)
    group = _get_group_or_404(db, pool.group_id)
    _require_pool_manager(db, pool, group, current_user)
    if pool.status not in ("open", "collecting"):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Cannot accept contributions when pool status is '{pool.status}'.",
        )

    contrib = _get_contribution_or_404(db, pool.id, contribution_id, lock=True)
    if contrib.status != "proposed":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Only proposed contributions can be accepted (current: {contrib.status}).",
        )

    prev_pool_status = pool.status
    contrib.status = "accepted"
    if pool.status == "open":
        pool.status = "collecting"

    _record_pool_event(
        db,
        pool_id=pool.id,
        actor_user_id=current_user.id,
        event_type="contribution_accepted",
        from_status=prev_pool_status,
        to_status=pool.status,
        notes=f"Accepted {contrib.quantity} {contrib.unit} contribution.",
    )
    db.commit()
    db.refresh(pool)
    return _build_pool_detail_out(db, pool)


def reject_contribution(
    db: Session,
    current_user: User,
    pool_id: str,
    contribution_id: str,
    reason: Optional[str] = None,
) -> ScrapPoolDetailOut:
    pool = _get_pool_or_404(db, pool_id, lock=True)
    group = _get_group_or_404(db, pool.group_id)
    _require_pool_manager(db, pool, group, current_user)
    contrib = _get_contribution_or_404(db, pool.id, contribution_id, lock=True)
    if contrib.status != "proposed":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Only proposed contributions can be rejected (current: {contrib.status}).",
        )

    contrib.status = "rejected"
    if reason:
        contrib.notes = f"{contrib.notes} | Rejected: {reason}".strip(" |")
    _restore_inventory_lot_if_linked(db, contrib)

    _record_pool_event(
        db,
        pool_id=pool.id,
        actor_user_id=current_user.id,
        event_type="contribution_rejected",
        from_status=pool.status,
        to_status=pool.status,
        notes=reason or f"Rejected {contrib.quantity} {contrib.unit} contribution.",
    )
    db.commit()
    db.refresh(pool)
    return _build_pool_detail_out(db, pool)


def withdraw_contribution(
    db: Session, current_user: User, pool_id: str, contribution_id: str
) -> ScrapPoolDetailOut:
    pool = _get_pool_or_404(db, pool_id, lock=True)
    contrib = _get_contribution_or_404(db, pool.id, contribution_id, lock=True)
    if contrib.collector_user_id != current_user.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the contributing collector can withdraw their contribution.",
        )
    if pool.status not in ("draft", "open", "collecting"):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=(
                f"Cannot withdraw contribution after pool has reached '{pool.status}'."
            ),
        )
    if contrib.status not in ("proposed", "accepted"):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=(
                f"Contribution in status '{contrib.status}' cannot be withdrawn."
            ),
        )

    contrib.status = "withdrawn"
    contrib.member_approved_for_commit = False
    _restore_inventory_lot_if_linked(db, contrib)

    _record_pool_event(
        db,
        pool_id=pool.id,
        actor_user_id=current_user.id,
        event_type="contribution_withdrawn",
        from_status=pool.status,
        to_status=pool.status,
        notes=f"Collector withdrew {contrib.quantity} {contrib.unit} contribution.",
    )
    db.commit()
    db.refresh(pool)
    return _build_pool_detail_out(db, pool)


def mark_pool_ready(
    db: Session, current_user: User, pool_id: str
) -> ScrapPoolDetailOut:
    pool = _get_pool_or_404(db, pool_id, lock=True)
    group = _get_group_or_404(db, pool.group_id)
    _require_pool_manager(db, pool, group, current_user)
    if pool.status not in ("open", "collecting"):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Pool cannot move to ready from '{pool.status}'.",
        )

    contribs = db.scalars(
        with_row_lock(
            select(PoolContribution).where(PoolContribution.pool_id == pool.id),
            db,
        )
    ).all()
    accepted = [c for c in contribs if c.status == "accepted"]
    accepted_qty = quantize_qty(
        sum((Decimal(c.quantity) for c in accepted), ZERO_QTY)
    )
    threshold_qty = quantize_qty(Decimal(pool.min_threshold_quantity))
    if accepted_qty < threshold_qty:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=(
                f"Accepted quantity ({accepted_qty} {pool.unit}) is below "
                f"minimum threshold ({threshold_qty} {pool.unit})."
            ),
        )

    for c in accepted:
        c.status = "reserved"

    prev_status = pool.status
    pool.status = "ready"
    _record_pool_event(
        db,
        pool_id=pool.id,
        actor_user_id=current_user.id,
        event_type="pool_marked_ready",
        from_status=prev_status,
        to_status="ready",
        notes=(
            f"Reserved {accepted_qty} {pool.unit} across {len(accepted)} "
            "accepted contributions; awaiting contributor commit approvals."
        ),
    )
    db.commit()
    db.refresh(pool)
    return _build_pool_detail_out(db, pool)


def approve_pool_commit(
    db: Session, current_user: User, pool_id: str
) -> ScrapPoolDetailOut:
    pool = _get_pool_or_404(db, pool_id, lock=True)
    if pool.status not in ("collecting", "ready"):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Commit approval is not valid when pool status is '{pool.status}'.",
        )
    my_contribs = db.scalars(
        with_row_lock(
            select(PoolContribution).where(
                PoolContribution.pool_id == pool.id,
                PoolContribution.collector_user_id == current_user.id,
                PoolContribution.status.in_(("accepted", "reserved")),
            ),
            db,
        )
    ).all()
    if not my_contribs:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You have no active contributions in this pool to approve.",
        )

    now = _utcnow()
    for c in my_contribs:
        c.member_approved_for_commit = True
        c.approved_at = now

    _record_pool_event(
        db,
        pool_id=pool.id,
        actor_user_id=current_user.id,
        event_type="contributor_commit_approved",
        from_status=pool.status,
        to_status=pool.status,
        notes="Contributor approved commitment of pooled material.",
    )
    db.commit()
    db.refresh(pool)
    return _build_pool_detail_out(db, pool)


def complete_pool(
    db: Session,
    current_user: User,
    pool_id: str,
    payload: ScrapPoolCompleteRequest,
) -> ScrapPoolDetailOut:
    pool = _get_pool_or_404(db, pool_id, lock=True)
    group = _get_group_or_404(db, pool.group_id)
    _require_pool_manager(db, pool, group, current_user)
    if pool.status != "ready":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Only ready pools can be completed (current: {pool.status}).",
        )

    contribs = db.scalars(
        with_row_lock(
            select(PoolContribution).where(PoolContribution.pool_id == pool.id),
            db,
        )
    ).all()
    reserved = [c for c in contribs if c.status == "reserved"]
    if not reserved:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Pool has no reserved contributions to complete.",
        )
    unapproved = [c for c in reserved if not c.member_approved_for_commit]
    if unapproved:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=(
                "All contributing collectors must approve commitment before "
                "completing this pool."
            ),
        )

    for c in reserved:
        c.status = "completed"

    pool.status = "completed"
    pool.completed_at = _utcnow()
    pool.completed_reference = payload.completed_reference
    _record_pool_event(
        db,
        pool_id=pool.id,
        actor_user_id=current_user.id,
        event_type="pool_completed",
        from_status="ready",
        to_status="completed",
        notes=payload.notes or "Pool completed with full contributor approval.",
    )
    _record_audit(
        db,
        actor_user_id=current_user.id,
        action="scrap_pool_completed",
        resource_type="scrap_pool",
        resource_id=pool.id,
        details={"completed_reference": payload.completed_reference},
    )
    db.commit()
    db.refresh(pool)
    return _build_pool_detail_out(db, pool)


def cancel_pool(
    db: Session,
    current_user: User,
    pool_id: str,
    payload: ScrapPoolCancelRequest,
) -> ScrapPoolDetailOut:
    pool = _get_pool_or_404(db, pool_id, lock=True)
    group = _get_group_or_404(db, pool.group_id)
    _require_pool_manager(db, pool, group, current_user)
    if pool.status in ("completed", "cancelled"):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Pool in status '{pool.status}' cannot be cancelled.",
        )

    contribs = db.scalars(
        with_row_lock(
            select(PoolContribution).where(PoolContribution.pool_id == pool.id),
            db,
        )
    ).all()
    for c in contribs:
        if c.status in CONTRIBUTION_HOLD_STATUSES:
            c.status = "withdrawn"
            c.member_approved_for_commit = False
            _restore_inventory_lot_if_linked(db, c)

    prev_status = pool.status
    pool.status = "cancelled"
    pool.cancelled_at = _utcnow()
    _record_pool_event(
        db,
        pool_id=pool.id,
        actor_user_id=current_user.id,
        event_type="pool_cancelled",
        from_status=prev_status,
        to_status="cancelled",
        notes=payload.reason or "Pool cancelled; active lots returned to contributors.",
    )
    _record_audit(
        db,
        actor_user_id=current_user.id,
        action="scrap_pool_cancelled",
        resource_type="scrap_pool",
        resource_id=pool.id,
        details={"reason": payload.reason},
    )
    db.commit()
    db.refresh(pool)
    return _build_pool_detail_out(db, pool)


def _score_location_fit(
    target_city: Optional[str],
    target_area: Optional[str],
    candidate_city: Optional[str],
    candidate_area: Optional[str],
) -> Tuple[float, List[str]]:
    score = 0.0
    reasons: List[str] = []
    if target_city and candidate_city and target_city.strip().lower() == candidate_city.strip().lower():
        score += 25.0
        reasons.append(f"Same city ({candidate_city})")
    elif not target_city or not candidate_city:
        score += 5.0
        reasons.append("City matching skipped (city incomplete)")

    if target_area and candidate_area and target_area.strip().lower() == candidate_area.strip().lower():
        score += 15.0
        reasons.append(f"Same area ({candidate_area})")
    return score, reasons


def recommend_collectors_for_pool(
    db: Session, current_user: User, pool_id: str
) -> PoolCollectorMatchResponse:
    pool = _get_pool_or_404(db, pool_id)
    breakdown, _, _ = _compute_pool_metrics(db, pool)
    remaining = breakdown.remaining_to_target

    active_member_ids = set(
        db.scalars(
            select(CollectorGroupMember.user_id).where(
                CollectorGroupMember.group_id == pool.group_id,
                CollectorGroupMember.status == "active",
            )
        ).all()
    )

    compatible_lots = db.scalars(
        select(CollectorInventoryItem).where(
            func.lower(CollectorInventoryItem.material_category)
            == pool.material_category.lower(),
            func.lower(CollectorInventoryItem.unit) == pool.unit.lower(),
            CollectorInventoryItem.available_quantity > ZERO_QTY,
        )
    ).all()

    lots_by_collector: Dict[str, List[CollectorInventoryItem]] = defaultdict(list)
    for lot in compatible_lots:
        lots_by_collector[lot.collector_user_id].append(lot)

    candidate_users = db.scalars(
        select(User).where(
            User.is_active.is_(True),
            User.role.in_((UserRole.kabadiwala.value, UserRole.admin.value)),
        )
    ).all()

    pool_lat, pool_lng = get_user_default_coordinates(db, pool.created_by_user_id)
    recommendations: List[PoolCandidateCollectorOut] = []
    for candidate in candidate_users:
        lots = lots_by_collector.get(candidate.id, [])
        avail_qty = quantize_qty(
            sum((Decimal(lot.available_quantity) for lot in lots), ZERO_QTY)
        )
        is_member = candidate.id in active_member_ids
        if avail_qty <= ZERO_QTY and not is_member:
            continue

        reasons: List[str] = []
        score = 0.0

        if avail_qty > ZERO_QTY:
            if remaining > ZERO_QTY:
                coverage = min(float(avail_qty / remaining), 1.0)
                score += round(coverage * 45.0, 1)
            else:
                score += 35.0
            reasons.append(
                f"Holds {avail_qty} {pool.unit} compatible {pool.material_category} across {len(lots)} lot(s)"
            )
        else:
            reasons.append("Confirmed group member (0 compatible stock currently logged)")

        loc_score, loc_reasons = _score_location_fit(
            pool.city, pool.area, candidate.city, candidate.area
        )
        score += loc_score
        reasons.extend(loc_reasons)

        cand_lat, cand_lng = get_user_default_coordinates(db, candidate.id)
        raw_dist = (
            haversine_km(pool_lat, pool_lng, cand_lat, cand_lng)
            if pool_lat is not None and cand_lat is not None
            else None
        )
        dist_km = round(raw_dist, 1) if raw_dist is not None else None
        if dist_km is not None:
            reasons.append(f"Approx. {dist_km} km from pool origin (Haversine)")

        if is_member:
            score += 15.0
            reasons.append("Confirmed active member of this collector group")
            participation_status = "confirmed_member"
        else:
            reasons.append("External candidate collector (requires invite/join to contribute)")
            participation_status = "recommended_candidate"

        recommendations.append(
            PoolCandidateCollectorOut(
                collector_user_id=candidate.id,
                collector_name=candidate.full_name,
                city=candidate.city,
                area=candidate.area,
                participation_status=participation_status,  # type: ignore[arg-type]
                compatible_available_quantity=avail_qty,
                unit=pool.unit,
                compatible_lot_count=len(lots),
                distance_km=dist_km,
                suitability_score=round(min(score, 100.0), 1),
                match_reasons=reasons,
            )
        )

    recommendations.sort(
        key=lambda item: (
            item.suitability_score,
            float(item.compatible_available_quantity),
        ),
        reverse=True,
    )
    geo_available = any(item.distance_km is not None for item in recommendations)
    return PoolCollectorMatchResponse(
        pool_id=pool.id,
        material_category=pool.material_category,
        material_grade=pool.material_grade,
        unit=pool.unit,
        remaining_to_target=remaining,
        geolocation_available=geo_available,
        distance_note=(
            DISTANCE_AVAILABLE_NOTE if geo_available else DISTANCE_UNAVAILABLE_NOTE
        ),
        recommendations=recommendations,
    )


def recommend_pools_for_collector(
    db: Session, current_user: User
) -> CollectorPoolMatchResponse:
    my_lots = db.scalars(
        select(CollectorInventoryItem).where(
            CollectorInventoryItem.collector_user_id == current_user.id,
            CollectorInventoryItem.available_quantity > ZERO_QTY,
        )
    ).all()
    stock_by_mat_unit: Dict[Tuple[str, str], Decimal] = defaultdict(lambda: ZERO_QTY)
    for lot in my_lots:
        key = (lot.material_category.lower(), lot.unit.lower())
        stock_by_mat_unit[key] = quantize_qty(
            stock_by_mat_unit[key] + Decimal(lot.available_quantity)
        )

    my_group_ids = set(
        db.scalars(
            select(CollectorGroupMember.group_id).where(
                CollectorGroupMember.user_id == current_user.id,
                CollectorGroupMember.status == "active",
            )
        ).all()
    )

    pools = db.scalars(
        select(ScrapPool).where(ScrapPool.status.in_(("open", "collecting")))
    ).all()

    group_ids = {p.group_id for p in pools}
    groups = (
        {
            g.id: g
            for g in db.scalars(
                select(CollectorGroup).where(CollectorGroup.id.in_(group_ids))
            ).all()
        }
        if group_ids
        else {}
    )

    my_lat, my_lng = get_user_default_coordinates(db, current_user.id)
    recommendations: List[RecommendedPoolOut] = []
    for pool in pools:
        compat_qty = stock_by_mat_unit.get(
            (pool.material_category.lower(), pool.unit.lower()), ZERO_QTY
        )
        is_member = pool.group_id in my_group_ids
        if compat_qty <= ZERO_QTY and not is_member:
            continue

        breakdown, _, _ = _compute_pool_metrics(db, pool)
        remaining = breakdown.remaining_to_target
        reasons: List[str] = []
        score = 0.0

        if compat_qty > ZERO_QTY:
            if remaining > ZERO_QTY:
                coverage = min(float(compat_qty / remaining), 1.0)
                score += round(coverage * 45.0, 1)
            else:
                score += 30.0
            reasons.append(
                f"Matches your {compat_qty} {pool.unit} {pool.material_category} inventory"
            )
        else:
            reasons.append("Pool in your active collector group")

        loc_score, loc_reasons = _score_location_fit(
            pool.city, pool.area, current_user.city, current_user.area
        )
        score += loc_score
        reasons.extend(loc_reasons)

        pool_lat, pool_lng = get_user_default_coordinates(db, pool.created_by_user_id)
        raw_dist = (
            haversine_km(my_lat, my_lng, pool_lat, pool_lng)
            if my_lat is not None and pool_lat is not None
            else None
        )
        dist_km = round(raw_dist, 1) if raw_dist is not None else None
        if dist_km is not None:
            reasons.append(f"Approx. {dist_km} km from your saved location (Haversine)")

        if is_member:
            score += 15.0
            reasons.append("Confirmed member of hosting collector group")
            participation_status = "confirmed_member"
        else:
            reasons.append("Recommended open pool (join group voluntarily to contribute)")
            participation_status = "recommended_candidate"

        group = groups.get(pool.group_id)
        recommendations.append(
            RecommendedPoolOut(
                pool_id=pool.id,
                group_id=pool.group_id,
                group_name=group.name if group else "Collector Group",
                title=pool.title,
                material_category=pool.material_category,
                material_grade=pool.material_grade,
                accepted_quality=pool.accepted_quality,  # type: ignore[arg-type]
                unit=pool.unit,
                status=pool.status,  # type: ignore[arg-type]
                city=pool.city,
                area=pool.area,
                target_quantity=breakdown.target_quantity,
                remaining_to_target=remaining,
                my_compatible_available_quantity=compat_qty,
                distance_km=dist_km,
                participation_status=participation_status,  # type: ignore[arg-type]
                suitability_score=round(min(score, 100.0), 1),
                match_reasons=reasons,
            )
        )

    recommendations.sort(
        key=lambda item: (
            item.suitability_score,
            float(item.my_compatible_available_quantity),
        ),
        reverse=True,
    )
    geo_available = any(item.distance_km is not None for item in recommendations)
    return CollectorPoolMatchResponse(
        collector_user_id=current_user.id,
        geolocation_available=geo_available,
        distance_note=(
            DISTANCE_AVAILABLE_NOTE if geo_available else DISTANCE_UNAVAILABLE_NOTE
        ),
        recommendations=recommendations,
    )
