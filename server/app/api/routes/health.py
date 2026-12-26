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
    db_status = "unreachable"
    postgis_status = "unreachable"
    postgis_version: Optional[str] = None
    database_info = {}

    try:
        result = await db.execute(text("""
            SELECT
                current_database() AS database_name,
                current_user AS database_user,
                inet_server_addr()::text AS server_address,
                current_schema() AS current_schema,
                current_setting('search_path') AS search_path
        """))

        row = result.mappings().one()
        database_info = dict(row)
        db_status = "connected"

    except Exception as e:
        logger.error("Database diagnostic failed: %s", str(e))
        db_status = "unreachable"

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
            logger.warning("PostGIS check failed: %s", str(e))
            postgis_status = "unavailable"

    is_healthy = (
        db_status == "connected"
        and postgis_status == "available"
    )

    return {
        "status": "healthy" if is_healthy else "degraded",
        "database": db_status,
        "database_info": database_info,
        "postgis": postgis_status,
        "postgis_version": postgis_version,
        "service": "OptiRoad API",
        "dependencies": {
            "database": {
                "status": db_status
            },
            "postgis": {
                "status": postgis_status,
                "version": postgis_version
            }
        }
    }


@router.get("/api/health")
async def api_health_check(
    db: AsyncSession = Depends(get_db)
) -> Dict[str, Any]:
    return await health_check(db)