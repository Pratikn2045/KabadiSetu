"""Health check endpoint for API v1."""

from datetime import datetime, timezone
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import text
from sqlalchemy.orm import Session

from app.core.config import settings
from app.db.session import get_db

router = APIRouter()


@router.get("", summary="API v1 Health Status")
async def get_v1_health(db: Session = Depends(get_db)):
    """Returns the operational status of the API v1 layer and live DB connectivity."""
    try:
        conn = db.connection()
        conn.execute(text("SELECT 1"))
        dialect = conn.dialect.name if getattr(conn, "dialect", None) else "unknown"
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=f"Database health check failed: {exc}",
        ) from exc

    return {
        "status": "online",
        "api_version": "v1",
        "service": settings.APP_NAME,
        "database": {"connected": True, "dialect": dialect},
        "timestamp": datetime.now(timezone.utc).isoformat(),
    }

