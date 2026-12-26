"""Role-specific persistent onboarding curriculum & progress synchronization."""

from __future__ import annotations

import json
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Tuple

from fastapi import HTTPException
from sqlalchemy.orm import Session

from app.models.user import AuditLog, User, UserRole
from app.schemas.dispute import (
    OnboardingStepDefOut,
    RoleOnboardingStateOut,
    RoleOnboardingUpdateRequest,
)


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


_ROLE_STEPS: Dict[str, Tuple[str, Optional[str], List[Tuple[str, str, str, str, str]]]] = {
    UserRole.household.value: (
        "Household Onboarding",
        "Your doorstep pickup addresses stay private until you schedule a collection with an assigned Collector.",
        [
            ("hh_dashboard", "Household Dashboard", "Track active listings, pickups, payouts, and verified environmental weight from one screen.", "Open Home", "dashboard"),
            ("hh_map_location", "Saved Pickup Locations (KabadiMap)", "Pin your pickup spot on KabadiMap or save labelled household addresses with GPS fallback.", "Set Location", "locations"),
            ("hh_ai_scan", "Scan Waste with YOLOv8", "Capture or upload scrap photos to classify plastic, paper, glass, metal, e-waste, or organic.", "Open Scanner", "scan"),
            ("hh_valuation", "Review Indicative AI Valuation", "Check indicative rate ranges cleanly labelled ESTIMATE ONLY before creating a listing.", "Check Value", "valuation"),
            ("hh_create_listing", "Create Scrap Listing", "Publish verified material quantities, grades, and preferred pickup slots.", "Create Listing", "listings"),
            ("hh_receive_offers", "Receive Collector Offers", "Compare transparent offers from verified neighborhood Kabadiwalas.", "View Offers", "listings"),
            ("hh_accept_collector", "Accept a Collector", "Choose the best Collector offer to unlock pickup scheduling.", "Pick Collector", "pickups"),
            ("hh_schedule_pickup", "Schedule Pickup", "Confirm pickup time window and handover instructions.", "View Schedule", "pickups"),
            ("hh_confirm_weight", "Confirm Final Weighment", "Verify measured scale weight and agreed total INR payout upon collection.", "Confirm Handover", "pickups"),
            ("hh_payment_receipt", "View Payment & Digital Receipt", "Review Collector → Household payment confirmation and HMAC-signed receipts.", "Open Receipts", "receipts"),
            ("hh_track_collector", "Track Assigned Collector Status", "See coarse privacy-preserving approaching status only while an assigned trip is active.", "Live Status", "pickups"),
            ("hh_raise_dispute", "Raise Complaint When Necessary", "Open weight, rate, no-show, or payment disputes directly with evidence in Dispute Centre.", "Dispute Centre", "disputes"),
        ],
    ),
    UserRole.kabadiwala.value: (
        "Collector Onboarding",
        "Collect household scrap, manage stock & routes, pool loads, and settle directly without middleman wallets.",
        [
            ("col_dashboard", "Collector Dashboard", "Monitor open listings, scheduled pickups, active business hub metrics, and settlements.", "Open Home", "dashboard"),
            ("col_subtype", "Collector Subtype & Profile", "Keep your collector work category, service city, and preferred language updated.", "My Profile", "profile"),
            ("col_business_hub", "Business Hub Overview", "Manage real customer accounts, buyer balances, and multi-lot inventory.", "Business Hub", "business_hub"),
            ("col_cashbook_ledger", "Cashbook & Ledger", "Record daily operating expenses, income, and linked pickup/sale ledger rows.", "Open Cashbook", "business_hub"),
            ("col_pickups", "Household Pickup Management", "Send offers, schedule pickups, record physical weighment, and complete handovers.", "Pickup Queue", "pickups"),
            ("col_route_planner", "Route Planner & Optimization", "Sequence daily pickups using nearest-neighbor + 2-opt straight-line optimization.", "Route Planner", "routes"),
            ("col_active_trip", "Foreground Active-Trip GPS", "Start/pause/stop explicit active-trip GPS only during foreground collection runs.", "Start Trip", "routes"),
            ("col_pay_household", "Collector → Household Payments", "Settle doorstep purchases directly via Cash, UPI UTR, or Server-Verified Gateway.", "Pay Household", "pickups"),
            ("col_pooling", "Collective Scrap Pooling", "Combine compatible inventory voluntarily with peer collector groups and smart matches.", "Pooling Hub", "pooling"),
            ("col_auctions", "Individual & Collective Auctions", "Offer individual stock or committed pools for competitive sealed Recycler bids.", "Scrap Auctions", "auctions"),
            ("col_recycler_settlement", "Recycler → Collector Settlement", "Confirm incoming Recycler payments, partial installments, and contributor splits.", "Auction Payouts", "auctions"),
            ("col_scrap_dna", "ScrapDNA Material Traceability", "Maintain verified QR provenance from pickup collection to Recycler handover.", "ScrapDNA", "scrap_dna"),
            ("col_kabadi_ai", "Kabadi AI Voice Assistant", "Use Marathi, Hindi, and English voice commands with offline synchronization.", "Kabadi AI", "kabadi_ai"),
            ("col_worker_welfare", "Training, Safety & Worker Welfare", "Complete safety checklists, courses, and verify curated government welfare info.", "Worker Hub", "worker_welfare"),
            ("col_receipts_disputes", "Digital Receipts & Disputes", "Issue/verify immutable HMAC receipts and raise payment or weight disputes cleanly.", "Disputes", "disputes"),
        ],
    ),
    UserRole.recycler.value: (
        "Recycler Facility Onboarding",
        "Recycler procurement operates strictly through Collector-mediated auctions and verified batches. "
        "Recyclers cannot access private Household accounts, pickup addresses, or live Collector GPS tracking.",
        [
            ("rec_dashboard", "Recycler Dashboard", "Track plant verification, awarded auctions, intake batches, and compliance tools.", "Open Home", "dashboard"),
            ("rec_facility_profile", "Facility Profile & Verification", "Maintain facility capacities, accepted waste streams, and verification documents.", "Facility Profile", "recyclers"),
            ("rec_kabadi_map", "KabadiMap Facility Location", "Set plant coordinates accurately so Collector auctions can calculate straight-line range.", "Facility Map", "recyclers"),
            ("rec_material_discovery", "Collector Material Discovery", "Browse verified individual and collective Collector auction lots.", "Discover Lots", "auctions"),
            ("rec_mediation_policy", "Collector-Mediated Procurement Rules", "Understand privacy separation: no direct Household addresses or live Collector GPS trails.", "Review Policy", "auctions"),
            ("rec_sealed_auctions", "Sealed-Bid Auctions", "Submit, revise, or withdraw confidential competitive bids cleanly.", "Open Auctions", "auctions"),
            ("rec_award_fulfillment", "Award & Material Fulfilment", "Coordinate scheduled handover and confirm weighed intake upon plant arrival.", "Fulfil Awards", "auctions"),
            ("rec_pay_collector", "Recycler → Collector Payments", "Initiate direct Cash, UTR, or Digital Gateway settlement (partial or full).", "Settle Payment", "auctions"),
            ("rec_receipts", "Digital Settlement Receipts", "Access immutable KS-RCP payment receipts and verify integrity hashes.", "Open Receipts", "receipts"),
            ("rec_intake_batches", "Plant Intake Batches", "Track sorting, washing, shredding, and recycled output stages cleanly.", "Manage Batches", "recyclers"),
            ("rec_scrap_dna", "ScrapDNA Material Verification", "Verify multi-hop provenance custody records linked to plant intake batches.", "ScrapDNA", "scrap_dna"),
            ("rec_disputes", "Complaint & Dispute Centre", "Report material quantity/grade discrepancies or settlement issues with evidence.", "Dispute Centre", "disputes"),
        ],
    ),
    UserRole.admin.value: (
        "Platform Governance Walkthrough",
        "Administrative access is restricted to verified platform governance accounts protected by TOTP MFA.",
        [
            ("adm_governance", "Governance Dashboard", "Monitor platform-wide SQL KPIs, active roles, and ecosystem workflows.", "Admin Home", "admin_home"),
            ("adm_users_verification", "User & Recycler Verification", "Review pending facility compliance and enforce account activation policies.", "Users & Recyclers", "admin_console"),
            ("adm_moderation", "Listing Moderation", "Inspect reported listings and preserve clean marketplace hygiene.", "Moderation", "admin_console"),
            ("adm_rates_audit", "Material Rates & Audit Logs", "Publish verified scrap price feeds and review immutable security audit trails.", "Rates & Audit", "admin_console"),
            ("adm_worker_programme", "Worker Welfare Programme", "Manage multilingual safety guides, training curricula, and incident reports.", "Programme", "admin_console"),
            ("adm_trip_ops", "Route & Trip Operational Monitoring", "View restricted active/paused collector trip counts and stop completion progress.", "Trip Ops", "admin_console"),
            ("adm_payments_receipts", "Payments & Receipts Oversight", "Search KS-PAY orders, failed/pending transactions, and issue audited refunds.", "Payments", "admin_payments"),
            ("adm_disputes", "Complaint & Dispute Resolution", "Triage case queues, inspect private evidence, record internal notes & final decisions.", "Dispute Queue", "disputes"),
        ],
    ),
}


