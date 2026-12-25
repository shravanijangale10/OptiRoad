"""
OptiRoad Section Dataset Generator & Spatial Leakage Prevention Engine.
Generates reproducible ML datasets from RouteSection geometries and PostGIS spatial tables.
Implements spatial blocking to prevent geographic data leakage between train and test folds.
"""

import math
from typing import List, Dict, Any, Optional, Tuple
from uuid import UUID
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, func
from geoalchemy2.shape import to_shape
from shapely.geometry import LineString, Point

from app.models.route_analysis import RouteSection, RouteAnalysis
from app.models.terrain import GhatSection, LandslideRecord
from app.models.hotspot import Hotspot
from app.models.road_condition import RoadConditionReport
from app.models.weather import WeatherRecord
from app.ml.feature_extractor import RouteSectionFeatureExtractor


class SpatialLeakageBlocker:
    """
    Assigns sections to spatial clusters to prevent spatial autocorrelation leakage.
    Ensures adjacent sections or sections sharing a black spot or mountain pass remain
    in the same validation fold.
    """

    @staticmethod
    def assign_spatial_group(
        coords: List[List[float]],
        intersecting_ghat_name: Optional[str] = None,
        nearest_hotspot_id: Optional[str] = None,
        nearest_hotspot_dist_m: Optional[float] = None,
    ) -> str:
        """
        Assign a deterministic spatial block identifier.
        Rule 1: If section intersects a named ghat pass, the ghat pass name defines the block.
        Rule 2: If section is within 2500m of a black spot, that black spot defines the block.
        Rule 3: Otherwise, grid-based spatial cell (~10km x 10km grid: 0.1 degree lat/lon) defines the block.
        """
        if intersecting_ghat_name:
            clean_name = intersecting_ghat_name.upper().replace(" ", "_").replace("(", "").replace(")", "")
            return f"CORRIDOR_GHAT_{clean_name}"

        if nearest_hotspot_id and nearest_hotspot_dist_m is not None and nearest_hotspot_dist_m <= 2500.0:
            return f"HOTSPOT_CLUSTER_{str(nearest_hotspot_id)[:8]}"

        # Grid cell by centroid coordinates
        if coords:
            lons = [c[0] for c in coords]
            lats = [c[1] for c in coords]
            mid_lon = round(sum(lons) / len(lons), 1)
            mid_lat = round(sum(lats) / len(lats), 1)
            return f"GRID_{mid_lat:.1f}N_{mid_lon:.1f}E"

        return "UNASSIGNED_CLUSTER"


