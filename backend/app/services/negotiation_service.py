"""Smart Negotiation & Net-Return Optimization Service (Phase 6)."""

from __future__ import annotations

import json
from decimal import Decimal
from typing import Dict, List, Optional

from fastapi import HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models.auction import AuctionBid, ScrapAuction
from app.models.collector_business import CollectorInventoryItem
from app.models.collector_pooling import CollectorGroup, CollectorGroupMember, ScrapPool
from app.models.listing import WasteListing
from app.models.offer import PickupOffer
from app.models.recycler import RecyclerProfile
from app.models.user import User, UserRole
from app.schemas.negotiation import (
    ChannelNetReturnOut,
    NegotiationRangeOut,
    NegotiationRecommendRequest,
    NegotiationRecommendResponse,
    OfferNetComparisonOut,
)
from app.services.collector_business_service import (
    ZERO_MONEY,
    quantize_money,
    quantize_qty,
)
from app.services.valuation_service import (
    resolve_active_price,
    resolve_material_for_category,
)

QUALITY_MULTIPLIERS: Dict[str, Decimal] = {
    "graded": Decimal("1.05"),
    "clean": Decimal("1.00"),
    "mixed": Decimal("0.85"),
    "contaminated": Decimal("0.65"),
}


def _normalize_cat(raw: str) -> str:
    cleaned = raw.strip().lower().replace("-", "_").replace(" ", "_")
    if cleaned in ("ewaste", "e_waste"):
        return "ewaste"
    return cleaned


def _parse_json_list(raw: Optional[str]) -> List[str]:
    if not raw:
        return []
    try:
        parsed = json.loads(raw)
        if isinstance(parsed, list):
            return [str(x).strip() for x in parsed if str(x).strip()]
    except Exception:
        pass
    return []


