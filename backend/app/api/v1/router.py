"""Centralized API Router aggregating all v1 sub-routes."""

from fastapi import APIRouter
from app.api.v1.endpoints import health, waste, kabadi_ai

api_router = APIRouter()

api_router.include_router(health.router, prefix="/health", tags=["Health"])
api_router.include_router(waste.router, prefix="/waste", tags=["Waste Identification"])
api_router.include_router(kabadi_ai.router, prefix="/kabadi-ai", tags=["Kabadi AI"])

