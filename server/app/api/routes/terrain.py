from typing import List, Dict, Any
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, func, cast
from geoalchemy2 import Geography
from app.api.dependencies import get_db
from app.models.terrain import GhatSection, LandslideRecord
from app.models.route import Route

router = APIRouter(tags=["Terrain"])


@router.get("/ghat-sections")
async def list_ghat_sections(db: AsyncSession = Depends(get_db)):
    stmt = select(GhatSection)
    res = await db.execute(stmt)
    ghats = res.scalars().all()
    return [
        {
            "id": str(g.id),
            "name": g.name,
            "region": g.region,
            "elevation_gain_meters": g.elevation_gain_meters,
            "sharp_turn_count": g.sharp_turn_count,
            "poor_visibility_prone": g.poor_visibility_prone,
        }
        for g in ghats
    ]


@router.get("/routes/{route_id}/landslide-risk")
async def get_route_landslide_risk(route_id: UUID, db: AsyncSession = Depends(get_db)):
    """
    Returns landslide susceptibility and intersecting ghat sections along the route.
    Derives risk from actual persisted LandslideRecords and GhatSections.
    Never returns fabricated 'LOW' risk when regional data is absent or unassessed.
    """
    route_stmt = select(Route).where(Route.id == route_id)
    route_res = await db.execute(route_stmt)
    route = route_res.scalar_one_or_none()
    if not route:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Route not found")

    # 1. Query intersecting GhatSections within 50.0 meters (WGS-84 Geography meters)
    ghat_stmt = select(GhatSection).where(
        func.ST_DWithin(
            cast(GhatSection.geometry, Geography),
            cast(route.route_geometry, Geography),
            50.0
        )
    )
    ghat_res = await db.execute(ghat_stmt)
    matched_ghats = ghat_res.scalars().all()

    # 2. Query intersecting LandslideRecords within 200.0 meters
    ls_stmt = select(LandslideRecord).where(
        func.ST_DWithin(
            cast(LandslideRecord.location, Geography),
            cast(route.route_geometry, Geography),
            200.0
        )
    )
    ls_res = await db.execute(ls_stmt)
    matched_landslides = ls_res.scalars().all()

    # 3. Check regional database coverage
    total_ghats_count = (await db.execute(select(func.count(GhatSection.id)))).scalar() or 0

    # 4. Evaluate evidence: strictly based on verified corridor and hazard intersections.
    # Proximity (<50km) to a corridor is NOT evidence of regional survey coverage.
    # Without an official regional survey polygon, routes with no intersecting corridor
    # remain UNASSESSED with NO_REGIONAL_COVERAGE; they are never falsely claimed 'LOW' or 'VERIFIED_CLEAR'.
    if total_ghats_count == 0:
        susceptibility = "UNASSESSED"
        data_status = "NO_REGIONAL_COVERAGE"
    elif matched_landslides:
        has_high_severity = any(
            (ls.severity or "").upper() in ["HIGH", "CRITICAL"] for ls in matched_landslides
        )
        susceptibility = "HIGH" if has_high_severity else "MEDIUM"
        data_status = "RECORDED_HAZARDS"
    elif matched_ghats:
        # Route intersects documented surveyed mountain pass corridor
        susceptibility = "MODERATE"
        data_status = "GHAT_SECTION_PRESENT"
    else:
        # Route does not intersect any documented mountain pass corridor or hazard records.
        # Truthful reporting: without verified survey polygon coverage, terrain risk is UNASSESSED.
        susceptibility = "UNASSESSED"
        data_status = "NO_REGIONAL_COVERAGE"

    affected_sections = [
        {
            "ghat_id": str(g.id),
            "name": g.name,
            "region": g.region,
            "elevation_gain_meters": g.elevation_gain_meters,
            "sharp_turn_count": g.sharp_turn_count,
            "poor_visibility_prone": g.poor_visibility_prone,
            "source": g.source,
        }
        for g in matched_ghats
    ]

    return {
        "route_id": str(route_id),
        "has_ghat_sections": len(matched_ghats) > 0,
        "landslide_susceptibility": susceptibility,
        "affected_sections": affected_sections,
        "landslide_events_recorded": len(matched_landslides),
        "data_status": data_status,
    }
