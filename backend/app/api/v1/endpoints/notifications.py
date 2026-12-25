"""Authenticated Smart Notification Centre API (/api/v1/notifications)."""

from __future__ import annotations

from datetime import datetime, timezone
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session

from app.core.security import get_current_user
from app.db.session import get_db
from app.models.notification import UserNotification
from app.models.user import User
from app.schemas.notification import (
    MarkAllReadResponse,
    NotificationListResponse,
    UnreadCountResponse,
    UserNotificationOut,
)

router = APIRouter()


@router.get("", response_model=NotificationListResponse)
def list_notifications(
    unread_only: bool = Query(default=False),
    category: Optional[str] = Query(default=None),
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> NotificationListResponse:
    """Lists only the authenticated user's notifications."""
    base_query = db.query(UserNotification).filter(
        UserNotification.user_id == current_user.id
    )
    unread_count = (
        db.query(UserNotification)
        .filter(
            UserNotification.user_id == current_user.id,
            UserNotification.is_read.is_(False),
        )
        .count()
    )

    filtered = base_query
    if unread_only:
        filtered = filtered.filter(UserNotification.is_read.is_(False))
    if category:
        filtered = filtered.filter(UserNotification.category == category.strip().lower())

    total = filtered.count()
    rows = (
        filtered.order_by(UserNotification.created_at.desc())
        .offset(offset)
        .limit(limit)
        .all()
    )
    return NotificationListResponse(
        items=[UserNotificationOut.model_validate(r) for r in rows],
        unread_count=unread_count,
        total=total,
    )


@router.get("/unread-count", response_model=UnreadCountResponse)
def get_unread_notification_count(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> UnreadCountResponse:
    """Returns unread notification count for the authenticated user."""
    unread_count = (
        db.query(UserNotification)
        .filter(
            UserNotification.user_id == current_user.id,
            UserNotification.is_read.is_(False),
        )
        .count()
    )
    return UnreadCountResponse(unread_count=unread_count)


@router.patch("/{notification_id}/read", response_model=UserNotificationOut)
def mark_notification_read(
    notification_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> UserNotificationOut:
    """Marks a single owned notification as read."""
    row = (
        db.query(UserNotification)
        .filter(UserNotification.id == notification_id)
        .first()
    )
    if row is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Notification not found.",
        )
    if row.user_id != current_user.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="You are not authorized to access this notification.",
        )
    if not row.is_read:
        row.is_read = True
        row.read_at = datetime.now(timezone.utc)
        db.commit()
        db.refresh(row)
    return UserNotificationOut.model_validate(row)


@router.post("/read-all", response_model=MarkAllReadResponse)
def mark_all_notifications_read(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> MarkAllReadResponse:
    """Marks all unread notifications owned by the authenticated user as read."""
    now = datetime.now(timezone.utc)
    updated = (
        db.query(UserNotification)
        .filter(
            UserNotification.user_id == current_user.id,
            UserNotification.is_read.is_(False),
        )
        .update(
            {
                UserNotification.is_read: True,
                UserNotification.read_at: now,
            },
            synchronize_session=False,
        )
    )
    db.commit()
    return MarkAllReadResponse(marked_count=int(updated or 0), unread_count=0)
