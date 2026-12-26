"""Service layer for Individual & Collective Scrap Auctions (Phase 3)."""

from __future__ import annotations

import io
import json
import uuid
from collections import defaultdict
from datetime import datetime, timezone
from decimal import Decimal, ROUND_HALF_UP
from pathlib import Path
from typing import Dict, Iterable, List, Optional, Tuple

from fastapi import HTTPException, UploadFile, status
from PIL import Image, UnidentifiedImageError
from sqlalchemy import and_, func, or_, select
from sqlalchemy.orm import Session

from app.db.session import with_row_lock
from app.models.auction import (
    AuctionAuditEvent,
    AuctionAward,
    AuctionBid,
    AuctionBidHistory,
    AuctionContributorPayout,
    AuctionSettlementPayment,
    ScrapAuction,
)
from app.models.collector_business import CollectorInventoryItem, CollectorLedgerEntry
from app.models.collector_pooling import (
    CollectorGroup,
    CollectorGroupMember,
    PoolContribution,
    ScrapPool,
)
from app.models.listing import ListingStatus, WasteListing
from app.models.pickup import PickupRequest, PickupStatus
from app.models.recycler import RecyclerBatch, RecyclerProfile
from app.models.user import AuditLog, User, UserRole
from app.schemas.auction import (
    AuctionAuditEventOut,
    AuctionAwardOut,
    AuctionAwardRequest,
    AuctionBidHistoryOut,
    AuctionBidOut,
    AuctionBidSubmitRequest,
    AuctionCancelRequest,
    AuctionCloseRequest,
    AuctionContributorPayoutOut,
    AuctionCreateRequest,
    AuctionEligibleSourcesOut,
    AuctionFulfillmentUpdateRequest,
    AuctionPaymentRecordRequest,
    AuctionPayoutConfirmRequest,
    AuctionSettlementPaymentOut,
    EligibleInventorySourceOut,
    EligibleListingSourceOut,
    EligiblePoolSourceOut,
    MyAwardsSummaryOut,
    OfferComparisonOut,
    ScrapAuctionDetailOut,
    ScrapAuctionOut,
)
from app.services.collector_business_service import (
    ZERO_MONEY,
    ZERO_QTY,
    quantize_money,
    quantize_qty,
)

PCT_QUANT = Decimal("0.01")
ZERO_PCT = Decimal("0.00")

BACKEND_ROOT = Path(__file__).resolve().parents[2]
AUCTION_UPLOAD_DIR = BACKEND_ROOT / "uploads" / "auctions"
ALLOWED_IMAGE_FORMATS = {
    "JPEG": (".jpg", "image/jpeg"),
    "PNG": (".png", "image/png"),
    "WEBP": (".webp", "image/webp"),
}
MAX_IMAGE_BYTES = 5 * 1024 * 1024

REVEALED_BID_STATUSES = ("closed", "awarded", "in_settlement", "settled", "no_award")
ACTIVE_AUCTION_LOCK_STATUSES = (
    "draft",
    "open",
    "closed",
    "awarded",
    "in_settlement",
    "settled",
)
SETTLEMENT_LEDGER_MODE_MAP = {
    "manual_cash": "cash",
    "manual_upi": "upi",
    "manual_bank_transfer": "bank_transfer",
    "verified_gateway_reference": "bank_transfer",
}


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _ensure_aware(dt: Optional[datetime]) -> Optional[datetime]:
    if dt is None:
        return None
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc)
    return dt


def _quantize_pct(value: Decimal) -> Decimal:
    return value.quantize(PCT_QUANT, rounding=ROUND_HALF_UP)


def _is_admin(user: User) -> bool:
    return user.role == UserRole.admin.value


def _normalize_category(value: str) -> str:
    cleaned = value.strip().lower().replace("-", "_").replace(" ", "_")
    if cleaned in ("ewaste", "e_waste"):
        return "e_waste"
    return cleaned


def _parse_json_list(raw: Optional[str]) -> List[str]:
    if not raw:
        return []
    try:
        parsed = json.loads(raw)
        if isinstance(parsed, list):
            return [str(item).strip() for item in parsed if str(item).strip()]
    except (TypeError, ValueError):
        return []
    return []


def _user_map(db: Session, user_ids: Iterable[str]) -> Dict[str, User]:
    ids = {uid for uid in user_ids if uid}
    if not ids:
        return {}
    rows = db.scalars(select(User).where(User.id.in_(ids))).all()
    return {row.id: row for row in rows}


def _group_map(db: Session, group_ids: Iterable[str]) -> Dict[str, CollectorGroup]:
    ids = {gid for gid in group_ids if gid}
    if not ids:
        return {}
    rows = db.scalars(select(CollectorGroup).where(CollectorGroup.id.in_(ids))).all()
    return {row.id: row for row in rows}


def _is_household_origin_auction(db: Session, auction: ScrapAuction) -> bool:
    """Return True when the auction originates from a Household seller or waste listing."""
    if auction.waste_listing_id:
        return True
    seller = db.get(User, auction.seller_user_id)
    return seller is not None and seller.role == UserRole.household.value


def _assert_auction_accessible_to_user(
    db: Session,
    auction: ScrapAuction,
    current_user: User,
    *,
    allow_prior_bidder: bool = True,
) -> None:
    """Enforce strict lane separation between Household->Collector and Collector->Verified-Recycler auctions."""
    if _is_admin(current_user):
        return
    is_hh_auction = _is_household_origin_auction(db, auction)

    if current_user.role == UserRole.recycler.value:
        if is_hh_auction:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Recyclers cannot access or bid on Household-origin auctions.",
            )
        profile = db.scalar(
            select(RecyclerProfile).where(RecyclerProfile.user_id == current_user.id)
        )
        is_verified = (
            current_user.is_active
            and profile is not None
            and bool(profile.is_verified)
            and (profile.verification_status or "verified") not in ("rejected", "suspended")
        )
        if not is_verified:
            has_prior_bid = (
                allow_prior_bidder
                and db.scalar(
                    select(AuctionBid.id).where(
                        AuctionBid.auction_id == auction.id,
                        AuctionBid.recycler_user_id == current_user.id,
                    )
                )
                is not None
            )
            if not has_prior_bid:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="Only verified recycler facilities can inspect or bid on Collector-origin auctions.",
                )
        return

    if current_user.role == UserRole.household.value:
        if auction.seller_user_id != current_user.id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Households can only access their own scrap auctions.",
            )
        return

    if current_user.role == UserRole.kabadiwala.value:
        if _can_manage_auction(db, auction, current_user):
            return
        if auction.auction_kind == "collective" and auction.collector_group_id:
            _, is_member = _is_group_leader_or_member(
                db, auction.collector_group_id, current_user.id
            )
            if is_member:
                return
        if is_hh_auction:
            if not current_user.is_active:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="Inactive collector accounts cannot inspect household auctions.",
                )
            return
        has_prior_bid = (
            allow_prior_bidder
            and db.scalar(
                select(AuctionBid.id).where(
                    AuctionBid.auction_id == auction.id,
                    AuctionBid.recycler_user_id == current_user.id,
                )
            )
            is not None
        )
        if not has_prior_bid:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Collectors cannot access other collectors' Recycler-lane auctions.",
            )


def _profile_map(db: Session, profile_ids: Iterable[Optional[str]]) -> Dict[str, RecyclerProfile]:
    ids = {pid for pid in profile_ids if pid}
    if not ids:
        return {}
    rows = db.scalars(select(RecyclerProfile).where(RecyclerProfile.id.in_(ids))).all()
    return {row.id: row for row in rows}


def _profile_by_user_map(db: Session, user_ids: Iterable[str]) -> Dict[str, RecyclerProfile]:
    ids = {uid for uid in user_ids if uid}
    if not ids:
        return {}
    rows = db.scalars(
        select(RecyclerProfile).where(RecyclerProfile.user_id.in_(ids))
    ).all()
    return {row.user_id: row for row in rows}


def _record_audit_event(
    db: Session,
    auction_id: str,
    actor_user_id: Optional[str],
    event_type: str,
    from_status: Optional[str],
    to_status: Optional[str],
    notes: Optional[str] = None,
) -> AuctionAuditEvent:
    event = AuctionAuditEvent(
        auction_id=auction_id,
        actor_user_id=actor_user_id,
        event_type=event_type,
        from_status=from_status,
        to_status=to_status,
        notes=notes,
    )
    db.add(event)
    if actor_user_id:
        db.add(
            AuditLog(
                actor_user_id=actor_user_id,
                action=f"auction_{event_type}",
                resource_type="scrap_auction",
                resource_id=auction_id,
                detail=notes or f"{from_status or '-'} -> {to_status or '-'}",
            )
        )
    return event


def _sync_auction_clock(db: Session, auction: ScrapAuction) -> bool:
    """Transition open auction to closed when its configured closing time is reached."""
    now = _utcnow()
    closes_at = _ensure_aware(auction.closes_at)
    if auction.status == "open" and closes_at is not None and now >= closes_at:
        auction.status = "closed"
        auction.closed_at = now
        _record_audit_event(
            db,
            auction_id=auction.id,
            actor_user_id=None,
            event_type="auction_auto_closed",
            from_status="open",
            to_status="closed",
            notes="Auction closing timestamp reached.",
        )
        return True
    return False


def _auction_image_url(auction: ScrapAuction) -> Optional[str]:
    if auction.image_path:
        return f"/api/v1/auctions/{auction.id}/image"
    if auction.waste_listing_id:
        return f"/api/v1/listings/{auction.waste_listing_id}/image"
    return None


def _is_group_leader_or_member(
    db: Session, group_id: Optional[str], user_id: str
) -> Tuple[bool, bool]:
    """Return (is_leader, is_active_member) for the given user in a collector group."""
    if not group_id:
        return False, False
    group = db.get(CollectorGroup, group_id)
    if not group:
        return False, False
    if group.leader_user_id == user_id:
        return True, True
    member = db.scalar(
        select(CollectorGroupMember).where(
            CollectorGroupMember.group_id == group_id,
            CollectorGroupMember.user_id == user_id,
            CollectorGroupMember.status == "active",
        )
    )
    return False, member is not None


def _can_manage_auction(db: Session, auction: ScrapAuction, user: User) -> bool:
    if _is_admin(user):
        return True
    if auction.seller_user_id == user.id:
        return True
    if auction.auction_kind == "collective" and auction.collector_group_id:
        is_leader, _ = _is_group_leader_or_member(db, auction.collector_group_id, user.id)
        if is_leader:
            return True
    return False


def _can_view_bids_post_closure(db: Session, auction: ScrapAuction, user: User) -> bool:
    if _can_manage_auction(db, auction, user):
        return True
    if auction.auction_kind == "collective" and auction.collector_group_id:
        _, is_member = _is_group_leader_or_member(db, auction.collector_group_id, user.id)
        if is_member:
            return True
    return False


