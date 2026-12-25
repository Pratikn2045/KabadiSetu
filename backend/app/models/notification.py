"""SQLAlchemy ORM model for persistent role-aware user notifications."""

from __future__ import annotations

import uuid
from datetime import datetime, timezone
from typing import Optional

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    DateTime,
    ForeignKey,
    Index,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.session import Base


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _uuid_str() -> str:
    return str(uuid.uuid4())


class UserNotification(Base):
    """Persistent in-app notification scoped strictly to a target user."""

    __tablename__ = "user_notifications"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    event_type: Mapped[str] = mapped_column(String(64), nullable=False, index=True)
    title: Mapped[str] = mapped_column(String(160), nullable=False)
    body: Mapped[str] = mapped_column(Text, nullable=False)
    category: Mapped[str] = mapped_column(String(48), nullable=False, index=True)
    resource_type: Mapped[Optional[str]] = mapped_column(String(48), nullable=True)
    resource_id: Mapped[Optional[str]] = mapped_column(
        String(64), nullable=True, index=True
    )
    priority: Mapped[str] = mapped_column(String(16), nullable=False, default="normal")
    dedup_key: Mapped[Optional[str]] = mapped_column(String(160), nullable=True)
    is_read: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    read_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow, index=True
    )

    user = relationship("User")

    __table_args__ = (
        CheckConstraint(
            "priority IN ('low', 'normal', 'high')",
            name="ck_user_notifications_priority",
        ),
        Index(
            "ix_user_notifications_user_read_created",
            "user_id",
            "is_read",
            "created_at",
        ),
        UniqueConstraint(
            "user_id",
            "dedup_key",
            name="uq_user_notifications_user_dedup",
        ),
    )
