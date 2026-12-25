import uuid
from sqlalchemy import Column, String, Text, DateTime, func
from sqlalchemy.dialects.postgresql import UUID
from geoalchemy2 import Geography
from app.core.database import Base


class RoadConditionReport(Base):
    __tablename__ = "road_condition_reports"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    location = Column(Geography(geometry_type="POINT", srid=4326), nullable=False)
    location_name = Column(String(255), nullable=True)
    hazard_type = Column(String(100), nullable=False)  # pothole, waterlogging, landslide, construction, accident
    severity = Column(String(50), nullable=False)  # LOW, MEDIUM, HIGH, CRITICAL
    description = Column(Text, nullable=True)
    photo_url = Column(String(500), nullable=True)
    status = Column(String(50), nullable=False, default="PENDING")  # PENDING, VERIFIED, REJECTED, RESOLVED
    resolved_at = Column(DateTime(timezone=True), nullable=True)
    reporter_id = Column(String(100), nullable=True)
    reported_at = Column(DateTime(timezone=True), server_default=func.now(), nullable=False)
    verified_at = Column(DateTime(timezone=True), nullable=True)