def _serialize_bid(
    bid: AuctionBid,
    users: Dict[str, User],
    profiles: Dict[str, RecyclerProfile],
    *,
    rank: Optional[int] = None,
    is_tied_top: bool = False,
    is_tied_with_another: bool = False,
) -> AuctionBidOut:
    recycler = users.get(bid.recycler_user_id)
    profile = profiles.get(bid.recycler_profile_id) if bid.recycler_profile_id else None
    return AuctionBidOut(
        id=bid.id,
        auction_id=bid.auction_id,
        recycler_user_id=bid.recycler_user_id,
        recycler_profile_id=bid.recycler_profile_id,
        recycler_name=recycler.full_name if recycler else None,
        facility_name=profile.facility_name if profile else None,
        facility_city=profile.city if profile else (recycler.city if recycler else None),
        facility_verified=profile.is_verified if profile else None,
        doorstep_pickup=profile.doorstep_pickup if profile else None,
        bid_amount_total=quantize_money(bid.bid_amount_total),
        bid_rate_per_unit=quantize_money(bid.bid_rate_per_unit),
        conditions_note=bid.conditions_note,
        pickup_window=bid.pickup_window,
        revision_number=bid.revision_number,
        status=bid.status,
        rank=rank,
        is_tied_top=is_tied_top,
        is_tied_with_another=is_tied_with_another,
        submitted_at=bid.submitted_at,
        updated_at=bid.updated_at,
        decided_at=bid.decided_at,
        decision_note=bid.decision_note,
    )


def _rank_bids(
    db: Session,
    auction: ScrapAuction,
) -> Tuple[List[AuctionBidOut], bool]:
    """Return deterministically ranked non-withdrawn bids and whether top bids tie."""
    raw_bids = db.scalars(
        select(AuctionBid)
        .where(
            AuctionBid.auction_id == auction.id,
            AuctionBid.status != "withdrawn",
        )
        .order_by(
            AuctionBid.bid_amount_total.desc(),
            AuctionBid.submitted_at.asc(),
            AuctionBid.id.asc(),
        )
    ).all()

    if not raw_bids:
        return [], False

    amount_counts: Dict[Decimal, int] = defaultdict(int)
    for bid in raw_bids:
        amount_counts[quantize_money(bid.bid_amount_total)] += 1

    top_amount = quantize_money(raw_bids[0].bid_amount_total)
    has_top_tie = amount_counts[top_amount] > 1

    users = _user_map(db, [b.recycler_user_id for b in raw_bids])
    profiles = _profile_map(db, [b.recycler_profile_id for b in raw_bids])

    ranked: List[AuctionBidOut] = []
    for idx, bid in enumerate(raw_bids, start=1):
        amt = quantize_money(bid.bid_amount_total)
        tied_with_other = amount_counts[amt] > 1
        ranked.append(
            _serialize_bid(
                bid,
                users,
                profiles,
                rank=idx,
                is_tied_top=(amt == top_amount and has_top_tie),
                is_tied_with_another=tied_with_other,
            )
        )
    return ranked, has_top_tie


def _serialize_award(db: Session, award: AuctionAward) -> AuctionAwardOut:
    payments = db.scalars(
        select(AuctionSettlementPayment)
        .where(AuctionSettlementPayment.award_id == award.id)
        .order_by(AuctionSettlementPayment.paid_at.asc())
    ).all()
    payouts = db.scalars(
        select(AuctionContributorPayout)
        .where(AuctionContributorPayout.award_id == award.id)
        .order_by(
            AuctionContributorPayout.share_percentage.desc(),
            AuctionContributorPayout.collector_user_id.asc(),
        )
    ).all()

    user_ids = [
        award.seller_user_id,
        award.recycler_user_id,
        *[p.recorded_by_user_id for p in payments if p.recorded_by_user_id],
        *[po.collector_user_id for po in payouts],
    ]
    users = _user_map(db, user_ids)
    profiles = _profile_by_user_map(db, [award.recycler_user_id])
    profile = profiles.get(award.recycler_user_id)

    agreed = quantize_money(award.agreed_amount_total)
    paid = quantize_money(award.total_paid_amount)

    return AuctionAwardOut(
        id=award.id,
        auction_id=award.auction_id,
        winning_bid_id=award.winning_bid_id,
        seller_user_id=award.seller_user_id,
        seller_name=users.get(award.seller_user_id).full_name
        if users.get(award.seller_user_id)
        else None,
        recycler_user_id=award.recycler_user_id,
        recycler_name=users.get(award.recycler_user_id).full_name
        if users.get(award.recycler_user_id)
        else None,
        facility_name=profile.facility_name if profile else None,
        awarded_by_user_id=award.awarded_by_user_id,
        agreed_amount_total=agreed,
        agreed_rate_per_unit=quantize_money(award.agreed_rate_per_unit),
        awarded_quantity=quantize_qty(award.awarded_quantity),
        unit=award.unit,
        fulfillment_status=award.fulfillment_status,
        measured_weight_kg=quantize_qty(award.measured_weight_kg)
        if award.measured_weight_kg is not None
        else None,
        payment_status=award.payment_status,
        total_paid_amount=paid,
        outstanding_amount=quantize_money(agreed - paid),
        recycler_batch_id=award.recycler_batch_id,
        ledger_synced=award.ledger_synced,
        selection_note=award.selection_note,
        dispute_note=award.dispute_note,
        awarded_at=award.awarded_at,
        received_at=award.received_at,
        settled_at=award.settled_at,
        payments=[
            AuctionSettlementPaymentOut(
                id=p.id,
                award_id=p.award_id,
                auction_id=p.auction_id,
                recorded_by_user_id=p.recorded_by_user_id,
                recorded_by_name=users.get(p.recorded_by_user_id).full_name
                if p.recorded_by_user_id and users.get(p.recorded_by_user_id)
                else None,
                amount=quantize_money(p.amount),
                payment_channel=p.payment_channel,
                reference_code=p.reference_code,
                is_verified_gateway=p.is_verified_gateway,
                notes=p.notes,
                paid_at=p.paid_at,
                created_at=p.created_at,
            )
            for p in payments
        ],
        contributor_payouts=[
            AuctionContributorPayoutOut(
                id=po.id,
                award_id=po.award_id,
                auction_id=po.auction_id,
                scrap_pool_id=po.scrap_pool_id,
                collector_user_id=po.collector_user_id,
                collector_name=users.get(po.collector_user_id).full_name
                if users.get(po.collector_user_id)
                else None,
                contributed_quantity=quantize_qty(po.contributed_quantity),
                share_percentage=_quantize_pct(po.share_percentage),
                gross_allocated_amount=quantize_money(po.gross_allocated_amount),
                paid_amount=quantize_money(po.paid_amount),
                outstanding_amount=quantize_money(
                    quantize_money(po.gross_allocated_amount) - quantize_money(po.paid_amount)
                ),
                payout_status=po.payout_status,
                payment_channel=po.payment_channel,
                payout_reference=po.payout_reference,
                confirmed_by_user_id=po.confirmed_by_user_id,
                paid_at=po.paid_at,
                created_at=po.created_at,
                updated_at=po.updated_at,
            )
            for po in payouts
        ],
    )


def _serialize_auction_summary(
    db: Session,
    auction: ScrapAuction,
    current_user: User,
    users: Dict[str, User],
    groups: Dict[str, CollectorGroup],
) -> ScrapAuctionOut:
    seller = users.get(auction.seller_user_id)
    group = groups.get(auction.collector_group_id) if auction.collector_group_id else None

    bid_count = (
        db.scalar(
            select(func.count(AuctionBid.id)).where(
                AuctionBid.auction_id == auction.id,
                AuctionBid.status != "withdrawn",
            )
        )
        or 0
    )

    my_bid_row = None
    if current_user.role in (UserRole.recycler.value, UserRole.kabadiwala.value):
        my_bid_row = db.scalar(
            select(AuctionBid).where(
                AuctionBid.auction_id == auction.id,
                AuctionBid.recycler_user_id == current_user.id,
            )
        )

    my_bid_out = None
    if my_bid_row is not None:
        bid_users = _user_map(db, [my_bid_row.recycler_user_id])
        bid_profiles = (
            _profile_map(db, [my_bid_row.recycler_profile_id])
            if my_bid_row.recycler_profile_id
            else {}
        )
        my_bid_out = _serialize_bid(my_bid_row, bid_users, bid_profiles)

    return ScrapAuctionOut(
        id=auction.id,
        auction_code=auction.auction_code,
        auction_kind=auction.auction_kind,
        seller_user_id=auction.seller_user_id,
        seller_name=seller.full_name if seller else None,
        seller_role=seller.role if seller else None,
        collector_group_id=auction.collector_group_id,
        group_name=group.name if group else None,
        scrap_pool_id=auction.scrap_pool_id,
        waste_listing_id=auction.waste_listing_id,
        collector_inventory_item_id=auction.collector_inventory_item_id,
        title=auction.title,
        description=auction.description,
        material_category=auction.material_category,
        material_grade=auction.material_grade,
        quality=auction.quality,
        quantity=quantize_qty(auction.quantity),
        unit=auction.unit,
        reserve_price_total=quantize_money(auction.reserve_price_total),
        reserve_price_per_unit=quantize_money(auction.reserve_price_per_unit),
        city=auction.city,
        area=auction.area,
        allowed_cities=_parse_json_list(auction.allowed_cities_json),
        image_url=_auction_image_url(auction),
        status=auction.status,
        allow_bid_revision=auction.allow_bid_revision,
        authorization_confirmed=auction.authorization_confirmed,
        lot_locked=auction.lot_locked,
        sealed_bids_hidden=auction.status not in REVEALED_BID_STATUSES,
        bid_count=int(bid_count),
        has_bids=int(bid_count) > 0,
        starts_at=auction.starts_at,
        closes_at=auction.closes_at,
        closed_at=auction.closed_at,
        awarded_at=auction.awarded_at,
        settled_at=auction.settled_at,
        cancelled_at=auction.cancelled_at,
        cancellation_reason=auction.cancellation_reason,
        created_at=auction.created_at,
        updated_at=auction.updated_at,
        my_bid=my_bid_out,
    )


def _release_locked_lot(db: Session, auction: ScrapAuction) -> None:
    """Release reserved WasteListing, CollectorInventoryItem, or ScrapPool lock."""
    if not auction.lot_locked:
        return

    if auction.waste_listing_id:
        listing = db.scalar(
            with_row_lock(
                select(WasteListing).where(WasteListing.id == auction.waste_listing_id),
                db,
            )
        )
        if listing and listing.status == ListingStatus.assigned.value:
            active_pickup = db.scalar(
                select(PickupRequest.id).where(
                    PickupRequest.listing_id == listing.id,
                    PickupRequest.status != PickupStatus.cancelled.value,
                )
            )
            if not active_pickup:
                listing.status = ListingStatus.open.value

    if auction.collector_inventory_item_id:
        lot = db.scalar(
            with_row_lock(
                select(CollectorInventoryItem).where(
                    CollectorInventoryItem.id == auction.collector_inventory_item_id
                ),
                db,
            )
        )
        if lot:
            lot.available_quantity = quantize_qty(
                Decimal(lot.available_quantity) + Decimal(auction.quantity)
            )

    auction.lot_locked = False


