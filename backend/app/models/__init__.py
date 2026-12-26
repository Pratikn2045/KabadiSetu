"""SQLAlchemy ORM model exports for Alembic metadata discovery."""

from app.db.session import Base
from app.models.auction import (
    AuctionAuditEvent,
    AuctionAward,
    AuctionBid,
    AuctionBidHistory,
    AuctionContributorPayout,
    AuctionSettlementPayment,
    ScrapAuction,
)
from app.models.collector_business import (
    CollectorCashbookEntry,
    CollectorContact,
    CollectorInventoryItem,
    CollectorLedgerEntry,
)
from app.models.collector_pooling import (
    CollectorGroup,
    CollectorGroupMember,
    PoolContribution,
    PoolLifecycleEvent,
    ScrapPool,
)
from app.models.dispute import DisputeCase, DisputeEvent, DisputeEvidence
from app.models.listing import ListingStatus, VisionScan, WasteListing
from app.models.location import SavedLocation
from app.models.notification import UserNotification
from app.models.offer import OfferStatus, PickupOffer
from app.models.payment import (
    DigitalReceipt,
    PaymentGatewayOrder,
    PaymentWebhookEvent,
)
from app.models.pickup import (
    PickupRequest,
    PickupStatus,
    PickupStatusHistory,
    TransactionRecord,
)
from app.models.pricing import MarketPrice, Material
from app.models.recycler import RecyclerBatch, RecyclerProfile
from app.models.route_trip import (
    CollectorRoute,
    CollectorRouteStop,
    CollectorTrip,
    TripLocationPoint,
)
from app.models.scrap_dna import (
    ScrapDnaEvent,
    ScrapDnaEvidence,
    ScrapDnaPassport,
    ScrapDnaProvenanceLink,
)
from app.models.user import AuditLog, RefreshToken, User, UserRole
from app.models.voice_sync import CollectorVoiceSyncOp
from app.models.worker_welfare import (
    GroupInitiativeAttendance,
    GroupWorkerInitiative,
    SafetyChecklistLog,
    SafetyGuide,
    SafetyIncidentReport,
    TrainingCertificate,
    TrainingCourse,
    TrainingEnrollment,
    TrainingLesson,
    WelfareScheme,
    WorkerProfile,
    WorkerSavedScheme,
    WorkerSupportRequest,
)

__all__ = [
    "AuctionAuditEvent",
    "AuctionAward",
    "AuctionBid",
    "AuctionBidHistory",
    "AuctionContributorPayout",
    "AuctionSettlementPayment",
    "AuditLog",
    "Base",
    "CollectorCashbookEntry",
    "CollectorContact",
    "CollectorGroup",
    "CollectorGroupMember",
    "CollectorInventoryItem",
    "CollectorLedgerEntry",
    "CollectorRoute",
    "CollectorRouteStop",
    "CollectorTrip",
    "CollectorVoiceSyncOp",
    "DigitalReceipt",
    "DisputeCase",
    "DisputeEvent",
    "DisputeEvidence",
    "GroupInitiativeAttendance",
    "GroupWorkerInitiative",
    "ListingStatus",
    "MarketPrice",
    "Material",
    "OfferStatus",
    "PaymentGatewayOrder",
    "PaymentWebhookEvent",
    "PickupOffer",
    "PickupRequest",
    "PickupStatus",
    "PickupStatusHistory",
    "PoolContribution",
    "PoolLifecycleEvent",
    "RecyclerBatch",
    "RecyclerProfile",
    "RefreshToken",
    "SafetyChecklistLog",
    "SafetyGuide",
    "SafetyIncidentReport",
    "SavedLocation",
    "ScrapAuction",
    "ScrapDnaEvent",
    "ScrapDnaEvidence",
    "ScrapDnaPassport",
    "ScrapDnaProvenanceLink",
    "ScrapPool",
    "TrainingCertificate",
    "TrainingCourse",
    "TrainingEnrollment",
    "TrainingLesson",
    "TransactionRecord",
    "TripLocationPoint",
    "User",
    "UserNotification",
    "UserRole",
    "VisionScan",
    "WasteListing",
    "WelfareScheme",
    "WorkerProfile",
    "WorkerSavedScheme",
    "WorkerSupportRequest",
]
