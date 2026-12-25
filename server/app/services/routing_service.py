from typing import Optional, Dict, Any, List, Tuple
from uuid import UUID
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select
from geoalchemy2.shape import to_shape
from shapely.geometry import Point, LineString
from app.models.route import Route
from app.integrations.maps.osrm_client import OSRMClient, OSRMException


class RoutingService:
    def __init__(self, osrm_client: Optional[OSRMClient] = None):
        self.osrm_client = osrm_client or OSRMClient()

    async def create_route(
        self,
        db: AsyncSession,
        origin_lat: float,
        origin_lng: float,
        dest_lat: float,
        dest_lng: float,
        origin_name: Optional[str] = "Origin",
        dest_name: Optional[str] = "Destination",
    ) -> Route:
        """
        Calculates driving route via OSRM and transactionally persists Route record.
        Does NOT generate RouteSections (sections belong to RouteAnalysis in Phase 4).
        """
        # 1. Fetch real route from OSRM
        osrm_data = await self.osrm_client.get_driving_route(
            origin_lat=origin_lat,
            origin_lng=origin_lng,
            dest_lat=dest_lat,
            dest_lng=dest_lng,
        )

        coordinates = osrm_data["coordinates"]  # [[lng, lat], ...]
        distance_meters = osrm_data["distance_meters"]
        duration_seconds = osrm_data["duration_seconds"]

        # 2. Build PostGIS WKT formats
        origin_wkt = f"SRID=4326;POINT({origin_lng} {origin_lat})"
        dest_wkt = f"SRID=4326;POINT({dest_lng} {dest_lat})"
        
        linestring_coords = ", ".join(f"{coord[0]} {coord[1]}" for coord in coordinates)
        route_wkt = f"SRID=4326;LINESTRING({linestring_coords})"

        # 3. Create Route record
        new_route = Route(
            origin_point=origin_wkt,
            destination_point=dest_wkt,
            origin_name=origin_name,
            destination_name=dest_name,
            route_geometry=route_wkt,
            distance_meters=distance_meters,
            duration_seconds=duration_seconds,
        )

        db.add(new_route)
        await db.commit()
        await db.refresh(new_route)
        return new_route

    async def get_route(self, db: AsyncSession, route_id: UUID) -> Optional[Route]:
        stmt = select(Route).where(Route.id == route_id)
        result = await db.execute(stmt)
        return result.scalar_one_or_none()

    @staticmethod
    def extract_geojson_coordinates(route: Route) -> List[List[float]]:
        shape = to_shape(route.route_geometry)
        if isinstance(shape, LineString):
            return [[float(x), float(y)] for x, y in shape.coords]
        return []

    @staticmethod
    def extract_point_coordinates(point_geom) -> Tuple[float, float]:
        shape = to_shape(point_geom)
        if isinstance(shape, Point):
            return float(shape.y), float(shape.x)  # (lat, lng)
        return 0.0, 0.0
