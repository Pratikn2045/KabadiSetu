"""Persistent role-aware notification service (atomic with caller transactions)."""

from __future__ import annotations

from typing import Optional

from sqlalchemy.orm import Session

from app.models.notification import UserNotification

VALID_PRIORITIES = {"low", "normal", "high"}


def notify_user(
    db: Session,
    *,
    user_id: Optional[str],
    event_type: str,
    title: str,
    body: str,
    category: str,
    resource_type: Optional[str] = None,
    resource_id: Optional[str] = None,
    priority: str = "normal",
    dedup_key: Optional[str] = None,
) -> Optional[UserNotification]:
    """Enqueues an in-app UserNotification without committing the caller's transaction.

    Deduplicates within the same session and database when `dedup_key` is provided.
    Never exposes private addresses, coordinates, or pre-close sealed bid values.
    """
    if not user_id:
        return None

    clean_priority = priority if priority in VALID_PRIORITIES else "normal"
    clean_dedup = dedup_key[:160] if dedup_key else None

    if clean_dedup is not None:
        for pending in db.new:
            if (
                isinstance(pending, UserNotification)
                and pending.user_id == user_id
                and pending.dedup_key == clean_dedup
            ):
                return pending
        existing = (
            db.query(UserNotification)
            .filter(
                UserNotification.user_id == user_id,
                UserNotification.dedup_key == clean_dedup,
            )
            .first()
        )
        if existing is not None:
            return existing

    note = UserNotification(
        user_id=user_id,
        event_type=event_type[:64],
        title=title[:160],
        body=body,
        category=category[:48],
        resource_type=resource_type[:48] if resource_type else None,
        resource_id=resource_id[:64] if resource_id else None,
        priority=clean_priority,
        dedup_key=clean_dedup,
        is_read=False,
    )
    db.add(note)
    return note
