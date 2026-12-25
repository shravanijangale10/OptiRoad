from typing import Optional, List
from pydantic import BaseModel
from uuid import UUID
from datetime import datetime


class HotspotStatisticResponse(BaseModel):
    accident_type: str
    count: int
    percentage: float


class HotspotResponse(BaseModel):
    id: UUID
    latitude: float
    longitude: float
    radius_meters: float
    risk_level: str
    total_accidents: int
    identified_at: datetime
    statistics: List[HotspotStatisticResponse] = []

    class Config:
        from_attributes = True
