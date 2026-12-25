from typing import List
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, desc
from geoalchemy2.shape import to_shape
from shapely.geometry import Point
from app.api.dependencies import get_db
from app.schemas.alert import SafetyAlertResponse
from app.models.route import Route
from app.models.route_analysis import RouteAnalysis, RouteSection
from app.models.alert import SafetyAlert

router = APIRouter(tags=["Alerts"])


@router.get("/routes/{route_id}/alerts", response_model=List[SafetyAlertResponse])
async def get_route_alerts(route_id: UUID, db: AsyncSession = Depends(get_db)):
    route_stmt = select(Route).where(Route.id == route_id)
    route_res = await db.execute(route_stmt)
    route = route_res.scalar_one_or_none()
    if not route:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Route not found")

    # Filter strictly by the latest analysis to avoid historical alert leakage across re-runs
    latest_analysis_stmt = (
        select(RouteAnalysis)
        .where(RouteAnalysis.route_id == route_id)
        .order_by(desc(RouteAnalysis.analyzed_at))
        .limit(1)
    )
    analysis_res = await db.execute(latest_analysis_stmt)
    latest_analysis = analysis_res.scalar_one_or_none()
    if not latest_analysis:
        return []

    stmt = (
        select(SafetyAlert)
        .join(RouteSection, SafetyAlert.section_id == RouteSection.id)
        .where(RouteSection.analysis_id == latest_analysis.id)
        .order_by(RouteSection.section_index, SafetyAlert.created_at)
    )
    res = await db.execute(stmt)
    alerts = res.scalars().all()

    items = []
    for a in alerts:
        pt = to_shape(a.location) if a.location else None
        lat = float(pt.y) if isinstance(pt, Point) else None
        lng = float(pt.x) if isinstance(pt, Point) else None
        items.append(
            SafetyAlertResponse(
                id=a.id,
                section_id=a.section_id,
                alert_type=a.alert_type,
                severity=a.severity,
                message=a.message,
                latitude=lat,
                longitude=lng,
                created_at=a.created_at,
            )
        )
    return items
