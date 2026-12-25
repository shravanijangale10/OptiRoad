import os
import time
from datetime import datetime, timezone
from typing import Dict, Any, Optional
from dotenv import load_dotenv

# Load environment variables early
load_dotenv()

from fastapi import FastAPI, status
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

from app.core.config import settings
from app.api.routes import (
    routes_router,
    safety_router,
    risk_router,
    hotspots_router,
    weather_router,
    terrain_router,
    road_conditions_router,
    alerts_router,
    admin_router,
    geocoding_router,
    auth_router,
)
from app.api.routes.csv_import import csv_import_router


START_TIME = time.time()

app = FastAPI(
    title="OptiRoad API",
    description="OptiRoad — AI-Based Road Accident Hotspot & Risk Assessment System",
    version="1.0.0",
)

# CORS Middleware
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Static Files for Uploads
from fastapi.staticfiles import StaticFiles
os.makedirs(os.path.join(settings.UPLOAD_DIR, "hazards"), exist_ok=True)
app.mount("/uploads", StaticFiles(directory=settings.UPLOAD_DIR), name="uploads")


class DependencyHealth(BaseModel):
    status: str
    details: Optional[str] = None
    version: Optional[str] = None


class HealthResponse(BaseModel):
    status: str = Field(..., examples=["healthy"])
    service: str = Field(default="safe-route-backend")
    version: str = Field(default="0.1.0")
    timestamp: str = Field(..., examples=["2026-10-19T01:30:00Z"])
    uptime_seconds: float = Field(..., examples=[120.5])
    environment: str = Field(default="development")
    database: Optional[str] = None
    postgis: Optional[str] = None
    postgis_version: Optional[str] = None
    dependencies: Dict[str, DependencyHealth]


def check_db_and_postgis_health() -> tuple[DependencyHealth, DependencyHealth]:
    db_url = settings.DATABASE_URL_SYNC or settings.DATABASE_URL
    if not db_url:
        return (
            DependencyHealth(status="not_configured", details="DATABASE_URL not set"),
            DependencyHealth(status="unavailable", details="DATABASE_URL not set"),
        )

    db_health = DependencyHealth(status="unreachable", details="Connection failed")
    postgis_health = DependencyHealth(status="unavailable", details="Database unreachable")

    try:
        from sqlalchemy import create_engine, text
        sync_url = db_url.replace("+asyncpg", "+psycopg2")
        if sync_url.startswith("postgres://"):
            sync_url = sync_url.replace("postgres://", "postgresql+psycopg2://")
        elif not sync_url.startswith("postgresql+psycopg2://") and sync_url.startswith("postgresql://"):
            sync_url = sync_url.replace("postgresql://", "postgresql+psycopg2://")
        engine = create_engine(sync_url, connect_args={"connect_timeout": 2})
        with engine.connect() as conn:
            conn.execute(text("SELECT 1"))
            db_health = DependencyHealth(status="connected", details="PostgreSQL connection established")
            try:
                gis_res = conn.execute(text("SELECT PostGIS_Version()")).scalar()
                if gis_res:
                    postgis_health = DependencyHealth(status="available", details="PostGIS spatial extension active", version=str(gis_res))
                else:
                    postgis_health = DependencyHealth(status="unavailable", details="PostGIS returned empty version")
            except Exception as gis_err:
                postgis_health = DependencyHealth(status="unavailable", details=str(gis_err))
    except Exception as e:
        db_health = DependencyHealth(status="unreachable", details=str(e))
        postgis_health = DependencyHealth(status="unavailable", details="Database unreachable")

    return db_health, postgis_health


@app.get(
    "/health",
    response_model=HealthResponse,
    tags=["Health"],
    summary="Health Check API",
    description="Returns service health status, uptime, database connectivity, and PostGIS availability."
)
@app.get(
    "/api/health",
    response_model=HealthResponse,
    include_in_schema=False
)
def get_health() -> HealthResponse:
    db_health, postgis_health = check_db_and_postgis_health()
    overall_status = "healthy"
    if db_health.status != "connected" or postgis_health.status != "available":
        overall_status = "degraded"

    return HealthResponse(
        status=overall_status,
        service="safe-route-backend",
        version="0.1.0",
        timestamp=datetime.now(timezone.utc).isoformat(),
        uptime_seconds=round(time.time() - START_TIME, 2),
        environment=os.getenv("ENVIRONMENT", "development"),
        database=db_health.status,
        postgis=postgis_health.status,
        postgis_version=postgis_health.version,
        dependencies={
            "database": db_health,
            "postgis": postgis_health,
        }
    )


@app.get("/", tags=["Root"])
def read_root():
    return {
        "status": "online",
        "service": "FastAPI Server",
        "version": "0.1.0",
        "docs_url": "/docs",
        "health_url": "/health"
    }


# Include all v1 API routers (Frozen 22-endpoint contract + Geocoding proxy)
app.include_router(routes_router, prefix=settings.API_V1_STR)
app.include_router(safety_router, prefix=settings.API_V1_STR)
app.include_router(risk_router, prefix=settings.API_V1_STR)
app.include_router(hotspots_router, prefix=settings.API_V1_STR)
app.include_router(weather_router, prefix=settings.API_V1_STR)
app.include_router(terrain_router, prefix=settings.API_V1_STR)
app.include_router(road_conditions_router, prefix=settings.API_V1_STR)
app.include_router(alerts_router, prefix=settings.API_V1_STR)
app.include_router(admin_router, prefix=settings.API_V1_STR)
app.include_router(geocoding_router, prefix=settings.API_V1_STR)
app.include_router(auth_router, prefix=settings.API_V1_STR)
app.include_router(csv_import_router, prefix=settings.API_V1_STR)