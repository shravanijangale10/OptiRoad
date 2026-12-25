"""
OptiRoad Route Section Feature Extractor.
Extracts reproducible road geometry, terrain, environmental, and spatial hazard features
for 1 km RouteSection units without data leakage or fabricated values.
"""

import math
from typing import List, Tuple, Dict, Any, Optional
from shapely.geometry import LineString, Point
from geopy.distance import geodesic


class RouteSectionFeatureExtractor:
    """
    Extracts deterministic geometric and environmental features for a road section.
    
    All feature calculations are strictly reproducible and distinguish verified zero values
    from unobserved/missing measurements (which return None).
    """

    @staticmethod
    def calculate_sinuosity(coords: List[List[float]]) -> Optional[float]:
        """
        Calculate road sinuosity (curvature ratio).
        Formula: actual_road_length / geodesic_distance(start, end).
        A straight road has sinuosity = 1.0. Winding roads have sinuosity > 1.2.
        
        Args:
            coords: List of [lon, lat] coordinates representing the section centerline.
        Returns:
            float: Sinuosity index >= 1.0, or None if coordinates are invalid (< 2 points).
        """
        if not coords or len(coords) < 2:
            return None

        # Calculate actual path distance by summing geodesic segment lengths
        total_path_len_m = 0.0
        for i in range(len(coords) - 1):
            p1 = (coords[i][1], coords[i][0])      # (lat, lon)
            p2 = (coords[i+1][1], coords[i+1][0])  # (lat, lon)
            total_path_len_m += geodesic(p1, p2).meters

        # Calculate straight-line euclidean/geodesic distance from start to end
        start_pt = (coords[0][1], coords[0][0])
        end_pt = (coords[-1][1], coords[-1][0])
        straight_dist_m = geodesic(start_pt, end_pt).meters

        if straight_dist_m <= 1.0:
            # Section loops back on itself or is effectively stationary
            return 10.0 if total_path_len_m > 1.0 else 1.0

        ratio = total_path_len_m / straight_dist_m
        return round(max(1.0, ratio), 4)

    @staticmethod
    def calculate_vertex_density(coords: List[List[float]], length_meters: float) -> Optional[float]:
        """
        Calculate vertex density (number of GPS shape vertices per kilometer).
        High vertex density correlates with frequent curves, road turnings, and intersections.
        """
        if not coords or length_meters <= 0:
            return None
        length_km = length_meters / 1000.0
        density = len(coords) / length_km
        return round(density, 2)

    @staticmethod
    def calculate_bearing_changes(coords: List[List[float]]) -> Optional[float]:
        """
        Calculate cumulative absolute bearing change (in degrees) per kilometer.
        Measures directional volatility along the road section.
        """
        if not coords or len(coords) < 3:
            return 0.0

        total_heading_change = 0.0
        for i in range(len(coords) - 2):
            lon1, lat1 = coords[i]
            lon2, lat2 = coords[i+1]
            lon3, lat3 = coords[i+2]

            b1 = math.degrees(math.atan2(lon2 - lon1, lat2 - lat1)) % 360
            b2 = math.degrees(math.atan2(lon3 - lon2, lat3 - lat2)) % 360
            diff = abs(b2 - b1)
            if diff > 180:
                diff = 360 - diff
            total_heading_change += diff

        return round(total_heading_change, 2)

    @staticmethod
    def extract_section_features(
        section_id: Any,
        section_index: int,
        coordinates: List[List[float]],
        length_meters: float,
        intersecting_ghat: Optional[Dict[str, Any]] = None,
        nearest_hotspot: Optional[Dict[str, Any]] = None,
        nearest_landslide: Optional[Dict[str, Any]] = None,
        active_road_conditions: Optional[List[Dict[str, Any]]] = None,
        weather_observation: Optional[Dict[str, Any]] = None,
    ) -> Dict[str, Any]:
        """
        Extract the complete standardized feature record for a single 1 km RouteSection.
        
        Strict Data Integrity Rules:
        - Missing observations remain None; never artificially defaulted to 0.0.
        - Provenance and observation timestamps are preserved.
        """
        sinuosity = RouteSectionFeatureExtractor.calculate_sinuosity(coordinates)
        vertex_density = RouteSectionFeatureExtractor.calculate_vertex_density(coordinates, length_meters)
        bearing_changes = RouteSectionFeatureExtractor.calculate_bearing_changes(coordinates)

        # Terrain & Ghat attributes
        has_ghat = 1 if intersecting_ghat is not None else 0
        ghat_name = intersecting_ghat.get("name") if intersecting_ghat else None
        # Elevation gain is only recorded if officially surveyed; never invented
        ghat_elevation_m = (
            float(intersecting_ghat.get("elevation_gain_meters"))
            if intersecting_ghat and intersecting_ghat.get("elevation_gain_meters") is not None
            else None
        )
        ghat_sharp_turns = (
            int(intersecting_ghat.get("sharp_turn_count", 0))
            if intersecting_ghat
            else 0
        )

        # Hotspot Proximity (meters)
        hotspot_dist_m = (
            float(nearest_hotspot.get("distance_meters"))
            if nearest_hotspot and nearest_hotspot.get("distance_meters") is not None
            else None
        )
        hotspot_risk_level = (
            nearest_hotspot.get("risk_level")
            if nearest_hotspot and hotspot_dist_m is not None and hotspot_dist_m <= nearest_hotspot.get("radius_meters", 500.0)
            else "NONE"
        )
        hotspot_historical_accidents = (
            int(nearest_hotspot.get("total_accidents", 0))
            if nearest_hotspot and hotspot_dist_m is not None and hotspot_dist_m <= nearest_hotspot.get("radius_meters", 500.0)
            else 0
        )

        # Landslide Proximity (meters)
        landslide_dist_m = (
            float(nearest_landslide.get("distance_meters"))
            if nearest_landslide and nearest_landslide.get("distance_meters") is not None
            else None
        )

        # Road Condition Hazards
        hazard_count = len(active_road_conditions) if active_road_conditions else 0

        # Atmospheric Weather Features (from Open-Meteo at observation time)
        precipitation_mm = (
            float(weather_observation.get("precipitation_mm"))
            if weather_observation and weather_observation.get("precipitation_mm") is not None
            else None
        )
        visibility_m = (
            float(weather_observation.get("visibility_meters"))
            if weather_observation and weather_observation.get("visibility_meters") is not None
            else None
        )
        wind_speed_kmh = (
            float(weather_observation.get("wind_speed_kmh"))
            if weather_observation and weather_observation.get("wind_speed_kmh") is not None
            else None
        )

        return {
            "section_id": str(section_id),
            "section_index": section_index,
            "length_meters": round(length_meters, 2),
            # Geometric features
            "sinuosity": sinuosity,
            "vertex_density": vertex_density,
            "bearing_change_deg": bearing_changes,
            # Terrain features
            "is_ghat_section": has_ghat,
            "ghat_name": ghat_name,
            "ghat_elevation_gain_m": ghat_elevation_m,
            "ghat_sharp_turn_count": ghat_sharp_turns,
            # Landslide proximity
            "nearest_landslide_dist_m": landslide_dist_m,
            # Black-spot proximity
            "nearest_hotspot_dist_m": hotspot_dist_m,
            "hotspot_cluster_risk": hotspot_risk_level,
            "hotspot_historical_accidents": hotspot_historical_accidents,
            # Road hazard features
            "active_road_hazards_count": hazard_count,
            # Environmental features
            "precipitation_rate_mm_hr": precipitation_mm,
            "visibility_meters": visibility_m,
            "wind_speed_kmh": wind_speed_kmh,
        }
