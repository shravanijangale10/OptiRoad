import uuid
from sqlalchemy import Column, String, Float, Integer, Text, DateTime, ForeignKey, UniqueConstraint, func
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import relationship
from geoalchemy2 import Geography
from app.core.database import Base


class RouteAnalysis(Base):
    __tablename__ = "route_analyses"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    route_id = Column(UUID(as_uuid=True), ForeignKey("routes.id", ondelete="CASCADE"), nullable=False, index=True)
    status = Column(String(50), nullable=False, default="PENDING")  # PENDING, RUNNING, COMPLETED, PARTIAL, FAILED
    overall_risk_level = Column(String(50), nullable=True)  # LOW, MEDIUM, HIGH, UNASSESSED
    overall_risk_score = Column(Float, nullable=True)
    total_sections = Column(Integer, default=0, nullable=False)
    high_risk_sections = Column(Integer, default=0, nullable=False)
    medium_risk_sections = Column(Integer, default=0, nullable=False)
    low_risk_sections = Column(Integer, default=0, nullable=False)
    unassessed_sections = Column(Integer, default=0, nullable=False)
    total_alerts = Column(Integer, default=0, nullable=False)
    error_message = Column(Text, nullable=True)
    analyzed_at = Column(DateTime(timezone=True), server_default=func.now(), nullable=False)
    expires_at = Column(DateTime(timezone=True), nullable=True)

    route = relationship("Route", back_populates="analyses")
    sections = relationship("RouteSection", back_populates="analysis", cascade="all, delete-orphan", order_by="RouteSection.section_index")
    weather_records = relationship("WeatherRecord", back_populates="analysis", cascade="all, delete-orphan")


class RouteSection(Base):
    __tablename__ = "route_sections"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    analysis_id = Column(UUID(as_uuid=True), ForeignKey("route_analyses.id", ondelete="CASCADE"), nullable=False, index=True)
    section_index = Column(Integer, nullable=False)
    geometry = Column(Geography(geometry_type="LINESTRING", srid=4326), nullable=False)
    road_name = Column(String(255), nullable=True)
    length_meters = Column(Float, nullable=False)
    created_at = Column(DateTime(timezone=True), server_default=func.now(), nullable=False)

    __table_args__ = (
        UniqueConstraint("analysis_id", "section_index", name="uq_analysis_section_index"),
    )

    analysis = relationship("RouteAnalysis", back_populates="sections")
    risk_assessment = relationship("RiskAssessment", back_populates="section", uselist=False, cascade="all, delete-orphan")
    alerts = relationship("SafetyAlert", back_populates="section", cascade="all, delete-orphan")
