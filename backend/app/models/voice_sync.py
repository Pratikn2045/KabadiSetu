"""SQLAlchemy ORM model for idempotent offline voice synchronization (Phase 4)."""

from __future__ import annotations

import uuid
from datetime import datetime, timezone
from typing import Optional

from sqlalchemy import (
    CheckConstraint,
    DateTime,
    ForeignKey,
    Index,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.db.session import Base


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _uuid_str() -> str:
    return str(uuid.uuid4())


class CollectorVoiceSyncOp(Base):
    """Tracks synced offline voice/business operations with strict user+client_operation_id idempotency."""

    __tablename__ = "collector_voice_sync_ops"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_uuid_str)
    collector_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    client_operation_id: Mapped[str] = mapped_column(
        String(64), nullable=False
    )
    operation_type: Mapped[str] = mapped_column(String(32), nullable=False)
    language: Mapped[str] = mapped_column(String(10), nullable=False, default="en")
    payload_json: Mapped[str] = mapped_column(Text, nullable=False)
    client_created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )
    sync_status: Mapped[str] = mapped_column(
        String(24), nullable=False, default="synced"
    )
    result_resource_type: Mapped[Optional[str]] = mapped_column(
        String(32), nullable=True
    )
    result_resource_id: Mapped[Optional[str]] = mapped_column(
        String(36), nullable=True
    )
    result_summary: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    synced_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=_utcnow
    )

    __table_args__ = (
        CheckConstraint(
            "operation_type IN ('collection', 'purchase', 'sale', 'expense', 'income')",
            name="ck_collector_voice_sync_ops_valid_type",
        ),
        CheckConstraint(
            "sync_status IN ('synced', 'failed')",
            name="ck_collector_voice_sync_ops_valid_status",
        ),
        UniqueConstraint(
            "collector_user_id",
            "client_operation_id",
            name="uq_voice_sync_ops_user_client_op",
        ),
        Index(
            "ix_collector_voice_sync_ops_user_synced",
            "collector_user_id",
            "synced_at",
        ),
    )
