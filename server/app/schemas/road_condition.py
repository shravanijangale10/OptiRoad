from typing import Optional
from pydantic import BaseModel
from uuid import UUID
from datetime import datetime


class RoadConditionReportResponse(BaseModel):
    id: UUID
    latitude: float
    longitude: float
    location_name: Optional[str] = None
    hazard_type: str
    severity: str
    description: Optional[str] = None
    photo_url: Optional[str] = None
    status: str
    reported_at: datetime
    verified_at: Optional[datetime] = None

    class Config:
        from_attributes = True