def get_eligible_sources(db: Session, current_user: User) -> AuctionEligibleSourcesOut:
    """Return unallocated listings for Households and inventory lots + approved pools for Collectors."""
    listings_out: List[EligibleListingSourceOut] = []
    inventory_out: List[EligibleInventorySourceOut] = []
    pools_out: List[EligiblePoolSourceOut] = []

    if current_user.role in (UserRole.household.value, UserRole.admin.value):
        active_pickup_listing_ids = set(
            db.scalars(
                select(PickupRequest.listing_id).where(
                    PickupRequest.status != PickupStatus.cancelled.value
                )
            ).all()
        )
        locked_listing_ids = set(
            db.scalars(
                select(ScrapAuction.waste_listing_id).where(
                    ScrapAuction.waste_listing_id.is_not(None),
                    ScrapAuction.status.in_(ACTIVE_AUCTION_LOCK_STATUSES),
                )
            ).all()
        )
        lst_query = select(WasteListing).where(
            WasteListing.status == ListingStatus.open.value
        )
        if not _is_admin(current_user):
            lst_query = lst_query.where(WasteListing.household_id == current_user.id)
        lst_rows = db.scalars(lst_query.order_by(WasteListing.created_at.desc())).all()
        for lst in lst_rows:
            if lst.id in active_pickup_listing_ids or lst.id in locked_listing_ids:
                continue
            listings_out.append(
                EligibleListingSourceOut(
                    id=lst.id,
                    title=lst.title,
                    category=lst.category,
                    estimated_weight_kg=quantize_qty(lst.estimated_weight_kg),
                    condition=lst.condition,
                    city=lst.city,
                    area=lst.area,
                    image_url=f"/api/v1/listings/{lst.id}/image" if lst.image_path else None,
                )
            )

    if current_user.role in (UserRole.kabadiwala.value, UserRole.admin.value):
        inv_query = select(CollectorInventoryItem).where(
            CollectorInventoryItem.available_quantity > ZERO_QTY
        )
        if not _is_admin(current_user):
            inv_query = inv_query.where(
                CollectorInventoryItem.collector_user_id == current_user.id
            )
        inv_rows = db.scalars(
            inv_query.order_by(CollectorInventoryItem.created_at.desc())
        ).all()
        for lot in inv_rows:
            inventory_out.append(
                EligibleInventorySourceOut(
                    id=lot.id,
                    material_category=lot.material_category,
                    available_quantity=quantize_qty(lot.available_quantity),
                    unit=lot.unit,
                    source_type=lot.acquisition_source,
                    notes=lot.notes,
                )
            )

        locked_pool_ids = set(
            db.scalars(
                select(ScrapAuction.scrap_pool_id).where(
                    ScrapAuction.scrap_pool_id.is_not(None),
                    ScrapAuction.status.in_(ACTIVE_AUCTION_LOCK_STATUSES),
                )
            ).all()
        )
        completed_pools = db.scalars(
            select(ScrapPool)
            .where(ScrapPool.status == "completed")
            .order_by(ScrapPool.updated_at.desc())
        ).all()
        groups = _group_map(db, [p.group_id for p in completed_pools])
        for pool in completed_pools:
            if pool.id in locked_pool_ids:
                continue
            group = groups.get(pool.group_id)
            if not group:
                continue
            is_leader, is_member = _is_group_leader_or_member(
                db, pool.group_id, current_user.id
            )
            if not _is_admin(current_user) and not (is_leader or is_member):
                continue
            contribs = db.scalars(
                select(PoolContribution).where(
                    PoolContribution.pool_id == pool.id,
                    PoolContribution.status == "completed",
                )
            ).all()
            if not contribs:
                continue
            all_approved = all(c.member_approved_for_commit for c in contribs)
            if not all_approved:
                continue
            total_qty = sum((Decimal(c.quantity) for c in contribs), ZERO_QTY)
            if total_qty <= ZERO_QTY:
                continue
            pools_out.append(
                EligiblePoolSourceOut(
                    id=pool.id,
                    group_id=pool.group_id,
                    group_name=group.name,
                    title=pool.title,
                    material_category=pool.material_category,
                    material_grade=pool.material_grade,
                    accepted_quality=pool.accepted_quality,
                    completed_quantity=quantize_qty(total_qty),
                    unit=pool.unit,
                    city=pool.city or group.city,
                    area=pool.area or group.area,
                    contributor_count=len({c.collector_user_id for c in contribs}),
                    all_contributors_approved=all_approved,
                )
            )

    return AuctionEligibleSourcesOut(
        listings=listings_out,
        inventory_items=inventory_out,
        completed_pools=pools_out,
    )


def create_auction(
    db: Session,
    current_user: User,
    payload: AuctionCreateRequest,
) -> ScrapAuctionDetailOut:
    """Create and optionally open a role-appropriate Household or Collector/Collective auction."""
    if current_user.role not in (
        UserRole.household.value,
        UserRole.kabadiwala.value,
        UserRole.admin.value,
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only households, collectors, or admins may create scrap auctions.",
        )
    if current_user.role == UserRole.household.value:
        if payload.auction_kind == "collective" or payload.scrap_pool_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Collective scrap pool auctions are reserved for Collector groups.",
            )
        if payload.collector_inventory_item_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Households cannot auction collector inventory items.",
            )
    if current_user.role == UserRole.kabadiwala.value and payload.waste_listing_id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Collectors auction collected inventory lots or completed pools, not raw household waste listings.",
        )

    now = _utcnow()
    starts_at = _ensure_aware(payload.starts_at) or now
    closes_at = _ensure_aware(payload.closes_at)
    if closes_at is None or closes_at <= starts_at:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Auction closes_at must be strictly after starts_at.",
        )

    collector_group_id: Optional[str] = None
    image_path: Optional[str] = None
    image_content_type: Optional[str] = None
    material_category = payload.material_category
    material_grade = payload.material_grade
    quality = payload.quality
    quantity = quantize_qty(payload.quantity) if payload.quantity is not None else None
    unit = payload.unit
    city = payload.city
    area = payload.area
    title = payload.title
    description = payload.description
    lot_locked = False

    if payload.waste_listing_id:
        if current_user.role not in (UserRole.household.value, UserRole.admin.value):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only household sellers or admins can auction waste listings.",
            )
        listing = db.scalar(
            with_row_lock(
                select(WasteListing).where(WasteListing.id == payload.waste_listing_id),
                db,
            )
        )
        if not listing:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Referenced waste listing not found.",
            )
        if not _is_admin(current_user) and listing.household_id != current_user.id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="You do not own the referenced waste listing.",
            )
        if listing.status != ListingStatus.open.value:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Only open waste listings can enter an auction.",
            )
        active_pickup = db.scalar(
            select(PickupRequest.id).where(
                PickupRequest.listing_id == listing.id,
                PickupRequest.status != PickupStatus.cancelled.value,
            )
        )
        if active_pickup:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="This waste listing already has an active pickup request.",
            )
        existing_auc = db.scalar(
            select(ScrapAuction.id).where(
                ScrapAuction.waste_listing_id == listing.id,
                ScrapAuction.status.in_(ACTIVE_AUCTION_LOCK_STATUSES),
            )
        )
        if existing_auc:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="This waste listing is already allocated to an auction.",
            )

        listing.status = ListingStatus.assigned.value
        lot_locked = True
        title = title or listing.title
        description = description or listing.description
        material_category = material_category or listing.category
        quality = quality or (
            listing.condition if listing.condition in ("clean", "mixed", "graded") else "clean"
        )
        quantity = quantity or quantize_qty(listing.estimated_weight_kg)
        city = city or listing.city
        area = area or listing.area
        image_path = listing.image_path
        image_content_type = listing.image_content_type

    elif payload.collector_inventory_item_id:
        if current_user.role not in (UserRole.kabadiwala.value, UserRole.admin.value):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only collectors or admins can auction collector inventory lots.",
            )
        lot = db.scalar(
            with_row_lock(
                select(CollectorInventoryItem).where(
                    CollectorInventoryItem.id == payload.collector_inventory_item_id
                ),
                db,
            )
        )
        if not lot:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Collector inventory lot not found.",
            )
        if not _is_admin(current_user) and lot.collector_user_id != current_user.id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="You do not own the referenced collector inventory lot.",
            )
        qty_to_lock = quantity or quantize_qty(lot.available_quantity)
        if qty_to_lock <= ZERO_QTY:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Auction quantity must be positive.",
            )
        if Decimal(lot.available_quantity) < qty_to_lock:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Insufficient available inventory quantity for this auction.",
            )
        if material_category and _normalize_category(material_category) != _normalize_category(lot.material_category):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Auction material_category must match the inventory lot material.",
            )
        lot.available_quantity = quantize_qty(Decimal(lot.available_quantity) - qty_to_lock)
        lot_locked = True
        material_category = lot.material_category
        unit = lot.unit
        quantity = qty_to_lock
        title = title or f"{lot.material_category.title()} Lot Auction ({qty_to_lock} {lot.unit})"
        description = description or lot.notes

    elif payload.scrap_pool_id:
        if current_user.role not in (UserRole.kabadiwala.value, UserRole.admin.value):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only collectors or admins may launch collective pool auctions.",
            )
        if not payload.authorization_confirmed:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Explicit group/contributor authorization is required before auctioning a pool.",
            )
        pool = db.scalar(
            with_row_lock(
                select(ScrapPool).where(ScrapPool.id == payload.scrap_pool_id),
                db,
            )
        )
        if not pool:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Scrap pool not found.",
            )
        if pool.status != "completed":
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Only completed pools with verified contributor approvals can enter collective auctions.",
            )
        existing_pool_auc = db.scalar(
            select(ScrapAuction.id).where(
                ScrapAuction.scrap_pool_id == pool.id,
                ScrapAuction.status.in_(ACTIVE_AUCTION_LOCK_STATUSES),
            )
        )
        if existing_pool_auc:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="This pooled scrap lot is already allocated to an auction and cannot be auctioned twice.",
            )

        is_leader, is_member = _is_group_leader_or_member(
            db, pool.group_id, current_user.id
        )
        if not _is_admin(current_user) and not (is_leader or is_member):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only group leaders or verified active members can launch a collective auction.",
            )

        contribs = db.scalars(
            select(PoolContribution).where(
                PoolContribution.pool_id == pool.id,
                PoolContribution.status == "completed",
            )
        ).all()
        if not contribs:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="This completed pool has no committed contributions.",
            )
        if not all(c.member_approved_for_commit for c in contribs):
            pending_ids = [
                c.collector_user_id for c in contribs if not c.member_approved_for_commit
            ]
            pending_users = _user_map(db, pending_ids)
            missing_names = [
                pending_users[uid].full_name if uid in pending_users else uid
                for uid in dict.fromkeys(pending_ids)
            ]
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=(
                    "All pool contributors must confirm commit approval before "
                    f"collective auctioning. Pending approval from: {', '.join(missing_names)}."
                ),
            )

        pooled_total = quantize_qty(
            sum((Decimal(c.quantity) for c in contribs), ZERO_QTY)
        )
        if pooled_total <= ZERO_QTY:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Committed pool quantity must be positive.",
            )
        if not is_leader and not _is_admin(current_user):
            is_contributor = any(c.collector_user_id == current_user.id for c in contribs)
            if not is_contributor:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="Only the group leader or a participating contributor may launch this collective auction.",
                )

        group = db.get(CollectorGroup, pool.group_id)
        collector_group_id = pool.group_id
        lot_locked = True
        material_category = pool.material_category
        material_grade = material_grade or pool.material_grade
        quality = (
            pool.accepted_quality
            if pool.accepted_quality in ("clean", "mixed", "graded")
            else payload.quality
        )
        quantity = pooled_total
        unit = pool.unit
        city = city or pool.city or (group.city if group else None)
        area = area or pool.area or (group.area if group else None)
        title = title or f"Collective {pool.title}"
        description = description or pool.notes

    if not material_category or not material_category.strip():
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="material_category is required.",
        )
    if quantity is None or quantity <= ZERO_QTY:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="quantity must be greater than zero.",
        )
    if not title or not title.strip():
        title = f"{material_category.strip().title()} Scrap Auction ({quantity} {unit})"

    reserve_total = quantize_money(payload.reserve_price_total)
    reserve_rate = quantize_money(reserve_total / quantity)

    initial_status = "open" if payload.open_immediately else "draft"
    if initial_status == "open" and closes_at <= now:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Cannot immediately open an auction whose closes_at timestamp is already in the past.",
        )

    auction = ScrapAuction(
        auction_code=f"AUC-{uuid.uuid4().hex[:8].upper()}",
        auction_kind=payload.auction_kind,
        seller_user_id=current_user.id,
        collector_group_id=collector_group_id,
        scrap_pool_id=payload.scrap_pool_id,
        waste_listing_id=payload.waste_listing_id,
        collector_inventory_item_id=payload.collector_inventory_item_id,
        title=title.strip(),
        description=description.strip() if description else None,
        material_category=_normalize_category(material_category),
        material_grade=material_grade.strip() if material_grade else None,
        quality=quality,
        quantity=quantity,
        unit=unit,
        reserve_price_total=reserve_total,
        reserve_price_per_unit=reserve_rate,
        city=city.strip() if city else None,
        area=area.strip() if area else None,
        allowed_cities_json=json.dumps(
            [c.strip() for c in payload.allowed_cities if c.strip()]
        ),
        image_path=image_path,
        image_content_type=image_content_type,
        status=initial_status,
        allow_bid_revision=payload.allow_bid_revision,
        authorization_confirmed=payload.authorization_confirmed,
        lot_locked=lot_locked,
        starts_at=starts_at,
        closes_at=closes_at,
    )
    db.add(auction)
    db.flush()

    _record_audit_event(
        db,
        auction_id=auction.id,
        actor_user_id=current_user.id,
        event_type="auction_created" if initial_status == "draft" else "auction_opened",
        from_status=None,
        to_status=initial_status,
        notes=f"Created {auction.auction_kind} auction {auction.auction_code} ({quantity} {unit} {auction.material_category}).",
    )
    db.commit()
    db.refresh(auction)
    return get_auction_detail(db, auction.id, current_user)


