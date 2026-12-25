from typing import List, Optional
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Query, status, Form, UploadFile, File, Request
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, func, cast
from geoalchemy2 import Geography
from geoalchemy2.shape import to_shape
from shapely.geometry import Point
from app.api.dependencies import get_db
from app.schemas.road_condition import RoadConditionReportResponse
from app.models.road_condition import RoadConditionReport
from app.models.route import Route
from app.services.rate_limiter import rate_limiter
from app.services.upload_service import upload_service

router = APIRouter(tags=["Road Conditions"])

VALID_HAZARD_TYPES = {
    "POTHOLE",
    "WATERLOGGING",
    "UNEVEN_SURFACE",
    "CONSTRUCTION_DIVERSION",
    "SHARP_BEND",
    "LANDSLIDE_DEBRIS",
    "ACCIDENT_OBSTRUCTION",
    "ACCIDENT_PRONE_AREA",
    "OTHER",
}

VALID_SEVERITIES = {"LOW", "MEDIUM", "HIGH", "CRITICAL"}


@router.post("/road-conditions", response_model=RoadConditionReportResponse, status_code=status.HTTP_201_CREATED)
async def submit_road_condition(
    request: Request,
    latitude: float = Form(...),
    longitude: float = Form(...),
    hazard_type: str = Form(...),
    severity: str = Form("MEDIUM"),
    description: Optional[str] = Form(None),
    location_name: Optional[str] = Form(None),
    photo: Optional[UploadFile] = File(None),
    db: AsyncSession = Depends(get_db),
):
    """
    Submits a user-reported community road hazard.
    Enforces IP-based rate limiting (5 submissions per 10 mins).
    Validates coordinates, hazard types, description length, and photo magic bytes.
    New reports are always set to status PENDING (unverified user evidence).
    """
    # 1. Enforce rate limiting
    rate_limiter.check_rate_limit(request)

    # 2. Coordinate validation
    if not (-90.0 <= latitude <= 90.0 and -180.0 <= longitude <= 180.0):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=f"Invalid coordinates: latitude ({latitude}) must be in [-90, 90] and longitude ({longitude}) in [-180, 180]."
        )

    # 3. Hazard type validation
    norm_hazard = hazard_type.strip().upper().replace(" ", "_")
    if norm_hazard not in VALID_HAZARD_TYPES:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=f"Invalid hazard_type '{hazard_type}'. Must be one of: {', '.join(sorted(VALID_HAZARD_TYPES))}."
        )

    # 4. Description length validation
    clean_desc = description.strip() if description else None
    if clean_desc and len(clean_desc) > 500:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=f"Description length ({len(clean_desc)}) exceeds maximum allowed limit of 500 characters."
        )

    clean_location_name = location_name.strip() if location_name else None

    if clean_location_name and len(clean_location_name) > 255:
        clean_location_name = clean_location_name[:255]

    # 5. Severity validation (advisory user input; pending verification)
    norm_severity = severity.strip().upper() if severity else "MEDIUM"
    if norm_severity not in VALID_SEVERITIES:
        norm_severity = "MEDIUM"

    # 6. Secure photo upload handling
    saved_photo_url = None
    saved_abs_path = None
    if photo and photo.filename:
        saved_photo_url, saved_abs_path = await upload_service.validate_and_save_hazard_photo(photo)

    # 7. Persist to database with rollback protection against orphaned uploads
    wkt = f"SRID=4326;POINT({longitude} {latitude})"
    try:
        report = RoadConditionReport(
            location=wkt,
            location_name=clean_location_name,
            hazard_type=norm_hazard,
            severity=norm_severity,
            description=clean_desc,
            photo_url=saved_photo_url,
            status="PENDING",  # Critical safety rule: strictly unverified pending review
        )
        db.add(report)
        await db.commit()
        await db.refresh(report)
    except Exception:
        # Prevent orphaned upload if database write fails
        upload_service.remove_file(saved_abs_path)
        raise

    return RoadConditionReportResponse(
        id=report.id,
        latitude=latitude,
        longitude=longitude,
        location_name=report.location_name,
        hazard_type=report.hazard_type,
        severity=report.severity,
        description=report.description,
        photo_url=report.photo_url,
        status=report.status,
        reported_at=report.reported_at,
        verified_at=report.verified_at,
    )


