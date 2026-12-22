"""Decimal Scrap Valuation Service enforcing rate validity, expiry, and expense transparency."""

from __future__ import annotations

import json
from datetime import datetime, timezone
from decimal import Decimal
from typing import List, Optional, Tuple

from fastapi import HTTPException, status
from sqlalchemy.orm import Session

from app.models.pricing import MarketPrice, Material
from app.schemas.valuation import (
    QualityMultiplierSchema,
    ValuationCalculateRequest,
    ValuationEstimateOut,
)
from app.services.collector_business_service import ZERO_MONEY, quantize_money, quantize_qty


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _ensure_aware(dt: Optional[datetime]) -> Optional[datetime]:
    if dt is None:
        return None
    return dt if dt.tzinfo is not None else dt.replace(tzinfo=timezone.utc)


def parse_multipliers(raw_json: Optional[str]) -> List[QualityMultiplierSchema]:
    if not raw_json:
        return []
    try:
        items = json.loads(raw_json)
        if isinstance(items, list):
            return [QualityMultiplierSchema.model_validate(item) for item in items]
    except Exception:
        pass
    return []


def is_price_currently_valid(price: MarketPrice, now: Optional[datetime] = None) -> bool:
    cur = now or _utcnow()
    eff = _ensure_aware(price.effective_at)
    exp = _ensure_aware(price.expires_at)
    if eff is not None and eff > cur:
        return False
    if exp is not None and exp <= cur:
        return False
    return True


def resolve_active_price(
    db: Session,
    material_id: str,
    city: Optional[str],
    grade: Optional[str] = None,
) -> Tuple[Optional[MarketPrice], bool]:
    """Return (valid_non_expired_price, found_expired_only)."""
    now = _utcnow()
    saw_expired = False

    def _pick(rows: List[MarketPrice]) -> Optional[MarketPrice]:
        nonlocal saw_expired
        for r in rows:
            if is_price_currently_valid(r, now):
                return r
            saw_expired = True
        return None

    if city:
        q = (
            db.query(MarketPrice)
            .filter(
                MarketPrice.material_id == material_id,
                MarketPrice.is_active.is_(True),
                MarketPrice.city.ilike(city.strip()),
            )
            .order_by(MarketPrice.updated_at.desc())
        )
        rows = q.all()
        if grade:
            grade_rows = [r for r in rows if (r.grade or "").lower() == grade.strip().lower()]
            found = _pick(grade_rows)
            if found:
                return found, saw_expired
        found = _pick(rows)
        if found:
            return found, saw_expired

    default_rows = (
        db.query(MarketPrice)
        .filter(
            MarketPrice.material_id == material_id,
            MarketPrice.is_active.is_(True),
            MarketPrice.city.is_(None),
        )
        .order_by(MarketPrice.updated_at.desc())
        .all()
    )
    if grade:
        grade_rows = [r for r in default_rows if (r.grade or "").lower() == grade.strip().lower()]
        found = _pick(grade_rows)
        if found:
            return found, saw_expired
    found = _pick(default_rows)
    return found, saw_expired


def resolve_material_for_category(db: Session, category_or_id: str) -> Optional[Material]:
    cleaned = category_or_id.strip().lower().replace("-", "_").replace(" ", "_")
    mat = (
        db.query(Material)
        .filter(Material.id == cleaned, Material.is_active.is_(True))
        .first()
    )
    if mat:
        return mat
    all_mats = db.query(Material).filter(Material.is_active.is_(True)).all()
    for candidate in all_mats:
        cid = candidate.category_id.strip().lower()
        name = candidate.name.strip().lower()
        if cleaned in (cid, name, cid.replace("-", "_")) or (
            cleaned in ("ewaste", "e_waste") and cid in ("ewaste", "e_waste", "e-waste")
        ):
            return candidate
    return None


