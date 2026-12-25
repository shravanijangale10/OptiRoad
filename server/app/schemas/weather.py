from typing import Optional
from pydantic import BaseModel, ConfigDict, Field
from datetime import datetime, timezone


class WeatherResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    latitude: float
    longitude: float
    temperature_c: Optional[float] = None
    condition: Optional[str] = None
    visibility_meters: Optional[float] = None
    precipitation_mm: Optional[float] = None
    wind_speed_kmh: Optional[float] = None
    visibility_level: Optional[str] = None  # NORMAL, LOW, SEVERE, UNKNOWN
    visibility_warning: Optional[str] = None
    recorded_at: datetime = Field(default_factory=lambda: datetime.now(timezone.utc))
