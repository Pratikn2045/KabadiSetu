"""Pydantic schemas for authentication, JWT tokens, and user profiles."""

from __future__ import annotations

from datetime import datetime
from typing import Optional

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

from app.core.security import validate_password_policy

SELF_REGISTER_ROLES = {"household", "kabadiwala", "recycler"}
ALLOWED_COLLECTOR_SUBTYPES = {
    "independent_collector",
    "door_to_door",
    "waste_picker",
    "scrap_aggregator",
    "sorting_worker",
    "other",
}
ALLOWED_LANGUAGES = {"en", "hi", "mr"}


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
    password: str = Field(..., min_length=15, max_length=128)
    role: str = Field(default="household")
    collector_subtype: Optional[str] = Field(default=None, max_length=40)
    city: Optional[str] = Field(default=None, max_length=100)
    area: Optional[str] = Field(default=None, max_length=120)

    @field_validator("password")
    @classmethod
    def _validate_passphrase(cls, v: str) -> str:
        return validate_password_policy(v)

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

    @field_validator("collector_subtype")
    @classmethod
    def _validate_subtype(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return None
        cleaned = v.strip().lower()
        if not cleaned:
            return None
        if cleaned not in ALLOWED_COLLECTOR_SUBTYPES:
            raise ValueError("Invalid collector subtype.")
        return cleaned

    @model_validator(mode="after")
    def _validate_collector_fields(self) -> "RegisterRequest":
        if not self.email and not self.phone:
            raise ValueError("Either email or phone number is required.")
        if self.role != "kabadiwala":
            self.collector_subtype = None
        return self


class LoginRequest(BaseModel):
    """Credentials payload supporting login via email or phone (role never accepted from client)."""

    identifier: str = Field(..., min_length=3, max_length=255)
    password: str = Field(..., min_length=1, max_length=128)
    mfa_code: Optional[str] = Field(default=None, max_length=16)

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
    pickup_address: Optional[str] = Field(default=None, max_length=400)
    pickup_preferences: Optional[str] = Field(default=None, max_length=400)
    preferred_language: Optional[str] = Field(default=None, max_length=8)
    notifications_enabled: Optional[bool] = None
    collector_subtype: Optional[str] = Field(default=None, max_length=40)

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

    @field_validator("city", "area", "pickup_address", "pickup_preferences")
    @classmethod
    def _clean_location(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return None
        cleaned = v.strip()
        return cleaned or None

    @field_validator("preferred_language")
    @classmethod
    def _validate_lang(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return None
        cleaned = v.strip().lower()
        if cleaned not in ALLOWED_LANGUAGES:
            raise ValueError("preferred_language must be one of: en, hi, mr.")
        return cleaned

    @field_validator("collector_subtype")
    @classmethod
    def _validate_profile_subtype(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return None
        cleaned = v.strip().lower()
        if not cleaned:
            return None
        if cleaned not in ALLOWED_COLLECTOR_SUBTYPES:
            raise ValueError("Invalid collector subtype.")
        return cleaned


class ChangePasswordRequest(BaseModel):
    """Authenticated password/passphrase upgrade request."""

    current_password: str = Field(..., min_length=1, max_length=128)
    new_password: str = Field(..., min_length=15, max_length=128)

    @field_validator("new_password")
    @classmethod
    def _validate_new_passphrase(cls, v: str) -> str:
        return validate_password_policy(v)


class PasswordResetRequest(BaseModel):
    """Initiates an expiring password reset token for an email/phone identifier."""

    identifier: str = Field(..., min_length=3, max_length=255)


class PasswordResetConfirmRequest(BaseModel):
    """Completes a password reset with a valid opaque token and new passphrase."""

    token: str = Field(..., min_length=16, max_length=256)
    new_password: str = Field(..., min_length=15, max_length=128)

    @field_validator("new_password")
    @classmethod
    def _validate_reset_passphrase(cls, v: str) -> str:
        return validate_password_policy(v)


class AdminMfaSetupResponse(BaseModel):
    """Secret & provisioning URI for Admin TOTP enrollment."""

    mfa_enabled: bool
    secret: str
    otpauth_uri: str


class AdminMfaVerifyRequest(BaseModel):
    """Confirms Admin TOTP enrollment with a live 6-digit code."""

    code: str = Field(..., min_length=6, max_length=16)


class UserOut(BaseModel):
    """Serialized public/authenticated user profile (never exposes password_hash or mfa_secret)."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    email: Optional[str] = None
    phone: Optional[str] = None
    full_name: str
    role: str
    city: Optional[str] = None
    area: Optional[str] = None
    pickup_address: Optional[str] = None
    pickup_preferences: Optional[str] = None
    preferred_language: str = "en"
    notifications_enabled: bool = True
    collector_subtype: Optional[str] = None
    is_active: bool
    is_verified: bool
    mfa_enabled: bool = False
    onboarding_completed_at: Optional[datetime] = None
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