def _parse_checklist_blob(raw: Optional[str]) -> Dict[str, Any]:
    if not raw:
        return {}
    try:
        data = json.loads(raw)
        if isinstance(data, dict):
            return data
    except Exception:
        pass
    return {}


def get_role_onboarding_state(user: User) -> RoleOnboardingStateOut:
    role_key = user.role if user.role in _ROLE_STEPS else UserRole.household.value
    role_title, privacy_notice, raw_steps = _ROLE_STEPS[role_key]
    blob = _parse_checklist_blob(user.onboarding_checklist_json)
    raw_completed = blob.get("completed_steps") if isinstance(blob.get("completed_steps"), dict) else {}

    steps: List[OnboardingStepDefOut] = []
    done_count = 0
    for idx, (s_key, title, desc, action_label, route) in enumerate(raw_steps, start=1):
        is_done = bool(raw_completed.get(s_key, False)) or (user.onboarding_completed_at is not None)
        if is_done:
            done_count += 1
        steps.append(
            OnboardingStepDefOut(
                step_key=s_key,
                order=idx,
                title=title,
                description=desc,
                action_label=action_label,
                action_route=route,
                completed=is_done,
            )
        )

    total = len(steps)
    pct = int(round((done_count / total) * 100)) if total else 100
    last_idx = int(blob.get("last_step_index") or 0)
    if total and last_idx >= total:
        last_idx = total - 1

    return RoleOnboardingStateOut(
        role=role_key,
        role_title=role_title,
        privacy_notice=privacy_notice,
        completed=user.onboarding_completed_at is not None,
        skipped=bool(blob.get("skipped", False)),
        last_step_index=max(0, last_idx),
        completed_steps_count=done_count,
        total_steps_count=total,
        progress_percentage=pct,
        onboarding_completed_at=user.onboarding_completed_at,
        steps=steps,
    )


