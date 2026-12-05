"""Waste detection and classification endpoints (Phase 2 milestone)."""

from fastapi import APIRouter

router = APIRouter()


@router.get("/categories", summary="List Waste Categories")
async def list_waste_categories():
    """Returns supported waste classification categories."""
    return {
        "categories": [
            {"id": "plastic", "name": "Plastic", "recyclable": True},
            {"id": "paper", "name": "Paper & Cardboard", "recyclable": True},
            {"id": "glass", "name": "Glass", "recyclable": True},
            {"id": "metal", "name": "Metals (Iron, Copper, Aluminum)", "recyclable": True},
            {"id": "ewaste", "name": "Electronic Waste", "recyclable": True},
            {"id": "organic", "name": "Organic / Biodegradable", "recyclable": False},
        ]
    }

