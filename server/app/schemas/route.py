from typing import Optional, List
from pydantic import BaseModel, Field
from uuid import UUID
from datetime import datetime
from app.schemas.common import GeoJSONGeometry


class RouteCreateRequest(BaseModel):
    origin_lat: float = Field(..., ge=-90.0, le=90.0)
    origin_lng: float = Field(..., ge=-180.0, le=180.0)
    dest_lat: float = Field(..., ge=-90.0, le=90.0)
    dest_lng: float = Field(..., ge=-180.0, le=180.0)
    origin_name: Optional[str] = "Origin"
    dest_name: Optional[str] = "Destination"


class RouteResponse(BaseModel):
    id: UUID
    origin_lat: float
    origin_lng: float
    dest_lat: float
    dest_lng: float
    origin_name: Optional[str] = None
    dest_name: Optional[str] = None
    route_geometry: GeoJSONGeometry
    distance_meters: float
    duration_seconds: float
    created_at: datetime

    class Config:
        from_attributes = True
