"""KabadiSetu Backend Application Entrypoint.

FastAPI application providing health checks, modular API routing,
and integration layers for computer vision and generative AI.
"""

from datetime import datetime, timezone
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from app.core.config import settings
from app.api.v1.router import api_router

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
)

# Configure Cross-Origin Resource Sharing (CORS)
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.BACKEND_CORS_ORIGINS if settings.BACKEND_CORS_ORIGINS else ["*"],
    allow_credentials=True,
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
async def health_check():
    """Health check endpoint to verify backend service availability.

    Returns:
        JSON response with operational status, service name, version, and timestamp.
    """
    return {
        "status": "healthy",
        "message": "KabadiSetu backend is running",
        "service": settings.PROJECT_NAME,
        "version": settings.VERSION,
        "environment": settings.ENVIRONMENT,
        "timestamp": datetime.now(timezone.utc).isoformat(),
    }

