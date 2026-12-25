"""
OptiRoad Verified Data Ingestion Pipeline.
Handles validation, coordinate normalization into PostGIS EPSG:4326,
deterministic deduplication, and atomic transactional persistence.
"""

from datetime import datetime, date, timezone
from typing import Dict, Any, List, Optional, Tuple
from uuid import UUID
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, func, and_
from geoalchemy2.shape import to_shape
from shapely.geometry import Point, LineString

from app.models.accident import AccidentType, AccidentRecord
from app.models.terrain import GhatSection, LandslideRecord
from app.models.hotspot import Hotspot, HotspotStatistic
from app.models.road_condition import RoadConditionReport
from app.data_ingestion.sources.accident_types_data import STANDARD_ACCIDENT_TYPES
from app.data_ingestion.sources.ghat_sections_data import VERIFIED_GHAT_SECTIONS
from app.data_ingestion.sources.landslides_data import VERIFIED_LANDSLIDES
from app.data_ingestion.sources.hotspots_data import VERIFIED_HOTSPOTS
from app.data_ingestion.sources.road_conditions_data import VERIFIED_ROAD_CONDITIONS


class IngestionPipeline:
    @staticmethod
    def validate_point_coordinates(lat: Any, lng: Any) -> Tuple[float, float]:
        try:
            f_lat = float(lat)
            f_lng = float(lng)
        except (ValueError, TypeError):
            raise ValueError(f"Invalid coordinate format: lat={lat}, lng={lng}")

        if not (-90.0 <= f_lat <= 90.0):
            raise ValueError(f"Latitude out of bounds [-90, 90]: {f_lat}")
        if not (-180.0 <= f_lng <= 180.0):
            raise ValueError(f"Longitude out of bounds [-180, 180]: {f_lng}")

        return f_lat, f_lng

    @staticmethod
    def validate_linestring_coordinates(coords: Any) -> List[List[float]]:
        if not isinstance(coords, list) or len(coords) < 2:
            raise ValueError("LineString requires a list of at least 2 coordinate pairs [[lng, lat], ...]")

        validated = []
        for pair in coords:
            if not isinstance(pair, (list, tuple)) or len(pair) < 2:
                raise ValueError(f"Malformed coordinate pair in LineString: {pair}")
            lng, lat = float(pair[0]), float(pair[1])
            if not (-180.0 <= lng <= 180.0 and -90.0 <= lat <= 90.0):
                raise ValueError(f"Coordinate pair out of bounds: [{lng}, {lat}]")
            validated.append([lng, lat])

        return validated

    async def ingest_accident_types(self, db: AsyncSession) -> Dict[str, Any]:
        stats = {"dataset": "accident_types", "imported": 0, "updated": 0, "skipped": 0, "rejected": 0, "messages": []}

        for item in STANDARD_ACCIDENT_TYPES:
            name = item.get("name")
            desc = item.get("description")
            if not name:
                stats["rejected"] += 1
                stats["messages"].append("Missing required field 'name'")
                continue

            stmt = select(AccidentType).where(AccidentType.name == name)
            res = await db.execute(stmt)
            existing = res.scalar_one_or_none()

            if existing:
                if existing.description != desc:
                    existing.description = desc
                    stats["updated"] += 1
                else:
                    stats["skipped"] += 1
            else:
                db.add(AccidentType(name=name, description=desc))
                stats["imported"] += 1

        await db.commit()
        return stats

    async def ingest_ghat_sections(self, db: AsyncSession) -> Dict[str, Any]:
        stats = {"dataset": "ghat_sections", "imported": 0, "updated": 0, "skipped": 0, "rejected": 0, "messages": []}

        for item in VERIFIED_GHAT_SECTIONS:
            name = item.get("name")
            coords = item.get("coordinates")
            if not name or not coords:
                stats["rejected"] += 1
                stats["messages"].append(f"Ghat section missing name or coordinates: {name}")
                continue

            try:
                validated_coords = self.validate_linestring_coordinates(coords)
            except ValueError as e:
                stats["rejected"] += 1
                stats["messages"].append(f"Rejected ghat '{name}': {str(e)}")
                continue

            wkt_points = ", ".join(f"{c[0]} {c[1]}" for c in validated_coords)
            wkt = f"SRID=4326;LINESTRING({wkt_points})"

            stmt = select(GhatSection).where(GhatSection.name == name)
            res = await db.execute(stmt)
            existing = res.scalar_one_or_none()

            if existing:
                existing.region = item.get("region")
                existing.elevation_gain_meters = item.get("elevation_gain_meters")
                existing.sharp_turn_count = item.get("sharp_turn_count", 0)
                existing.poor_visibility_prone = item.get("poor_visibility_prone", False)
                existing.source = item.get("source")
                existing.geometry = wkt
                stats["updated"] += 1
            else:
                ghat = GhatSection(
                    name=name,
                    region=item.get("region"),
                    elevation_gain_meters=item.get("elevation_gain_meters"),
                    sharp_turn_count=item.get("sharp_turn_count", 0),
                    poor_visibility_prone=item.get("poor_visibility_prone", False),
                    source=item.get("source"),
                    geometry=wkt,
                )
                db.add(ghat)
                stats["imported"] += 1

        await db.commit()
        return stats

    async def ingest_landslides(self, db: AsyncSession) -> Dict[str, Any]:
        stats = {"dataset": "landslides", "imported": 0, "updated": 0, "skipped": 0, "rejected": 0, "messages": []}

        for item in VERIFIED_LANDSLIDES:
            ghat_name = item.get("ghat_name")
            lat = item.get("latitude")
            lng = item.get("longitude")
            event_date_str = item.get("event_date")

            try:
                v_lat, v_lng = self.validate_point_coordinates(lat, lng)
            except ValueError as e:
                stats["rejected"] += 1
                stats["messages"].append(f"Rejected landslide: {str(e)}")
                continue

            # Lookup parent GhatSection by name
            ghat_res = await db.execute(select(GhatSection).where(GhatSection.name == ghat_name))
            ghat = ghat_res.scalar_one_or_none()
            if not ghat:
                stats["rejected"] += 1
                stats["messages"].append(f"Parent ghat '{ghat_name}' not found for landslide record")
                continue

            point_wkt = f"SRID=4326;POINT({v_lng} {v_lat})"
            ev_date = datetime.strptime(event_date_str, "%Y-%m-%d").date() if event_date_str else None

            # Deduplication: match on ghat_section_id, event_date, and proximity < 50m
            dup_stmt = select(LandslideRecord).where(
                LandslideRecord.ghat_section_id == ghat.id,
                LandslideRecord.event_date == ev_date,
                func.ST_DWithin(LandslideRecord.location, func.ST_GeogFromText(point_wkt), 50.0)
            )
            dup_res = await db.execute(dup_stmt)
            existing = dup_res.scalar_one_or_none()

            if existing:
                existing.severity = item.get("severity")
                existing.description = item.get("description")
                stats["updated"] += 1
            else:
                db.add(LandslideRecord(
                    ghat_section_id=ghat.id,
                    location=point_wkt,
                    event_date=ev_date,
                    severity=item.get("severity", "MEDIUM"),
                    description=item.get("description"),
                ))
                stats["imported"] += 1

        await db.commit()
        return stats

    async def ingest_hotspots(self, db: AsyncSession) -> Dict[str, Any]:
        stats = {"dataset": "hotspots", "imported": 0, "updated": 0, "skipped": 0, "rejected": 0, "messages": []}

        for item in VERIFIED_HOTSPOTS:
            lat = item.get("latitude")
            lng = item.get("longitude")
            risk_level = item.get("risk_level", "HIGH")
            total_accidents = item.get("total_accidents", 0)

            try:
                v_lat, v_lng = self.validate_point_coordinates(lat, lng)
            except ValueError as e:
                stats["rejected"] += 1
                stats["messages"].append(f"Rejected hotspot: {str(e)}")
                continue

            point_wkt = f"SRID=4326;POINT({v_lng} {v_lat})"
            radius = float(item.get("radius_meters", 500.0))

            # Deduplication: match existing hotspot within 50 meters
            dup_stmt = select(Hotspot).where(
                func.ST_DWithin(Hotspot.center_point, func.ST_GeogFromText(point_wkt), 50.0)
            )
            dup_res = await db.execute(dup_stmt)
            existing = dup_res.scalar_one_or_none()

            if existing:
                existing.radius_meters = radius
                existing.risk_level = risk_level
                existing.total_accidents = total_accidents
                hotspot_id = existing.id
                stats["updated"] += 1
            else:
                new_hs = Hotspot(
                    center_point=point_wkt,
                    radius_meters=radius,
                    risk_level=risk_level,
                    total_accidents=total_accidents,
                )
                db.add(new_hs)
                await db.flush()
                hotspot_id = new_hs.id
                stats["imported"] += 1

            # Ingest associated HotspotStatistic breakdowns
            stats_list = item.get("statistics", [])
            for st in stats_list:
                type_id = st.get("accident_type_id")
                count = st.get("count", 0)
                pct = st.get("percentage", 0.0)

                stat_stmt = select(HotspotStatistic).where(
                    HotspotStatistic.hotspot_id == hotspot_id,
                    HotspotStatistic.accident_type_id == type_id
                )
                stat_res = await db.execute(stat_stmt)
                existing_stat = stat_res.scalar_one_or_none()

                if existing_stat:
                    existing_stat.count = count
                    existing_stat.percentage = pct
                else:
                    db.add(HotspotStatistic(
                        hotspot_id=hotspot_id,
                        accident_type_id=type_id,
                        count=count,
                        percentage=pct,
                    ))

        await db.commit()
        return stats

    async def ingest_road_conditions(self, db: AsyncSession) -> Dict[str, Any]:
        stats = {"dataset": "road_conditions", "imported": 0, "updated": 0, "skipped": 0, "rejected": 0, "messages": []}

        for item in VERIFIED_ROAD_CONDITIONS:
            lat = item.get("latitude")
            lng = item.get("longitude")
            hazard_type = item.get("hazard_type")
            severity = item.get("severity", "MEDIUM")

            try:
                v_lat, v_lng = self.validate_point_coordinates(lat, lng)
            except ValueError as e:
                stats["rejected"] += 1
                stats["messages"].append(f"Rejected road condition: {str(e)}")
                continue

            point_wkt = f"SRID=4326;POINT({v_lng} {v_lat})"

            # Deduplication: match on hazard_type and proximity < 30m
            dup_stmt = select(RoadConditionReport).where(
                RoadConditionReport.hazard_type == hazard_type,
                func.ST_DWithin(RoadConditionReport.location, func.ST_GeogFromText(point_wkt), 30.0)
            )
            dup_res = await db.execute(dup_stmt)
            existing = dup_res.scalar_one_or_none()

            if existing:
                existing.severity = severity
                existing.description = item.get("description")
                existing.status = item.get("status", "VERIFIED")
                existing.photo_url = item.get("photo_url")
                existing.verified_at = datetime.now(timezone.utc)
                stats["updated"] += 1
            else:
                db.add(RoadConditionReport(
                    location=point_wkt,
                    hazard_type=hazard_type,
                    severity=severity,
                    description=item.get("description"),
                    photo_url=item.get("photo_url"),
                    status=item.get("status", "VERIFIED"),
                    reported_at=datetime.now(timezone.utc),
                    verified_at=datetime.now(timezone.utc),
                ))
                stats["imported"] += 1

        await db.commit()
        return stats

    async def run_all(self, db: AsyncSession) -> List[Dict[str, Any]]:
        results = []
        results.append(await self.ingest_accident_types(db))
        results.append(await self.ingest_ghat_sections(db))
        results.append(await self.ingest_landslides(db))
        results.append(await self.ingest_hotspots(db))
        results.append(await self.ingest_road_conditions(db))
        return results