async def upload_auction_image(
    db: Session,
    auction_id: str,
    current_user: User,
    file: UploadFile,
) -> ScrapAuctionDetailOut:
    """Attach a validated JPEG/PNG/WEBP material photo to an auction."""
    auction = db.get(ScrapAuction, auction_id)
    if not auction:
        raise HTTPException(status_code=404, detail="Auction not found.")

    if current_user.role == UserRole.recycler.value:
        seller_user = db.get(User, auction.seller_user_id)
        if auction.waste_listing_id or (
            seller_user is not None and seller_user.role == UserRole.household.value
        ):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Recyclers may only access Collector-mediated auctions.",
            )
    if not _can_manage_auction(db, auction, current_user):
        raise HTTPException(status_code=403, detail="Not authorized to update auction image.")
    if auction.status in ("settled", "cancelled", "no_award"):
        raise HTTPException(
            status_code=409,
            detail="Cannot attach images to a closed/cancelled/settled auction.",
        )

    raw_bytes = await file.read()
    if not raw_bytes or len(raw_bytes) > MAX_IMAGE_BYTES:
        raise HTTPException(
            status_code=400,
            detail="Image must be non-empty and under 5 MB.",
        )
    try:
        img = Image.open(io.BytesIO(raw_bytes))
        img.verify()
        fmt = (img.format or "").upper()
    except (UnidentifiedImageError, OSError):
        raise HTTPException(status_code=400, detail="Unsupported or invalid image file.")

    if fmt not in ALLOWED_IMAGE_FORMATS:
        raise HTTPException(
            status_code=400,
            detail="Supported image formats are JPEG, PNG, and WEBP.",
        )
    ext, content_type = ALLOWED_IMAGE_FORMATS[fmt]
    AUCTION_UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
    target = AUCTION_UPLOAD_DIR / f"{auction.id}{ext}"
    target.write_bytes(raw_bytes)

    auction.image_path = f"auctions/{auction.id}{ext}"
    auction.image_content_type = content_type
    _record_audit_event(
        db,
        auction_id=auction.id,
        actor_user_id=current_user.id,
        event_type="image_uploaded",
        from_status=auction.status,
        to_status=auction.status,
        notes=f"Uploaded verified {fmt} image.",
    )
    db.commit()
    return get_auction_detail(db, auction.id, current_user)


def get_auction_image_file(
    db: Session,
    auction_id: str,
    current_user: Optional[User] = None,
) -> Tuple[Path, str]:
    auction = db.get(ScrapAuction, auction_id)
    if not auction or not auction.image_path:
        raise HTTPException(status_code=404, detail="Auction image not found.")
    if current_user is not None:
        _assert_auction_accessible_to_user(db, auction, current_user)
    elif auction.status == "draft":
        raise HTTPException(status_code=403, detail="Draft auction image is private.")
    uploads_root = BACKEND_ROOT / "uploads"
    candidate = (uploads_root / auction.image_path).resolve()
    if not str(candidate).startswith(str(uploads_root.resolve())) or not candidate.is_file():
        raise HTTPException(status_code=404, detail="Auction image file unavailable.")
    return candidate, auction.image_content_type or "image/jpeg"


def list_auctions(
    db: Session,
    current_user: User,
    *,
    material_category: Optional[str] = None,
    auction_kind: Optional[str] = None,
    auction_status: Optional[str] = None,
    city: Optional[str] = None,
    min_quantity: Optional[Decimal] = None,
    mine_only: bool = False,
) -> List[ScrapAuctionOut]:
    """List role-authorized scrap auctions with strict lane isolation and sealed-bid confidentiality."""
    open_rows = db.scalars(
        select(ScrapAuction).where(ScrapAuction.status == "open")
    ).all()
    dirty = False
    for row in open_rows:
        if _sync_auction_clock(db, row):
            dirty = True
    if dirty:
        db.commit()

    query = select(ScrapAuction)
    if material_category:
        query = query.where(
            ScrapAuction.material_category == _normalize_category(material_category)
        )
    if auction_kind:
        query = query.where(ScrapAuction.auction_kind == auction_kind)
    if auction_status:
        query = query.where(ScrapAuction.status == auction_status)
    if city:
        query = query.where(func.lower(ScrapAuction.city) == city.strip().lower())
    if min_quantity is not None:
        query = query.where(ScrapAuction.quantity >= quantize_qty(min_quantity))

    household_ids = select(User.id).where(User.role == UserRole.household.value)

    if mine_only:
        if current_user.role == UserRole.recycler.value:
            bid_auction_ids = select(AuctionBid.auction_id).where(
                AuctionBid.recycler_user_id == current_user.id
            )
            query = query.where(
                ScrapAuction.id.in_(bid_auction_ids),
                ScrapAuction.waste_listing_id.is_(None),
                ScrapAuction.seller_user_id.not_in(household_ids),
            )
        elif current_user.role == UserRole.kabadiwala.value:
            member_group_ids = select(CollectorGroupMember.group_id).where(
                CollectorGroupMember.user_id == current_user.id,
                CollectorGroupMember.status == "active",
            )
            bid_auction_ids = select(AuctionBid.auction_id).where(
                AuctionBid.recycler_user_id == current_user.id
            )
            query = query.where(
                or_(
                    ScrapAuction.seller_user_id == current_user.id,
                    ScrapAuction.collector_group_id.in_(member_group_ids),
                    ScrapAuction.id.in_(bid_auction_ids),
                )
            )
        else:
            query = query.where(ScrapAuction.seller_user_id == current_user.id)
    elif current_user.role == UserRole.recycler.value:
        profile = db.scalar(
            select(RecyclerProfile).where(RecyclerProfile.user_id == current_user.id)
        )
        is_verified = (
            current_user.is_active
            and profile is not None
            and bool(profile.is_verified)
            and (profile.verification_status or "verified") not in ("rejected", "suspended")
        )
        bid_auction_ids = select(AuctionBid.auction_id).where(
            AuctionBid.recycler_user_id == current_user.id
        )
        query = query.where(
            ScrapAuction.waste_listing_id.is_(None),
            ScrapAuction.seller_user_id.not_in(household_ids),
        )
        if not is_verified:
            return []
        if not auction_status:
            query = query.where(
                or_(
                    ScrapAuction.status == "open",
                    ScrapAuction.id.in_(bid_auction_ids),
                )
            )
    elif current_user.role == UserRole.kabadiwala.value:
        if not current_user.is_active:
            return []
        bid_auction_ids = select(AuctionBid.auction_id).where(
            AuctionBid.recycler_user_id == current_user.id
        )
        is_household_origin = or_(
            ScrapAuction.waste_listing_id.is_not(None),
            ScrapAuction.seller_user_id.in_(household_ids),
        )
        if not auction_status:
            query = query.where(
                or_(
                    and_(is_household_origin, ScrapAuction.status == "open"),
                    ScrapAuction.id.in_(bid_auction_ids),
                )
            )
        else:
            query = query.where(is_household_origin)
    elif current_user.role == UserRole.household.value:
        query = query.where(ScrapAuction.seller_user_id == current_user.id)

    rows = db.scalars(query.order_by(ScrapAuction.created_at.desc())).all()
    users = _user_map(db, [r.seller_user_id for r in rows])
    groups = _group_map(db, [r.collector_group_id for r in rows if r.collector_group_id])
    return [_serialize_auction_summary(db, row, current_user, users, groups) for row in rows]


