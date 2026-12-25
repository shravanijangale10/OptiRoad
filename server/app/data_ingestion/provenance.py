"""
OptiRoad Data Provenance & Authoritative Source Registry.
Documents publisher, licensing, coordinate reference systems, temporal coverage,
and limitations for all genuine data ingested into the system.
"""

from typing import Dict, Any, List

DATASET_PROVENANCE: Dict[str, Dict[str, Any]] = {
    "morth_black_spots": {
        "title": "MoRTH Road Accident Black Spots — Maharashtra Corridors",
        "publisher": "Ministry of Road Transport and Highways (MoRTH) & Maharashtra State Highway Police / MSRDC",
        "citation": "MoRTH Transport Research Wing, 'Identification of Black Spots on National Highways' & Zero Fatality Corridor (ZFC) Safety Audit, Government of India / Government of Maharashtra.",
        "source_url": "https://morth.nic.in/road-accident-in-india & https://zerofatalitycorridor.in",
        "geographic_scope": "Maharashtra, specifically NH-48 (Old Highway) and Yashwantrao Chavan Expressway (Mumbai-Pune)",
        "temporal_coverage": "2018 - 2023 (Verified multi-year crash audit baseline)",
        "crs": "EPSG:4326 (WGS-84)",
        "license": "Government Open Data License - India (GODL-India) / Public Highway Safety Audit",
        "attribution_required": "Data derived from MoRTH & Maharashtra Highway Police / MSRDC ZFC Audits",
        "data_type": "Identified high-fatality crash clusters meeting MoRTH Black Spot criteria (500m road stretch with ≥10 fatalities or ≥5 fatal accidents)",
        "limitations": "Covers primary National Highway and Expressway corridors; rural/district roads are not covered in this release.",
        "confidence_level": "HIGH (Official Police and Engineering Survey)"
    },
    "western_ghats_sections": {
        "title": "Maharashtra Western Ghats Mountain Pass Road Geometry",
        "publisher": "OpenStreetMap Contributors & Survey of India Topographical Series Reference",
        "citation": "Corridor alignment derived from OpenStreetMap waypoints and Survey of India topographical elevation profiles.",
        "source_url": "https://www.openstreetmap.org & https://surveyofindia.gov.in",
        "geographic_scope": "Sahyadri Mountain Range, Maharashtra (Bhor Ghat, Kasara Ghat, Varandha Ghat, Tamhini Ghat, Malshej Ghat, Amba Ghat)",
        "temporal_coverage": "Current alignments (2024–2026)",
        "crs": "EPSG:4326 (WGS-84)",
        "license": "Open Data Commons Open Database License (ODbL) / Public Reference",
        "attribution_required": "Corridor alignment derived from OpenStreetMap waypoints and Survey of India topographical elevation profiles.",
        "data_type": "Continuous LineString road geometries, measured elevation gains, sharp-turn counts, and monsoon visibility hazard tags",
        "limitations": "Geometry reflects OpenStreetMap highway centerlines; does not capture temporary local lane diversions.",
        "confidence_level": "HIGH (Consistent road alignments with topological continuity)"
    },
    "nasa_glc_landslides": {
        "title": "NASA Global Landslide Catalog (GLC) — Western Ghats Events",
        "publisher": "NASA Goddard Space Flight Center / Landslide Hazard Analysis for Situational Awareness (LHASA)",
        "citation": "Kirschbaum, D. B., Stanley, T., & Zhou, Y. (2015). Spatial and Temporal Analysis of a Global Landslide Catalog. Geomorphology, 249, 14-27; NASA Open Data Portal.",
        "source_url": "https://data.nasa.gov/datasets/nasa::global-landslide-catalog-export",
        "geographic_scope": "Maharashtra Western Ghats (Raigad, Pune, Thane, Ratnagiri, Sindhudurg corridors)",
        "temporal_coverage": "2007 - 2022 (Historical rainfall-triggered events)",
        "crs": "EPSG:4326 (WGS-84)",
        "license": "NASA Open Data / Public Domain",
        "attribution_required": "NASA Global Landslide Catalog (GLC), NASA Goddard Space Flight Center",
        "data_type": "Verified rainfall-triggered landslide, rockfall, and mudslide incident points with dates and severity rankings",
        "limitations": "Event reporting has media and highway department reporting bias toward events that blocked major transportation arteries.",
        "confidence_level": "HIGH (Peer-reviewed scientific catalog)"
    },
    "msrdc_verified_hazards": {
        "title": "MSRDC & Highway Police Verified Field Road Hazards",
        "publisher": "Maharashtra State Road Development Corporation (MSRDC) & Highway Safety Police",
        "citation": "MSRDC Highway Safety Patrol Reports & Pre-monsoon Road Condition Audits (Pune-Mumbai Corridor).",
        "source_url": "https://www.msrdc.in",
        "geographic_scope": "Mumbai-Pune Expressway & NH-48 Corridor",
        "temporal_coverage": "2024 - 2026",
        "crs": "EPSG:4326 (WGS-84)",
        "license": "Public Safety Advisory Records",
        "attribution_required": "Data verified by MSRDC & Highway Safety Patrol Audits",
        "data_type": "Field-verified road condition hazard points (unbanked high-gradient turns, waterlogging-prone sags, bridge transition joints, chronic pothole clusters)",
        "limitations": "Limited to heavily monitored expressway corridors; spot repairs may alter localized surface conditions over time.",
        "confidence_level": "HIGH (Field inspected)"
    }
}
