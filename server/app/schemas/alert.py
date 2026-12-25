from typing import Optional
from pydantic import BaseModel
from uuid import UUID
from datetime import datetime


class SafetyAlertResponse(BaseModel):
    id: UUID
    section_id: Optional[UUID] = None
    alert_type: str
    severity: str  # LOW, MEDIUM, HIGH, CRITICAL
    message: str
    latitude: Optional[float] = None
    longitude: Optional[float] = None
    created_at: datetime

    class Config:
        from_attributes = True
