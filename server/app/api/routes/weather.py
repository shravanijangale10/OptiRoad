from typing import List
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, desc
from geoalchemy2.shape import to_shape
from shapely.geometry import Point
from app.api.dependencies import get_db
from app.schemas.weather import WeatherResponse
from app.models.route import Route
from app.models.route_analysis import RouteAnalysis
from app.models.weather import WeatherRecord
from app.services.routing_service import RoutingService
from app.integrations.weather.weather_client import WeatherClient, WeatherClientException, classify_visibility

router = APIRouter(tags=["Weather"])
weather_client = WeatherClient()


@router.get("/weather", response_model=WeatherResponse)
async def get_current_weather(
    lat: float = Query(..., ge=-90.0, le=90.0),
    lng: float = Query(..., ge=-180.0, le=180.0),
):
    """
    Fetches real-time weather observations from Open-Meteo for the specified coordinates.
    Never returns fabricated or hardcoded weather conditions.
    """
    try:
        data = await weather_client.get_current_weather(lat=lat, lng=lng)
        return WeatherResponse(**data)
    except WeatherClientException as e:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=f"Weather service unavailable: {str(e)}",
        )


@router.get("/routes/{route_id}/weather", response_model=List[WeatherResponse])
async def get_route_weather(route_id: UUID, db: AsyncSession = Depends(get_db)):
    """
    Returns weather observations mapped to the route.
    Queries persisted WeatherRecords for the route's latest analysis, or samples
    live weather at route waypoints if no historical analysis records exist.
    """
    route_stmt = select(Route).where(Route.id == route_id)
    route_res = await db.execute(route_stmt)
    route = route_res.scalar_one_or_none()
    if not route:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Route not found")

    # 1. Check for persisted weather records from the latest analysis
    latest_analysis_stmt = (
        select(RouteAnalysis)
        .where(RouteAnalysis.route_id == route_id)
        .order_by(desc(RouteAnalysis.analyzed_at))
        .limit(1)
    )
    analysis_res = await db.execute(latest_analysis_stmt)
    latest_analysis = analysis_res.scalar_one_or_none()

    if latest_analysis:
        records_stmt = (
            select(WeatherRecord)
            .where(WeatherRecord.analysis_id == latest_analysis.id)
            .order_by(WeatherRecord.recorded_at)
        )
        records_res = await db.execute(records_stmt)
        records = records_res.scalars().all()
        if records:
            results = []
            for r in records:
                pt = to_shape(r.location)
                vis_info = classify_visibility(r.visibility_meters)
                results.append(
                    WeatherResponse(
                        latitude=float(pt.y) if isinstance(pt, Point) else 0.0,
                        longitude=float(pt.x) if isinstance(pt, Point) else 0.0,
                        temperature_c=r.temperature_c,
                        condition=r.condition,
                        visibility_meters=r.visibility_meters,
                        precipitation_mm=r.precipitation_mm,
                        wind_speed_kmh=r.wind_speed_kmh,
                        visibility_level=vis_info["level"],
                        visibility_warning=vis_info["warning"],
                        recorded_at=r.recorded_at,
                    )
                )
            return results

    # 2. If no persisted records exist, fetch live weather at route origin
    orig_lat, orig_lng = RoutingService.extract_point_coordinates(route.origin_point)
    try:
        live_data = await weather_client.get_current_weather(lat=orig_lat, lng=orig_lng)
        return [WeatherResponse(**live_data)]
    except WeatherClientException:
        # Return empty list rather than fake or fabricated observations
        return []

