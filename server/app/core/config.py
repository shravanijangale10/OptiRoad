from typing import List, Union, Any, Optional
from pydantic_settings import BaseSettings
from pydantic import AnyHttpUrl, field_validator
import os


class Settings(BaseSettings):
    PROJECT_NAME: str = "OptiRoad API"
    API_V1_STR: str = "/api/v1"
    DEBUG: bool = True
    PORT: int = 8000
    HOST: str = "0.0.0.0"

    # Database
    DATABASE_URL: str = "postgresql+asyncpg://postgres:postgres@localhost:5434/saferoute_db"
    DATABASE_URL_SYNC: str = "postgresql://postgres:postgres@localhost:5434/saferoute_db"

    # External Integrations
    OSRM_SERVER_URL: str = "http://router.project-osrm.org"
    NOMINATIM_URL: str = "https://nominatim.openstreetmap.org/search"
    NOMINATIM_USER_AGENT: str = "OptiRoad-Backend/1.0 (academic-project)"
    WEATHER_API_KEY: str = "mock_dev_key"

    # CORS
    BACKEND_CORS_ORIGINS: List[str] = ["*"]

    # Phase 4 & 5: Reviewer Authorization, Upload & Rate Limiting
    ENVIRONMENT: str = "development"
    DEV_PLACEHOLDER_KEY: str = "optiroad-reviewer-secret-key-2026"
    REVIEWER_SECRET_KEY: str = ""
    UPLOAD_DIR: str = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "uploads")
    MAX_UPLOAD_SIZE_BYTES: int = 5 * 1024 * 1024  # 5 MB
    RATE_LIMIT_MAX_REQUESTS: int = 5
    RATE_LIMIT_WINDOW_SECONDS: int = 600  # 10 minutes
    RATE_LIMIT_MAX_TRACKED_IPS: int = 10000  # Bounded state capacity
    TRUSTED_PROXIES: List[str] = ["127.0.0.1", "::1"]

    @field_validator("DATABASE_URL", mode="before")
    @classmethod
    def assemble_async_database_url(cls, v: Union[str, None]) -> str:
        if not v or not v.strip():
            return "postgresql+asyncpg://postgres:postgres@localhost:5434/saferoute_db"
        url = v.strip().strip("'\"")
        if url.startswith("DATABASE_URL="):
            url = url[len("DATABASE_URL="):].strip().strip("'\"")
        if url.startswith("postgres://"):
            url = "postgresql+asyncpg://" + url[len("postgres://"):]
        elif url.startswith("postgresql://") and not url.startswith("postgresql+"):
            url = "postgresql+asyncpg://" + url[len("postgresql://"):]
        return url

    @field_validator("DATABASE_URL_SYNC", mode="before")
    @classmethod
    def assemble_sync_database_url(cls, v: Union[str, None]) -> str:
        if v and v.strip():
            url = v.strip().strip("'\"")
            if url.startswith("DATABASE_URL_SYNC="):
                url = url[len("DATABASE_URL_SYNC="):].strip().strip("'\"")
            elif url.startswith("DATABASE_URL="):
                url = url[len("DATABASE_URL="):].strip().strip("'\"")
            if url.startswith("postgres://"):
                return "postgresql://" + url[len("postgres://"):]
            if url.startswith("postgresql+asyncpg://"):
                return "postgresql://" + url[len("postgresql+asyncpg://"):]
            return url
        return ""

    @field_validator("REVIEWER_SECRET_KEY", mode="before")
    @classmethod
    def set_reviewer_secret_key(cls, v: Union[str, None]) -> str:
        if v and v.strip():
            return v.strip()
        return ""

    def model_post_init(self, __context: Any) -> None:
        super().model_post_init(__context)
        if not self.DATABASE_URL_SYNC:
            if self.DATABASE_URL.startswith("postgresql+asyncpg://"):
                self.DATABASE_URL_SYNC = self.DATABASE_URL.replace("postgresql+asyncpg://", "postgresql://")
            else:
                self.DATABASE_URL_SYNC = self.DATABASE_URL

        is_prod = not self.DEBUG or self.ENVIRONMENT.lower() in ("production", "prod")
        key = self.REVIEWER_SECRET_KEY.strip() if self.REVIEWER_SECRET_KEY else ""
        if is_prod:
            if not key:
                raise ValueError("CRITICAL SECURITY ERROR: REVIEWER_SECRET_KEY must be explicitly configured in production via environment variables.")
            if key == self.DEV_PLACEHOLDER_KEY:
                raise ValueError("CRITICAL SECURITY ERROR: REVIEWER_SECRET_KEY cannot use the default development placeholder in production.")
            if len(key) < 16:
                raise ValueError("CRITICAL SECURITY ERROR: REVIEWER_SECRET_KEY must be at least 16 characters in production.")
        else:
            if not key:
                self.REVIEWER_SECRET_KEY = self.DEV_PLACEHOLDER_KEY

    class Config:
        env_file = ".env"
        extra = "ignore"


settings = Settings()
