"""Server-side RBAC protected admin governance, moderation, and rate management APIs."""

from __future__ import annotations

from typing import List, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import or_
from sqlalchemy.orm import Session

from app.core.security import require_roles
from app.db.session import get_db
from app.models.listing import ListingStatus, WasteListing
from app.models.pickup import TransactionRecord
from app.models.pricing import Material
from app.models.user import AuditLog, User, UserRole
from app.schemas.auth import AuditLogOut, UserOut
from app.schemas.listing import WasteListingOut
from app.schemas.pickup import TransactionOut
from app.schemas.valuation import ValuationMaterialOut

router = APIRouter()

ALLOWED_ROLES = {r.value for r in UserRole}


class AdminUserRoleRequest(BaseModel):
    role: str
    reason: Optional[str] = Field(default=None, max_length=500)

    @field_validator("role")
    @classmethod
    def _validate_role(cls, v: str) -> str:
        cleaned = v.strip().lower()
        if cleaned not in ALLOWED_ROLES:
            raise ValueError("Invalid role.")
        return cleaned


class AdminUserStatusRequest(BaseModel):
    is_active: bool


class AdminMaterialCreateRequest(BaseModel):
    id: str = Field(..., min_length=2, max_length=64, pattern=r"^[a-z0-9_]+$")
    name: str = Field(..., min_length=2, max_length=120)
    category_id: str = Field(..., min_length=2, max_length=64)
    recyclable: bool = True


class AdminMaterialUpdateRequest(BaseModel):
    name: Optional[str] = Field(default=None, min_length=2, max_length=120)
    category_id: Optional[str] = Field(default=None, min_length=2, max_length=64)
    recyclable: Optional[bool] = None
    is_active: Optional[bool] = None


class AdminListingModerateRequest(BaseModel):
    status: str
    reason: Optional[str] = Field(default=None, max_length=500)

    @field_validator("status")
    @classmethod
    def _validate_status(cls, v: str) -> str:
        cleaned = v.strip().lower()
        if cleaned not in {ListingStatus.cancelled.value, ListingStatus.open.value}:
            raise ValueError("Moderation status must be 'cancelled' or 'open'.")
        return cleaned


@router.get("/users", response_model=List[UserOut])
def list_users(
    q: Optional[str] = Query(default=None),
    role: Optional[str] = Query(default=None),
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
    _admin: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> List[UserOut]:
    """Lists registered user accounts with search/role filters (admin only)."""
    query = db.query(User)
    if q and q.strip():
        pat = f"%{q.strip()}%"
        query = query.filter(
            or_(
                User.full_name.ilike(pat),
                User.email.ilike(pat),
                User.phone.ilike(pat),
            )
        )
    if role and role.strip():
        query = query.filter(User.role == role.strip().lower())

    users = (
        query.order_by(User.created_at.desc())
        .offset(offset)
        .limit(limit)
        .all()
    )
    return [UserOut.model_validate(u) for u in users]


@router.patch("/users/{user_id}/role", response_model=UserOut)
def update_user_role(
    user_id: str,
    payload: AdminUserRoleRequest,
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> UserOut:
    """Changes a non-admin user's role while blocking admin privilege escalation and self-demotion."""
    user = db.query(User).filter(User.id == user_id).first()
    if user is None:
        raise HTTPException(status_code=404, detail="User account not found.")
    if user.id == admin_user.id and payload.role != UserRole.admin.value:
        raise HTTPException(
            status_code=409,
            detail="Admins cannot demote their own active admin role.",
        )
    if payload.role == UserRole.admin.value and user.role != UserRole.admin.value:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Ordinary role updates cannot escalate an account to admin; use audited admin bootstrap.",
        )

    old_role = user.role
    user.role = payload.role
    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="admin.user_role_updated",
            resource_type="user",
            resource_id=user.id,
            detail=f"old_role={old_role};new_role={user.role};reason={(payload.reason or '').strip()}",
        )
    )
    db.commit()
    db.refresh(user)
    return UserOut.model_validate(user)


@router.patch("/users/{user_id}/status", response_model=UserOut)
def update_user_status(
    user_id: str,
    payload: AdminUserStatusRequest,
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> UserOut:
    """Activates or deactivates a user account (prevents self-deactivation)."""
    user = db.query(User).filter(User.id == user_id).first()
    if user is None:
        raise HTTPException(status_code=404, detail="User account not found.")
    if user.id == admin_user.id and not payload.is_active:
        raise HTTPException(
            status_code=409,
            detail="Admins cannot deactivate their own account.",
        )

    user.is_active = payload.is_active
    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="admin.user_status_updated",
            resource_type="user",
            resource_id=user.id,
            detail=f"is_active={user.is_active}",
        )
    )
    db.commit()
    db.refresh(user)
    return UserOut.model_validate(user)


