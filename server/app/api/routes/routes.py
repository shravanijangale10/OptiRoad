from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.ext.asyncio import AsyncSession
from app.api.dependencies import get_db
from app.schemas.route import RouteCreateRequest, RouteResponse
from app.schemas.route_analysis import RouteAnalysisResponse
from app.schemas.common import GeoJSONGeometry
from app.services.routing_service import RoutingService
from app.services.route_analysis_service import RouteAnalysisService
from app.integrations.maps.osrm_client import OSRMException
from app.api.routes.weather import weather_client

router = APIRouter(prefix="/routes", tags=["Routes"])
routing_service = RoutingService()
analysis_service = RouteAnalysisService(weather_client=weather_client)

@router.post("", response_model=RouteResponse, status_code=status.HTTP_201_CREATED)
async def create_route(payload: RouteCreateRequest, db: AsyncSession = Depends(get_db)):
    """
    Calculates driving route via OSRM and transactionally persists the Route record.
    Returns route metadata and decoded GeoJSON geometry.
    Sections are NOT created here (they belong to RouteAnalysis in Phase 4).
    """
    try:
        route = await routing_service.create_route(
            db=db,
            origin_lat=payload.origin_lat,
            origin_lng=payload.origin_lng,
            dest_lat=payload.dest_lat,
            dest_lng=payload.dest_lng,
            origin_name=payload.origin_name,
            dest_name=payload.dest_name,
        )
    except OSRMException as e:
        raise HTTPException(status_code=status.HTTP_502_BAD_GATEWAY, detail=str(e))
    except Exception as e:
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail=f"Failed to persist route: {str(e)}")

    coords = RoutingService.extract_geojson_coordinates(route)
    return RouteResponse(
        id=route.id,
        origin_lat=payload.origin_lat,
        origin_lng=payload.origin_lng,
        dest_lat=payload.dest_lat,
        dest_lng=payload.dest_lng,
        origin_name=route.origin_name,
        dest_name=route.destination_name,
        route_geometry=GeoJSONGeometry(type="LineString", coordinates=coords),
        distance_meters=route.distance_meters,
        duration_seconds=route.duration_seconds,
        created_at=route.created_at,
    )


@router.get("/{route_id}", response_model=RouteResponse)
async def get_route(route_id: UUID, db: AsyncSession = Depends(get_db)):
    """
    Retrieves route metadata and geometry.
    Does NOT return sections or risk assessments (strict adherence to Fix #5).
    """
    route = await routing_service.get_route(db, route_id)
    if not route:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Route not found")

    coords = RoutingService.extract_geojson_coordinates(route)
    orig_lat, orig_lng = RoutingService.extract_point_coordinates(route.origin_point)
    dest_lat, dest_lng = RoutingService.extract_point_coordinates(route.destination_point)

    return RouteResponse(
        id=route.id,
        origin_lat=orig_lat,
        origin_lng=orig_lng,
        dest_lat=dest_lat,
        dest_lng=dest_lng,
        origin_name=route.origin_name,
        dest_name=route.destination_name,
        route_geometry=GeoJSONGeometry(type="LineString", coordinates=coords),
        distance_meters=route.distance_meters,
        duration_seconds=route.duration_seconds,
        created_at=route.created_at,
    )


@router.post("/{route_id}/analyze", response_model=RouteAnalysisResponse, status_code=status.HTTP_202_ACCEPTED)
async def analyze_route(route_id: UUID, db: AsyncSession = Depends(get_db)):
    """
    Triggers the 6-step analysis pipeline for the route.
    Creates versioned RouteAnalysis and divides route into geodesic RouteSections.
    """
    try:
        analysis = await analysis_service.run_analysis(db, route_id)
        return RouteAnalysisResponse.model_validate(analysis)
    except ValueError as e:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(e))
    except Exception as e:
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail=f"Analysis pipeline failed: {str(e)}")