class SectionDatasetGenerator:
    """
    Generates reproducible feature datasets from PostGIS route sections.
    """

    def __init__(self, db: AsyncSession):
        self.db = db

    async def extract_features_for_analysis(
        self,
        analysis_id: UUID,
    ) -> List[Dict[str, Any]]:
        """
        Extract features for all sections in a completed RouteAnalysis.
        """
        sec_stmt = (
            select(RouteSection)
            .where(RouteSection.analysis_id == analysis_id)
            .order_by(RouteSection.section_index)
        )
        sec_res = await self.db.execute(sec_stmt)
        sections = sec_res.scalars().all()

        dataset: List[Dict[str, Any]] = []

        for sec in sections:
            shape = to_shape(sec.geometry)
            coords = [[float(x), float(y)] for x, y in shape.coords] if isinstance(shape, LineString) else []

            # 1. Query intersecting Ghat section (buffer 50m)
            ghat_stmt = (
                select(GhatSection)
                .where(func.ST_DWithin(GhatSection.geometry, sec.geometry, 50.0))
                .limit(1)
            )
            ghat_res = await self.db.execute(ghat_stmt)
            ghat = ghat_res.scalar_one_or_none()
            ghat_dict = (
                {
                    "name": ghat.name,
                    "elevation_gain_meters": ghat.elevation_gain_meters,
                    "sharp_turn_count": ghat.sharp_turn_count,
                }
                if ghat
                else None
            )

            # 2. Query nearest Hotspot and distance
            hotspot_stmt = (
                select(
                    Hotspot,
                    func.ST_Distance(Hotspot.center_point, sec.geometry).label("dist_m"),
                )
                .order_by(func.ST_Distance(Hotspot.center_point, sec.geometry))
                .limit(1)
            )
            hs_res = await self.db.execute(hotspot_stmt)
            hs_row = hs_res.first()
            hotspot_dict = (
                {
                    "id": str(hs_row[0].id),
                    "risk_level": hs_row[0].risk_level,
                    "total_accidents": hs_row[0].total_accidents,
                    "radius_meters": hs_row[0].radius_meters,
                    "distance_meters": float(hs_row[1]),
                }
                if hs_row
                else None
            )

            # 3. Query nearest Landslide and distance
            ls_stmt = (
                select(
                    LandslideRecord,
                    func.ST_Distance(LandslideRecord.location, sec.geometry).label("dist_m"),
                )
                .order_by(func.ST_Distance(LandslideRecord.location, sec.geometry))
                .limit(1)
            )
            ls_res = await self.db.execute(ls_stmt)
            ls_row = ls_res.first()
            landslide_dict = (
                {
                    "id": str(ls_row[0].id),
                    "distance_meters": float(ls_row[1]),
                }
                if ls_row
                else None
            )

            # 4. Query active road hazards within 50m
            rc_stmt = select(RoadConditionReport).where(
                RoadConditionReport.status == "VERIFIED",
                func.ST_DWithin(RoadConditionReport.location, sec.geometry, 50.0),
            )
            rc_res = await self.db.execute(rc_stmt)
            rc_reports = rc_res.scalars().all()
            rc_list = [{"id": str(r.id), "hazard_type": r.hazard_type} for r in rc_reports]

            # 5. Query Weather for analysis (if recorded)
            w_stmt = (
                select(WeatherRecord)
                .where(WeatherRecord.analysis_id == analysis_id)
                .order_by(WeatherRecord.recorded_at.desc())
                .limit(1)
            )
            w_res = await self.db.execute(w_stmt)
            w_rec = w_res.scalar_one_or_none()
            w_dict = (
                {
                    "precipitation_mm": w_rec.precipitation,
                    "visibility_meters": w_rec.visibility,
                    "wind_speed_kmh": w_rec.wind_speed,
                }
                if w_rec
                else None
            )

            # Extract standardized feature dictionary
            features = RouteSectionFeatureExtractor.extract_section_features(
                section_id=sec.id,
                section_index=sec.section_index,
                coordinates=coords,
                length_meters=sec.length_meters,
                intersecting_ghat=ghat_dict,
                nearest_hotspot=hotspot_dict,
                nearest_landslide=landslide_dict,
                active_road_conditions=rc_list,
                weather_observation=w_dict,
            )

            # Assign spatial leakage block
            spatial_group = SpatialLeakageBlocker.assign_spatial_group(
                coords=coords,
                intersecting_ghat_name=ghat.name if ghat else None,
                nearest_hotspot_id=hotspot_dict["id"] if hotspot_dict else None,
                nearest_hotspot_dist_m=hotspot_dict["distance_meters"] if hotspot_dict else None,
            )
            features["spatial_group_id"] = spatial_group

            # Target Label Evaluation:
            # Explicit constraint: We do NOT label unobserved sections as "LOW" or "0 accidents"
            # If section overlaps a verified black spot within its radius, that black spot defines the label.
            # Otherwise, the section is strictly marked "UNASSESSED" (missing ground-truth).
            if hotspot_dict and hotspot_dict["distance_meters"] <= hotspot_dict["radius_meters"]:
                features["ground_truth_label"] = hotspot_dict["risk_level"]
                features["ground_truth_accidents"] = hotspot_dict["total_accidents"]
                features["label_status"] = "VERIFIED_HOTSPOT"
            else:
                features["ground_truth_label"] = "UNASSESSED"
                features["ground_truth_accidents"] = None  # None, NOT 0!
                features["label_status"] = "UNOBSERVED_OUTCOME"

            dataset.append(features)

        return dataset

    @staticmethod
    def audit_dataset_quality(dataset: List[Dict[str, Any]]) -> Dict[str, Any]:
        """
        Audit the generated dataset for sample size, class imbalance, missingness,
        and spatial group diversity.
        """
        total = len(dataset)
        if total == 0:
            return {"total_records": 0, "status": "EMPTY"}

        labels: Dict[str, int] = {}
        spatial_groups: Dict[str, int] = {}
        missing_counts: Dict[str, int] = {}

        for row in dataset:
            # Labels
            lbl = row.get("ground_truth_label", "UNKNOWN")
            labels[lbl] = labels.get(lbl, 0) + 1

            # Spatial groups
            grp = row.get("spatial_group_id", "UNKNOWN")
            spatial_groups[grp] = spatial_groups.get(grp, 0) + 1

            # Missingness
            for k, v in row.items():
                if v is None:
                    missing_counts[k] = missing_counts.get(k, 0) + 1

        return {
            "total_sections": total,
            "label_distribution": labels,
            "spatial_group_count": len(spatial_groups),
            "spatial_groups": spatial_groups,
            "missing_field_counts": missing_counts,
            "unassessed_ratio": round(labels.get("UNASSESSED", 0) / total, 4) if total > 0 else 0.0,
            "verified_hotspot_ratio": round((total - labels.get("UNASSESSED", 0)) / total, 4) if total > 0 else 0.0,
        }
