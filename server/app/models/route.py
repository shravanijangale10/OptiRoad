import uuid
from sqlalchemy import Column, String, Float, DateTime, func
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import relationship
from geoalchemy2 import Geography
from app.core.database import Base


class Route(Base):
    __tablename__ = "routes"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    origin_point = Column(Geography(geometry_type="POINT", srid=4326), nullable=False)
    destination_point = Column(Geography(geometry_type="POINT", srid=4326), nullable=False)
    origin_name = Column(String(255), nullable=True)
    destination_name = Column(String(255), nullable=True)
    route_geometry = Column(Geography(geometry_type="LINESTRING", srid=4326), nullable=False)
    distance_meters = Column(Float, nullable=False)
    duration_seconds = Column(Float, nullable=False)
    created_at = Column(DateTime(timezone=True), server_default=func.now(), nullable=False)

    analyses = relationship("RouteAnalysis", back_populates="route", cascade="all, delete-orphan")
