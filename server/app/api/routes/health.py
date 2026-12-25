import logging
from typing import Dict, Any, Optional
from fastapi import APIRouter, Depends
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import text
from app.api.dependencies import get_db

logger = logging.getLogger(__name__)

router = APIRouter(tags=["Health"])


@router.get("/health")
async def health_check(db: AsyncSession = Depends(get_db)) -> Dict[str, Any]:
    """
    Component-level health check endpoint.
    Performs safe, read-only diagnostic checks for core database connectivity
    and PostGIS spatial extension availability.
    """
    db_status = "unreachable"
    postgis_status = "unreachable"
    postgis_version: Optional[str] = None

    # 1. Database connectivity check
    try:
        result = await db.execute(text("SELECT 1"))
        if result.scalar() == 1:
            db_status = "connected"
    except Exception as e:
        logger.error("Health check database connectivity failure: %s", str(e))
        db_status = "unreachable"

    # 2. PostGIS spatial extension check (only if database is reachable)
    if db_status == "connected":
        try:
            gis_res = await db.execute(text("SELECT PostGIS_Version()"))
            version_str = gis_res.scalar()
            if version_str:
                postgis_status = "available"
                postgis_version = str(version_str)
            else:
                postgis_status = "unavailable"
        except Exception as e:
            logger.warning("Health check PostGIS extension verification failed: %s", str(e))
            postgis_status = "unavailable"

    is_healthy = (db_status == "connected" and postgis_status == "available")

    return {
        "status": "healthy" if is_healthy else "degraded",
        "database": db_status,
        "postgis": postgis_status,
        "postgis_version": postgis_version,
        "service": "OptiRoad API",
        "dependencies": {
            "database": {"status": db_status, "details": "PostgreSQL connection established" if db_status == "connected" else "unreachable"},
            "postgis": {"status": postgis_status, "details": "PostGIS spatial extension active" if postgis_status == "available" else "unavailable", "version": postgis_version}
        }
    }


@router.get("/api/health")
async def api_health_check(db: AsyncSession = Depends(get_db)) -> Dict[str, Any]:
    return await health_check(db)

