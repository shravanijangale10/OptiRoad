import uuid
from sqlalchemy import Column, String, Text, DateTime, ForeignKey, func
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import relationship
from geoalchemy2 import Geography
from app.core.database import Base


class SafetyAlert(Base):
    __tablename__ = "safety_alerts"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    section_id = Column(UUID(as_uuid=True), ForeignKey("route_sections.id", ondelete="CASCADE"), nullable=True, index=True)
    alert_type = Column(String(100), nullable=False)  # accident_hotspot, adverse_weather, landslide_zone, pothole
    severity = Column(String(50), nullable=False)  # LOW, MEDIUM, HIGH, CRITICAL
    message = Column(Text, nullable=False)
    location = Column(Geography(geometry_type="POINT", srid=4326), nullable=True)
    created_at = Column(DateTime(timezone=True), server_default=func.now(), nullable=False)

    section = relationship("RouteSection", back_populates="alerts")
