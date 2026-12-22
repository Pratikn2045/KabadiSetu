"""DB-backed Decimal Scrap Valuation and Admin Market Pricing API endpoints (Phase 6)."""

from __future__ import annotations

import json
from typing import List, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session

from app.core.security import require_roles
from app.db.session import get_db
from app.models.pricing import MarketPrice, Material
from app.models.user import AuditLog, User, UserRole
from app.schemas.valuation import (
    MarketPriceUpsertRequest,
    ValuationCalculateRequest,
    ValuationEstimateOut,
    ValuationMaterialOut,
    ValuationRatesResponse,
)
from app.services import valuation_service

router = APIRouter()


@router.get("/rates", response_model=ValuationRatesResponse)
def get_valuation_rates(
    city: Optional[str] = Query(default=None),
    grade: Optional[str] = Query(default=None),
    db: Session = Depends(get_db),
) -> ValuationRatesResponse:
    """Returns canonical materials and non-expired verified active DB market rates."""
    materials = (
        db.query(Material)
        .filter(Material.is_active.is_(True))
        .order_by(Material.name.asc())
        .all()
    )

    items: List[ValuationMaterialOut] = []
    has_pricing = False
    for mat in materials:
        price, saw_expired = valuation_service.resolve_active_price(
            db, mat.id, city, grade=grade
        )
        if price is not None:
            has_pricing = True
        items.append(
            ValuationMaterialOut(
                id=mat.id,
                name=mat.name,
                category_id=mat.category_id,
                recyclable=mat.recyclable,
                rate_per_kg=price.rate_per_kg if price else None,
                currency=price.currency if price else "INR",
                unit=price.unit if price else mat.unit,
                grade=price.grade if price else None,
                rate_type=price.rate_type if price else None,
                pricing_source=price.pricing_source if price else None,
                effective_at=price.effective_at if price else None,
                expires_at=price.expires_at if price else None,
                expired_rate_hidden=(price is None and saw_expired),
                last_updated=price.updated_at if price else None,
                quality_multipliers=valuation_service.parse_multipliers(
                    price.quality_multipliers_json if price else None
                ),
            )
        )

    message = (
        "Live verified scrap rates loaded from database."
        if has_pricing
        else "Material categories loaded; no active non-expired market rates published."
    )
    return ValuationRatesResponse(
        materials=items,
        has_pricing_configured=has_pricing,
        city=city,
        message=message,
    )


@router.post("/calculate", response_model=ValuationEstimateOut)
def calculate_valuation(
    payload: ValuationCalculateRequest,
    db: Session = Depends(get_db),
) -> ValuationEstimateOut:
    """Computes transparent Decimal valuation with optional deductions and manual fallback."""
    return valuation_service.compute_valuation(db, payload)


@router.put("/rates/{material_id}", response_model=ValuationMaterialOut)
def upsert_market_price(
    material_id: str,
    payload: MarketPriceUpsertRequest,
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> ValuationMaterialOut:
    """Publishes or updates a verified market rate in DB (Admin role strictly required)."""
    material = (
        db.query(Material)
        .filter(Material.id == material_id, Material.is_active.is_(True))
        .first()
    )
    if material is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Material '{material_id}' not found.",
        )

    prior_query = db.query(MarketPrice).filter(
        MarketPrice.material_id == material.id,
        MarketPrice.is_active.is_(True),
    )
    if payload.city:
        prior_query = prior_query.filter(MarketPrice.city.ilike(payload.city))
    else:
        prior_query = prior_query.filter(MarketPrice.city.is_(None))
    if payload.grade:
        prior_query = prior_query.filter(MarketPrice.grade.ilike(payload.grade))
    else:
        prior_query = prior_query.filter(MarketPrice.grade.is_(None))
    prior_query.update({"is_active": False}, synchronize_session=False)

    new_price = MarketPrice(
        material_id=material.id,
        city=payload.city,
        grade=payload.grade,
        unit=payload.unit,
        rate_per_kg=payload.rate_per_kg,
        currency=payload.currency.upper(),
        rate_type=payload.rate_type,
        pricing_source=payload.pricing_source,
        effective_at=payload.effective_at,
        expires_at=payload.expires_at,
        quality_multipliers_json=json.dumps(
            [m.model_dump() for m in payload.quality_multipliers]
        )
        if payload.quality_multipliers
        else None,
        is_active=True,
        updated_by_user_id=admin_user.id,
    )
    db.add(new_price)
    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="market_price.updated",
            resource_type="market_price",
            resource_id=material.id,
            detail=(
                f"rate={payload.rate_per_kg};city={payload.city or 'default'};"
                f"type={payload.rate_type};source={payload.pricing_source}"
            ),
        )
    )
    db.commit()
    db.refresh(new_price)

    return ValuationMaterialOut(
        id=material.id,
        name=material.name,
        category_id=material.category_id,
        recyclable=material.recyclable,
        rate_per_kg=new_price.rate_per_kg,
        currency=new_price.currency,
        unit=new_price.unit,
        grade=new_price.grade,
        rate_type=new_price.rate_type,
        pricing_source=new_price.pricing_source,
        effective_at=new_price.effective_at,
        expires_at=new_price.expires_at,
        last_updated=new_price.updated_at,
        quality_multipliers=valuation_service.parse_multipliers(
            new_price.quality_multipliers_json
        ),
    )
