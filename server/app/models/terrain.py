import uuid
from sqlalchemy import Column, String, Float, Integer, Boolean, Text, Date, DateTime, ForeignKey, func
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import relationship
from geoalchemy2 import Geography
from app.core.database import Base


class GhatSection(Base):
    __tablename__ = "ghat_sections"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    geometry = Column(Geography(geometry_type="LINESTRING", srid=4326), nullable=False)
    name = Column(String(255), nullable=False)
    region = Column(String(100), nullable=True)
    elevation_gain_meters = Column(Float, nullable=True)
    sharp_turn_count = Column(Integer, default=0, nullable=False)
    poor_visibility_prone = Column(Boolean, default=False, nullable=False)
    source = Column(String(100), nullable=True)
    created_at = Column(DateTime(timezone=True), server_default=func.now(), nullable=False)

    landslides = relationship("LandslideRecord", back_populates="ghat_section")

class LandslideRecord(Base):
    __tablename__ = "landslide_records"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    ghat_section_id = Column(
        UUID(as_uuid=True),
        ForeignKey("ghat_sections.id", ondelete="SET NULL"),
        nullable=True,
        index=True
    )
    location = Column(Geography(geometry_type="POINT", srid=4326), nullable=False)
    event_date = Column(Date, nullable=True)
    severity = Column(String(50), nullable=True)
    description = Column(Text, nullable=True)

    ghat_section = relationship("GhatSection", back_populates="landslides")
