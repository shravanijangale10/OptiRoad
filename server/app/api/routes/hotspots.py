from typing import List, Optional, Dict
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, func, desc
from geoalchemy2.shape import to_shape
from shapely.geometry import Point
from app.api.dependencies import get_db
from app.schemas.hotspot import HotspotResponse, HotspotStatisticResponse
from app.models.hotspot import Hotspot, HotspotStatistic
from app.models.accident import AccidentType
from app.models.route import Route

router = APIRouter(tags=["Hotspots"])


async def load_hotspot_statistics_map(
    db: AsyncSession, hotspot_ids: List[UUID]
) -> Dict[UUID, List[HotspotStatisticResponse]]:
    if not hotspot_ids:
        return {}
    stat_stmt = (
        select(HotspotStatistic, AccidentType.name)
        .outerjoin(AccidentType, HotspotStatistic.accident_type_id == AccidentType.id)
        .where(HotspotStatistic.hotspot_id.in_(hotspot_ids))
        .order_by(desc(HotspotStatistic.count), HotspotStatistic.id)
    )
    res = await db.execute(stat_stmt)
    mapping: Dict[UUID, List[HotspotStatisticResponse]] = {hid: [] for hid in hotspot_ids}
    for stat, type_name in res.all():
        mapping[stat.hotspot_id].append(
            HotspotStatisticResponse(
                accident_type=type_name or "Unknown",
                count=stat.count,
                percentage=stat.percentage,
            )
        )
    return mapping


@router.get("/hotspots", response_model=List[HotspotResponse])
async def list_hotspots(
    limit: int = Query(50, ge=1, le=200),
    db: AsyncSession = Depends(get_db)
):
    stmt = select(Hotspot).limit(limit)
    res = await db.execute(stmt)
    hotspots = res.scalars().all()
    if not hotspots:
        return []

    stats_map = await load_hotspot_statistics_map(db, [h.id for h in hotspots])
    results = []
    for h in hotspots:
        pt = to_shape(h.center_point)
        results.append(
            HotspotResponse(
                id=h.id,
                latitude=float(pt.y) if isinstance(pt, Point) else 0.0,
                longitude=float(pt.x) if isinstance(pt, Point) else 0.0,
                radius_meters=h.radius_meters,
                risk_level=h.risk_level,
                total_accidents=h.total_accidents,
                identified_at=h.identified_at,
                statistics=stats_map.get(h.id, []),
            )
        )
    return results


@router.get("/hotspots/{hotspot_id}", response_model=HotspotResponse)
async def get_hotspot_detail(hotspot_id: UUID, db: AsyncSession = Depends(get_db)):
    stmt = select(Hotspot).where(Hotspot.id == hotspot_id)
    res = await db.execute(stmt)
    h = res.scalar_one_or_none()
    if not h:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Hotspot not found")
    stats_map = await load_hotspot_statistics_map(db, [h.id])
    pt = to_shape(h.center_point)
    return HotspotResponse(
        id=h.id,
        latitude=float(pt.y) if isinstance(pt, Point) else 0.0,
        longitude=float(pt.x) if isinstance(pt, Point) else 0.0,
        radius_meters=h.radius_meters,
        risk_level=h.risk_level,
        total_accidents=h.total_accidents,
        identified_at=h.identified_at,
        statistics=stats_map.get(h.id, []),
    )


@router.get("/routes/{route_id}/hotspots", response_model=List[HotspotResponse])
async def get_route_hotspots(route_id: UUID, db: AsyncSession = Depends(get_db)):
    route_stmt = select(Route).where(Route.id == route_id)
    route_res = await db.execute(route_stmt)
    route = route_res.scalar_one_or_none()
    if not route:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Route not found")

    stmt = select(Hotspot).where(
        func.ST_DWithin(
            Hotspot.center_point,
            route.route_geometry,
            Hotspot.radius_meters
        )
    )
    res = await db.execute(stmt)
    hotspots = res.scalars().all()
    if not hotspots:
        return []

    stats_map = await load_hotspot_statistics_map(db, [h.id for h in hotspots])
    results = []
    for h in hotspots:
        pt = to_shape(h.center_point)
        results.append(
            HotspotResponse(
                id=h.id,
                latitude=float(pt.y) if isinstance(pt, Point) else 0.0,
                longitude=float(pt.x) if isinstance(pt, Point) else 0.0,
                radius_meters=h.radius_meters,
                risk_level=h.risk_level,
                total_accidents=h.total_accidents,
                identified_at=h.identified_at,
                statistics=stats_map.get(h.id, []),
            )
        )
    return results

