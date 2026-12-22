"""FastAPI endpoints for Collective Scrap Pooling & Smart Matching (Phase 2)."""

from __future__ import annotations

from typing import List, Optional

from fastapi import APIRouter, Depends, Query, status
from sqlalchemy.orm import Session

from app.core.security import require_roles
from app.db.session import get_db
from app.models.user import User, UserRole
from app.schemas.collector_pooling import (
    CollectorGroupCreate,
    CollectorGroupDetailOut,
    CollectorGroupMemberInviteRequest,
    CollectorGroupOut,
    CollectorGroupUpdate,
    CollectorPoolMatchResponse,
    PoolCollectorMatchResponse,
    PoolContributionCreate,
    PoolContributionRejectRequest,
    ScrapPoolCancelRequest,
    ScrapPoolCompleteRequest,
    ScrapPoolCreate,
    ScrapPoolDetailOut,
    ScrapPoolOut,
)
from app.services import collector_pooling_service

router = APIRouter()

CollectorUserDep = Depends(
    require_roles(UserRole.kabadiwala.value, UserRole.admin.value)
)


@router.get("/groups", response_model=List[CollectorGroupOut])
def list_groups(
    mine_only: bool = Query(default=False),
    city: Optional[str] = Query(default=None),
    material: Optional[str] = Query(default=None),
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> List[CollectorGroupOut]:
    return collector_pooling_service.list_groups(
        db, current_user, mine_only=mine_only, city=city, material=material
    )


@router.post(
    "/groups",
    response_model=CollectorGroupDetailOut,
    status_code=status.HTTP_201_CREATED,
)
def create_group(
    payload: CollectorGroupCreate,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> CollectorGroupDetailOut:
    return collector_pooling_service.create_group(db, current_user, payload)


@router.get("/groups/{group_id}", response_model=CollectorGroupDetailOut)
def get_group_detail(
    group_id: str,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> CollectorGroupDetailOut:
    return collector_pooling_service.get_group_detail(db, current_user, group_id)


@router.patch("/groups/{group_id}", response_model=CollectorGroupDetailOut)
def update_group(
    group_id: str,
    payload: CollectorGroupUpdate,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> CollectorGroupDetailOut:
    return collector_pooling_service.update_group(db, current_user, group_id, payload)


@router.post("/groups/{group_id}/invite", response_model=CollectorGroupDetailOut)
def invite_group_member(
    group_id: str,
    payload: CollectorGroupMemberInviteRequest,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> CollectorGroupDetailOut:
    return collector_pooling_service.invite_group_member(
        db, current_user, group_id, payload
    )


@router.post(
    "/groups/{group_id}/accept-invite", response_model=CollectorGroupDetailOut
)
def accept_group_invite(
    group_id: str,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> CollectorGroupDetailOut:
    return collector_pooling_service.accept_group_invite(db, current_user, group_id)


@router.post("/groups/{group_id}/join", response_model=CollectorGroupDetailOut)
def join_group(
    group_id: str,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> CollectorGroupDetailOut:
    return collector_pooling_service.join_group(db, current_user, group_id)


@router.post("/groups/{group_id}/leave", response_model=CollectorGroupDetailOut)
def leave_group(
    group_id: str,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> CollectorGroupDetailOut:
    return collector_pooling_service.leave_group(db, current_user, group_id)


@router.get("/pools", response_model=List[ScrapPoolOut])
def list_pools(
    group_id: Optional[str] = Query(default=None),
    status_filter: Optional[str] = Query(default=None, alias="status"),
    material: Optional[str] = Query(default=None),
    city: Optional[str] = Query(default=None),
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> List[ScrapPoolOut]:
    return collector_pooling_service.list_pools(
        db,
        current_user,
        group_id=group_id,
        status_filter=status_filter,
        material=material,
        city=city,
    )


@router.post(
    "/pools",
    response_model=ScrapPoolDetailOut,
    status_code=status.HTTP_201_CREATED,
)
def create_pool(
    payload: ScrapPoolCreate,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> ScrapPoolDetailOut:
    return collector_pooling_service.create_pool(db, current_user, payload)


@router.get("/pools/{pool_id}", response_model=ScrapPoolDetailOut)
def get_pool_detail(
    pool_id: str,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> ScrapPoolDetailOut:
    return collector_pooling_service.get_pool_detail(db, current_user, pool_id)


@router.post("/pools/{pool_id}/open", response_model=ScrapPoolDetailOut)
def open_pool(
    pool_id: str,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> ScrapPoolDetailOut:
    return collector_pooling_service.open_pool(db, current_user, pool_id)


@router.post(
    "/pools/{pool_id}/contributions",
    response_model=ScrapPoolDetailOut,
    status_code=status.HTTP_201_CREATED,
)
def propose_contribution(
    pool_id: str,
    payload: PoolContributionCreate,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> ScrapPoolDetailOut:
    return collector_pooling_service.propose_contribution(
        db, current_user, pool_id, payload
    )


@router.post(
    "/pools/{pool_id}/contributions/{contribution_id}/accept",
    response_model=ScrapPoolDetailOut,
)
def accept_contribution(
    pool_id: str,
    contribution_id: str,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> ScrapPoolDetailOut:
    return collector_pooling_service.accept_contribution(
        db, current_user, pool_id, contribution_id
    )


@router.post(
    "/pools/{pool_id}/contributions/{contribution_id}/reject",
    response_model=ScrapPoolDetailOut,
)
def reject_contribution(
    pool_id: str,
    contribution_id: str,
    payload: Optional[PoolContributionRejectRequest] = None,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> ScrapPoolDetailOut:
    return collector_pooling_service.reject_contribution(
        db,
        current_user,
        pool_id,
        contribution_id,
        reason=payload.reason if payload else None,
    )


@router.post(
    "/pools/{pool_id}/contributions/{contribution_id}/withdraw",
    response_model=ScrapPoolDetailOut,
)
def withdraw_contribution(
    pool_id: str,
    contribution_id: str,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> ScrapPoolDetailOut:
    return collector_pooling_service.withdraw_contribution(
        db, current_user, pool_id, contribution_id
    )


@router.post("/pools/{pool_id}/ready", response_model=ScrapPoolDetailOut)
def mark_pool_ready(
    pool_id: str,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> ScrapPoolDetailOut:
    return collector_pooling_service.mark_pool_ready(db, current_user, pool_id)


@router.post("/pools/{pool_id}/approve-commit", response_model=ScrapPoolDetailOut)
def approve_pool_commit(
    pool_id: str,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> ScrapPoolDetailOut:
    return collector_pooling_service.approve_pool_commit(db, current_user, pool_id)


@router.post("/pools/{pool_id}/complete", response_model=ScrapPoolDetailOut)
def complete_pool(
    pool_id: str,
    payload: Optional[ScrapPoolCompleteRequest] = None,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> ScrapPoolDetailOut:
    return collector_pooling_service.complete_pool(
        db,
        current_user,
        pool_id,
        payload or ScrapPoolCompleteRequest(),
    )


@router.post("/pools/{pool_id}/cancel", response_model=ScrapPoolDetailOut)
def cancel_pool(
    pool_id: str,
    payload: Optional[ScrapPoolCancelRequest] = None,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> ScrapPoolDetailOut:
    return collector_pooling_service.cancel_pool(
        db,
        current_user,
        pool_id,
        payload or ScrapPoolCancelRequest(),
    )


@router.get(
    "/pools/{pool_id}/recommendations",
    response_model=PoolCollectorMatchResponse,
)
def recommend_collectors_for_pool(
    pool_id: str,
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> PoolCollectorMatchResponse:
    return collector_pooling_service.recommend_collectors_for_pool(
        db, current_user, pool_id
    )


@router.get("/matches/pools", response_model=CollectorPoolMatchResponse)
def recommend_pools_for_collector(
    current_user: User = CollectorUserDep,
    db: Session = Depends(get_db),
) -> CollectorPoolMatchResponse:
    return collector_pooling_service.recommend_pools_for_collector(db, current_user)