@router.get("/road-conditions", response_model=List[RoadConditionReportResponse])
async def list_road_conditions(
    status_filter: Optional[str] = Query(None, alias="status"),
    db: AsyncSession = Depends(get_db),
):
    stmt = select(RoadConditionReport)
    if status_filter:
        stmt = stmt.where(RoadConditionReport.status == status_filter.upper())
    res = await db.execute(stmt)
    reports = res.scalars().all()
    results = []
    for r in reports:
        pt = to_shape(r.location)
        results.append(
            RoadConditionReportResponse(
                id=r.id,
                latitude=float(pt.y) if isinstance(pt, Point) else 0.0,
                longitude=float(pt.x) if isinstance(pt, Point) else 0.0,
                location_name=r.location_name,
                hazard_type=r.hazard_type,
                severity=r.severity,
                description=r.description,
                photo_url=r.photo_url,
                status=r.status,
                reported_at=r.reported_at,
                verified_at=r.verified_at,
            )
        )
    return results


@router.get("/road-conditions/{id}", response_model=RoadConditionReportResponse)
async def get_road_condition(id: UUID, db: AsyncSession = Depends(get_db)):
    stmt = select(RoadConditionReport).where(RoadConditionReport.id == id)
    res = await db.execute(stmt)
    r = res.scalar_one_or_none()
    if not r:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Report not found")
    pt = to_shape(r.location)
    return RoadConditionReportResponse(
        id=r.id,
        latitude=float(pt.y) if isinstance(pt, Point) else 0.0,
        longitude=float(pt.x) if isinstance(pt, Point) else 0.0,
        location_name=r.location_name,
        hazard_type=r.hazard_type,
        severity=r.severity,
        description=r.description,
        photo_url=r.photo_url,
        status=r.status,
        reported_at=r.reported_at,
        verified_at=r.verified_at,
    )


@router.get("/routes/{route_id}/road-conditions", response_model=List[RoadConditionReportResponse])
async def get_route_road_conditions(
    route_id: UUID,
    status_filter: Optional[str] = Query("VERIFIED", alias="status", description="Filter reports by status ('VERIFIED', 'PENDING', or 'ALL')"),
    tolerance_meters: float = Query(100.0, ge=10.0, le=500.0, description="Spatial matching buffer in meters"),
    db: AsyncSession = Depends(get_db),
):
    """
    Returns road condition hazard reports located within tolerance_meters of the route geometry.
    Filters by verification status (defaulting to VERIFIED community reports per API contract).
    Pending and rejected reports are excluded from verified hazard outputs.
    """
    route_stmt = select(Route).where(Route.id == route_id)
    route_res = await db.execute(route_stmt)
    route = route_res.scalar_one_or_none()
    if not route:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Route not found")

    stmt = select(RoadConditionReport).where(
        func.ST_DWithin(
            cast(RoadConditionReport.location, Geography),
            cast(route.route_geometry, Geography),
            tolerance_meters,
        )
    )
    if status_filter and status_filter.upper() != "ALL":
        stmt = stmt.where(RoadConditionReport.status == status_filter.upper())

    res = await db.execute(stmt)
    reports = res.scalars().all()

    results = []
    for r in reports:
        pt = to_shape(r.location)
        results.append(
            RoadConditionReportResponse(
                id=r.id,
                latitude=float(pt.y) if isinstance(pt, Point) else 0.0,
                longitude=float(pt.x) if isinstance(pt, Point) else 0.0,
                location_name=r.location_name,
                hazard_type=r.hazard_type,
                severity=r.severity,
                description=r.description,
                photo_url=r.photo_url,
                status=r.status,
                reported_at=r.reported_at,
                verified_at=r.verified_at,
            )
        )
    return results
