"""Core configurations and settings for KabadiSetu backend."""

import os
from typing import List

try:
    from pydantic_settings import BaseSettings, SettingsConfigDict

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
        VERSION: str = "0.1.0"
        API_V1_STR: str = "/api/v1"
        ENVIRONMENT: str = "development"
        DEBUG: bool = True
        SECRET_KEY: str = "temporary-development-secret-key-change-in-production"

        HOST: str = "127.0.0.1"
        PORT: int = 8000

        BACKEND_CORS_ORIGINS: List[str] = [
            "http://localhost",
            "http://localhost:3000",
            "http://localhost:8080",
            "http://127.0.0.1:3000",
            "*",
        ]

        POSTGRES_SERVER: str = "localhost"
        POSTGRES_USER: str = "kabadisetu_user"
        POSTGRES_PASSWORD: str = "change_password"
        POSTGRES_DB: str = "kabadisetu_db"
        POSTGRES_PORT: int = 5432
        DATABASE_URL: str = (
            "postgresql+psycopg2://kabadisetu_user:change_password@localhost:5432/kabadisetu_db"
        )

        OPENAI_API_KEY: str = ""
        OPENAI_MODEL: str = "gpt-4o-mini"

    settings = Settings()

except ImportError:
    from pydantic import BaseModel

    class Settings(BaseModel):  # type: ignore
        """Fallback application settings using standard pydantic and os.getenv."""

        PROJECT_NAME: str = os.getenv("PROJECT_NAME", "KabadiSetu API")
        APP_NAME: str = os.getenv("APP_NAME", "KabadiSetu")
        VERSION: str = "0.1.0"
        API_V1_STR: str = os.getenv("API_V1_STR", "/api/v1")
        ENVIRONMENT: str = os.getenv("ENVIRONMENT", "development")
        DEBUG: bool = os.getenv("DEBUG", "True").lower() in ("true", "1", "yes")
        SECRET_KEY: str = os.getenv("SECRET_KEY", "temporary-development-secret-key-change-in-production")

        HOST: str = os.getenv("HOST", "127.0.0.1")
        PORT: int = int(os.getenv("PORT", 8000))

        BACKEND_CORS_ORIGINS: List[str] = [
            "http://localhost",
            "http://localhost:3000",
            "http://localhost:8080",
            "http://127.0.0.1:3000",
            "*",
        ]

        POSTGRES_SERVER: str = os.getenv("POSTGRES_SERVER", "localhost")
        POSTGRES_USER: str = os.getenv("POSTGRES_USER", "kabadisetu_user")
        POSTGRES_PASSWORD: str = os.getenv("POSTGRES_PASSWORD", "change_password")
        POSTGRES_DB: str = os.getenv("POSTGRES_DB", "kabadisetu_db")
        POSTGRES_PORT: int = int(os.getenv("POSTGRES_PORT", 5432))
        DATABASE_URL: str = os.getenv(
            "DATABASE_URL",
            "postgresql+psycopg2://kabadisetu_user:change_password@localhost:5432/kabadisetu_db",
        )

        OPENAI_API_KEY: str = os.getenv("OPENAI_API_KEY", "")
        OPENAI_MODEL: str = os.getenv("OPENAI_MODEL", "gpt-4o-mini")

    settings = Settings()
