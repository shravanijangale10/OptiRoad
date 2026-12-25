from typing import Optional, List, Any, Dict
from pydantic import BaseModel, Field
from datetime import datetime


class GeoJSONGeometry(BaseModel):
    type: str = "LineString"
    coordinates: List[List[float]]  # [[lng, lat], [lng, lat], ...]


class LocationInput(BaseModel):
    latitude: float = Field(..., ge=-90.0, le=90.0)
    longitude: float = Field(..., ge=-180.0, le=180.0)
    address: Optional[str] = None


class DataFreshness(BaseModel):
    source: str = "OptiRoad Live Pipeline"
    fetched_at: datetime
    is_cached: bool = False
    status: str = "FRESH"  # FRESH, STALE, OFFLINE


class ErrorResponse(BaseModel):
    detail: str
    error_code: Optional[str] = None
    timestamp: datetime = Field(default_factory=datetime.utcnow)
