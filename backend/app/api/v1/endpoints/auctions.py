"""FastAPI endpoints for Individual and Collective Scrap Auctions (Phase 3)."""

from __future__ import annotations

from decimal import Decimal
from typing import List, Optional

from fastapi import APIRouter, Depends, File, Query, UploadFile, status
from fastapi.responses import FileResponse
from sqlalchemy.orm import Session

from app.core.security import get_current_user, get_optional_current_user, require_roles
from app.db.session import get_db
from app.models.user import User, UserRole
from app.schemas.auction import (
    AuctionAwardOut,
    AuctionAwardRequest,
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
    MyAwardsSummaryOut,
    OfferComparisonOut,
    ScrapAuctionDetailOut,
    ScrapAuctionOut,
)
from app.services import auction_service

router = APIRouter()

SellerOrAdminDep = Depends(
    require_roles(
        UserRole.household.value,
        UserRole.kabadiwala.value,
        UserRole.admin.value,
    )
)
BidderDep = Depends(
    require_roles(
        UserRole.kabadiwala.value,
        UserRole.recycler.value,
    )
)
RecyclerDep = Depends(require_roles(UserRole.recycler.value))


@router.get("/eligible-sources", response_model=AuctionEligibleSourcesOut)
def get_eligible_sources(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return auction_service.get_eligible_sources(db, current_user)


@router.get("/my-awards", response_model=MyAwardsSummaryOut)
def get_my_awards_and_payouts(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return auction_service.get_my_awards_and_payouts(db, current_user)


@router.get("", response_model=List[ScrapAuctionOut])
def list_auctions(
    material_category: Optional[str] = Query(default=None),
    auction_kind: Optional[str] = Query(default=None),
    auction_status: Optional[str] = Query(default=None, alias="status"),
    city: Optional[str] = Query(default=None),
    min_quantity: Optional[Decimal] = Query(default=None, gt=0),
    mine_only: bool = Query(default=False),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return auction_service.list_auctions(
        db,
        current_user,
        material_category=material_category,
        auction_kind=auction_kind,
        auction_status=auction_status,
        city=city,
        min_quantity=min_quantity,
        mine_only=mine_only,
    )


@router.post("", response_model=ScrapAuctionDetailOut, status_code=status.HTTP_201_CREATED)
def create_auction(
    payload: AuctionCreateRequest,
    db: Session = Depends(get_db),
    current_user: User = SellerOrAdminDep,
):
    return auction_service.create_auction(db, current_user, payload)


@router.get("/{auction_id}", response_model=ScrapAuctionDetailOut)
def get_auction_detail(
    auction_id: str,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return auction_service.get_auction_detail(db, auction_id, current_user)


@router.post("/{auction_id}/image", response_model=ScrapAuctionDetailOut)
async def upload_auction_image(
    auction_id: str,
    file: UploadFile = File(...),
    db: Session = Depends(get_db),
    current_user: User = SellerOrAdminDep,
):
    return await auction_service.upload_auction_image(db, auction_id, current_user, file)


@router.get("/{auction_id}/image")
def get_auction_image(
    auction_id: str,
    current_user: User | None = Depends(get_optional_current_user),
    db: Session = Depends(get_db),
):
    path, media_type = auction_service.get_auction_image_file(
        db, auction_id, current_user=current_user
    )
    return FileResponse(path=str(path), media_type=media_type)


@router.post("/{auction_id}/open", response_model=ScrapAuctionDetailOut)
def open_auction(
    auction_id: str,
    db: Session = Depends(get_db),
    current_user: User = SellerOrAdminDep,
):
    return auction_service.open_auction(db, auction_id, current_user)


@router.post("/{auction_id}/close", response_model=ScrapAuctionDetailOut)
def close_auction(
    auction_id: str,
    payload: Optional[AuctionCloseRequest] = None,
    db: Session = Depends(get_db),
    current_user: User = SellerOrAdminDep,
):
    return auction_service.close_auction(db, auction_id, current_user, payload)


@router.post("/{auction_id}/cancel", response_model=ScrapAuctionDetailOut)
def cancel_auction(
    auction_id: str,
    payload: AuctionCancelRequest,
    db: Session = Depends(get_db),
    current_user: User = SellerOrAdminDep,
):
    return auction_service.cancel_auction(db, auction_id, current_user, payload)


@router.post("/{auction_id}/no-award", response_model=ScrapAuctionDetailOut)
def mark_no_award(
    auction_id: str,
    payload: Optional[AuctionCloseRequest] = None,
    db: Session = Depends(get_db),
    current_user: User = SellerOrAdminDep,
):
    return auction_service.mark_no_award(
        db, auction_id, current_user, payload or AuctionCloseRequest()
    )


@router.post("/{auction_id}/bids", response_model=AuctionBidOut)
def submit_or_revise_bid(
    auction_id: str,
    payload: AuctionBidSubmitRequest,
    db: Session = Depends(get_db),
    current_user: User = BidderDep,
):
    return auction_service.submit_or_revise_bid(db, auction_id, current_user, payload)


@router.post("/{auction_id}/bids/withdraw", response_model=AuctionBidOut)
def withdraw_bid(
    auction_id: str,
    db: Session = Depends(get_db),
    current_user: User = BidderDep,
):
    return auction_service.withdraw_bid(db, auction_id, current_user)


@router.get("/{auction_id}/offers", response_model=OfferComparisonOut)
def get_offer_comparison(
    auction_id: str,
    db: Session = Depends(get_db),
    current_user: User = SellerOrAdminDep,
):
    return auction_service.get_offer_comparison(db, auction_id, current_user)


@router.post("/{auction_id}/award", response_model=ScrapAuctionDetailOut)
def award_auction(
    auction_id: str,
    payload: AuctionAwardRequest,
    db: Session = Depends(get_db),
    current_user: User = SellerOrAdminDep,
):
    return auction_service.award_auction(db, auction_id, current_user, payload)


@router.post("/{auction_id}/fulfillment", response_model=AuctionAwardOut)
def update_fulfillment(
    auction_id: str,
    payload: AuctionFulfillmentUpdateRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return auction_service.update_fulfillment(db, auction_id, current_user, payload)


@router.post("/{auction_id}/payments", response_model=AuctionAwardOut)
def record_settlement_payment(
    auction_id: str,
    payload: AuctionPaymentRecordRequest,
    db: Session = Depends(get_db),
    current_user: User = SellerOrAdminDep,
):
    return auction_service.record_settlement_payment(db, auction_id, current_user, payload)


@router.post(
    "/{auction_id}/payouts/{payout_id}/confirm",
    response_model=AuctionContributorPayoutOut,
)
def confirm_contributor_payout(
    auction_id: str,
    payout_id: str,
    payload: AuctionPayoutConfirmRequest,
    db: Session = Depends(get_db),
    current_user: User = SellerOrAdminDep,
):
    return auction_service.confirm_contributor_payout(
        db, auction_id, payout_id, current_user, payload
    )
