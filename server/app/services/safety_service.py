from typing import Optional, List, Dict, Any
from uuid import UUID
from datetime import datetime
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, desc, func
from geoalchemy2.shape import to_shape
from shapely.geometry import LineString, Point
from app.models.route import Route
from app.models.route_analysis import RouteAnalysis, RouteSection
from app.models.risk import RiskAssessment, RiskFactor
from app.models.hotspot import Hotspot, HotspotStatistic
from app.models.alert import SafetyAlert
from app.models.weather import WeatherRecord
from app.models.road_condition import RoadConditionReport
from app.schemas.safety import ConsolidatedSafetyResponse, RouteSectionSafetyItem
from app.schemas.common import GeoJSONGeometry, DataFreshness
from app.schemas.hotspot import HotspotResponse, HotspotStatisticResponse
from app.schemas.alert import SafetyAlertResponse
from app.schemas.weather import WeatherResponse
from app.schemas.road_condition import RoadConditionReportResponse
from app.schemas.risk import RiskFactorResponse
from app.api.routes.hotspots import load_hotspot_statistics_map
from app.integrations.weather.weather_client import classify_visibility


class SafetyService:
    async def get_consolidated_safety(self, db: AsyncSession, route_id: UUID) -> Optional[ConsolidatedSafetyResponse]:
        # 1. Fetch Route
        route_stmt = select(Route).where(Route.id == route_id)
        route_res = await db.execute(route_stmt)
        route = route_res.scalar_one_or_none()
        if not route:
            return None

        # 2. Fetch Latest RouteAnalysis
        analysis_stmt = (
            select(RouteAnalysis)
            .where(RouteAnalysis.route_id == route_id)
            .order_by(desc(RouteAnalysis.analyzed_at))
            .limit(1)
        )
        analysis_res = await db.execute(analysis_stmt)
        analysis = analysis_res.scalar_one_or_none()
        if not analysis:
            return None

        # 3. Load sections
        sec_stmt = (
            select(RouteSection)
            .where(RouteSection.analysis_id == analysis.id)
            .order_by(RouteSection.section_index)
        )
        sec_res = await db.execute(sec_stmt)
        sections = sec_res.scalars().all()

        seen_indices = set()
        seen_ids = set()
        section_items: List[RouteSectionSafetyItem] = []
        for sec in sections:
            if sec.section_index in seen_indices or sec.id in seen_ids:
                continue
            seen_indices.add(sec.section_index)
            seen_ids.add(sec.id)

            shape = to_shape(sec.geometry)
            coords = [[float(x), float(y)] for x, y in shape.coords] if isinstance(shape, LineString) else []

            # Load risk assessment for section
            risk_stmt = select(RiskAssessment).where(RiskAssessment.section_id == sec.id)
            risk_res = await db.execute(risk_stmt)
            risk_assessment = risk_res.scalar_one_or_none()

            factors_list = []
            if risk_assessment:
                rf_stmt = select(RiskFactor).where(RiskFactor.assessment_id == risk_assessment.id)
                rf_res = await db.execute(rf_stmt)
                factors = rf_res.scalars().all()
                factors_list = [
                    RiskFactorResponse(type=f.factor_type, value=f.value, weight=f.weight)
                    for f in factors
                ]

            section_items.append(
                RouteSectionSafetyItem(
                    id=sec.id,
                    section_index=sec.section_index,
                    geometry=GeoJSONGeometry(type="LineString", coordinates=coords),
                    road_name=sec.road_name,
                    length_meters=sec.length_meters,
                    risk_level=risk_assessment.risk_level if risk_assessment else "UNASSESSED",
                    risk_score=risk_assessment.risk_score if risk_assessment else None,
                    risk_factors=factors_list,
                )
            )

        # 4. Load alerts
        alert_stmt = select(SafetyAlert).join(RouteSection, SafetyAlert.section_id == RouteSection.id).where(RouteSection.analysis_id == analysis.id)
        alert_res = await db.execute(alert_stmt)
        alerts_db = alert_res.scalars().all()

        alert_items = []
        for a in alerts_db:
            pt = to_shape(a.location) if a.location else None
            lat = float(pt.y) if isinstance(pt, Point) else None
            lng = float(pt.x) if isinstance(pt, Point) else None
            alert_items.append(
                SafetyAlertResponse(
                    id=a.id,
                    section_id=a.section_id,
                    alert_type=a.alert_type,
                    severity=a.severity,
                    message=a.message,
                    latitude=lat,
                    longitude=lng,
                    created_at=a.created_at,
                )
            )

        # 5. Load intersecting hotspots along the route
        hotspot_stmt = select(Hotspot).where(
            func.ST_DWithin(
                Hotspot.center_point,
                route.route_geometry,
                Hotspot.radius_meters,
            )
        )
        hs_res = await db.execute(hotspot_stmt)
        matched_hotspots = hs_res.scalars().all()
        hs_stats_map = await load_hotspot_statistics_map(db, [h.id for h in matched_hotspots]) if matched_hotspots else {}
        hotspot_items: List[HotspotResponse] = []
        for h in matched_hotspots:
            pt = to_shape(h.center_point)
            hotspot_items.append(
                HotspotResponse(
                    id=h.id,
                    latitude=float(pt.y) if isinstance(pt, Point) else 0.0,
                    longitude=float(pt.x) if isinstance(pt, Point) else 0.0,
                    radius_meters=h.radius_meters,
                    risk_level=h.risk_level,
                    total_accidents=h.total_accidents,
                    identified_at=h.identified_at,
                    statistics=hs_stats_map.get(h.id, []),
                )
            )

        # 6. Load verified road condition reports along the route within 100 meters
        rc_stmt = select(RoadConditionReport).where(
            RoadConditionReport.status == "VERIFIED",
            func.ST_DWithin(
                RoadConditionReport.location,
                route.route_geometry,
                100.0,
            )
        )
        rc_res = await db.execute(rc_stmt)
        matched_reports = rc_res.scalars().all()
        rc_items: List[RoadConditionReportResponse] = []
        for r in matched_reports:
            pt = to_shape(r.location)
            rc_items.append(
                RoadConditionReportResponse(
                    id=r.id,
                    latitude=float(pt.y) if isinstance(pt, Point) else 0.0,
                    longitude=float(pt.x) if isinstance(pt, Point) else 0.0,
                    hazard_type=r.hazard_type,
                    severity=r.severity,
                    description=r.description,
                    photo_url=r.photo_url,
                    status=r.status,
                    reported_at=r.reported_at,
                    verified_at=r.verified_at,
                )
            )

        # 7. Load weather records for this analysis
        weather_stmt = select(WeatherRecord).where(WeatherRecord.analysis_id == analysis.id)
        weather_res = await db.execute(weather_stmt)
        weather_records = weather_res.scalars().all()
        weather_items: List[WeatherResponse] = []
        for w in weather_records:
            pt = to_shape(w.location)
            vis_info = classify_visibility(w.visibility_meters)
            weather_items.append(
                WeatherResponse(
                    latitude=float(pt.y) if isinstance(pt, Point) else 0.0,
                    longitude=float(pt.x) if isinstance(pt, Point) else 0.0,
                    temperature_c=w.temperature_c,
                    condition=w.condition,
                    visibility_meters=w.visibility_meters,
                    precipitation_mm=w.precipitation_mm,
                    wind_speed_kmh=w.wind_speed_kmh,
                    visibility_level=vis_info["level"],
                    visibility_warning=vis_info["warning"],
                    recorded_at=w.recorded_at,
                )
            )

        # 8. Build freshness metadata
        freshness = DataFreshness(
            source="OptiRoad Pipeline",
            fetched_at=analysis.analyzed_at,
            is_cached=False,
            status="FRESH",
        )

        return ConsolidatedSafetyResponse(
            route_id=route.id,
            analysis_id=analysis.id,
            status=analysis.status,
            overall_risk_level=analysis.overall_risk_level or "UNASSESSED",
            overall_risk_score=analysis.overall_risk_score,
            total_distance_meters=route.distance_meters,
            total_duration_seconds=route.duration_seconds,
            total_sections=analysis.total_sections,
            high_risk_sections=analysis.high_risk_sections,
            medium_risk_sections=analysis.medium_risk_sections,
            low_risk_sections=analysis.low_risk_sections,
            unassessed_sections=analysis.unassessed_sections,
            sections=section_items,
            hotspots=hotspot_items,
            weather=weather_items,
            alerts=alert_items,
            road_conditions=rc_items,
            data_freshness=freshness,
        )
