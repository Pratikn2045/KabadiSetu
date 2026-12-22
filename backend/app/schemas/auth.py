"""Pydantic schemas for authentication, JWT tokens, and user profiles."""

from __future__ import annotations

from datetime import datetime
from typing import Optional

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

SELF_REGISTER_ROLES = {"household", "kabadiwala", "recycler"}


def normalize_email(value: Optional[str]) -> Optional[str]:
    if value is None:
        return None
    cleaned = value.strip().lower()
    return cleaned or None


def normalize_phone(value: Optional[str]) -> Optional[str]:
    if value is None:
        return None
    cleaned = "".join(ch for ch in value.strip() if ch.isdigit() or ch == "+")
    return cleaned or None


class RegisterRequest(BaseModel):
    """Payload for registering a new household, kabadiwala, or recycler user."""

    full_name: str = Field(..., min_length=2, max_length=120)
    email: Optional[str] = Field(default=None, max_length=255)
    phone: Optional[str] = Field(default=None, max_length=32)
    password: str = Field(..., min_length=8, max_length=128)
    role: str = Field(default="household")
    city: Optional[str] = Field(default=None, max_length=100)
    area: Optional[str] = Field(default=None, max_length=120)

    @field_validator("full_name")
    @classmethod
    def _clean_full_name(cls, v: str) -> str:
        cleaned = v.strip()
        if len(cleaned) < 2:
            raise ValueError("Full name must be at least 2 characters.")
        return cleaned

    @field_validator("email")
    @classmethod
    def _validate_email(cls, v: Optional[str]) -> Optional[str]:
        cleaned = normalize_email(v)
        if cleaned is not None and ("@" not in cleaned or "." not in cleaned.split("@")[-1]):
            raise ValueError("Please enter a valid email address.")
        return cleaned

    @field_validator("phone")
    @classmethod
    def _validate_phone(cls, v: Optional[str]) -> Optional[str]:
        cleaned = normalize_phone(v)
        if cleaned is not None:
            digits = cleaned.lstrip("+")
            if not digits.isdigit() or not (8 <= len(digits) <= 15):
                raise ValueError("Phone number must contain 8 to 15 digits.")
        return cleaned

    @field_validator("role")
    @classmethod
    def _validate_role(cls, v: str) -> str:
        cleaned = v.strip().lower()
        if cleaned == "citizen":
            cleaned = "household"
        if cleaned == "admin":
            raise ValueError("Admin accounts cannot be self-registered.")
        if cleaned not in SELF_REGISTER_ROLES:
            raise ValueError(
                "Invalid role. Allowed self-registration roles: household, kabadiwala, recycler."
            )
        return cleaned

    @field_validator("city", "area")
    @classmethod
    def _clean_location(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return None
        cleaned = v.strip()
        return cleaned or None

    @model_validator(mode="after")
    def _require_email_or_phone(self) -> "RegisterRequest":
        if not self.email and not self.phone:
            raise ValueError("Either email or phone number is required.")
        return self


class LoginRequest(BaseModel):
    """Credentials payload supporting login via email or phone."""

    identifier: str = Field(..., min_length=3, max_length=255)
    password: str = Field(..., min_length=1, max_length=128)

    @field_validator("identifier")
    @classmethod
    def _clean_identifier(cls, v: str) -> str:
        cleaned = v.strip()
        if not cleaned:
            raise ValueError("Email or phone is required.")
        return cleaned


class RefreshRequest(BaseModel):
    """Refresh token rotation request."""

    refresh_token: str = Field(..., min_length=10)


class LogoutRequest(BaseModel):
    """Logout request revoking the supplied refresh token."""

    refresh_token: Optional[str] = Field(default=None)


class ProfileUpdateRequest(BaseModel):
    """Editable profile fields for the authenticated user."""

    full_name: Optional[str] = Field(default=None, min_length=2, max_length=120)
    phone: Optional[str] = Field(default=None, max_length=32)
    city: Optional[str] = Field(default=None, max_length=100)
    area: Optional[str] = Field(default=None, max_length=120)

    @field_validator("full_name")
    @classmethod
    def _clean_full_name(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return None
        cleaned = v.strip()
        if len(cleaned) < 2:
            raise ValueError("Full name must be at least 2 characters.")
        return cleaned

    @field_validator("phone")
    @classmethod
    def _validate_phone(cls, v: Optional[str]) -> Optional[str]:
        cleaned = normalize_phone(v)
        if cleaned is not None:
            digits = cleaned.lstrip("+")
            if not digits.isdigit() or not (8 <= len(digits) <= 15):
                raise ValueError("Phone number must contain 8 to 15 digits.")
        return cleaned

    @field_validator("city", "area")
    @classmethod
    def _clean_location(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return None
        cleaned = v.strip()
        return cleaned or None


class UserOut(BaseModel):
    """Serialized public/authenticated user profile (never exposes password_hash)."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    email: Optional[str] = None
    phone: Optional[str] = None
    full_name: str
    role: str
    city: Optional[str] = None
    area: Optional[str] = None
    is_active: bool
    is_verified: bool
    created_at: datetime
    updated_at: datetime


class AuthTokenResponse(BaseModel):
    """Issued JWT token pair along with user profile."""

    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: int
    user: UserOut


class MessageResponse(BaseModel):
    """Generic status message response."""

    message: str


class AuditLogOut(BaseModel):
    """Serialized audit log record for admin endpoints."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    actor_user_id: Optional[str] = None
    action: str
    resource_type: str
    resource_id: Optional[str] = None
    detail: Optional[str] = None
    created_at: datetime
