from typing import Optional, List, Dict
from pydantic import BaseModel
from uuid import UUID
from datetime import datetime
from app.schemas.common import GeoJSONGeometry, DataFreshness
from app.schemas.hotspot import HotspotResponse
from app.schemas.weather import WeatherResponse
from app.schemas.alert import SafetyAlertResponse
from app.schemas.road_condition import RoadConditionReportResponse
from app.schemas.risk import RiskFactorResponse


class RouteSectionSafetyItem(BaseModel):
    id: UUID
    section_index: int
    geometry: GeoJSONGeometry
    road_name: Optional[str] = None
    length_meters: float
    risk_level: str = "UNASSESSED"  # LOW, MEDIUM, HIGH, UNASSESSED
    risk_score: Optional[float] = None
    risk_factors: List[RiskFactorResponse] = []


class ConsolidatedSafetyResponse(BaseModel):
    route_id: UUID
    analysis_id: UUID
    status: str  # PENDING, RUNNING, COMPLETED, PARTIAL, FAILED
    overall_risk_level: str = "UNASSESSED"  # LOW, MEDIUM, HIGH, UNASSESSED
    overall_risk_score: Optional[float] = None
    total_distance_meters: float
    total_duration_seconds: float
    total_sections: int
    high_risk_sections: int = 0
    medium_risk_sections: int = 0
    low_risk_sections: int = 0
    unassessed_sections: int = 0
    sections: List[RouteSectionSafetyItem] = []
    hotspots: List[HotspotResponse] = []
    weather: List[WeatherResponse] = []
    alerts: List[SafetyAlertResponse] = []
    road_conditions: List[RoadConditionReportResponse] = []
    data_freshness: DataFreshness
    legal_disclaimer: str = (
        "Risk classifications and hazard alerts are advisory estimates based on "
        "historical and environmental records. They do not constitute a guarantee "
        "of road conditions or accident immunity."
    )
