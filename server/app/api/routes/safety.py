from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.ext.asyncio import AsyncSession
from app.api.dependencies import get_db
from app.schemas.safety import ConsolidatedSafetyResponse
from app.services.safety_service import SafetyService

router = APIRouter(prefix="/routes", tags=["Safety"])
safety_service = SafetyService()


@router.get("/{route_id}/safety", response_model=ConsolidatedSafetyResponse)
async def get_route_safety(route_id: UUID, db: AsyncSession = Depends(get_db)):
    """
    Primary endpoint for Flutter Route Map Screen.
    Returns consolidated safety assessment including geodesic sections, risk levels,
    alerts, and data freshness metadata.
    """
    safety_data = await safety_service.get_consolidated_safety(db, route_id)
    if not safety_data:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Safety analysis not found for this route. Trigger analysis first via POST /routes/{id}/analyze"
        )
    return safety_data
