"""Core configurations and settings for KabadiSetu backend."""

import os
from pathlib import Path
from typing import List

from pydantic import Field, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict
from sqlalchemy.engine import make_url

BACKEND_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_LOCAL_SQLITE_URL = f"sqlite:///{(BACKEND_ROOT / 'kabadisetu.db').as_posix()}"

_PLACEHOLDER_SECRETS = {
    "kabadisetu-dev-secret-key-change-in-production-32bytes",
    "change-this-to-a-super-secret-key-in-production",
    "replace-with-a-secure-random-secret-key-at-least-32-chars",
}
_PLACEHOLDER_DB_PASSWORDS = {
    "your_password",
    "your_secure_password_here",
    "change_password",
}


def normalize_database_url(raw_url: str) -> str:
    """Normalizes postgres:// and postgresql:// URIs to postgresql+psycopg2://."""
    cleaned = (raw_url or "").strip()
    if cleaned.startswith("postgres://"):
        return "postgresql+psycopg2://" + cleaned[len("postgres://") :]
    if cleaned.startswith("postgresql://"):
        return "postgresql+psycopg2://" + cleaned[len("postgresql://") :]
    return cleaned


def _resolve_default_database_url() -> str:
    """Uses explicit DATABASE_URL if set; otherwise local SQLite file for zero-setup persistence."""
    env_url = os.getenv("DATABASE_URL", "").strip()
    if env_url:
        return normalize_database_url(env_url)
    return DEFAULT_LOCAL_SQLITE_URL


