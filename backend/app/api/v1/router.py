"""Centralized API Router aggregating all v1 sub-routes."""

from fastapi import APIRouter
from app.api.v1.endpoints import (
    admin,
    analytics,
    auctions,
    auth,
    collector_business,
    collector_pooling,
    disputes,
    health,
    kabadi_ai,
    listings,
    locations,
    matching,
    negotiation,
    notifications,
    offers,
    payments,
    pickups,
    receipts,
    recyclers,
    routes,
    scrap_dna,
    trips,
    valuation,
    vision,
    waste,
    worker_welfare,
)

api_router = APIRouter()

api_router.include_router(auth.router, prefix="/auth", tags=["Authentication & RBAC"])
api_router.include_router(admin.router, prefix="/admin", tags=["Admin & Governance"])
api_router.include_router(analytics.router, prefix="/analytics", tags=["Analytics"])
api_router.include_router(listings.router, prefix="/listings", tags=["Waste Listings"])
api_router.include_router(matching.router, prefix="/matching", tags=["Recycler Matching"])
api_router.include_router(offers.router, prefix="/offers", tags=["Kabadiwala Offers"])
api_router.include_router(pickups.router, prefix="/pickups", tags=["Pickups & Transactions"])
api_router.include_router(recyclers.router, prefix="/recyclers", tags=["Recyclers & Batches"])
api_router.include_router(scrap_dna.router, prefix="/scrap-dna", tags=["ScrapDNA Traceability"])
api_router.include_router(valuation.router, prefix="/valuation", tags=["Market Pricing & Valuation"])
api_router.include_router(negotiation.router, prefix="/negotiation", tags=["Smart Negotiation & Net Return"])
api_router.include_router(health.router, prefix="/health", tags=["Health"])
api_router.include_router(waste.router, prefix="/waste", tags=["Waste Identification"])
api_router.include_router(vision.router, prefix="/vision", tags=["AI Vision Detection"])
api_router.include_router(kabadi_ai.router, prefix="/kabadi-ai", tags=["Kabadi AI"])
api_router.include_router(
    collector_business.router,
    prefix="/collector/business",
    tags=["Collector Business Management"],
)
api_router.include_router(
    collector_pooling.router,
    prefix="/collector/pooling",
    tags=["Collector Collective Pooling"],
)
api_router.include_router(
    auctions.router,
    prefix="/auctions",
    tags=["Scrap Auctions"],
)
api_router.include_router(
    worker_welfare.router,
    prefix="/worker-welfare",
    tags=["Worker Training, Safety & Welfare Support"],
)
api_router.include_router(
    locations.router,
    prefix="/locations",
    tags=["Saved Locations"],
)
api_router.include_router(
    notifications.router,
    prefix="/notifications",
    tags=["Notifications"],
)
api_router.include_router(
    routes.router,
    prefix="/routes",
    tags=["Collector Route Optimization"],
)
api_router.include_router(
    trips.router,
    prefix="/trips",
    tags=["Active Trip GPS Tracking"],
)
api_router.include_router(
    payments.router,
    prefix="/payments",
    tags=["Direct Payments & Settlement"],
)
api_router.include_router(
    receipts.router,
    prefix="/receipts",
    tags=["Digital Receipts"],
)
api_router.include_router(
    disputes.router,
    prefix="/disputes",
    tags=["Complaint & Dispute Centre"],
)