def get_auction_detail(
    db: Session,
    auction_id: str,
    current_user: User,
) -> ScrapAuctionDetailOut:
    """Return auction detail while enforcing lane separation and sealed-bid confidentiality."""
    auction = db.get(ScrapAuction, auction_id)
    if not auction:
        raise HTTPException(status_code=404, detail="Auction not found.")

    _assert_auction_accessible_to_user(db, auction, current_user)

    if _sync_auction_clock(db, auction):
        db.commit()
        db.refresh(auction)

    users = _user_map(db, [auction.seller_user_id])
    groups = _group_map(
        db, [auction.collector_group_id] if auction.collector_group_id else []
    )
    summary = _serialize_auction_summary(db, auction, current_user, users, groups)

    ranked_bids: List[AuctionBidOut] = []
    has_top_tie = False
    if (
        auction.status in REVEALED_BID_STATUSES
        and _can_view_bids_post_closure(db, auction, current_user)
    ):
        ranked_bids, has_top_tie = _rank_bids(db, auction)

    my_history: List[AuctionBidHistoryOut] = []
    if current_user.role in (UserRole.recycler.value, UserRole.kabadiwala.value):
        hist_rows = db.scalars(
            select(AuctionBidHistory)
            .where(
                AuctionBidHistory.auction_id == auction.id,
                AuctionBidHistory.recycler_user_id == current_user.id,
            )
            .order_by(AuctionBidHistory.revision_number.desc(), AuctionBidHistory.created_at.desc())
        ).all()
        my_history = [AuctionBidHistoryOut.model_validate(h) for h in hist_rows]

    award_out: Optional[AuctionAwardOut] = None
    award = db.scalar(select(AuctionAward).where(AuctionAward.auction_id == auction.id))
    if award:
        is_collective_member = False
        if auction.auction_kind == "collective" and auction.collector_group_id:
            _, is_collective_member = _is_group_leader_or_member(
                db, auction.collector_group_id, current_user.id
            )
        if (
            _can_manage_auction(db, auction, current_user)
            or award.recycler_user_id == current_user.id
            or is_collective_member
        ):
            award_out = _serialize_award(db, award)

    events = db.scalars(
        select(AuctionAuditEvent)
        .where(AuctionAuditEvent.auction_id == auction.id)
        .order_by(AuctionAuditEvent.created_at.asc())
    ).all()
    event_users = _user_map(
        db, [e.actor_user_id for e in events if e.actor_user_id]
    )
    events_out = [
        AuctionAuditEventOut(
            id=e.id,
            auction_id=e.auction_id,
            actor_user_id=e.actor_user_id,
            actor_name=event_users.get(e.actor_user_id).full_name
            if e.actor_user_id and event_users.get(e.actor_user_id)
            else None,
            event_type=e.event_type,
            from_status=e.from_status,
            to_status=e.to_status,
            notes=e.notes,
            created_at=e.created_at,
        )
        for e in events
    ]

    return ScrapAuctionDetailOut(
        **summary.model_dump(),
        bids=ranked_bids,
        my_bid_history=my_history,
        award=award_out,
        audit_events=events_out,
        has_top_tie=has_top_tie,
    )


def open_auction(db: Session, auction_id: str, current_user: User) -> ScrapAuctionDetailOut:
    auction = db.scalar(
        with_row_lock(select(ScrapAuction).where(ScrapAuction.id == auction_id), db)
    )
    if not auction:
        raise HTTPException(status_code=404, detail="Auction not found.")

    if current_user.role == UserRole.recycler.value:
        seller_user = db.get(User, auction.seller_user_id)
        if auction.waste_listing_id or (
            seller_user is not None and seller_user.role == UserRole.household.value
        ):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Recyclers may only access Collector-mediated auctions.",
            )
    if not _can_manage_auction(db, auction, current_user):
        raise HTTPException(status_code=403, detail="Not authorized to open this auction.")
    if auction.status != "draft":
        raise HTTPException(status_code=409, detail="Only draft auctions can be opened.")
    now = _utcnow()
    closes_at = _ensure_aware(auction.closes_at)
    if closes_at is not None and closes_at <= now:
        raise HTTPException(
            status_code=400,
            detail="Cannot open auction because closes_at is already in the past.",
        )

    auction.status = "open"
    _record_audit_event(
        db,
        auction_id=auction.id,
        actor_user_id=current_user.id,
        event_type="auction_opened",
        from_status="draft",
        to_status="open",
        notes="Auction opened for verified recycler sealed bidding.",
    )
    db.commit()
    return get_auction_detail(db, auction.id, current_user)


def close_auction(
    db: Session,
    auction_id: str,
    current_user: User,
    payload: Optional[AuctionCloseRequest] = None,
) -> ScrapAuctionDetailOut:
    auction = db.scalar(
        with_row_lock(select(ScrapAuction).where(ScrapAuction.id == auction_id), db)
    )
    if not auction:
        raise HTTPException(status_code=404, detail="Auction not found.")

    if current_user.role == UserRole.recycler.value:
        seller_user = db.get(User, auction.seller_user_id)
        if auction.waste_listing_id or (
            seller_user is not None and seller_user.role == UserRole.household.value
        ):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Recyclers may only access Collector-mediated auctions.",
            )
    if not _can_manage_auction(db, auction, current_user):
        raise HTTPException(status_code=403, detail="Not authorized to close this auction.")

    if not _sync_auction_clock(db, auction):
        if auction.status != "open":
            raise HTTPException(
                status_code=409,
                detail="Only open auctions can be closed.",
            )
        now = _utcnow()
        auction.status = "closed"
        auction.closed_at = now
        _record_audit_event(
            db,
            auction_id=auction.id,
            actor_user_id=current_user.id,
            event_type="auction_closed",
            from_status="open",
            to_status="closed",
            notes=(payload.note if payload and payload.note else "Closed by authorized seller/admin for offer comparison."),
        )

    db.commit()
    return get_auction_detail(db, auction.id, current_user)


def cancel_auction(
    db: Session,
    auction_id: str,
    current_user: User,
    payload: AuctionCancelRequest,
) -> ScrapAuctionDetailOut:
    auction = db.scalar(
        with_row_lock(select(ScrapAuction).where(ScrapAuction.id == auction_id), db)
    )
    if not auction:
        raise HTTPException(status_code=404, detail="Auction not found.")

    if current_user.role == UserRole.recycler.value:
        seller_user = db.get(User, auction.seller_user_id)
        if auction.waste_listing_id or (
            seller_user is not None and seller_user.role == UserRole.household.value
        ):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Recyclers may only access Collector-mediated auctions.",
            )
    if not _can_manage_auction(db, auction, current_user):
        raise HTTPException(status_code=403, detail="Not authorized to cancel this auction.")
    if auction.status in ("settled", "cancelled", "no_award"):
        raise HTTPException(
            status_code=409,
            detail=f"Auction in '{auction.status}' state cannot be cancelled.",
        )

    award = db.scalar(select(AuctionAward).where(AuctionAward.auction_id == auction.id))
    if award and Decimal(award.total_paid_amount) > ZERO_MONEY and not _is_admin(current_user):
        raise HTTPException(
            status_code=409,
            detail="Auction has recorded settlement payments; only an admin may cancel it.",
        )

    prev = auction.status
    now = _utcnow()
    auction.status = "cancelled"
    auction.cancelled_at = now
    auction.cancellation_reason = payload.reason.strip()
    _release_locked_lot(db, auction)

    active_bids = db.scalars(
        select(AuctionBid).where(
            AuctionBid.auction_id == auction.id,
            AuctionBid.status == "submitted",
        )
    ).all()
    for bid in active_bids:
        bid.status = "rejected"
        bid.decided_at = now
        bid.decision_note = f"Auction cancelled: {auction.cancellation_reason}"

    _record_audit_event(
        db,
        auction_id=auction.id,
        actor_user_id=current_user.id,
        event_type="auction_cancelled",
        from_status=prev,
        to_status="cancelled",
        notes=auction.cancellation_reason,
    )
    db.commit()
    return get_auction_detail(db, auction.id, current_user)


def mark_no_award(
    db: Session,
    auction_id: str,
    current_user: User,
    payload: AuctionCloseRequest,
) -> ScrapAuctionDetailOut:
    """Reject all submitted offers after closure and release lot without silent auto-award."""
    auction = db.scalar(
        with_row_lock(select(ScrapAuction).where(ScrapAuction.id == auction_id), db)
    )
    if not auction:
        raise HTTPException(status_code=404, detail="Auction not found.")

    if current_user.role == UserRole.recycler.value:
        seller_user = db.get(User, auction.seller_user_id)
        if auction.waste_listing_id or (
            seller_user is not None and seller_user.role == UserRole.household.value
        ):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Recyclers may only access Collector-mediated auctions.",
            )
    if not _can_manage_auction(db, auction, current_user):
        raise HTTPException(status_code=403, detail="Not authorized to decline auction awards.")

    _sync_auction_clock(db, auction)
    if auction.status != "closed":
        raise HTTPException(
            status_code=409,
            detail="Auction must be closed before declaring no_award.",
        )

    existing_award = db.scalar(
        select(AuctionAward.id).where(AuctionAward.auction_id == auction.id)
    )
    if existing_award:
        raise HTTPException(status_code=409, detail="Auction has already been awarded.")

    now = _utcnow()
    reason = (payload.note or "Seller chose not to award any bid.").strip()
    bids = db.scalars(
        select(AuctionBid).where(
            AuctionBid.auction_id == auction.id,
            AuctionBid.status == "submitted",
        )
    ).all()
    for bid in bids:
        bid.status = "rejected"
        bid.decided_at = now
        bid.decision_note = reason

    auction.status = "no_award"
    auction.cancellation_reason = reason
    _release_locked_lot(db, auction)

    _record_audit_event(
        db,
        auction_id=auction.id,
        actor_user_id=current_user.id,
        event_type="auction_no_award",
        from_status="closed",
        to_status="no_award",
        notes=reason,
    )
    db.commit()
    return get_auction_detail(db, auction.id, current_user)


