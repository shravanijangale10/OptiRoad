import uuid
from sqlalchemy import Column, String, Float, Integer, DateTime, ForeignKey, func
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import relationship
from geoalchemy2 import Geography
from app.core.database import Base


class Hotspot(Base):
    __tablename__ = "hotspots"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    center_point = Column(Geography(geometry_type="POINT", srid=4326), nullable=False)
    radius_meters = Column(Float, nullable=False, default=500.0)
    risk_level = Column(String(50), nullable=False)  # LOW, MEDIUM, HIGH, CRITICAL
    total_accidents = Column(Integer, default=0, nullable=False)
    identified_at = Column(DateTime(timezone=True), server_default=func.now(), nullable=False)
    updated_at = Column(DateTime(timezone=True), server_default=func.now(), onupdate=func.now(), nullable=False)

    statistics = relationship("HotspotStatistic", back_populates="hotspot", cascade="all, delete-orphan")


class HotspotStatistic(Base):
    __tablename__ = "hotspot_statistics"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    hotspot_id = Column(UUID(as_uuid=True), ForeignKey("hotspots.id", ondelete="CASCADE"), nullable=False, index=True)
    accident_type_id = Column(Integer, ForeignKey("accident_types.id"), nullable=True)
    count = Column(Integer, default=0, nullable=False)
    percentage = Column(Float, default=0.0, nullable=False)

    hotspot = relationship("Hotspot", back_populates="statistics")
