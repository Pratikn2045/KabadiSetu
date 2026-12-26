"""Immutable HMAC-Signed Digital Receipts API (/api/v1/receipts)."""

from __future__ import annotations

from typing import List, Optional

from fastapi import APIRouter, Depends, Query
from fastapi.responses import HTMLResponse
from sqlalchemy.orm import Session

from app.core.security import get_current_user
from app.db.session import get_db
from app.models.user import User
from app.schemas.payment import DigitalReceiptOut, ValuationEstimateReceiptRequest
from app.services import receipt_service

router = APIRouter()


@router.get("", response_model=List[DigitalReceiptOut])
def list_receipts(
    receipt_type: Optional[str] = Query(default=None),
    q: Optional[str] = Query(default=None),
    limit: int = Query(default=50, ge=1, le=200),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[DigitalReceiptOut]:
    """Lists digital receipts issued by or involving the authenticated user (or Admin search)."""
    return receipt_service.list_receipts(
        db, current_user, receipt_type=receipt_type, q=q, limit=limit
    )


@router.post("/pickup/{pickup_id}", response_model=DigitalReceiptOut, status_code=201)
def create_pickup_receipt(
    pickup_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> DigitalReceiptOut:
    """Generates an immutable pickup receipt snapshot."""
    return receipt_service.issue_pickup_receipt(db, pickup_id, current_user)


@router.post("/weighment/{pickup_id}", response_model=DigitalReceiptOut, status_code=201)
def create_weighment_receipt(
    pickup_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> DigitalReceiptOut:
    """Generates an immutable weighment receipt snapshot."""
    return receipt_service.issue_weighment_receipt(db, pickup_id, current_user)


@router.post("/valuation-estimate", response_model=DigitalReceiptOut, status_code=201)
def create_valuation_estimate_receipt(
    payload: ValuationEstimateReceiptRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> DigitalReceiptOut:
    """Generates an explicit ESTIMATE ONLY valuation receipt snapshot."""
    return receipt_service.issue_valuation_estimate_receipt(db, current_user, payload)


@router.post(
    "/payment/transaction/{transaction_id}",
    response_model=DigitalReceiptOut,
    status_code=201,
)
def create_transaction_payment_receipt(
    transaction_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> DigitalReceiptOut:
    """Generates an immutable payment receipt for a pickup transaction."""
    return receipt_service.issue_payment_receipt_for_transaction(
        db, transaction_id, current_user
    )


@router.post(
    "/payment/auction/{award_id}",
    response_model=DigitalReceiptOut,
    status_code=201,
)
def create_auction_payment_receipt(
    award_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> DigitalReceiptOut:
    """Generates an immutable payment receipt for an auction settlement award."""
    return receipt_service.issue_payment_receipt_for_auction_award(
        db, award_id, current_user
    )


@router.get("/{receipt_code}", response_model=DigitalReceiptOut)
def get_receipt(
    receipt_code: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> DigitalReceiptOut:
    """Fetches a specific immutable receipt with server-verified integrity flag."""
    return receipt_service.get_receipt_by_code(db, receipt_code, current_user)


@router.get("/{receipt_code}/html", response_class=HTMLResponse)
def get_receipt_printable_html(
    receipt_code: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> HTMLResponse:
    """Returns authorized printable/shareable HTML representation of the receipt."""
    html_body = receipt_service.render_receipt_html(db, receipt_code, current_user)
    return HTMLResponse(content=html_body, status_code=200)