def submit_or_revise_bid(
    db: Session,
    auction_id: str,
    current_user: User,
    payload: AuctionBidSubmitRequest,
) -> AuctionBidOut:
    """Submit or revise a confidential sealed bid enforcing Household->Collector and Collector->Verified-Recycler lanes."""
    if current_user.role not in (UserRole.recycler.value, UserRole.kabadiwala.value):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only eligible collectors (household auctions) or verified recyclers (collector auctions) may bid.",
        )
    if not current_user.is_active:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Suspended or inactive accounts cannot bid.",
        )

    auction = db.scalar(
        with_row_lock(select(ScrapAuction).where(ScrapAuction.id == auction_id), db)
    )
    if not auction:
        raise HTTPException(status_code=404, detail="Auction not found.")

    if auction.seller_user_id == current_user.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Sellers cannot bid on their own auction.",
        )

    is_hh_auction = _is_household_origin_auction(db, auction)
    profile: Optional[RecyclerProfile] = None

    if is_hh_auction:
        if current_user.role != UserRole.kabadiwala.value:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=(
                    "Only eligible Collectors can bid on Household auctions. "
                    "Direct Recycler-to-Household bidding is prohibited."
                ),
            )
    else:
        if current_user.role != UserRole.recycler.value:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Only verified Recycler accounts can bid on Collector-to-Recycler auctions.",
            )
        profile = db.scalar(
            select(RecyclerProfile).where(RecyclerProfile.user_id == current_user.id)
        )
        if (
            not profile
            or not profile.is_verified
            or (profile.verification_status or "verified") in ("rejected", "suspended")
        ):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Your recycler facility must be verified by an admin before bidding.",
            )

    if _sync_auction_clock(db, auction):
        db.commit()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Auction bidding window has already closed.",
        )

    now = _utcnow()
    starts_at = _ensure_aware(auction.starts_at)
    closes_at = _ensure_aware(auction.closes_at)
    if auction.status != "open":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Bids are only accepted when auction is open (current status: {auction.status}).",
        )
    if starts_at is not None and now < starts_at:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Auction bidding window has not opened yet.",
        )
    if closes_at is not None and now >= closes_at:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Auction bidding window has closed.",
        )

    if profile is not None:
        accepted = {_normalize_category(c) for c in _parse_json_list(profile.accepted_categories_json)}
        auc_cat = _normalize_category(auction.material_category)
        if accepted and "all" not in accepted and auc_cat not in accepted:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=f"Facility is not registered to accept '{auction.material_category}' material.",
            )

    allowed_cities = {c.lower() for c in _parse_json_list(auction.allowed_cities_json)}
    if allowed_cities:
        bidder_city = ((profile.city if profile else current_user.city) or "").strip().lower()
        if not bidder_city or bidder_city not in allowed_cities:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Auction is restricted to specific service cities outside your registered city.",
            )

    bid_total = quantize_money(payload.bid_amount_total)
    if bid_total < quantize_money(auction.reserve_price_total):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Bid amount must meet or exceed reserve price ({quantize_money(auction.reserve_price_total)}).",
        )
    bid_rate = quantize_money(bid_total / Decimal(auction.quantity))

    existing = db.scalar(
        with_row_lock(
            select(AuctionBid).where(
                AuctionBid.auction_id == auction.id,
                AuctionBid.recycler_user_id == current_user.id,
            ),
            db,
        )
    )

    if existing is None:
        bid = AuctionBid(
            auction_id=auction.id,
            recycler_user_id=current_user.id,
            recycler_profile_id=profile.id if profile else None,
            bid_amount_total=bid_total,
            bid_rate_per_unit=bid_rate,
            conditions_note=payload.conditions_note.strip() if payload.conditions_note else None,
            pickup_window=payload.pickup_window.strip() if payload.pickup_window else None,
            revision_number=1,
            status="submitted",
            submitted_at=now,
        )
        db.add(bid)
        db.flush()
        history_action = "submitted"
        audit_type = "bid_submitted"
    else:
        if existing.status == "submitted" and not auction.allow_bid_revision:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Bid revisions are not permitted for this auction.",
            )
        was_withdrawn = existing.status == "withdrawn"
        existing.revision_number += 1
        existing.bid_amount_total = bid_total
        existing.bid_rate_per_unit = bid_rate
        existing.conditions_note = (
            payload.conditions_note.strip() if payload.conditions_note else None
        )
        existing.pickup_window = (
            payload.pickup_window.strip() if payload.pickup_window else None
        )
        existing.status = "submitted"
        existing.updated_at = now
        bid = existing
        history_action = "resubmitted" if was_withdrawn else "revised"
        audit_type = f"bid_{history_action}"

    db.add(
        AuctionBidHistory(
            bid_id=bid.id,
            auction_id=auction.id,
            recycler_user_id=current_user.id,
            revision_number=bid.revision_number,
            bid_amount_total=bid_total,
            bid_rate_per_unit=bid_rate,
            conditions_note=bid.conditions_note,
            action=history_action,
            created_at=now,
        )
    )
    _record_audit_event(
        db,
        auction_id=auction.id,
        actor_user_id=current_user.id,
        event_type=audit_type,
        from_status=auction.status,
        to_status=auction.status,
        notes=f"Confidential bid revision #{bid.revision_number} recorded (amount sealed until closure).",
    )
    db.commit()
    db.refresh(bid)
    return _serialize_bid(
        bid,
        {current_user.id: current_user},
        {profile.id: profile} if profile is not None else {},
    )


def withdraw_bid(db: Session, auction_id: str, current_user: User) -> AuctionBidOut:
    """Withdraw a bidder's sealed bid prior to auction closure."""
    if current_user.role not in (UserRole.recycler.value, UserRole.kabadiwala.value):
        raise HTTPException(status_code=403, detail="Only eligible bidders can withdraw bids.")

    auction = db.scalar(
        with_row_lock(select(ScrapAuction).where(ScrapAuction.id == auction_id), db)
    )
    if not auction:
        raise HTTPException(status_code=404, detail="Auction not found.")

    _assert_auction_accessible_to_user(db, auction, current_user)

    if _sync_auction_clock(db, auction):
        db.commit()
        raise HTTPException(
            status_code=409,
            detail="Cannot withdraw bid after the auction has closed.",
        )
    if auction.status != "open":
        raise HTTPException(
            status_code=409,
            detail="Bids can only be withdrawn while the auction is open.",
        )

    bid = db.scalar(
        with_row_lock(
            select(AuctionBid).where(
                AuctionBid.auction_id == auction.id,
                AuctionBid.recycler_user_id == current_user.id,
            ),
            db,
        )
    )
    if not bid or bid.status != "submitted":
        raise HTTPException(status_code=404, detail="No active bid found to withdraw.")

    now = _utcnow()
    bid.status = "withdrawn"
    bid.revision_number += 1
    bid.updated_at = now
    db.add(
        AuctionBidHistory(
            bid_id=bid.id,
            auction_id=auction.id,
            recycler_user_id=current_user.id,
            revision_number=bid.revision_number,
            bid_amount_total=bid.bid_amount_total,
            bid_rate_per_unit=bid.bid_rate_per_unit,
            conditions_note=bid.conditions_note,
            action="withdrawn",
            created_at=now,
        )
    )
    _record_audit_event(
        db,
        auction_id=auction.id,
        actor_user_id=current_user.id,
        event_type="bid_withdrawn",
        from_status=auction.status,
        to_status=auction.status,
        notes=f"Recycler withdrew confidential bid at revision #{bid.revision_number}.",
    )
    db.commit()
    db.refresh(bid)
    profiles = _profile_map(db, [bid.recycler_profile_id]) if bid.recycler_profile_id else {}
    return _serialize_bid(bid, {current_user.id: current_user}, profiles)


def get_offer_comparison(
    db: Session,
    auction_id: str,
    current_user: User,
) -> OfferComparisonOut:
    """Return ranked post-closure offers to authorized seller/group/admin."""
    auction = db.get(ScrapAuction, auction_id)
    if not auction:
        raise HTTPException(status_code=404, detail="Auction not found.")

    if current_user.role == UserRole.recycler.value:
        seller_user = db.get(User, auction.seller_user_id)
        if auction.waste_listing_id or (
            seller_user is not None and seller_user.role == UserRole.household.value
        ):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Recyclers may only access Collector-mediated auctions.",
            )

    if _sync_auction_clock(db, auction):
        db.commit()
        db.refresh(auction)

    if not _can_view_bids_post_closure(db, auction, current_user):
        raise HTTPException(
            status_code=403,
            detail="Only the auction seller, participating group members, or admins can view offer comparison.",
        )

    if auction.status not in REVEALED_BID_STATUSES:
        raise HTTPException(
            status_code=409,
            detail="Confidential bids remain sealed until the auction closes.",
        )

    ranked, has_top_tie = _rank_bids(db, auction)
    award_exists = (
        db.scalar(select(AuctionAward.id).where(AuctionAward.auction_id == auction.id))
        is not None
    )
    return OfferComparisonOut(
        auction_id=auction.id,
        auction_code=auction.auction_code,
        auction_status=auction.status,
        reserve_price_total=quantize_money(auction.reserve_price_total),
        quantity=quantize_qty(auction.quantity),
        unit=auction.unit,
        bid_count=len(ranked),
        has_top_tie=has_top_tie,
        winner_selected=award_exists,
        bids=ranked,
    )


def _create_collective_payouts(
    db: Session,
    auction: ScrapAuction,
    award: AuctionAward,
) -> None:
    """Generate exact Decimal contributor payout allocations reconciled to the agreed award total."""
    contribs = db.scalars(
        select(PoolContribution).where(
            PoolContribution.pool_id == auction.scrap_pool_id,
            PoolContribution.status == "completed",
        )
    ).all()
    if not contribs:
        return

    qty_by_collector: Dict[str, Decimal] = defaultdict(lambda: ZERO_QTY)
    for c in contribs:
        qty_by_collector[c.collector_user_id] += Decimal(c.quantity)

    total_contributed = sum(qty_by_collector.values(), ZERO_QTY)
    if total_contributed <= ZERO_QTY:
        return

    sorted_collectors = sorted(
        qty_by_collector.items(),
        key=lambda item: (-item[1], item[0]),
    )
    agreed_total = quantize_money(award.agreed_amount_total)

    allocations: List[Tuple[str, Decimal, Decimal, Decimal]] = []
    pct_sum = ZERO_PCT
    amt_sum = ZERO_MONEY
    for collector_id, qty in sorted_collectors:
        ratio = qty / total_contributed
        share_pct = _quantize_pct(ratio * Decimal("100"))
        gross_amt = quantize_money(agreed_total * ratio)
        pct_sum += share_pct
        amt_sum += gross_amt
        allocations.append((collector_id, quantize_qty(qty), share_pct, gross_amt))

    # Reconcile exact Decimal totals to 100.00% and agreed_total on the primary contributor
    if allocations:
        c0_id, c0_qty, c0_pct, c0_amt = allocations[0]
        pct_diff = Decimal("100.00") - pct_sum
        amt_diff = agreed_total - amt_sum
        allocations[0] = (c0_id, c0_qty, _quantize_pct(c0_pct + pct_diff), quantize_money(c0_amt + amt_diff))

    for collector_id, qty, share_pct, gross_amt in allocations:
        db.add(
            AuctionContributorPayout(
                award_id=award.id,
                auction_id=auction.id,
                scrap_pool_id=auction.scrap_pool_id,
                collector_user_id=collector_id,
                contributed_quantity=qty,
                share_percentage=share_pct,
                gross_allocated_amount=gross_amt,
                paid_amount=ZERO_MONEY,
                payout_status="pending_settlement",
            )
        )


