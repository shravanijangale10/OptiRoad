import logging
import asyncio
import math
from typing import Optional, List, Dict, Any
from datetime import datetime, timedelta, timezone
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, func, delete, cast
from geoalchemy2 import Geography
from geoalchemy2.shape import to_shape
from shapely.geometry import LineString
from app.models.route import Route
from app.models.route_analysis import RouteAnalysis, RouteSection
from app.models.risk import RiskAssessment, RiskFactor
from app.models.hotspot import Hotspot
from app.models.terrain import GhatSection, LandslideRecord
from app.models.alert import SafetyAlert
from app.models.road_condition import RoadConditionReport
from app.models.weather import WeatherRecord
from app.services.section_divider import SectionDivider
from app.services.routing_service import RoutingService
from app.integrations.weather.weather_client import (
    WeatherClient,
    WeatherClientException,
    classify_visibility,
)
from app.ml.feature_extractor import RouteSectionFeatureExtractor
from app.ml.risk_classifier import RiskClassifier, _haversine_meters
from uuid import UUID, uuid4

logger = logging.getLogger(__name__)


class RouteAnalysisService:
    def __init__(
        self,
        section_divider: Optional[SectionDivider] = None,
        weather_client: Optional[WeatherClient] = None,
        hazard_recency_days: int = 30,
        max_weather_samples: int = 5,
        min_weather_sample_spacing_meters: float = 5000.0,
    ):
        self.section_divider = section_divider or SectionDivider()
        self.weather_client = weather_client or WeatherClient()
        self.hazard_recency_days = hazard_recency_days
        self.max_weather_samples = max_weather_samples
        self.min_weather_sample_spacing_meters = min_weather_sample_spacing_meters

    def _resolve_weather_sample_points(
        self,
        coords: List[List[float]],
        matched_ghats: List[Any],
    ) -> List[tuple[float, float, str]]:
        """
        Resolves deterministic representative corridor sampling points along route polyline:
        1. Route origin (first sample)
        2. Key intersecting mountain pass microclimates (ghat centroids)
        3. Intermediate corridor waypoints and destination for longer routes
        Enforces minimum geodesic spacing and strict maximum cap.
        """
        if not coords or len(coords) == 0:
            return []

        sample_points: List[tuple[float, float, str]] = []

        # 1. Origin point
        orig_lat, orig_lng = float(coords[0][1]), float(coords[0][0])
        sample_points.append((orig_lat, orig_lng, "corridor:origin"))

        # 2. Priority Mountain Passes (Ghat centroids)
        for ghat in matched_ghats:
            if len(sample_points) >= self.max_weather_samples:
                break
            try:
                ghat_shape = to_shape(ghat.geometry)
                ghat_centroid = ghat_shape.centroid
                c_lat, c_lng = float(ghat_centroid.y), float(ghat_centroid.x)
                is_close = any(
                    self.section_divider._segment_length([p[1], p[0]], [c_lng, c_lat])
                    < self.min_weather_sample_spacing_meters
                    for p in sample_points
                )
                if not is_close:
                    sample_points.append((c_lat, c_lng, f"ghat:{ghat.name}"))
            except Exception:
                pass

        # 3. Corridor distribution for routes >= min_weather_sample_spacing_meters
        if len(coords) >= 2 and len(sample_points) < self.max_weather_samples:
            cum_dists = [0.0]
            for i in range(len(coords) - 1):
                d = self.section_divider._segment_length(coords[i], coords[i + 1])
                cum_dists.append(cum_dists[-1] + d)
            total_dist = cum_dists[-1]

            def _point_at_dist(target_d: float) -> tuple[float, float]:
                if target_d <= 0.0:
                    return float(coords[0][1]), float(coords[0][0])
                if target_d >= total_dist:
                    return float(coords[-1][1]), float(coords[-1][0])
                for i in range(len(cum_dists) - 1):
                    if cum_dists[i] <= target_d <= cum_dists[i + 1]:
                        seg_len = cum_dists[i + 1] - cum_dists[i]
                        if seg_len <= 0.0:
                            return float(coords[i][1]), float(coords[i][0])
                        offset = target_d - cum_dists[i]
                        pt = self.section_divider._interpolate(
                            coords[i], coords[i + 1], offset
                        )
                        return float(pt[1]), float(pt[0])
                return float(coords[-1][1]), float(coords[-1][0])

            if total_dist >= self.min_weather_sample_spacing_meters:
                # Distribute intermediate steps evenly across route
                num_intervals = self.max_weather_samples
                interval_step = total_dist / num_intervals
                current_step_dist = interval_step

                step_idx = 1
                while (
                    current_step_dist < (total_dist - 1000.0)
                    and len(sample_points) < self.max_weather_samples
                ):
                    cand_lat, cand_lng = _point_at_dist(current_step_dist)
                    is_close = any(
                        self.section_divider._segment_length(
                            [p[1], p[0]], [cand_lng, cand_lat]
                        )
                        < self.min_weather_sample_spacing_meters
                        for p in sample_points
                    )
                    if not is_close:
                        sample_points.append(
                            (cand_lat, cand_lng, f"corridor:step_{step_idx}")
                        )
                    current_step_dist += interval_step
                    step_idx += 1

                # Include destination if far enough from existing points and slots remain
                if len(sample_points) < self.max_weather_samples:
                    dest_lat, dest_lng = float(coords[-1][1]), float(coords[-1][0])
                    is_dest_close = any(
                        self.section_divider._segment_length(
                            [p[1], p[0]], [dest_lng, dest_lat]
                        )
                        < self.min_weather_sample_spacing_meters
                        for p in sample_points
                    )
                    if not is_dest_close:
                        sample_points.append(
                            (dest_lat, dest_lng, "corridor:destination")
                        )

        return sample_points[: self.max_weather_samples]

    async def run_analysis(
        self, db: AsyncSession, route_id: UUID, current_time: Optional[datetime] = None
    ) -> RouteAnalysis:
        """
        Executes the formalized Candidate C evidence-based hazard analysis pipeline:
        1. Validate route exists
        2. Create RouteAnalysis record
        3. Geodesic 1-2km RouteSection division
        4. Spatial intersection queries (Hotspots, Ghats, Road Conditions, Landslides)
        5. Live weather sampling and observation capture
        6. Risk evaluation & alert generation with strict evidence-based semantics
        7. Persist results
        """
        stmt = select(Route).where(Route.id == route_id)
        res = await db.execute(stmt)
        route = res.scalar_one_or_none()
        if not route:
            raise ValueError(f"Route with ID {route_id} does not exist")

        now_utc = current_time or datetime.now(timezone.utc)
        # Clean up prior analyses for this route to prevent zombie alert/section accumulation in the database
        await db.execute(
            delete(RouteAnalysis).where(RouteAnalysis.route_id == route_id)
        )

        # Create versioned analysis record
        analysis = RouteAnalysis(
            route_id=route_id,
            status="RUNNING",
            analyzed_at=now_utc,
            expires_at=now_utc + timedelta(hours=24),
        )
        db.add(analysis)
        await db.flush()  # Generate analysis.id

        try:
            # Step 1: Divide route into geodesic sections
            coords = RoutingService.extract_geojson_coordinates(route)
            sections_data = self.section_divider.divide(coords)

            created_sections: List[RouteSection] = []
            section_coords_map: Dict[UUID, List[List[float]]] = {}
            for sec_dict in sections_data:
                s_coords = sec_dict["coordinates"]
                linestring_coords = ", ".join(f"{c[0]} {c[1]}" for c in s_coords)
                sec_wkt = f"SRID=4326;LINESTRING({linestring_coords})"

                section = RouteSection(
                    id=uuid4(),
                    analysis_id=analysis.id,
                    section_index=sec_dict["section_index"],
                    geometry=sec_wkt,
                    road_name=f"Section {sec_dict['section_index'] + 1}",
                    length_meters=sec_dict["length_meters"],
                )

                db.add(section)
                created_sections.append(section)
                section_coords_map[section.id] = s_coords

            await db.flush()

            # Step 2: Spatial queries for hotspots intersecting route
            hotspot_stmt = select(Hotspot).where(
                func.ST_DWithin(
                    cast(Hotspot.center_point, Geography),
                    cast(route.route_geometry, Geography),
                    Hotspot.radius_meters,
                )
            )
            hotspot_res = await db.execute(hotspot_stmt)
            matched_hotspots = hotspot_res.scalars().all()

            # Step 3: Spatial queries for Ghats
            ghat_stmt = select(GhatSection).where(
                func.ST_DWithin(
                    cast(GhatSection.geometry, Geography),
                    cast(route.route_geometry, Geography),
                    50.0,  # within 50 meters
                )
            )
            ghat_res = await db.execute(ghat_stmt)
            matched_ghats = ghat_res.scalars().all()

            # Step 4: Spatial queries for Verified Road Conditions (within active freshness window)
            freshness_cutoff = now_utc - timedelta(days=self.hazard_recency_days)

            rc_stmt = select(RoadConditionReport).where(
                RoadConditionReport.status == "VERIFIED",
                RoadConditionReport.verified_at.is_not(None),
                RoadConditionReport.verified_at >= freshness_cutoff,
                func.ST_DWithin(
                    cast(RoadConditionReport.location, Geography),
                    cast(route.route_geometry, Geography),
                    100.0,
                ),
            )
            rc_res = await db.execute(rc_stmt)
            matched_rc = rc_res.scalars().all()

            # Step 4b: Query expired verified reports to distinguish expired historical evidence from complete absence of evidence
            expired_rc_stmt = select(func.count(RoadConditionReport.id)).where(
                RoadConditionReport.status == "VERIFIED",
                RoadConditionReport.verified_at.is_not(None),
                RoadConditionReport.verified_at < freshness_cutoff,
                func.ST_DWithin(
                    cast(RoadConditionReport.location, Geography),
                    cast(route.route_geometry, Geography),
                    100.0,
                ),
            )
            expired_rc_count = (await db.execute(expired_rc_stmt)).scalar() or 0
            if expired_rc_count > 0:
                logger.info(
                    "Route %s has %d expired verified road condition report(s) outside the %d-day window. "
                    "Expired evidence does not imply road is safe; unassessed risk status preserved under Candidate C.",
                    route_id,
                    expired_rc_count,
                    self.hazard_recency_days,
                )

            # Step 4c: Check for verified reports with missing verification timestamps
            missing_ts_stmt = select(func.count(RoadConditionReport.id)).where(
                RoadConditionReport.status == "VERIFIED",
                RoadConditionReport.verified_at.is_(None),
                func.ST_DWithin(
                    cast(RoadConditionReport.location, Geography),
                    cast(route.route_geometry, Geography),
                    100.0,
                ),
            )
            missing_ts_count = (await db.execute(missing_ts_stmt)).scalar() or 0
            if missing_ts_count > 0:
                logger.warning(
                    "Route %s has %d verified road condition report(s) with missing verified_at timestamps. "
                    "Reports without trustworthy verification timestamps are excluded from active alerts.",
                    route_id,
                    missing_ts_count,
                )

            # Step 4c: Spatial query for Historical Landslide Records within 200.0 meters (WGS-84 Geography meters)
            ls_stmt = select(LandslideRecord).where(
                func.ST_DWithin(
                    cast(LandslideRecord.location, Geography),
                    cast(route.route_geometry, Geography),
                    200.0,
                )
            )
            ls_res = await db.execute(ls_stmt)
            matched_landslides = ls_res.scalars().all()

            # Step 5: Multi-Point Corridor Weather Sampling from Open-Meteo
            # Samples representative points along the route corridor:
            # 1. Route origin
            # 2. Key microclimates (verified intersecting mountain passes / ghats)
            # 3. Intermediate corridor waypoints and destination for longer routes
            # Enforces deterministic geodesic spacing and strict maximum cap.
            weather_sample_points = self._resolve_weather_sample_points(
                coords, matched_ghats
            )
            sampled_weather_list: List[Dict[str, Any]] = []

            # Fetch weather samples concurrently.
            weather_results = await asyncio.gather(
                *[
                    self.weather_client.get_current_weather(
                        lat=s_lat, lng=s_lng
                    )
                    for s_lat, s_lng, _ in weather_sample_points
                ],
                return_exceptions=True,
            )

            # Save successful results sequentially.
            for (s_lat, s_lng, loc_label), w_data in zip(
                weather_sample_points, weather_results
            ):
                if isinstance(w_data, Exception):
                    logger.warning(
                        "Weather provider retrieval degraded for %s (%f, %f): %s",
                        loc_label,
                        s_lat,
                        s_lng,
                        str(w_data),
                    )
                    continue

                if w_data:
                    w_rec = WeatherRecord(
                        analysis_id=analysis.id,
                        location=f"SRID=4326;POINT({s_lng} {s_lat})",
                        temperature_c=w_data.get("temperature_c"),
                        condition=w_data.get("condition"),
                        visibility_meters=w_data.get("visibility_meters"),
                        precipitation_mm=w_data.get("precipitation_mm"),
                        wind_speed_kmh=w_data.get("wind_speed_kmh"),
                        recorded_at=w_data.get("recorded_at") or now_utc,
                    )
                    db.add(w_rec)

                    sampled_weather_list.append(
                        {
                            "lat": s_lat,
                            "lng": s_lng,
                            "label": loc_label,
                            "data": w_data,
                        }
                    )
            # Step 6: Alert generation and section hazard association
            total_alerts = 0

            section_factors: Dict[UUID, List[Dict[str, Any]]] = {
                sec.id: [] for sec in created_sections
            }

            section_feature_inputs: Dict[UUID, Dict[str, Any]] = {
                sec.id: {
                    "ghat": None,
                    "hotspot": None,
                    "landslide": None,
                    "road_conditions": [],
                    "road_condition_severity": "NONE",
                }
                for sec in created_sections
            }

            # 6a. Accident Hotspots: batched nearest-section matching
            hotspot_section_map = {}

            if matched_hotspots and created_sections:
                hotspot_ids = [hs.id for hs in matched_hotspots]

                hs_distance = func.ST_Distance(
                    cast(RouteSection.geometry, Geography),
                    cast(Hotspot.center_point, Geography),
                )

                hotspot_ranked_stmt = (
                    select(
                        Hotspot.id.label("hotspot_id"),
                        RouteSection.id.label("section_id"),
                        func.row_number()
                        .over(
                            partition_by=Hotspot.id,
                            order_by=(hs_distance, RouteSection.section_index),
                        )
                        .label("rn"),
                    )
                    .join(RouteSection, RouteSection.analysis_id == analysis.id)
                    .where(
                        Hotspot.id.in_(hotspot_ids),
                        func.ST_DWithin(
                            cast(RouteSection.geometry, Geography),
                            cast(Hotspot.center_point, Geography),
                            Hotspot.radius_meters,
                        ),
                    )
                ).subquery()

                hotspot_match_stmt = select(
                    hotspot_ranked_stmt.c.hotspot_id, hotspot_ranked_stmt.c.section_id
                ).where(hotspot_ranked_stmt.c.rn == 1)

                hotspot_matches = (await db.execute(hotspot_match_stmt)).all()

                hotspot_section_map = {
                    row.hotspot_id: row.section_id for row in hotspot_matches
                }

            for hs in matched_hotspots:
                matching_section_id = hotspot_section_map.get(hs.id)

                if matching_section_id:
                    alert = SafetyAlert(
                        section_id=matching_section_id,
                        alert_type="accident_hotspot",
                        severity=(
                            "HIGH"
                            if hs.risk_level in ["HIGH", "CRITICAL"]
                            else "MEDIUM"
                        ),
                        message=f"Approaching identified accident hotspot with {hs.total_accidents} historical incidents",
                        location=hs.center_point,
                    )
                    db.add(alert)
                    total_alerts += 1

                    section_factors[matching_section_id].append(
                        {
                            "type": "verified_black_spot",
                            "value": float(hs.total_accidents),
                            "weight": 1.0,
                        }
                    )

                    section_feature_inputs[matching_section_id]["hotspot"] = {
                        "risk_level": hs.risk_level,
                        "total_accidents": hs.total_accidents,
                        "radius_meters": hs.radius_meters,
                        "distance_meters": 0.0,
                    }
                    # 6b. Ghat Sections: batched nearest-section matching
            seen_ghat_corridors = set()
            unique_ghats = []

            for ghat in matched_ghats:
                corridor_key = (ghat.name or "").strip().lower()
                if corridor_key in seen_ghat_corridors:
                    continue

                seen_ghat_corridors.add(corridor_key)
                unique_ghats.append(ghat)

            ghat_section_map = {}

            if unique_ghats and created_sections:
                ghat_ids = [ghat.id for ghat in unique_ghats]

                ghat_distance = func.ST_Distance(
                    cast(GhatSection.geometry, Geography),
                    cast(RouteSection.geometry, Geography),
                )

                ghat_ranked_stmt = (
                    select(
                        GhatSection.id.label("ghat_id"),
                        RouteSection.id.label("section_id"),
                        func.row_number()
                        .over(
                            partition_by=GhatSection.id,
                            order_by=(ghat_distance, RouteSection.section_index),
                        )
                        .label("rn"),
                    )
                    .select_from(GhatSection)
                    .join(RouteSection, RouteSection.analysis_id == analysis.id)
                    .where(GhatSection.id.in_(ghat_ids))
                ).subquery()

                ghat_match_stmt = select(
                    ghat_ranked_stmt.c.ghat_id, ghat_ranked_stmt.c.section_id
                ).where(ghat_ranked_stmt.c.rn == 1)

                ghat_matches = (await db.execute(ghat_match_stmt)).all()

                ghat_section_map = {row.ghat_id: row.section_id for row in ghat_matches}

            for ghat in unique_ghats:
                matching_section_id = ghat_section_map.get(ghat.id)

                if matching_section_id:
                    ghat_geom = (
                        func.ST_GeogFromText(ghat.geometry)
                        if isinstance(ghat.geometry, str)
                        else cast(ghat.geometry, Geography)
                    )

                    source_str = f" ({ghat.source})" if ghat.source else ""
                    turns_str = (
                        f" with {ghat.sharp_turn_count} sharp turns"
                        if ghat.sharp_turn_count
                        else ""
                    )

                    alert = SafetyAlert(
                        section_id=matching_section_id,
                        alert_type="ghat_section",
                        severity="MEDIUM",
                        message=f"Ghat section ahead: {ghat.name}{turns_str}{source_str}. Steep gradient with sharp curves; adverse weather caution.",
                        location=func.ST_Centroid(ghat_geom),
                    )
                    db.add(alert)
                    total_alerts += 1

                    section_factors[matching_section_id].append(
                        {
                            "type": "ghat_pass_presence",
                            "value": (
                                float(ghat.sharp_turn_count)
                                if ghat.sharp_turn_count
                                else 1.0
                            ),
                            "weight": 1.0,
                        }
                    )

                    section_feature_inputs[matching_section_id]["ghat"] = {
                        "name": ghat.name,
                        "elevation_gain_meters": ghat.elevation_gain_meters,
                        "sharp_turn_count": ghat.sharp_turn_count,
                    }
            # 6c. Verified Community Road Conditions: batched nearest-section matching
            road_condition_section_map = {}

            if matched_rc and created_sections:
                report_ids = [report.id for report in matched_rc]

                rc_distance = func.ST_Distance(
                    cast(RoadConditionReport.location, Geography),
                    cast(RouteSection.geometry, Geography),
                )

                rc_ranked_stmt = (
                    select(
                        RoadConditionReport.id.label("report_id"),
                        RouteSection.id.label("section_id"),
                        func.row_number()
                        .over(
                            partition_by=RoadConditionReport.id,
                            order_by=(rc_distance, RouteSection.section_index),
                        )
                        .label("rn"),
                    )
                    .select_from(RoadConditionReport)
                    .join(RouteSection, RouteSection.analysis_id == analysis.id)
                    .where(
                        RoadConditionReport.id.in_(report_ids),
                        func.ST_DWithin(
                            cast(RoadConditionReport.location, Geography),
                            cast(RouteSection.geometry, Geography),
                            100.0,
                        ),
                    )
                ).subquery()

                rc_match_stmt = select(
                    rc_ranked_stmt.c.report_id, rc_ranked_stmt.c.section_id
                ).where(rc_ranked_stmt.c.rn == 1)

                rc_matches = (await db.execute(rc_match_stmt)).all()

                road_condition_section_map = {
                    row.report_id: row.section_id for row in rc_matches
                }

            for report in matched_rc:
                matching_sec_id = road_condition_section_map.get(report.id)

                if matching_sec_id:
                    alert = SafetyAlert(
                        section_id=matching_sec_id,
                        alert_type=f"road_hazard_{report.hazard_type.lower()}",
                        severity=(
                            report.severity.upper() if report.severity else "MEDIUM"
                        ),
                        message=f"Reported road hazard: {report.hazard_type} - {report.description or 'Caution advised'}",
                        location=report.location,
                    )
                    db.add(alert)
                    total_alerts += 1

                    section_factors[matching_sec_id].append(
                        {
                            "type": f"road_hazard_{report.hazard_type.lower()}",
                            "value": 1.0,
                            "weight": 1.0,
                        }
                    )

                    section_feature_inputs[matching_sec_id]["road_conditions"].append(
                        {
                            "hazard_type": report.hazard_type,
                            "severity": report.severity,
                        }
                    )

                    cur_sev = section_feature_inputs[matching_sec_id][
                        "road_condition_severity"
                    ]
                    rep_sev = (report.severity or "MEDIUM").upper()
                    sev_rank = {
                        "NONE": 0,
                        "LOW": 1,
                        "MEDIUM": 2,
                        "HIGH": 3,
                        "CRITICAL": 4,
                    }

                    if sev_rank.get(rep_sev, 2) > sev_rank.get(cur_sev, 0):
                        section_feature_inputs[matching_sec_id][
                            "road_condition_severity"
                        ] = rep_sev
                        # 6d. Historical Landslide Records: batch-match to nearest section within 200 meters
            if matched_landslides:
                landslide_ids = [ls.id for ls in matched_landslides]

                ls_distance = func.ST_Distance(
                    cast(LandslideRecord.location, Geography),
                    cast(RouteSection.geometry, Geography),
                )

                ls_ranked_stmt = (
                    select(
                        LandslideRecord.id.label("landslide_id"),
                        RouteSection.id.label("section_id"),
                        func.row_number()
                        .over(
                            partition_by=LandslideRecord.id,
                            order_by=(ls_distance, RouteSection.section_index),
                        )
                        .label("rn"),
                    )
                    .select_from(LandslideRecord)
                    .join(RouteSection, RouteSection.analysis_id == analysis.id)
                    .where(
                        LandslideRecord.id.in_(landslide_ids),
                        func.ST_DWithin(
                            cast(LandslideRecord.location, Geography),
                            cast(RouteSection.geometry, Geography),
                            200.0,
                        ),
                    )
                ).subquery()

                ls_match_stmt = select(
                    ls_ranked_stmt.c.landslide_id, ls_ranked_stmt.c.section_id
                ).where(ls_ranked_stmt.c.rn == 1)

                ls_matches = (await db.execute(ls_match_stmt)).all()

                landslide_section_map = {
                    row.landslide_id: row.section_id for row in ls_matches
                }

                for ls in matched_landslides:
                    matching_sec_id = landslide_section_map.get(ls.id)

                    if matching_sec_id:
                        ls_severity = (
                            ls.severity.upper()
                            if ls.severity and ls.severity.strip()
                            else "UNKNOWN"
                        )
                        event_date_str = (
                            f"on {ls.event_date.isoformat()}"
                            if ls.event_date
                            else "undated"
                        )
                        desc_detail = f" — {ls.description}" if ls.description else ""

                        alert = SafetyAlert(
                            section_id=matching_sec_id,
                            alert_type="historical_landslide",
                            severity=ls_severity,
                            message=(
                                f"Historical landslide record ({event_date_str}){desc_detail}. "
                                "Historical event record only; does not represent an active warning or imminent slope failure."
                            ),
                            location=ls.location,
                        )
                        db.add(alert)
                        total_alerts += 1

                        section_factors[matching_sec_id].append(
                            {
                                "type": "historical_landslide_proximity",
                                "value": 1.0,
                                "weight": 1.0,
                            }
                        )

                        section_feature_inputs[matching_sec_id]["landslide"] = {
                            "distance_meters": 0.0
                        }
            # 6e. Visibility Warnings from live weather observations
            for w_sample in sampled_weather_list:
                w_data = w_sample["data"]
                vis_m = w_data.get("visibility_meters")
                vis_info = classify_visibility(vis_m)
                if vis_info["level"] in ("SEVERE", "LOW") and created_sections:
                    w_pt = f"SRID=4326;POINT({w_sample['lng']} {w_sample['lat']})"
                    nearest_sec_stmt = (
                        select(RouteSection.id)
                        .where(RouteSection.analysis_id == analysis.id)
                        .order_by(
                            func.ST_Distance(
                                cast(RouteSection.geometry, Geography),
                                func.ST_GeogFromText(w_pt),
                            ),
                            RouteSection.section_index,
                        )
                        .limit(1)
                    )
                    matching_sec_id = (
                        await db.execute(nearest_sec_stmt)
                    ).scalar_one_or_none()
                    if matching_sec_id:
                        is_severe = vis_info["level"] == "SEVERE"
                        alert = SafetyAlert(
                            section_id=matching_sec_id,
                            alert_type=(
                                "severe_visibility" if is_severe else "low_visibility"
                            ),
                            severity="HIGH" if is_severe else "MEDIUM",
                            message=vis_info["warning"]
                            or "Reduced visibility detected.",
                            location=w_pt,
                        )
                        db.add(alert)
                        total_alerts += 1
                        section_factors[matching_sec_id].append(
                            {
                                "type": (
                                    "severe_visibility"
                                    if is_severe
                                    else "low_visibility"
                                ),
                                "value": float(vis_m) if vis_m is not None else 0.0,
                                "weight": 1.0,
                            }
                        )

            # Step 7: Random Forest Risk Classification (LOW / MEDIUM / HIGH)
            classifier = RiskClassifier.load_or_train()
            high_count = 0
            medium_count = 0
            low_count = 0
            weighted_score_sum = 0.0
            total_len_m = 0.0

            for sec in created_sections:
                s_coords = section_coords_map.get(sec.id, [])
                sec_inputs = section_feature_inputs.get(sec.id, {})

                # Match nearest sampled weather observation to this section's midpoint
                nearest_weather = None
                if sampled_weather_list and s_coords:
                    mid_lon = sum(c[0] for c in s_coords) / len(s_coords)
                    mid_lat = sum(c[1] for c in s_coords) / len(s_coords)
                    nearest_sample = min(
                        sampled_weather_list,
                        key=lambda ws: _haversine_meters(
                            mid_lat, mid_lon, ws["lat"], ws["lng"]
                        ),
                    )
                    nearest_weather = nearest_sample["data"]

                features = RouteSectionFeatureExtractor.extract_section_features(
                    section_id=sec.id,
                    section_index=sec.section_index,
                    coordinates=s_coords,
                    length_meters=sec.length_meters,
                    intersecting_ghat=sec_inputs.get("ghat"),
                    nearest_hotspot=sec_inputs.get("hotspot"),
                    nearest_landslide=sec_inputs.get("landslide"),
                    active_road_conditions=sec_inputs.get("road_conditions"),
                    weather_observation=nearest_weather,
                )
                # Map extracted feature names to Random Forest classifier names
                features.update(
                    {
                        "bearing_changes": features.get("bearing_change_deg"),
                        "has_ghat": features.get("is_ghat_section", 0),
                        "ghat_elevation_m": features.get("ghat_elevation_gain_m"),
                        "ghat_sharp_turns": features.get("ghat_sharp_turn_count", 0),
                        "hotspot_risk_level": features.get(
                            "hotspot_cluster_risk", "NONE"
                        ),
                        "hotspot_dist_m": features.get("nearest_hotspot_dist_m"),
                        "landslide_dist_m": features.get("nearest_landslide_dist_m"),
                        "active_road_condition_count": features.get(
                            "active_road_hazards_count", 0
                        ),
                        "weather_visibility_m": features.get("visibility_meters"),
                        "weather_precip_mm": features.get("precipitation_rate_mm_hr"),
                        "weather_wind_kmh": features.get("wind_speed_kmh"),
                    }
                )
                features["road_condition_severity"] = sec_inputs.get(
                    "road_condition_severity", "NONE"
                )

                prediction = classifier.predict_section(features)
                pred_level = prediction["risk_level"]
                pred_score = prediction["risk_score"]

                # Store actual numeric inputs used by the AI assessment.
                ai_inputs = {
                    "bearing_changes": features.get("bearing_changes"),
                    "ghat_elevation_m": features.get("ghat_elevation_m"),
                    "ghat_sharp_turns": features.get("ghat_sharp_turns"),
                    "hotspot_dist_m": features.get("hotspot_dist_m"),
                    "hotspot_accidents": features.get("hotspot_historical_accidents"),
                    "landslide_dist_m": features.get("landslide_dist_m"),
                    "road_hazard_count": features.get("active_road_condition_count"),
                    "visibility_m": features.get("weather_visibility_m"),
                    "rainfall_mm": features.get("weather_precip_mm"),
                    "wind_kmh": features.get("weather_wind_kmh"),
                }

                for name, value in ai_inputs.items():
                    if value is None:
                        continue

                    try:
                        numeric_value = float(value)
                    except (TypeError, ValueError):
                        continue

                    if not math.isfinite(numeric_value):
                        continue

                    section_factors[sec.id].append(
                        {
                            "type": f"ai_input_{name}",
                            "value": numeric_value,
                            "weight": 0.0,
                        }
                    )

                if pred_level == "HIGH":
                    high_count += 1
                elif pred_level == "MEDIUM":
                    medium_count += 1
                else:
                    low_count += 1

                sec_len = max(float(sec.length_meters or 0.0), 1.0)
                weighted_score_sum += pred_score * sec_len
                total_len_m += sec_len

                assessment = RiskAssessment(
                    id=uuid4(),
                    section_id=sec.id,
                    risk_score=pred_score,
                    risk_level=pred_level,
                    model_version=prediction["model_version"],
                )

                db.add(assessment)

                for f in section_factors.get(sec.id, []):
                    rf = RiskFactor(
                        assessment_id=assessment.id,
                        factor_type=f["type"],
                        value=f["value"],
                        weight=f["weight"],
                    )
                    db.add(rf)

            await db.flush()

            overall_score = (
                round(weighted_score_sum / total_len_m, 4) if total_len_m > 0 else 0.0
            )
            if high_count > 0 or overall_score >= 0.65:
                overall_level = "HIGH"
            elif medium_count > 0 or overall_score >= 0.35:
                overall_level = "MEDIUM"
            else:
                overall_level = "LOW"

            analysis.total_sections = len(created_sections)
            analysis.high_risk_sections = high_count
            analysis.medium_risk_sections = medium_count
            analysis.low_risk_sections = low_count
            analysis.unassessed_sections = 0
            analysis.total_alerts = total_alerts
            analysis.overall_risk_level = overall_level
            analysis.overall_risk_score = overall_score
            analysis.status = "COMPLETED"

            await db.commit()
            await db.refresh(analysis)
            return analysis

        except Exception as e:
            await db.rollback()
            # In a new transaction record failure
            analysis.status = "FAILED"
            analysis.error_message = str(e)
            db.add(analysis)
            await db.commit()
            raise