def update_role_onboarding_state(
    db: Session,
    user: User,
    payload: RoleOnboardingUpdateRequest,
) -> RoleOnboardingStateOut:
    role_key = user.role if user.role in _ROLE_STEPS else UserRole.household.value
    _, _, raw_steps = _ROLE_STEPS[role_key]
    allowed_keys = {row[0] for row in raw_steps}

    blob = _parse_checklist_blob(user.onboarding_checklist_json)
    completed_map: Dict[str, bool] = (
        dict(blob["completed_steps"])
        if isinstance(blob.get("completed_steps"), dict)
        else {}
    )

    if payload.reset:
        completed_map = {}
        user.onboarding_completed_at = None
        blob["skipped"] = False
        blob["last_step_index"] = 0

    if payload.completed_step_keys is not None:
        invalid = [k for k in payload.completed_step_keys if k not in allowed_keys]
        if invalid:
            raise HTTPException(
                status_code=400,
                detail=f"Invalid onboarding step keys for role '{role_key}': {', '.join(invalid)}",
            )
        for k in payload.completed_step_keys:
            completed_map[k] = True

    if payload.toggle_step_key:
        if payload.toggle_step_key not in allowed_keys:
            raise HTTPException(
                status_code=400,
                detail=f"Step '{payload.toggle_step_key}' does not belong to role '{role_key}'.",
            )
        new_val = (
            bool(payload.step_completed)
            if payload.step_completed is not None
            else not bool(completed_map.get(payload.toggle_step_key, False))
        )
        completed_map[payload.toggle_step_key] = new_val

    if payload.last_step_index is not None:
        blob["last_step_index"] = min(max(payload.last_step_index, 0), max(len(raw_steps) - 1, 0))

    if payload.mark_skipped is True:
        blob["skipped"] = True

    if payload.mark_completed is True:
        for k in allowed_keys:
            completed_map[k] = True
        blob["skipped"] = False
        if user.onboarding_completed_at is None:
            user.onboarding_completed_at = _utcnow()
            db.add(
                AuditLog(
                    actor_user_id=user.id,
                    action="onboarding.completed",
                    resource_type="user",
                    resource_id=user.id,
                    detail=f"role={role_key}",
                )
            )
    elif len(completed_map) == len(allowed_keys) and all(
        completed_map.get(k, False) for k in allowed_keys
    ) and not payload.reset:
        if user.onboarding_completed_at is None:
            user.onboarding_completed_at = _utcnow()

    blob["role"] = role_key
    blob["completed_steps"] = completed_map
    user.onboarding_checklist_json = json.dumps(blob, sort_keys=True)
    db.commit()
    db.refresh(user)
    return get_role_onboarding_state(user)
