import logging
from typing import List, Dict, Any
from uuid import UUID
from datetime import datetime, timezone
from fastapi import APIRouter, Depends, HTTPException, Body, status
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, func
from app.api.dependencies import get_db, get_current_reviewer
from app.models.route_analysis import RouteAnalysis
from app.models.road_condition import RoadConditionReport
from app.models.hotspot import Hotspot
from app.models.terrain import GhatSection
from geoalchemy2.shape import to_shape

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/admin", tags=["Admin"])


@router.get("/risk-summary")
async def get_admin_risk_summary(
    reviewer: str = Depends(get_current_reviewer),
    db: AsyncSession = Depends(get_db)
):
    """
    Endpoint #20: Aggregated risk statistics.
    Requires authorized reviewer.
    Returns real database-backed aggregates.
    """
    try:
        # Total routes analyzed
        total_analyses_stmt = select(func.count(RouteAnalysis.id))
        total_analyses = (
            await db.execute(total_analyses_stmt)
        ).scalar() or 0

        # Average risk score from completed route analyses
        average_score_stmt = select(
            func.avg(RouteAnalysis.overall_risk_score)
        ).where(
            RouteAnalysis.status == "COMPLETED",
            RouteAnalysis.overall_risk_score.isnot(None)
        )

        average_risk_score = (
            await db.execute(average_score_stmt)
        ).scalar()

        # High and critical risk clusters
        high_risk_stmt = select(func.count(Hotspot.id)).where(
            Hotspot.risk_level.in_(["HIGH", "CRITICAL"])
        )
        high_risk_cluster_count = (
            await db.execute(high_risk_stmt)
        ).scalar() or 0

        # Verified road condition reports
        verified_reports_stmt = select(
            func.count(RoadConditionReport.id)
        ).where(
            RoadConditionReport.status == "VERIFIED"
        )
        verified_reports_count = (
            await db.execute(verified_reports_stmt)
        ).scalar() or 0

        # Monitored mountain passes
        monitored_ghats_stmt = select(func.count(GhatSection.id))
        monitored_ghats_count = (
            await db.execute(monitored_ghats_stmt)
        ).scalar() or 0

        return {
            "total_routes_analyzed": int(total_analyses),
            "average_risk_score": (
                round(float(average_risk_score), 2)
                if average_risk_score is not None else None
            ),
            "high_risk_cluster_count": int(high_risk_cluster_count),
            "verified_reports_count": int(verified_reports_count),
            "monitored_ghats_count": int(monitored_ghats_count),
            "data_status": "OPERATIONAL"
        }

    except Exception as e:
        logger.error(
            "Failed to compute admin risk summary metrics: %s", str(e)
        )
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Failed to retrieve administrative risk summary metrics."
        )


@router.get("/reports")
async def get_admin_reports(
    reviewer: str = Depends(get_current_reviewer),
    db: AsyncSession = Depends(get_db)
):
    """
    Returns pending community reports with coordinates and photo URLs.
    """
    stmt = (
        select(RoadConditionReport)
        .where(RoadConditionReport.status == "PENDING")
        .order_by(RoadConditionReport.reported_at.desc())
    )

    res = await db.execute(stmt)
    reports = res.scalars().all()

    results = []

    for r in reports:
        point = to_shape(r.location)

        results.append({
            "id": str(r.id),
            "hazard_type": r.hazard_type,
            "severity": r.severity,
            "description": r.description,
            "latitude": float(point.y),
            "longitude": float(point.x),
            "location_name": r.location_name,
            "photo_url": r.photo_url,
            "reported_at": r.reported_at,
            "status": r.status,
        })

    return results

@router.get("/reports/verified")
async def get_verified_reports(
    reviewer: str = Depends(get_current_reviewer),
    db: AsyncSession = Depends(get_db)
):
    """
    Returns verified road-condition reports awaiting resolution.
    """
    stmt = (
        select(RoadConditionReport)
        .where(RoadConditionReport.status == "VERIFIED")
        .order_by(RoadConditionReport.verified_at.desc())
    )

    res = await db.execute(stmt)
    reports = res.scalars().all()

    results = []

    for r in reports:
        point = to_shape(r.location)

        results.append({
            "id": str(r.id),
            "hazard_type": r.hazard_type,
            "severity": r.severity,
            "description": r.description,
            "latitude": float(point.y),
            "longitude": float(point.x),
            "location_name": r.location_name,
            "photo_url": r.photo_url,
            "reported_at": r.reported_at,
            "verified_at": r.verified_at,
            "status": r.status,
        })

    return results


@router.patch("/reports/{report_id}/verification")
async def verify_report(
    report_id: UUID,
    status_update: str = Body(..., embed=True),
    reviewer: str = Depends(get_current_reviewer),
    db: AsyncSession = Depends(get_db),
):
    """
    Endpoint #22 (Correction D1): Verify or reject community report.
    Requires authorized reviewer.
    Only PENDING reports can transition to VERIFIED or REJECTED.
    """
    stmt = select(RoadConditionReport).where(RoadConditionReport.id == report_id)
    res = await db.execute(stmt)
    report = res.scalar_one_or_none()
    if not report:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Report not found")

    if status_update not in ["VERIFIED", "REJECTED"]:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Status must be VERIFIED or REJECTED"
        )

    # Validate status transition
    if report.status in ["VERIFIED", "REJECTED"] and report.status != status_update:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Invalid transition: report is already {report.status} and cannot be transitioned to {status_update}."
        )

    report.status = status_update
    if status_update == "VERIFIED":
        report.verified_at = datetime.now(timezone.utc)
    else:
        report.verified_at = None

    await db.commit()
    await db.refresh(report)
    return {
        "id": str(report.id),
        "status": report.status,
        "verified_at": report.verified_at.isoformat() if report.verified_at else None,
    }
@router.patch("/reports/{report_id}/resolve")
async def resolve_report(
    report_id: UUID,
    reviewer: str = Depends(get_current_reviewer),
    db: AsyncSession = Depends(get_db),
):
    """
    Mark a verified road condition report as resolved.
    Keeps the historical report in the database.
    """

    stmt = select(RoadConditionReport).where(
        RoadConditionReport.id == report_id
    )
    res = await db.execute(stmt)
    report = res.scalar_one_or_none()

    if not report:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Report not found"
        )

    if report.status != "VERIFIED":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Only VERIFIED reports can be marked as RESOLVED."
        )

    report.status = "RESOLVED"
    report.resolved_at = datetime.now(timezone.utc)

    await db.commit()
    await db.refresh(report)

    return {
        "id": str(report.id),
        "status": report.status,
        "resolved_at": (
            report.resolved_at.isoformat()
            if report.resolved_at else None
        ),
        "message": "Report successfully marked as resolved."
    }