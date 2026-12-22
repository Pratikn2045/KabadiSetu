"""FastAPI endpoints for Smart Negotiation & Net-Return Optimization (Phase 6)."""

from __future__ import annotations

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.core.security import get_current_user
from app.db.session import get_db
from app.models.user import User
from app.schemas.negotiation import (
    NegotiationRecommendRequest,
    NegotiationRecommendResponse,
)
from app.services import negotiation_service

router = APIRouter()


@router.post("/recommend", response_model=NegotiationRecommendResponse)
def get_negotiation_and_net_return_recommendation(
    payload: NegotiationRecommendRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> NegotiationRecommendResponse:
    """Computes offer comparison, counteroffer range, and 3-channel net returns (advisory only)."""
    return negotiation_service.recommend_negotiation_and_routes(db, current_user, payload)
