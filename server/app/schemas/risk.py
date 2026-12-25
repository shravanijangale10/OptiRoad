from typing import Optional, List, Dict
from pydantic import BaseModel
from uuid import UUID


class RiskFactorResponse(BaseModel):
    type: str
    value: float
    weight: float


class SectionRiskDetail(BaseModel):
    section_index: int
    risk_score: Optional[float] = None
    risk_level: str = "UNASSESSED"  # LOW, MEDIUM, HIGH, UNASSESSED
    feature_values: Dict[str, float] = {}
    risk_factors: List[RiskFactorResponse] = []


class RouteRiskSummary(BaseModel):
    route_id: UUID
    analysis_id: UUID
    overall_risk_level: str = "UNASSESSED"
    overall_risk_score: Optional[float] = None
    total_sections: int = 0
    high_risk_sections: int = 0
    medium_risk_sections: int = 0
    low_risk_sections: int = 0
    unassessed_sections: int = 0
    model_version: Optional[str] = None


class RouteSectionsRiskResponse(BaseModel):
    sections: List[SectionRiskDetail] = []