@router.post("/materials", response_model=ValuationMaterialOut, status_code=status.HTTP_201_CREATED)
def create_material(
    payload: AdminMaterialCreateRequest,
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> ValuationMaterialOut:
    """Creates a canonical material category (admin only)."""
    if db.query(Material).filter(Material.id == payload.id).first() is not None:
        raise HTTPException(status_code=409, detail=f"Material '{payload.id}' already exists.")

    mat = Material(
        id=payload.id,
        name=payload.name.strip(),
        category_id=payload.category_id.strip().lower(),
        recyclable=payload.recyclable,
        is_active=True,
    )
    db.add(mat)
    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="admin.material_created",
            resource_type="material",
            resource_id=mat.id,
        )
    )
    db.commit()
    db.refresh(mat)
    return ValuationMaterialOut(
        id=mat.id,
        name=mat.name,
        category_id=mat.category_id,
        recyclable=mat.recyclable,
        rate_per_kg=None,
    )


@router.patch("/materials/{material_id}", response_model=ValuationMaterialOut)
def update_material(
    material_id: str,
    payload: AdminMaterialUpdateRequest,
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> ValuationMaterialOut:
    """Updates material metadata or active status (admin only)."""
    mat = db.query(Material).filter(Material.id == material_id).first()
    if mat is None:
        raise HTTPException(status_code=404, detail="Material not found.")

    if payload.name is not None:
        mat.name = payload.name.strip()
    if payload.category_id is not None:
        mat.category_id = payload.category_id.strip().lower()
    if payload.recyclable is not None:
        mat.recyclable = payload.recyclable
    if payload.is_active is not None:
        mat.is_active = payload.is_active

    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="admin.material_updated",
            resource_type="material",
            resource_id=mat.id,
            detail=f"is_active={mat.is_active}",
        )
    )
    db.commit()
    db.refresh(mat)
    return ValuationMaterialOut(
        id=mat.id,
        name=mat.name,
        category_id=mat.category_id,
        recyclable=mat.recyclable,
        rate_per_kg=None,
    )


@router.get("/listings", response_model=List[WasteListingOut])
def list_all_listings_admin(
    status_filter: Optional[str] = Query(default=None, alias="status"),
    q: Optional[str] = Query(default=None),
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
    _admin: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> List[WasteListingOut]:
    """Lists all waste listings across platform for moderation (admin only)."""
    query = db.query(WasteListing)
    if status_filter and status_filter.strip():
        query = query.filter(WasteListing.status == status_filter.strip().lower())
    if q and q.strip():
        pat = f"%{q.strip()}%"
        query = query.filter(
            or_(
                WasteListing.title.ilike(pat),
                WasteListing.category.ilike(pat),
                WasteListing.city.ilike(pat),
            )
        )
    rows = (
        query.order_by(WasteListing.created_at.desc())
        .offset(offset)
        .limit(limit)
        .all()
    )
    return [WasteListingOut.model_validate(r) for r in rows]


@router.post("/listings/{listing_id}/moderate", response_model=WasteListingOut)
def moderate_listing(
    listing_id: str,
    payload: AdminListingModerateRequest,
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> WasteListingOut:
    """Cancels or re-opens a waste listing as an admin moderation action."""
    listing = db.query(WasteListing).filter(WasteListing.id == listing_id).first()
    if listing is None:
        raise HTTPException(status_code=404, detail="Waste listing not found.")

    listing.status = payload.status
    if payload.status == ListingStatus.open.value:
        listing.assigned_kabadiwala_id = None

    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="admin.listing_moderated",
            resource_type="waste_listing",
            resource_id=listing.id,
            detail=f"status={listing.status};reason={payload.reason or ''}",
        )
    )
    db.commit()
    db.refresh(listing)
    return WasteListingOut.model_validate(listing)


@router.get("/transactions", response_model=List[TransactionOut])
def list_all_transactions_admin(
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
    _admin: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> List[TransactionOut]:
    """Lists all settled transactions across the platform (admin only)."""
    rows = (
        db.query(TransactionRecord)
        .order_by(TransactionRecord.created_at.desc())
        .offset(offset)
        .limit(limit)
        .all()
    )
    return [TransactionOut.model_validate(r) for r in rows]


@router.get("/audit-logs", response_model=List[AuditLogOut])
def list_audit_logs(
    action: Optional[str] = Query(default=None),
    q: Optional[str] = Query(default=None),
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
    _admin: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> List[AuditLogOut]:
    """Returns filtered security/workflow audit logs (admin role required)."""
    query = db.query(AuditLog)
    if action and action.strip():
        query = query.filter(AuditLog.action.ilike(f"%{action.strip()}%"))
    if q and q.strip():
        pat = f"%{q.strip()}%"
        query = query.filter(
            or_(
                AuditLog.action.ilike(pat),
                AuditLog.resource_type.ilike(pat),
                AuditLog.detail.ilike(pat),
            )
        )
    logs = (
        query.order_by(AuditLog.created_at.desc())
        .offset(offset)
        .limit(limit)
        .all()
    )
    return [AuditLogOut.model_validate(log) for log in logs]