def recommend_negotiation_and_routes(
    db: Session,
    current_user: User,
    payload: NegotiationRecommendRequest,
) -> NegotiationRecommendResponse:
    """Compute explainable offer net returns, counteroffer range, and 3-channel strategy comparison."""
    qty_kg = quantize_qty(
        payload.quantity * Decimal("1000")
        if payload.unit == "ton"
        else payload.quantity
    )
    is_admin = current_user.role == UserRole.admin.value

    # 1. Ownership & confidentiality enforcement on linked domain objects
    if payload.waste_listing_id:
        listing = db.get(WasteListing, payload.waste_listing_id)
        if not listing:
            raise HTTPException(status_code=404, detail="Waste listing not found.")
        if not is_admin and listing.household_id != current_user.id:
            raise HTTPException(status_code=403, detail="You do not own this waste listing.")

    if payload.collector_inventory_item_id:
        lot = db.get(CollectorInventoryItem, payload.collector_inventory_item_id)
        if not lot:
            raise HTTPException(status_code=404, detail="Collector inventory lot not found.")
        if not is_admin and lot.collector_user_id != current_user.id:
            raise HTTPException(status_code=403, detail="You do not own this inventory lot.")

    linked_pool: Optional[ScrapPool] = None
    if payload.scrap_pool_id:
        linked_pool = db.get(ScrapPool, payload.scrap_pool_id)
        if not linked_pool:
            raise HTTPException(status_code=404, detail="Scrap pool not found.")
        grp = db.get(CollectorGroup, linked_pool.group_id)
        is_member = (
            db.scalar(
                select(CollectorGroupMember.id).where(
                    CollectorGroupMember.group_id == linked_pool.group_id,
                    CollectorGroupMember.user_id == current_user.id,
                    CollectorGroupMember.status == "active",
                )
            )
            is not None
        )
        if not is_admin and not (grp and grp.leader_user_id == current_user.id) and not is_member:
            raise HTTPException(status_code=403, detail="Not a member of this collective scrap pool.")

    linked_auction: Optional[ScrapAuction] = None
    if payload.auction_id:
        linked_auction = db.get(ScrapAuction, payload.auction_id)
        if not linked_auction:
            raise HTTPException(status_code=404, detail="Auction not found.")
        if not is_admin and linked_auction.seller_user_id != current_user.id:
            raise HTTPException(status_code=403, detail="Only the auction seller or admin may evaluate offers on this auction.")
        # Never bypass sealed-bid privacy before closure!
        if linked_auction.status in ("draft", "open"):
            raise HTTPException(
                status_code=409,
                detail="Confidential sealed bids cannot be evaluated or compared before the auction closes.",
            )

    # 2. Resolve verified non-expired DB market benchmark (never invent market prices!)
    material = resolve_material_for_category(db, payload.material_category)
    benchmark_price = None
    saw_expired = False
    if material is not None:
        benchmark_price, saw_expired = resolve_active_price(
            db, material.id, payload.city, grade=payload.grade
        )

    benchmark_rate: Optional[Decimal] = None
    benchmark_source: Optional[str] = None
    benchmark_indicative = False
    benchmark_updated = None

    if benchmark_price is not None:
        benchmark_rate = quantize_money(Decimal(str(benchmark_price.rate_per_kg)))
        benchmark_source = benchmark_price.pricing_source
        benchmark_indicative = benchmark_price.rate_type == "manual_user_entered"
        benchmark_updated = benchmark_price.updated_at
    elif payload.manual_benchmark_rate_per_kg is not None:
        benchmark_rate = quantize_money(payload.manual_benchmark_rate_per_kg)
        benchmark_source = "User-entered manual benchmark (indicative only)"
        benchmark_indicative = True

    quality_mult = QUALITY_MULTIPLIERS.get(payload.quality, Decimal("1.00"))
    non_transport_expenses = quantize_money(
        payload.labor_cost
        + payload.handling_sorting_cost
        + payload.platform_charge
        + payload.other_expenses
    )
    total_individual_expenses = quantize_money(
        payload.transport_cost + non_transport_expenses
    )

    def _compute_offer(
        *,
        option_id: str,
        buyer_name: str,
        offer_source: str,
        doorstep_pickup: bool,
        offered_rate_per_kg: Decimal,
        extra_deduction_inr: Decimal = ZERO_MONEY,
        is_indicative_only: bool = False,
        notes: Optional[str] = None,
    ) -> OfferNetComparisonOut:
        rate = quantize_money(offered_rate_per_kg)
        gross = quantize_money(qty_kg * rate)
        qual_adj_val = quantize_money(gross * quality_mult)
        qual_deduction = quantize_money(
            (gross - qual_adj_val)
            + quantize_money(
                qual_adj_val * (payload.contamination_deduction_pct / Decimal("100"))
            )
            + extra_deduction_inr
        )
        # Positive quality_deduction reduces payout; negative (premium) increases payout
        transport_charged = ZERO_MONEY if doorstep_pickup else payload.transport_cost
        expenses = quantize_money(transport_charged + non_transport_expenses)
        net_ret = quantize_money(gross - qual_deduction - expenses)
        net_per_kg = quantize_money(net_ret / qty_kg) if qty_kg > 0 else ZERO_MONEY
        return OfferNetComparisonOut(
            option_id=option_id,
            buyer_name=buyer_name,
            offer_source=offer_source,
            doorstep_pickup=doorstep_pickup,
            offered_rate_per_kg=rate,
            quantity_kg=qty_kg,
            gross_amount=gross,
            quality_deduction=qual_deduction,
            transport_and_expenses=expenses,
            estimated_net_return=net_ret,
            net_return_per_kg=net_per_kg,
            difference_vs_best=ZERO_MONEY,
            is_best_option=False,
            is_indicative_only=is_indicative_only,
            notes=notes,
        )

    raw_options: List[OfferNetComparisonOut] = []

    # 3A. Post-closure auction bids
    if linked_auction is not None:
        bids = db.scalars(
            select(AuctionBid).where(
                AuctionBid.auction_id == linked_auction.id,
                AuctionBid.status.in_(("submitted", "accepted")),
            )
        ).all()
        for b in bids:
            prof = db.get(RecyclerProfile, b.recycler_profile_id)
            rec_user = db.get(User, b.recycler_user_id)
            buyer_label = (
                prof.facility_name
                if prof
                else (rec_user.full_name if rec_user else "Verified Recycler")
            )
            raw_options.append(
                _compute_offer(
                    option_id=f"auc-bid-{b.id}",
                    buyer_name=buyer_label,
                    offer_source="auction_bid",
                    doorstep_pickup=prof.doorstep_pickup if prof else False,
                    offered_rate_per_kg=quantize_money(b.bid_amount_total / qty_kg),
                    notes=b.conditions_note or b.pickup_window,
                )
            )

    # 3B. Open pickup offers on linked WasteListing
    if payload.waste_listing_id:
        p_offers = db.scalars(
            select(PickupOffer).where(
                PickupOffer.listing_id == payload.waste_listing_id,
                PickupOffer.status.in_(("pending", "accepted")),
            )
        ).all()
        for po in p_offers:
            kab = db.get(User, po.kabadiwala_id)
            raw_options.append(
                _compute_offer(
                    option_id=f"pickup-offer-{po.id}",
                    buyer_name=kab.full_name if kab else "Registered Collector",
                    offer_source="pickup_offer",
                    doorstep_pickup=True,
                    offered_rate_per_kg=quantize_money(Decimal(str(po.offered_rate_per_kg))),
                    notes=po.notes,
                )
            )

    # 3C. Explicit user-submitted buyer quotes
    for idx, cq in enumerate(payload.custom_offers, start=1):
        raw_options.append(
            _compute_offer(
                option_id=f"quote-{idx}",
                buyer_name=cq.buyer_name.strip(),
                offer_source="buyer_quote",
                doorstep_pickup=cq.doorstep_pickup,
                offered_rate_per_kg=cq.offered_rate_per_kg,
                extra_deduction_inr=cq.extra_deduction_inr,
                is_indicative_only=False,
                notes=cq.notes,
            )
        )

    # 3D. Eligible Verified Recyclers evaluated ONLY when benchmark_rate is present
    norm_cat = _normalize_cat(payload.material_category)
    if benchmark_rate is not None:
        rec_query = select(RecyclerProfile).where(RecyclerProfile.is_verified.is_(True))
        if payload.city:
            rec_query = rec_query.where(RecyclerProfile.city.ilike(payload.city.strip()))
        rec_rows = db.scalars(rec_query).all()
        for rec in rec_rows:
            cats = {_normalize_cat(c) for c in _parse_json_list(rec.accepted_categories_json)}
            if cats and "all" not in cats and norm_cat not in cats:
                continue
            raw_options.append(
                _compute_offer(
                    option_id=f"recycler-{rec.id}",
                    buyer_name=f"{rec.facility_name} ({'Doorstep' if rec.doorstep_pickup else 'Drop-off'})",
                    offer_source="verified_recycler_benchmark",
                    doorstep_pickup=rec.doorstep_pickup,
                    offered_rate_per_kg=benchmark_rate,
                    is_indicative_only=benchmark_indicative,
                    notes=(
                        f"Evaluated at {'manual benchmark' if benchmark_indicative else 'DB market rate'} "
                        f"₹{benchmark_rate}/kg — request direct quote before dispatching."
                    ),
                )
            )

    # Sort & diff offers deterministically
    sorted_offers = sorted(
        raw_options,
        key=lambda o: (-o.estimated_net_return, -o.offered_rate_per_kg, o.buyer_name),
    )
    best_offer = sorted_offers[0] if sorted_offers else None
    offer_comparisons: List[OfferNetComparisonOut] = []
    if best_offer is not None:
        for idx, o in enumerate(sorted_offers):
            diff = quantize_money(o.estimated_net_return - best_offer.estimated_net_return)
            offer_comparisons.append(
                o.model_copy(
                    update={
                        "difference_vs_best": diff,
                        "is_best_option": idx == 0,
                    }
                )
            )

    # 4. Three-Channel Net-Return Strategy Comparison
    base_rate_for_channels = (
        best_offer.offered_rate_per_kg if best_offer is not None else benchmark_rate
    )
    channels_raw: List[ChannelNetReturnOut] = []

    # Channel 1: Selling Individually
    if best_offer is not None:
        channels_raw.append(
            ChannelNetReturnOut(
                channel="sell_individually",
                channel_label="Sell Individually",
                eligible=True,
                reference_label=best_offer.buyer_name,
                rate_used_per_kg=best_offer.offered_rate_per_kg,
                quantity_kg=qty_kg,
                gross_amount=best_offer.gross_amount,
                quality_deductions=best_offer.quality_deduction,
                total_expenses=best_offer.transport_and_expenses,
                estimated_net_return=best_offer.estimated_net_return,
                net_return_per_kg=best_offer.net_return_per_kg,
                difference_vs_best=ZERO_MONEY,
                explanation=(
                    f"Best individual option '{best_offer.buyer_name}' at ₹{best_offer.offered_rate_per_kg}/kg "
                    f"minus ₹{best_offer.quality_deduction} quality adjustment and ₹{best_offer.transport_and_expenses} expenses."
                ),
            )
        )
    else:
        channels_raw.append(
            ChannelNetReturnOut(
                channel="sell_individually",
                channel_label="Sell Individually",
                eligible=False,
                eligibility_reason="No active buyer quote or market benchmark rate available.",
                quantity_kg=qty_kg,
                gross_amount=ZERO_MONEY,
                quality_deductions=ZERO_MONEY,
                total_expenses=total_individual_expenses,
                estimated_net_return=quantize_money(-total_individual_expenses),
                net_return_per_kg=ZERO_MONEY,
                difference_vs_best=ZERO_MONEY,
                explanation="Enter an explicit buyer quote or manual benchmark rate to value direct sale.",
            )
        )

    # Channel 2: Collective Pooling (honestly accounts for additional pooling transport/handling/ops fees)
    is_collector_eligible = current_user.role in (
        UserRole.kabadiwala.value,
        UserRole.admin.value,
    )
    pool_extra_costs = quantize_money(
        payload.pool_transport_cost + payload.pool_handling_cost + payload.pool_operational_fee
    )
    if is_collector_eligible and base_rate_for_channels is not None:
        pool_rate = quantize_money(
            base_rate_for_channels + payload.expected_pool_rate_bonus_per_kg
        )
        pool_gross = quantize_money(qty_kg * pool_rate)
        pool_qual_adj = quantize_money(pool_gross * quality_mult)
        pool_qual_ded = quantize_money(
            (pool_gross - pool_qual_adj)
            + quantize_money(
                pool_qual_adj * (payload.contamination_deduction_pct / Decimal("100"))
            )
        )
        pool_total_exp = quantize_money(total_individual_expenses + pool_extra_costs)
        pool_net = quantize_money(pool_gross - pool_qual_ded - pool_total_exp)
        pool_net_per_kg = quantize_money(pool_net / qty_kg) if qty_kg > 0 else ZERO_MONEY
        channels_raw.append(
            ChannelNetReturnOut(
                channel="collective_pooling",
                channel_label="Collective Pooling",
                eligible=True,
                reference_id=linked_pool.id if linked_pool else None,
                reference_label=linked_pool.title if linked_pool else "Compatible Collector Pool",
                rate_used_per_kg=pool_rate,
                quantity_kg=qty_kg,
                gross_amount=pool_gross,
                quality_deductions=pool_qual_ded,
                total_expenses=pool_total_exp,
                estimated_net_return=pool_net,
                net_return_per_kg=pool_net_per_kg,
                difference_vs_best=ZERO_MONEY,
                explanation=(
                    f"Pooling rate ₹{pool_rate}/kg includes explicit extra pooling costs of ₹{pool_extra_costs} "
                    f"(hub transport ₹{payload.pool_transport_cost} + handling ₹{payload.pool_handling_cost} + ops ₹{payload.pool_operational_fee})."
                ),
            )
        )
    else:
        reason = (
            "Collective pooling is available for registered collectors."
            if not is_collector_eligible
            else "Benchmark rate or buyer quote needed to project collective pooling return."
        )
        channels_raw.append(
            ChannelNetReturnOut(
                channel="collective_pooling",
                channel_label="Collective Pooling",
                eligible=False,
                eligibility_reason=reason,
                quantity_kg=qty_kg,
                gross_amount=ZERO_MONEY,
                quality_deductions=ZERO_MONEY,
                total_expenses=pool_extra_costs,
                estimated_net_return=ZERO_MONEY,
                net_return_per_kg=ZERO_MONEY,
                difference_vs_best=ZERO_MONEY,
                explanation=reason,
            )
        )

    # Channel 3: Auction Marketplace
    auction_eligible = current_user.role in (
        UserRole.household.value,
        UserRole.kabadiwala.value,
        UserRole.admin.value,
    )
    if auction_eligible and (base_rate_for_channels is not None or linked_auction is not None):
        auc_rate = (
            quantize_money(best_offer.offered_rate_per_kg)
            if linked_auction is not None and best_offer is not None and best_offer.offer_source == "auction_bid"
            else quantize_money(benchmark_rate or base_rate_for_channels or ZERO_MONEY)
        )
        auc_gross = quantize_money(qty_kg * auc_rate)
        auc_qual_adj = quantize_money(auc_gross * quality_mult)
        auc_qual_ded = quantize_money(
            (auc_gross - auc_qual_adj)
            + quantize_money(
                auc_qual_adj * (payload.contamination_deduction_pct / Decimal("100"))
            )
        )
        auc_exp = total_individual_expenses
        auc_net = quantize_money(auc_gross - auc_qual_ded - auc_exp)
        auc_net_per_kg = quantize_money(auc_net / qty_kg) if qty_kg > 0 else ZERO_MONEY
        channels_raw.append(
            ChannelNetReturnOut(
                channel="auction_marketplace",
                channel_label="Sealed Auction Marketplace",
                eligible=True,
                reference_id=linked_auction.id if linked_auction else None,
                reference_label=linked_auction.auction_code
                if linked_auction
                else "Sealed Recycler Competition",
                rate_used_per_kg=auc_rate,
                quantity_kg=qty_kg,
                gross_amount=auc_gross,
                quality_deductions=auc_qual_ded,
                total_expenses=auc_exp,
                estimated_net_return=auc_net,
                net_return_per_kg=auc_net_per_kg,
                difference_vs_best=ZERO_MONEY,
                explanation=(
                    "Evaluates auction reserve/clearing benchmark net of handling and transport; "
                    "final price depends on competitive verified recycler bids after auction closure."
                ),
            )
        )
    else:
        reason = (
            "Auction listing is limited to households, collectors, or admins."
            if not auction_eligible
            else "Set a reserve/benchmark rate to model sealed auction returns."
        )
        channels_raw.append(
            ChannelNetReturnOut(
                channel="auction_marketplace",
                channel_label="Sealed Auction Marketplace",
                eligible=False,
                eligibility_reason=reason,
                quantity_kg=qty_kg,
                gross_amount=ZERO_MONEY,
                quality_deductions=ZERO_MONEY,
                total_expenses=total_individual_expenses,
                estimated_net_return=ZERO_MONEY,
                net_return_per_kg=ZERO_MONEY,
                difference_vs_best=ZERO_MONEY,
                explanation=reason,
            )
        )

    eligible_channels = [c for c in channels_raw if c.eligible]
    best_channel = (
        max(eligible_channels, key=lambda c: c.estimated_net_return)
        if eligible_channels
        else None
    )
    channel_comparisons: List[ChannelNetReturnOut] = []
    for c in channels_raw:
        if best_channel and c.eligible:
            diff = quantize_money(c.estimated_net_return - best_channel.estimated_net_return)
            channel_comparisons.append(
                c.model_copy(
                    update={
                        "difference_vs_best": diff,
                        "is_recommended": c.channel == best_channel.channel,
                    }
                )
            )
        else:
            channel_comparisons.append(c)

    # 5. Break-even & Negotiation Counteroffer Range
    effective_divisor = qty_kg * quality_mult * (
        Decimal("1") - (payload.contamination_deduction_pct / Decimal("100"))
    )
    break_even_per_kg = (
        quantize_money(total_individual_expenses / effective_divisor)
        if effective_divisor > 0
        else ZERO_MONEY
    )

    best_offered_rate = best_offer.offered_rate_per_kg if best_offer else None
    reasons: List[str] = []
    min_acceptable: Optional[Decimal] = None
    target_rate: Optional[Decimal] = None
    stretch_rate: Optional[Decimal] = None
    impact_inr: Optional[Decimal] = None

    anchor = benchmark_rate or best_offered_rate
    if anchor is not None:
        raw_min = max(break_even_per_kg, anchor * Decimal("0.95"))
        min_acceptable = quantize_money(raw_min)
        target_base = max(anchor, best_offered_rate or anchor)
        # Apply quality/cleanliness bonus cleanly only when clean/graded
        quality_factor = Decimal("1.05") if payload.quality in ("clean", "graded") else Decimal("1.00")
        target_rate = quantize_money(max(min_acceptable, target_base * quality_factor))
        stretch_rate = quantize_money(target_rate * Decimal("1.08"))

        if best_offered_rate is not None:
            impact_inr = quantize_money((target_rate - best_offered_rate) * qty_kg)

        reasons.append(
            f"Break-even floor covering ₹{total_individual_expenses} total expenses (adjusted for '{payload.quality}' quality) is ₹{break_even_per_kg}/kg."
        )
        if benchmark_rate is not None:
            reasons.append(
                f"Benchmark reference rate is ₹{benchmark_rate}/kg from '{benchmark_source}'."
            )
        elif saw_expired:
            reasons.append(
                "Stored DB market rate for this material has expired; calculation uses supplied quote/manual benchmark only."
            )
        if best_offer is not None and best_offer.doorstep_pickup and payload.transport_cost > ZERO_MONEY:
            reasons.append(
                f"Doorstep pickup from '{best_offer.buyer_name}' saves ₹{payload.transport_cost} in seller transport expenses."
            )
        if payload.quality in ("clean", "graded"):
            reasons.append(
                f"'{payload.quality.title()}' quality supports requesting a ~5%–8% counteroffer premium above baseline offers."
            )
        if best_channel and best_channel.channel == "sell_individually" and pool_extra_costs > ZERO_MONEY:
            reasons.append(
                f"Selling individually outperforms pooling here because pooling adds ₹{pool_extra_costs} in hub transport/handling costs."
            )

        if best_offered_rate is not None and impact_inr is not None:
            if best_offered_rate < break_even_per_kg:
                accept_summary = (
                    f"Accepting the current best offer (₹{best_offered_rate}/kg) fails to cover break-even (₹{break_even_per_kg}/kg). "
                    f"Counter at ₹{target_rate}/kg (+₹{impact_inr} total gain) or reject."
                )
            elif best_offered_rate >= target_rate:
                accept_summary = (
                    f"Current best offer (₹{best_offered_rate}/kg) meets or exceeds your target (₹{target_rate}/kg). "
                    f"You may accept manually or test an optional ₹{stretch_rate}/kg counter."
                )
            else:
                accept_summary = (
                    f"Accepting ₹{best_offered_rate}/kg yields ₹{best_offer.estimated_net_return} net immediately; "
                    f"countering at ₹{target_rate}/kg adds up to +₹{impact_inr} gross if accepted."
                )
        else:
            accept_summary = (
                f"No buyer offers submitted yet. Anchor initial negotiations between ₹{min_acceptable}/kg and ₹{target_rate}/kg."
            )
    else:
        accept_summary = (
            "No verified market rate or buyer quotes are available yet; enter a manual benchmark rate or buyer quote to compute a negotiation range."
        )
        reasons.append(
            f"Break-even minimum selling price covering ₹{total_individual_expenses} expenses is ₹{break_even_per_kg}/kg."
        )
        if saw_expired:
            reasons.append(
                "Note: Existing DB market pricing has expired and was excluded from recommendations."
            )

    disclaimer = (
        "Advisory calculation only: KabadiSetu never automatically accepts offers, awards auctions, or transfers ownership. "
        "All estimates depend on declared weights, entered expenses, and real rates."
    )

    return NegotiationRecommendResponse(
        advisory_only=True,
        material_category=payload.material_category,
        quantity_kg=qty_kg,
        grade=payload.grade,
        quality=payload.quality,
        best_net_option_label=best_offer.buyer_name
        if best_offer
        else (best_channel.channel_label if best_channel else None),
        best_estimated_net_return=best_offer.estimated_net_return
        if best_offer
        else (best_channel.estimated_net_return if best_channel else None),
        offer_comparisons=offer_comparisons,
        channel_comparisons=channel_comparisons,
        negotiation=NegotiationRangeOut(
            benchmark_rate_per_kg=benchmark_rate,
            benchmark_source=benchmark_source,
            benchmark_is_indicative=benchmark_indicative,
            benchmark_last_updated=benchmark_updated,
            break_even_per_kg=break_even_per_kg,
            best_offered_rate_per_kg=best_offered_rate,
            recommended_min_acceptable_per_kg=min_acceptable,
            recommended_target_per_kg=target_rate,
            recommended_stretch_per_kg=stretch_rate,
            accept_vs_counter_impact_inr=impact_inr,
            accept_vs_reject_summary=accept_summary,
            reasons=reasons,
        ),
        disclaimer=disclaimer,
    )
