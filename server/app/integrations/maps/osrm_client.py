from typing import List, Dict, Any, Tuple
import httpx
from app.core.config import settings


class OSRMException(Exception):
    pass


class OSRMClient:
    def __init__(self, base_url: str = settings.OSRM_SERVER_URL, timeout: float = 6.0):
        self.base_url = base_url.rstrip("/")
        self.timeout = timeout

    async def get_driving_route(
        self,
        origin_lat: float,
        origin_lng: float,
        dest_lat: float,
        dest_lng: float,
    ) -> Dict[str, Any]:
        """
        Calls OSRM route service.
        Note: OSRM expects coordinates in {longitude},{latitude} order!
        """
        # Format: {lng1},{lat1};{lng2},{lat2}
        url = f"{self.base_url}/route/v1/driving/{origin_lng},{origin_lat};{dest_lng},{dest_lat}"
        params = {
            "overview": "full",
            "geometries": "geojson",
            "steps": "false",
        }

        try:
            async with httpx.AsyncClient(timeout=self.timeout) as client:
                response = await client.get(url, params=params)
        except httpx.TimeoutException as e:
            raise OSRMException(f"OSRM server timed out after {self.timeout}s") from e
        except httpx.RequestError as e:
            raise OSRMException(f"Failed to connect to OSRM server: {str(e)}") from e

        if response.status_code != 200:
            raise OSRMException(f"OSRM returned HTTP {response.status_code}: {response.text}")

        data = response.json()
        if data.get("code") != "Ok" or not data.get("routes"):
            error_msg = data.get("message", "No route found")
            raise OSRMException(f"OSRM routing failed: {error_msg}")

        route = data["routes"][0]
        geometry = route.get("geometry", {})
        coordinates = geometry.get("coordinates", [])

        if not coordinates or len(coordinates) < 2:
            raise OSRMException("OSRM returned degenerate or empty route geometry")

        return {
            "coordinates": coordinates,  # [[lng, lat], ...]
            "distance_meters": float(route.get("distance", 0.0)),
            "duration_seconds": float(route.get("duration", 0.0)),
        }
