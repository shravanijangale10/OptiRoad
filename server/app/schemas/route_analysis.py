from typing import Optional, List
from pydantic import BaseModel
from uuid import UUID
from datetime import datetime
from app.schemas.common import GeoJSONGeometry


class RouteSectionResponse(BaseModel):
    id: UUID
    analysis_id: UUID
    section_index: int
    geometry: GeoJSONGeometry
    road_name: Optional[str] = None
    length_meters: float

    class Config:
        from_attributes = True


class RouteAnalysisResponse(BaseModel):
    id: UUID
    route_id: UUID
    status: str  # PENDING, RUNNING, COMPLETED, PARTIAL, FAILED
    overall_risk_level: Optional[str] = None  # LOW, MEDIUM, HIGH, UNASSESSED
    overall_risk_score: Optional[float] = None
    total_sections: int = 0
    high_risk_sections: int = 0
    medium_risk_sections: int = 0
    low_risk_sections: int = 0
    unassessed_sections: int = 0
    total_alerts: int = 0
    error_message: Optional[str] = None
    analyzed_at: datetime
    expires_at: Optional[datetime] = None

    class Config:
        from_attributes = True