def compute_valuation(
    db: Session,
    payload: ValuationCalculateRequest,
) -> ValuationEstimateOut:
    material = (
        db.query(Material)
        .filter(Material.id == payload.material_id, Material.is_active.is_(True))
        .first()
    )
    if material is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Material '{payload.material_id}' was not found.",
        )

    price, saw_expired = resolve_active_price(
        db, material.id, payload.city, grade=payload.grade
    )

    is_indicative_manual = False
    disclaimer: Optional[str] = None
    if price is None:
        if payload.manual_rate_per_kg is None:
            detail_msg = (
                f"Active market rate for '{material.name}' has expired."
                if saw_expired
                else f"No verified market rate is configured in database for '{material.name}'."
            )
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail=detail_msg,
            )
        rate_dec = quantize_money(payload.manual_rate_per_kg)
        rate_type = "manual_user_entered"
        pricing_source = "User-entered manual rate (indicative only — not externally verified)"
        is_indicative_manual = True
        disclaimer = (
            "Calculated using an unverified manual rate; confirm live buyer rates before settlement."
        )
        multipliers: List[QualityMultiplierSchema] = []
        currency = "INR"
        effective_at = None
        expires_at = None
        last_updated = None
    else:
        rate_dec = quantize_money(Decimal(str(price.rate_per_kg)))
        rate_type = price.rate_type
        pricing_source = price.pricing_source
        multipliers = parse_multipliers(price.quality_multipliers_json)
        currency = price.currency
        effective_at = price.effective_at
        expires_at = price.expires_at
        last_updated = price.updated_at

    chosen_multiplier = Decimal("1.000")
    chosen_label: Optional[str] = None
    if payload.quality_id:
        if multipliers:
            match = next((m for m in multipliers if m.id == payload.quality_id), None)
            if match is None:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail=f"Unsupported quality tier '{payload.quality_id}' for '{material.name}'.",
                )
            chosen_multiplier = Decimal(str(match.multiplier))
            chosen_label = match.label
        else:
            default_tiers = {
                "clean": (Decimal("1.00"), "Clean & Dry"),
                "graded": (Decimal("1.05"), "Graded / Sorted"),
                "mixed": (Decimal("0.85"), "Mixed"),
                "contaminated": (Decimal("0.65"), "Contaminated"),
            }
            if payload.quality_id in default_tiers:
                chosen_multiplier, chosen_label = default_tiers[payload.quality_id]
            else:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail=f"Unsupported quality tier '{payload.quality_id}' for '{material.name}'.",
                )

    qty_kg = quantize_qty(
        Decimal(str(payload.quantity_kg)) * Decimal("1000")
        if payload.unit == "ton"
        else Decimal(str(payload.quantity_kg))
    )

    gross_value = quantize_money(qty_kg * rate_dec)
    quality_adjusted_value = quantize_money(gross_value * chosen_multiplier)
    quality_adjustment = quantize_money(quality_adjusted_value - gross_value)

    contam_pct_deduction = quantize_money(
        quality_adjusted_value * (payload.contamination_deduction_pct / Decimal("100"))
    )
    contamination_deduction = quantize_money(
        contam_pct_deduction + payload.contamination_deduction_inr
    )
    adjusted_gross = quantize_money(quality_adjusted_value - contamination_deduction)
    if adjusted_gross < ZERO_MONEY:
        adjusted_gross = ZERO_MONEY

    total_expenses = quantize_money(
        payload.transport_cost
        + payload.labor_cost
        + payload.handling_sorting_cost
        + payload.platform_charge
        + payload.other_expenses
    )
    estimated_net_return = quantize_money(adjusted_gross - total_expenses)
    net_return_per_kg = (
        quantize_money(estimated_net_return / qty_kg) if qty_kg > 0 else ZERO_MONEY
    )

    break_even_total = quantize_money(total_expenses + contamination_deduction)
    effective_divisor = qty_kg * chosen_multiplier
    break_even_per_kg = (
        quantize_money(break_even_total / effective_divisor)
        if effective_divisor > 0
        else ZERO_MONEY
    )

    return ValuationEstimateOut(
        material_id=material.id,
        material_name=material.name,
        quantity_kg=payload.quantity_kg,
        unit=payload.unit,
        grade=payload.grade,
        rate_per_kg=float(rate_dec),
        estimated_total=float(adjusted_gross),
        currency=currency,
        pricing_source=pricing_source,
        rate_type=rate_type,
        is_indicative_manual=is_indicative_manual,
        effective_at=effective_at,
        expires_at=expires_at,
        last_updated=last_updated,
        quality_label=chosen_label,
        quality_multiplier=float(chosen_multiplier) if chosen_label else None,
        gross_material_value=gross_value,
        quality_adjustment=quality_adjustment,
        contamination_deduction=contamination_deduction,
        total_expenses=total_expenses,
        estimated_net_return=estimated_net_return,
        net_return_per_kg=net_return_per_kg,
        break_even_selling_price=break_even_total,
        break_even_per_kg=break_even_per_kg,
        disclaimer=disclaimer,
    )
