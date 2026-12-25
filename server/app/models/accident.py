import uuid
from sqlalchemy import Column, String, Integer, Text, Date, DateTime, ForeignKey, func
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import relationship
from geoalchemy2 import Geography
from app.core.database import Base


class AccidentType(Base):
    __tablename__ = "accident_types"

    id = Column(Integer, primary_key=True, autoincrement=True)
    name = Column(String(100), nullable=False, unique=True)
    description = Column(Text, nullable=True)

    accidents = relationship("AccidentRecord", back_populates="accident_type")


class AccidentRecord(Base):
    __tablename__ = "accident_records"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    location = Column(Geography(geometry_type="POINT", srid=4326), nullable=False)
    accident_type_id = Column(Integer, ForeignKey("accident_types.id"), nullable=True, index=True)
    accident_date = Column(Date, nullable=True)
    severity = Column(String(50), nullable=False)  # FATAL, GRIEVOUS, MINOR
    description = Column(Text, nullable=True)
    source = Column(String(100), nullable=True)
    source_date = Column(Date, nullable=True)
    created_at = Column(DateTime(timezone=True), server_default=func.now(), nullable=False)

    accident_type = relationship("AccidentType", back_populates="accidents")
