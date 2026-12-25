import uuid
from sqlalchemy import Column, String, Float, DateTime, ForeignKey, func
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import relationship
from app.core.database import Base


class RiskAssessment(Base):
    __tablename__ = "risk_assessments"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    section_id = Column(UUID(as_uuid=True), ForeignKey("route_sections.id", ondelete="CASCADE"), nullable=False, unique=True, index=True)
    risk_score = Column(Float, nullable=True)
    risk_level = Column(String(50), nullable=False, default="UNASSESSED")  # LOW, MEDIUM, HIGH, UNASSESSED
    model_version = Column(String(50), nullable=True)
    created_at = Column(DateTime(timezone=True), server_default=func.now(), nullable=False)

    section = relationship("RouteSection", back_populates="risk_assessment")
    factors = relationship("RiskFactor", back_populates="assessment", cascade="all, delete-orphan")


class RiskFactor(Base):
    __tablename__ = "risk_factors"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    assessment_id = Column(UUID(as_uuid=True), ForeignKey("risk_assessments.id", ondelete="CASCADE"), nullable=False, index=True)
    factor_type = Column(String(100), nullable=False)  # accident_density, weather_risk, terrain_risk, etc.
    value = Column(Float, nullable=False)
    weight = Column(Float, nullable=False)

    assessment = relationship("RiskAssessment", back_populates="factors")
