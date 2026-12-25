"""Pydantic schemas for Smart Notification Centre."""

from __future__ import annotations

from datetime import datetime
from typing import List, Optional

from pydantic import BaseModel, ConfigDict


class UserNotificationOut(BaseModel):
    """Serialized notification returned strictly to its owner."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    user_id: str
    event_type: str
    title: str
    body: str
    category: str
    resource_type: Optional[str] = None
    resource_id: Optional[str] = None
    priority: str
    is_read: bool
    read_at: Optional[datetime] = None
    created_at: datetime


class NotificationListResponse(BaseModel):
    """Paginated notifications list with unread count."""

    items: List[UserNotificationOut]
    unread_count: int
    total: int


class UnreadCountResponse(BaseModel):
    """Unread notification counter response."""

    unread_count: int


class MarkAllReadResponse(BaseModel):
    """Bulk mark-all-read confirmation response."""

    marked_count: int
    unread_count: int
