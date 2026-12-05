"""Health check endpoint for API v1."""

from datetime import datetime, timezone
from fastapi import APIRouter
from app.core.config import settings

router = APIRouter()


@router.get("", summary="API v1 Health Status")
async def get_v1_health():
    """Returns the operational status of the API v1 layer."""
    return {
        "status": "online",
        "api_version": "v1",
        "service": settings.APP_NAME,
        "timestamp": datetime.now(timezone.utc).isoformat(),
    }

