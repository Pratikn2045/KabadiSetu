"""KabadiSetu Backend Application Entrypoint.

FastAPI application providing health checks, modular API routing,
and integration layers for computer vision and generative AI.
"""

from contextlib import asynccontextmanager
from datetime import datetime, timezone
import logging

from fastapi import Depends, FastAPI, HTTPException, status
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy import text
from sqlalchemy.orm import Session

from app.core.config import settings
from app.api.v1.router import api_router
from app.db import session as db_session
from app.db.session import get_db, get_pool_status

logger = logging.getLogger("kabadisetu.startup")


def _probe_database(conn) -> dict:
    conn.execute(text("SELECT 1"))
    revision = None
    try:
        row = conn.execute(text("SELECT version_num FROM alembic_version LIMIT 1")).first()
        if row:
            revision = str(row[0])
    except Exception:
        revision = None
    dialect = conn.dialect.name if getattr(conn, "dialect", None) else "unknown"
    pool_info = get_pool_status(conn.engine)
    return {
        "connected": True,
        "dialect": dialect,
        "migration_revision": revision,
        "pool": pool_info,
    }


@asynccontextmanager
async def lifespan(_app: FastAPI):
    with db_session.engine.connect() as conn:
        db_info = _probe_database(conn)
    if (
        settings.ENVIRONMENT.strip().lower() == "production"
        and not db_info.get("migration_revision")
    ):
        logger.warning(
            "Database connected in production without an applied alembic_version revision."
        )
    logger.info(
        "Database verified at startup: dialect=%s revision=%s pool=%s",
        db_info["dialect"],
        db_info["migration_revision"],
        db_info["pool"].get("pool_class"),
    )
    try:
        yield
    finally:
        db_session.engine.dispose()
        logger.info("Database engine pool disposed cleanly on shutdown.")


# Initialize FastAPI application instance
app = FastAPI(
    title=settings.PROJECT_NAME,
    version=settings.VERSION,
    description=(
        "Backend REST API for KabadiSetu – AI-Powered Smart Waste Identification "
        "and Recycling Management System."
    ),
    openapi_url=f"{settings.API_V1_STR}/openapi.json",
    docs_url="/docs",
    redoc_url="/redoc",
    lifespan=lifespan,
)

# Configure Cross-Origin Resource Sharing (CORS)
# Localhost regex is enabled in non-production dev environments for dynamic Flutter Web ports.
is_production = settings.ENVIRONMENT.strip().lower() == "production"
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.BACKEND_CORS_ORIGINS if settings.BACKEND_CORS_ORIGINS else [],
    allow_origin_regex=None if is_production else r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$",
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Include modular API v1 router
app.include_router(api_router, prefix=settings.API_V1_STR)


@app.get("/", summary="Root API Welcome", tags=["General"])
async def root():
    """Root endpoint welcoming developers and linking to API documentation."""
    return {
        "message": "Welcome to KabadiSetu Backend API",
        "service": settings.APP_NAME,
        "version": settings.VERSION,
        "environment": settings.ENVIRONMENT,
        "documentation": "/docs",
        "health_check": "/health",
        "api_v1_prefix": settings.API_V1_STR,
    }


@app.get("/health", summary="Backend Health Check", tags=["Health"])
async def health_check(db: Session = Depends(get_db)):
    """Verifies application and live database connectivity without concealing DB failures."""
    try:
        conn = db.connection()
        db_info = _probe_database(conn)
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=f"Database health check failed: {exc}",
        ) from exc

    return {
        "status": "healthy",
        "message": "KabadiSetu backend is running",
        "service": settings.PROJECT_NAME,
        "version": settings.VERSION,
        "environment": settings.ENVIRONMENT,
        "database": db_info,
        "timestamp": datetime.now(timezone.utc).isoformat(),
    }

