from typing import List, Dict, Any, Tuple
from geographiclib.geodesic import Geodesic


class SectionDivider:
    """
    Divides a route polyline into discrete 1.0 - 2.0 km sections using
    exact WGS-84 ellipsoidal geodesic distance and forward direct interpolation.
    Preserves exact geometry, continuity, and avoids coordinate gaps or overlaps.
    """

    def __init__(self, target_length_meters: float = 1500.0, min_length_meters: float = 1000.0, max_length_meters: float = 2000.0):
        self.target_length = target_length_meters
        self.min_length = min_length_meters
        self.max_length = max_length_meters
        self.geod = Geodesic.WGS84

    def _segment_length(self, p1: List[float], p2: List[float]) -> float:
        # p is [lng, lat]
        res = self.geod.Inverse(p1[1], p1[0], p2[1], p2[0])
        return res['s12']

    def _interpolate(self, p1: List[float], p2: List[float], distance_from_p1: float) -> List[float]:
        # Returns [lng, lat] at distance_from_p1 meters from p1 toward p2
        res = self.geod.Inverse(p1[1], p1[0], p2[1], p2[0])
        direct = self.geod.Direct(p1[1], p1[0], res['azi1'], distance_from_p1)
        return [direct['lon2'], direct['lat2']]

    def divide(self, coordinates: List[List[float]]) -> List[Dict[str, Any]]:
        """
        Coordinates format: [[lng, lat], [lng, lat], ...]
        Returns a list of dicts:
        [
            {
                "section_index": int,
                "coordinates": [[lng, lat], ...],
                "length_meters": float
            }, ...
        ]
        """
        if not coordinates or len(coordinates) < 2:
            return [{
                "section_index": 0,
                "coordinates": coordinates,
                "length_meters": 0.0
            }]

        # 1. Compute total geodesic length
        total_length = 0.0
        segment_lengths = []
        for i in range(len(coordinates) - 1):
            slen = self._segment_length(coordinates[i], coordinates[i + 1])
            segment_lengths.append(slen)
            total_length += slen

        # If route is short, return as single section
        if total_length <= self.min_length:
            return [{
                "section_index": 0,
                "coordinates": coordinates,
                "length_meters": round(total_length, 2)
            }]

        # 2. Determine number of sections
        num_sections = max(1, round(total_length / self.target_length))
        nominal_length = total_length / num_sections

        sections: List[Dict[str, Any]] = []
        current_section_coords = [coordinates[0]]
        accumulated_dist_in_section = 0.0
        section_idx = 0

        coord_idx = 0
        curr_p = coordinates[0]

        while coord_idx < len(coordinates) - 1 and section_idx < num_sections - 1:
            next_p = coordinates[coord_idx + 1]
            dist_to_next = self._segment_length(curr_p, next_p)
            needed_dist = nominal_length - accumulated_dist_in_section

            if dist_to_next < needed_dist:
                # Add next vertex and advance
                current_section_coords.append(next_p)
                accumulated_dist_in_section += dist_to_next
                curr_p = next_p
                coord_idx += 1
            else:
                # Split along this segment
                split_p = self._interpolate(curr_p, next_p, needed_dist)
                current_section_coords.append(split_p)
                measured_len = accumulated_dist_in_section + needed_dist

                sections.append({
                    "section_index": section_idx,
                    "coordinates": current_section_coords,
                    "length_meters": round(measured_len, 2)
                })

                # Begin next section exactly at the split point (zero gap!)
                section_idx += 1
                current_section_coords = [split_p]
                accumulated_dist_in_section = 0.0
                curr_p = split_p
                # Do not advance coord_idx since we haven't reached next_p yet

        # Final section gets all remaining coordinates to the destination
        while coord_idx < len(coordinates) - 1:
            next_p = coordinates[coord_idx + 1]
            current_section_coords.append(next_p)
            coord_idx += 1

        # Calculate final section length
        final_len = 0.0
        for i in range(len(current_section_coords) - 1):
            final_len += self._segment_length(current_section_coords[i], current_section_coords[i + 1])

        sections.append({
            "section_index": section_idx,
            "coordinates": current_section_coords,
            "length_meters": round(final_len, 2)
        })

        return sections