class Settings(BaseSettings):
    """Application settings and environment configurations via pydantic-settings."""

    model_config = SettingsConfigDict(
        env_file=(".env", "../.env"),
        env_file_encoding="utf-8",
        case_sensitive=True,
        extra="ignore",
    )

    PROJECT_NAME: str = "KabadiSetu API"
    APP_NAME: str = "KabadiSetu"
    VERSION: str = "0.2.0"
    API_V1_STR: str = "/api/v1"
    ENVIRONMENT: str = "development"
    DEBUG: bool = True
    SECRET_KEY: str = "kabadisetu-dev-secret-key-change-in-production-32bytes"

    HOST: str = "127.0.0.1"
    PORT: int = 8001

    BACKEND_CORS_ORIGINS: List[str] = [
        "http://localhost",
        "http://localhost:3000",
        "http://127.0.0.1:3000",
        "http://localhost:8080",
        "http://127.0.0.1:8080",
    ]

    # Database (set DATABASE_URL to postgresql+psycopg2://... for PostgreSQL)
    POSTGRES_SERVER: str = "localhost"
    POSTGRES_USER: str = "kabadisetu_user"
    POSTGRES_PASSWORD: str = "change_password"
    POSTGRES_DB: str = "kabadisetu_db"
    POSTGRES_PORT: int = 5432
    DATABASE_URL: str = _resolve_default_database_url()

    # PostgreSQL Connection Pool & Timeout Settings (ignored for SQLite)
    DB_POOL_SIZE: int = Field(default=10, ge=1, le=200)
    DB_MAX_OVERFLOW: int = Field(default=20, ge=0, le=500)
    DB_POOL_TIMEOUT: int = Field(default=30, ge=1, le=300)
    DB_POOL_RECYCLE: int = Field(default=1800, ge=60, le=86400)
    DB_CONNECT_TIMEOUT: int = Field(default=10, ge=1, le=120)
    DB_ECHO: bool = False

    # JWT Authentication
    JWT_ALGORITHM: str = "HS256"
    ACCESS_TOKEN_EXPIRE_MINUTES: int = 30
    REFRESH_TOKEN_EXPIRE_DAYS: int = 7

    # Rate Limiting
    RATE_LIMIT_ENABLED: bool = True
    RATE_LIMIT_PER_MINUTE: int = 60
    AUTH_RATE_LIMIT_PER_MINUTE: int = 120

    # Generative AI (Kabadi AI — server-side credentials only)
    KABADI_AI_PROVIDER: str = "auto"  # auto | openai | gemini
    OPENAI_API_KEY: str = ""
    OPENAI_MODEL: str = "gpt-4o-mini"
    GEMINI_API_KEY: str = ""
    GEMINI_MODEL: str = "gemini-3.5-flash-lite"

    # AI Computer Vision (YOLOv8)
    YOLO_MODEL_PATH: str = "ai_vision/models/best.pt"
    CONFIDENCE_THRESHOLD: float = 0.50
    VISION_MAX_IMAGE_BYTES: int = 10 * 1024 * 1024
    VISION_INFERENCE_TIMEOUT_SECONDS: float = 15.0

    # Configurable Analytics / CO2e Estimate Factor
    CO2E_DEFAULT_FACTOR_KG_PER_KG: float = 0.65
    CO2E_METHODOLOGY_NOTE: str = (
        "Estimated using configurable average CO2e avoidance multiplier "
        "(0.65 kg CO2e saved per kg of verified recycled weight). Does not represent "
        "certified carbon credits."
    )

    # Bounded Active-Trip GPS Retention Policy (Phase B)
    TRIP_GPS_MAX_POINTS_PER_TRIP: int = Field(default=200, ge=10, le=5000)
    TRIP_GPS_RETENTION_HOURS: int = Field(default=24, ge=1, le=720)
    TRIP_APPROACHING_THRESHOLD_KM: float = Field(default=1.5, gt=0.1, le=25.0)

    # Direct Payment Gateway & Digital Receipts (Phase C — secrets stay server-side only)
    PAYMENT_PROVIDER_MODE: str = "sandbox"  # sandbox | razorpay_route
    PAYMENT_SANDBOX_SIGNING_SECRET: str = ""
    RAZORPAY_KEY_ID: str = ""
    RAZORPAY_KEY_SECRET: str = ""
    RAZORPAY_WEBHOOK_SECRET: str = ""
    RAZORPAY_ROUTE_ENABLED: bool = False
    RECEIPT_HMAC_SECRET: str = ""

    @field_validator("DATABASE_URL", mode="before")
    @classmethod
    def _normalize_db_url(cls, value: str) -> str:
        if value is None:
            return ""
        return normalize_database_url(str(value))

    def is_sqlite(self) -> bool:
        return self.DATABASE_URL.strip().lower().startswith("sqlite")

    def redacted_database_url(self) -> str:
        """Returns DATABASE_URL with password masked for safe logging."""
        if not self.DATABASE_URL:
            return ""
        try:
            return make_url(self.DATABASE_URL).render_as_string(hide_password=True)
        except Exception:
            return "<invalid-database-url>"

    @model_validator(mode="after")
    def _enforce_postgres_in_production(self) -> "Settings":
        if self.ENVIRONMENT.strip().lower() == "production":
            db_url = (self.DATABASE_URL or "").strip()
            if not db_url or db_url.lower().startswith("sqlite"):
                raise ValueError(
                    "Production mode cannot fall back to SQLite. "
                    "Configure DATABASE_URL with a valid PostgreSQL connection string."
                )
            try:
                parsed = make_url(db_url)
            except Exception as exc:
                raise ValueError(f"Invalid DATABASE_URL in production: {exc}") from exc
            if not parsed.drivername.startswith("postgresql"):
                raise ValueError(
                    "Production mode requires a PostgreSQL DATABASE_URL."
                )
            if (parsed.password or "").strip() in _PLACEHOLDER_DB_PASSWORDS:
                raise ValueError(
                    "Production mode cannot use a placeholder database password in DATABASE_URL."
                )
            if (
                not self.SECRET_KEY
                or self.SECRET_KEY.strip() in _PLACEHOLDER_SECRETS
                or len(self.SECRET_KEY.strip()) < 32
            ):
                raise ValueError(
                    "Production mode cannot use the development default or short SECRET_KEY. "
                    "Configure a strong SECRET_KEY (>= 32 characters)."
                )
            cleaned_origins = [o.strip() for o in self.BACKEND_CORS_ORIGINS if o.strip()]
            if not cleaned_origins or "*" in cleaned_origins:
                raise ValueError(
                    "Production mode cannot use wildcard '*' or empty BACKEND_CORS_ORIGINS. "
                    "Configure explicit allowed HTTPS frontend origins."
                )
            if self.PAYMENT_PROVIDER_MODE.strip().lower() == "razorpay_route":
                if (
                    not self.RAZORPAY_KEY_ID.strip()
                    or not self.RAZORPAY_KEY_SECRET.strip()
                    or not self.RAZORPAY_WEBHOOK_SECRET.strip()
                    or not self.RAZORPAY_ROUTE_ENABLED
                ):
                    raise ValueError(
                        "Production Razorpay Route mode requires RAZORPAY_KEY_ID, "
                        "RAZORPAY_KEY_SECRET, RAZORPAY_WEBHOOK_SECRET, and RAZORPAY_ROUTE_ENABLED=true."
                    )
        return self


settings = Settings()
