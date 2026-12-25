import uuid
from sqlalchemy import Column, String, Float, DateTime, ForeignKey, func
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import relationship
from geoalchemy2 import Geography
from app.core.database import Base


class WeatherRecord(Base):
    __tablename__ = "weather_records"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    analysis_id = Column(UUID(as_uuid=True), ForeignKey("route_analyses.id", ondelete="CASCADE"), nullable=True, index=True)
    location = Column(Geography(geometry_type="POINT", srid=4326), nullable=False)
    temperature_c = Column(Float, nullable=True)
    condition = Column(String(100), nullable=True)  # Rain, Clear, Fog, Heavy Rain
    visibility_meters = Column(Float, nullable=True)
    precipitation_mm = Column(Float, nullable=True)
    wind_speed_kmh = Column(Float, nullable=True)
    recorded_at = Column(DateTime(timezone=True), server_default=func.now(), nullable=False)

    analysis = relationship("RouteAnalysis", back_populates="weather_records")