def award_auction(
    db: Session,
    auction_id: str,
    current_user: User,
    payload: AuctionAwardRequest,
) -> ScrapAuctionDetailOut:
    """Explicitly award a closed auction to a seller-selected bid."""
    auction = db.scalar(
        with_row_lock(select(ScrapAuction).where(ScrapAuction.id == auction_id), db)
    )
    if not auction:
        raise HTTPException(status_code=404, detail="Auction not found.")

    if current_user.role == UserRole.recycler.value:
        seller_user = db.get(User, auction.seller_user_id)
        if auction.waste_listing_id or (
            seller_user is not None and seller_user.role == UserRole.household.value
        ):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Recyclers may only access Collector-mediated auctions.",
            )
    if not _can_manage_auction(db, auction, current_user):
        raise HTTPException(status_code=403, detail="Not authorized to award this auction.")

    _sync_auction_clock(db, auction)
    if auction.status != "closed":
        raise HTTPException(
            status_code=409,
            detail="Only closed auctions can be awarded.",
        )

    existing_award = db.scalar(
        select(AuctionAward.id).where(AuctionAward.auction_id == auction.id)
    )
    if existing_award:
        raise HTTPException(status_code=409, detail="An award already exists for this auction.")

    bids = db.scalars(
        with_row_lock(
            select(AuctionBid).where(
                AuctionBid.auction_id == auction.id,
                AuctionBid.status == "submitted",
            ),
            db,
        )
    ).all()
    winning_bid = next((b for b in bids if b.id == payload.winning_bid_id), None)
    if not winning_bid:
        raise HTTPException(
            status_code=404,
            detail="Selected winning bid was not found among submitted offers.",
        )

    now = _utcnow()
    selection_note = payload.selection_note.strip() if payload.selection_note else None
    for bid in bids:
        bid.decided_at = now
        if bid.id == winning_bid.id:
            bid.status = "accepted"
            bid.decision_note = selection_note or "Selected by seller."
        else:
            bid.status = "rejected"
            bid.decision_note = "Not selected during seller offer comparison."

    award = AuctionAward(
        auction_id=auction.id,
        winning_bid_id=winning_bid.id,
        seller_user_id=auction.seller_user_id,
        recycler_user_id=winning_bid.recycler_user_id,
        awarded_by_user_id=current_user.id,
        agreed_amount_total=quantize_money(winning_bid.bid_amount_total),
        agreed_rate_per_unit=quantize_money(winning_bid.bid_rate_per_unit),
        awarded_quantity=quantize_qty(auction.quantity),
        unit=auction.unit,
        fulfillment_status="awarded",
        payment_status="unpaid",
        total_paid_amount=ZERO_MONEY,
        selection_note=selection_note,
        awarded_at=now,
    )
    db.add(award)
    db.flush()

    if auction.auction_kind == "collective" and auction.scrap_pool_id:
        _create_collective_payouts(db, auction, award)
        pool = db.scalar(
            with_row_lock(
                select(ScrapPool).where(ScrapPool.id == auction.scrap_pool_id),
                db,
            )
        )
        if pool and not pool.completed_reference:
            pool.completed_reference = auction.auction_code

    auction.status = "awarded"
    auction.awarded_at = now
    _record_audit_event(
        db,
        auction_id=auction.id,
        actor_user_id=current_user.id,
        event_type="auction_awarded",
        from_status="closed",
        to_status="awarded",
        notes=f"Awarded to recycler {winning_bid.recycler_user_id} at {award.agreed_amount_total}. {selection_note or ''}".strip(),
    )
    from app.services import scrap_dna_service

    scrap_dna_service.sync_passports_for_auction_award(db, auction, current_user)
    from app.services.notification_service import notify_user

    notify_user(
        db,
        user_id=winning_bid.recycler_user_id,
        event_type="auction.awarded",
        title="Auction awarded to your facility",
        body=f"Your bid was selected for auction {auction.auction_code} ({auction.material_category}, {auction.quantity} {auction.unit}).",
        category="auction",
        resource_type="scrap_auction",
        resource_id=auction.id,
        priority="high",
        dedup_key=f"auction.awarded:recycler:{auction.id}:{winning_bid.recycler_user_id}",
    )
    if auction.auction_kind == "collective":
        payout_rows = db.scalars(
            select(AuctionContributorPayout).where(
                AuctionContributorPayout.award_id == award.id
            )
        ).all()
        for payout_row in payout_rows:
            notify_user(
                db,
                user_id=payout_row.collector_user_id,
                event_type="auction.awarded",
                title="Collective pool auction awarded",
                body=f"Collective auction {auction.auction_code} was awarded for {auction.material_category}.",
                category="auction",
                resource_type="scrap_auction",
                resource_id=auction.id,
                priority="high",
                dedup_key=f"auction.awarded:contributor:{auction.id}:{payout_row.collector_user_id}",
            )
    db.commit()
    return get_auction_detail(db, auction.id, current_user)


def update_fulfillment(
    db: Session,
    auction_id: str,
    current_user: User,
    payload: AuctionFulfillmentUpdateRequest,
) -> AuctionAwardOut:
    """Track pickup dispatch, weighing, and recycler intake batch linking."""
    auction = db.scalar(
        with_row_lock(select(ScrapAuction).where(ScrapAuction.id == auction_id), db)
    )
    if not auction:
        raise HTTPException(status_code=404, detail="Auction not found.")

    if current_user.role == UserRole.recycler.value:
        seller_user = db.get(User, auction.seller_user_id)
        if auction.waste_listing_id or (
            seller_user is not None and seller_user.role == UserRole.household.value
        ):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Recyclers may only access Collector-mediated auctions.",
            )
    award = db.scalar(
        with_row_lock(select(AuctionAward).where(AuctionAward.auction_id == auction.id), db)
    )
    if not award:
        raise HTTPException(status_code=409, detail="Auction has not been awarded yet.")

    is_seller = _can_manage_auction(db, auction, current_user)
    is_winner = award.recycler_user_id == current_user.id
    if not (is_seller or is_winner):
        raise HTTPException(status_code=403, detail="Not authorized to update fulfillment.")

    if payload.fulfillment_status in ("weighed_and_received", "completed") and not (
        is_winner or _is_admin(current_user)
    ):
        raise HTTPException(
            status_code=403,
            detail="Only the winning buyer or an admin may confirm weighing and receipt.",
        )

    prev_fulfillment = award.fulfillment_status
    award.fulfillment_status = payload.fulfillment_status
    if payload.measured_weight_kg is not None:
        award.measured_weight_kg = quantize_qty(payload.measured_weight_kg)
    if payload.dispute_note:
        award.dispute_note = payload.dispute_note.strip()

    now = _utcnow()
    winner_user = db.get(User, award.recycler_user_id)
    winner_is_recycler = (
        winner_user is not None and winner_user.role == UserRole.recycler.value
    )
    if payload.fulfillment_status in ("weighed_and_received", "completed"):
        if award.received_at is None:
            award.received_at = now
        if winner_is_recycler and award.recycler_batch_id is None:
            intake_kg = float(
                award.measured_weight_kg
                if award.measured_weight_kg is not None
                else (
                    Decimal(award.awarded_quantity) * Decimal("1000")
                    if award.unit == "ton"
                    else award.awarded_quantity
                )
            )
            declared_kg = float(
                Decimal(award.awarded_quantity) * Decimal("1000")
                if award.unit == "ton"
                else award.awarded_quantity
            )
            batch = RecyclerBatch(
                recycler_user_id=award.recycler_user_id,
                auction_id=auction.id,
                material_category=auction.material_category,
                declared_weight_kg=declared_kg,
                intake_weight_kg=intake_kg,
                processing_stage="received",
                processing_claim_level="declared_by_recycler",
                notes=f"Scrap auction {auction.auction_code} intake batch.",
            )
            db.add(batch)
            db.flush()
            award.recycler_batch_id = batch.id
        elif not winner_is_recycler and auction.waste_listing_id:
            listing = db.scalar(
                with_row_lock(
                    select(WasteListing).where(WasteListing.id == auction.waste_listing_id),
                    db,
                )
            )
            if listing and listing.status != ListingStatus.completed.value:
                listing.status = ListingStatus.collected.value

    if auction.status == "awarded":
        auction.status = "in_settlement"

    _record_audit_event(
        db,
        auction_id=auction.id,
        actor_user_id=current_user.id,
        event_type="fulfillment_updated",
        from_status=prev_fulfillment,
        to_status=award.fulfillment_status,
        notes=payload.notes or payload.dispute_note or f"Fulfillment -> {award.fulfillment_status}",
    )
    from app.services import scrap_dna_service

    scrap_dna_service.sync_passports_for_auction_award(db, auction, current_user)
    db.commit()
    db.refresh(award)
    return _serialize_award(db, award)


def record_settlement_payment(
    db: Session,
    auction_id: str,
    current_user: User,
    payload: AuctionPaymentRecordRequest,
) -> AuctionAwardOut:
    """Record partial or full settlement payment against an AuctionAward."""
    auction = db.scalar(
        with_row_lock(select(ScrapAuction).where(ScrapAuction.id == auction_id), db)
    )
    if not auction:
        raise HTTPException(status_code=404, detail="Auction not found.")

    if current_user.role == UserRole.recycler.value:
        seller_user = db.get(User, auction.seller_user_id)
        if auction.waste_listing_id or (
            seller_user is not None and seller_user.role == UserRole.household.value
        ):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Recyclers may only access Collector-mediated auctions.",
            )
    award = db.scalar(
        with_row_lock(select(AuctionAward).where(AuctionAward.auction_id == auction.id), db)
    )
    if not award:
        raise HTTPException(status_code=409, detail="Auction has not been awarded yet.")

    if not _can_manage_auction(db, auction, current_user):
        raise HTTPException(
            status_code=403,
            detail="Only the seller, group leader, or admin may confirm receipt of settlement payments.",
        )

    amt = quantize_money(payload.amount)
    agreed = quantize_money(award.agreed_amount_total)
    already_paid = quantize_money(award.total_paid_amount)
    remaining = quantize_money(agreed - already_paid)

    if remaining <= ZERO_MONEY:
        raise HTTPException(
            status_code=409,
            detail="Auction award is already fully paid.",
        )
    if amt > remaining:
        raise HTTPException(
            status_code=400,
            detail=f"Payment exceeds remaining balance ({remaining}).",
        )

    is_verified_gateway = (
        payload.payment_channel == "verified_gateway_reference"
        and payload.is_verified_gateway
    )
    paid_at = _ensure_aware(payload.paid_at) or _utcnow()

    payment = AuctionSettlementPayment(
        award_id=award.id,
        auction_id=auction.id,
        recorded_by_user_id=current_user.id,
        amount=amt,
        payment_channel=payload.payment_channel,
        reference_code=payload.reference_code.strip() if payload.reference_code else None,
        is_verified_gateway=is_verified_gateway,
        notes=payload.notes.strip() if payload.notes else None,
        paid_at=paid_at,
    )
    db.add(payment)
    db.flush()

    new_paid = quantize_money(already_paid + amt)
    award.total_paid_amount = new_paid
    award.payment_status = "paid" if new_paid >= agreed else "partial"

    prev_auc_status = auction.status
    if award.payment_status == "paid":
        award.settled_at = paid_at
        auction.status = "settled"
        auction.settled_at = paid_at
        if auction.waste_listing_id:
            listing = db.scalar(
                with_row_lock(
                    select(WasteListing).where(WasteListing.id == auction.waste_listing_id),
                    db,
                )
            )
            if listing:
                listing.status = ListingStatus.completed.value
        if (
            auction.auction_kind == "individual"
            and not award.ledger_synced
        ):
            seller = db.get(User, auction.seller_user_id)
            if seller and seller.role == UserRole.kabadiwala.value:
                db.add(
                    CollectorLedgerEntry(
                        collector_user_id=seller.id,
                        entry_type="sale",
                        inventory_item_id=auction.collector_inventory_item_id,
                        material_category=auction.material_category,
                        quantity=quantize_qty(award.awarded_quantity),
                        unit=award.unit,
                        rate_per_unit=quantize_money(award.agreed_rate_per_unit),
                        total_amount=agreed,
                        amount_paid=new_paid,
                        payment_mode=SETTLEMENT_LEDGER_MODE_MAP.get(
                            payload.payment_channel, "bank_transfer"
                        ),
                        entry_date=paid_at.date(),
                        notes=f"Scrap auction {auction.auction_code} settled.",
                    )
                )
                award.ledger_synced = True
    elif auction.status == "awarded":
        auction.status = "in_settlement"

    if auction.auction_kind == "collective":
        payouts = db.scalars(
            with_row_lock(
                select(AuctionContributorPayout).where(
                    AuctionContributorPayout.award_id == award.id
                ),
                db,
            )
        ).all()
        for payout in payouts:
            if payout.payout_status == "pending_settlement":
                payout.payout_status = "ready_for_distribution"

    _record_audit_event(
        db,
        auction_id=auction.id,
        actor_user_id=current_user.id,
        event_type="settlement_payment_recorded",
        from_status=prev_auc_status,
        to_status=auction.status,
        notes=f"Recorded {payload.payment_channel} payment of {amt} (total paid: {new_paid}/{agreed}).",
    )
    from app.services.notification_service import notify_user

    notify_user(
        db,
        user_id=auction.seller_user_id,
        event_type="auction.settlement_updated",
        title="Auction settlement payment recorded",
        body=f"Settlement payment of INR {amt} recorded for auction {auction.auction_code} (status: {award.payment_status}).",
        category="auction",
        resource_type="scrap_auction",
        resource_id=auction.id,
        priority="high",
        dedup_key=f"auction.settlement:{payment.id}:seller:{auction.seller_user_id}",
    )
    notify_user(
        db,
        user_id=award.recycler_user_id,
        event_type="auction.settlement_updated",
        title="Auction settlement updated",
        body=f"Payment of INR {amt} recorded against auction {auction.auction_code} (status: {award.payment_status}).",
        category="auction",
        resource_type="scrap_auction",
        resource_id=auction.id,
        priority="normal",
        dedup_key=f"auction.settlement:{payment.id}:recycler:{award.recycler_user_id}",
    )
    if auction.auction_kind == "collective":
        for payout_row in payouts:
            if payout_row.collector_user_id != auction.seller_user_id:
                notify_user(
                    db,
                    user_id=payout_row.collector_user_id,
                    event_type="auction.settlement_updated",
                    title="Collective auction settlement received",
                    body=f"Settlement update on collective auction {auction.auction_code} (status: {award.payment_status}).",
                    category="auction",
                    resource_type="scrap_auction",
                    resource_id=auction.id,
                    priority="normal",
                    dedup_key=f"auction.settlement:{payment.id}:contributor:{payout_row.collector_user_id}",
                )
    db.commit()
    db.refresh(award)
    return _serialize_award(db, award)


def confirm_contributor_payout(
    db: Session,
    auction_id: str,
    payout_id: str,
    current_user: User,
    payload: AuctionPayoutConfirmRequest,
) -> AuctionContributorPayoutOut:
    """Confirm actual distribution of settlement funds to a collective contributor."""
    auction = db.scalar(
        with_row_lock(select(ScrapAuction).where(ScrapAuction.id == auction_id), db)
    )
    if not auction:
        raise HTTPException(status_code=404, detail="Auction not found.")

    if current_user.role == UserRole.recycler.value:
        seller_user = db.get(User, auction.seller_user_id)
        if auction.waste_listing_id or (
            seller_user is not None and seller_user.role == UserRole.household.value
        ):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Recyclers may only access Collector-mediated auctions.",
            )
    if not _can_manage_auction(db, auction, current_user):
        raise HTTPException(
            status_code=403,
            detail="Only the collective leader, auction seller, or admin may confirm contributor payouts.",
        )

    award = db.scalar(
        with_row_lock(select(AuctionAward).where(AuctionAward.auction_id == auction.id), db)
    )
    if not award:
        raise HTTPException(status_code=409, detail="Auction award not found.")
    if Decimal(award.total_paid_amount) <= ZERO_MONEY:
        raise HTTPException(
            status_code=409,
            detail="Cannot distribute contributor payouts before settlement payment is received from the recycler.",
        )

    payout = db.scalar(
        with_row_lock(
            select(AuctionContributorPayout).where(
                AuctionContributorPayout.id == payout_id,
                AuctionContributorPayout.award_id == award.id,
            ),
            db,
        )
    )
    if not payout:
        raise HTTPException(status_code=404, detail="Contributor payout record not found.")

    amt = quantize_money(payload.amount)
    payout_remaining = quantize_money(
        Decimal(payout.gross_allocated_amount) - Decimal(payout.paid_amount)
    )
    if payout_remaining <= ZERO_MONEY:
        raise HTTPException(status_code=409, detail="Contributor payout is already paid.")
    if amt > payout_remaining:
        raise HTTPException(
            status_code=400,
            detail=f"Distribution exceeds contributor's remaining allocation ({payout_remaining}).",
        )

    all_payouts = db.scalars(
        select(AuctionContributorPayout).where(
            AuctionContributorPayout.award_id == award.id
        )
    ).all()
    total_distributed = sum((Decimal(p.paid_amount) for p in all_payouts), ZERO_MONEY)
    available_settlement_cash = quantize_money(
        Decimal(award.total_paid_amount) - total_distributed
    )
    if amt > available_settlement_cash:
        raise HTTPException(
            status_code=409,
            detail=f"Confirmed settlement receipts only cover {available_settlement_cash} more in distributions.",
        )

    now = _utcnow()
    payout.paid_amount = quantize_money(Decimal(payout.paid_amount) + amt)
    payout.payment_channel = payload.payment_channel
    payout.payout_reference = (
        payload.payout_reference.strip() if payload.payout_reference else None
    )
    payout.confirmed_by_user_id = current_user.id
    payout.paid_at = now
    payout.payout_status = (
        "paid"
        if Decimal(payout.paid_amount) >= Decimal(payout.gross_allocated_amount)
        else "partially_paid"
    )

    _record_audit_event(
        db,
        auction_id=auction.id,
        actor_user_id=current_user.id,
        event_type="contributor_payout_confirmed",
        from_status=auction.status,
        to_status=auction.status,
        notes=f"Confirmed {amt} distribution to contributor {payout.collector_user_id} via {payload.payment_channel}.",
    )
    from app.services.notification_service import notify_user

    notify_user(
        db,
        user_id=payout.collector_user_id,
        event_type="auction.payout_confirmed",
        title="Collective payout distributed",
        body=f"Distribution of INR {amt} recorded for collective auction {auction.auction_code} (status: {payout.payout_status}).",
        category="auction",
        resource_type="scrap_auction",
        resource_id=auction.id,
        priority="high",
        dedup_key=f"auction.payout:{payout.id}:{payout.paid_amount}",
    )
    db.commit()
    db.refresh(payout)
    users = _user_map(db, [payout.collector_user_id])
    return AuctionContributorPayoutOut(
        id=payout.id,
        award_id=payout.award_id,
        auction_id=payout.auction_id,
        scrap_pool_id=payout.scrap_pool_id,
        collector_user_id=payout.collector_user_id,
        collector_name=users.get(payout.collector_user_id).full_name
        if users.get(payout.collector_user_id)
        else None,
        contributed_quantity=quantize_qty(payout.contributed_quantity),
        share_percentage=_quantize_pct(payout.share_percentage),
        gross_allocated_amount=quantize_money(payout.gross_allocated_amount),
        paid_amount=quantize_money(payout.paid_amount),
        outstanding_amount=quantize_money(
            Decimal(payout.gross_allocated_amount) - Decimal(payout.paid_amount)
        ),
        payout_status=payout.payout_status,
        payment_channel=payout.payment_channel,
        payout_reference=payout.payout_reference,
        confirmed_by_user_id=payout.confirmed_by_user_id,
        paid_at=payout.paid_at,
        created_at=payout.created_at,
        updated_at=payout.updated_at,
    )


def get_my_awards_and_payouts(db: Session, current_user: User) -> MyAwardsSummaryOut:
    """Return role-appropriate seller awards, won recycler awards, and collective contributor payouts."""
    seller_award_rows = db.scalars(
        select(AuctionAward)
        .where(AuctionAward.seller_user_id == current_user.id)
        .order_by(AuctionAward.awarded_at.desc())
    ).all()
    recycler_award_rows = db.scalars(
        select(AuctionAward)
        .where(AuctionAward.recycler_user_id == current_user.id)
        .order_by(AuctionAward.awarded_at.desc())
    ).all()
    payout_rows = db.scalars(
        select(AuctionContributorPayout)
        .where(AuctionContributorPayout.collector_user_id == current_user.id)
        .order_by(AuctionContributorPayout.created_at.desc())
    ).all()

    users = _user_map(db, [p.collector_user_id for p in payout_rows])
    return MyAwardsSummaryOut(
        seller_awards=[_serialize_award(db, a) for a in seller_award_rows],
        recycler_awards=[_serialize_award(db, a) for a in recycler_award_rows],
        contributor_payouts=[
            AuctionContributorPayoutOut(
                id=po.id,
                award_id=po.award_id,
                auction_id=po.auction_id,
                scrap_pool_id=po.scrap_pool_id,
                collector_user_id=po.collector_user_id,
                collector_name=users.get(po.collector_user_id).full_name
                if users.get(po.collector_user_id)
                else None,
                contributed_quantity=quantize_qty(po.contributed_quantity),
                share_percentage=_quantize_pct(po.share_percentage),
                gross_allocated_amount=quantize_money(po.gross_allocated_amount),
                paid_amount=quantize_money(po.paid_amount),
                outstanding_amount=quantize_money(
                    Decimal(po.gross_allocated_amount) - Decimal(po.paid_amount)
                ),
                payout_status=po.payout_status,
                payment_channel=po.payment_channel,
                payout_reference=po.payout_reference,
                confirmed_by_user_id=po.confirmed_by_user_id,
                paid_at=po.paid_at,
                created_at=po.created_at,
                updated_at=po.updated_at,
            )
            for po in payout_rows
        ],
    )
