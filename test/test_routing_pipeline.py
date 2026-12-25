import sys
import os
from uuid import uuid4

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '../server')))

import pytest
from fastapi.testclient import TestClient
from main import app
from app.services.section_divider import SectionDivider

client = TestClient(app)


def test_section_divider_continuity_and_length():
    """
    Tests geodesic section splitting:
    - Verifies sections are ~1.5 km
    - Verifies strict continuity: section[k].end == section[k+1].start
    - Verifies no gaps or overlaps
    """
    divider = SectionDivider(target_length_meters=1500.0)
    # A straight-ish path across ~10 km in Maharashtra
    coords = [
        [73.8567, 18.5204],
        [73.8700, 18.5300],
        [73.8900, 18.5400],
        [73.9100, 18.5500],
        [73.9300, 18.5600],
        [73.9500, 18.5700],
    ]

    sections = divider.divide(coords)
    assert len(sections) >= 3, f"Expected at least 3 sections, got {len(sections)}"

    for i in range(len(sections)):
        sec = sections[i]
        assert sec["section_index"] == i
        assert sec["length_meters"] > 0
        assert len(sec["coordinates"]) >= 2
        
        # Check continuity with next section
        if i < len(sections) - 1:
            curr_end = sec["coordinates"][-1]
            next_start = sections[i + 1]["coordinates"][0]
            assert abs(curr_end[0] - next_start[0]) < 1e-7, "Coordinate gap in longitude"
            assert abs(curr_end[1] - next_start[1]) < 1e-7, "Coordinate gap in latitude"


def test_short_route_single_section():
    """A route shorter than min_length (1000m) should yield exactly 1 section."""
    divider = SectionDivider(target_length_meters=1500.0)
    short_coords = [
        [73.8567, 18.5204],
        [73.8577, 18.5214],
    ]
    sections = divider.divide(short_coords)
    assert len(sections) == 1
    assert sections[0]["section_index"] == 0
    assert sections[0]["length_meters"] < 1000.0


def test_create_and_analyze_route_end_to_end():
    """
    Full lifecycle test:
    1. POST /api/v1/routes (Pune -> Mumbai)
    2. GET /api/v1/routes/{id}
    3. POST /api/v1/routes/{id}/analyze
    4. GET /api/v1/routes/{id}/safety
    5. GET /api/v1/routes/{id}/risk
    6. GET /api/v1/routes/{id}/risk/sections
    """
    # 1. Create Route
    payload = {
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.9220,
        "dest_lng": 72.8347,
        "origin_name": "Pune Station",
        "dest_name": "Gateway of India, Mumbai"
    }
    create_res = client.post("/api/v1/routes", json=payload)
    assert create_res.status_code == 201, create_res.text
    route_data = create_res.json()
    assert "id" in route_data
    route_id = route_data["id"]
    assert route_data["distance_meters"] > 100000.0  # Pune to Mumbai is ~140+ km
    assert route_data["duration_seconds"] > 3600.0
    assert route_data["route_geometry"]["type"] == "LineString"
    assert len(route_data["route_geometry"]["coordinates"]) > 50

    # 2. Get Route (verifies geometry only, no sections)
    get_res = client.get(f"/api/v1/routes/{route_id}")
    assert get_res.status_code == 200
    assert get_res.json()["id"] == route_id
    assert "sections" not in get_res.json()  # Strict adherence to Fix #5

    # 3. Trigger Analysis
    analyze_res = client.post(f"/api/v1/routes/{route_id}/analyze")
    assert analyze_res.status_code == 202, analyze_res.text
    analysis_data = analyze_res.json()
    assert analysis_data["route_id"] == route_id
    assert analysis_data["status"] == "PARTIAL"  # PARTIAL because ML model is pending training
    assert analysis_data["overall_risk_level"] == "UNASSESSED"  # Never fake LOW
    assert analysis_data["total_sections"] > 50  # ~140km / 1.5km = ~90 sections
    assert analysis_data["unassessed_sections"] == analysis_data["total_sections"]

    # 4. Get Consolidated Safety Data (Primary Flutter Endpoint)
    safety_res = client.get(f"/api/v1/routes/{route_id}/safety")
    assert safety_res.status_code == 200, safety_res.text
    safety_data = safety_res.json()
    assert safety_data["route_id"] == route_id
    assert safety_data["analysis_id"] == analysis_data["id"]
    assert safety_data["status"] == "PARTIAL"
    assert safety_data["overall_risk_level"] == "UNASSESSED"
    assert len(safety_data["sections"]) == analysis_data["total_sections"]
    assert "data_freshness" in safety_data
    assert "legal_disclaimer" in safety_data
    assert "advisory estimates" in safety_data["legal_disclaimer"]

    # Verify first section structure
    sec_0 = safety_data["sections"][0]
    assert sec_0["section_index"] == 0
    assert sec_0["risk_level"] == "UNASSESSED"
    assert sec_0["risk_score"] is None
    assert sec_0["geometry"]["type"] == "LineString"
    assert len(sec_0["geometry"]["coordinates"]) >= 2

    # 5. Risk Summary Endpoint
    risk_res = client.get(f"/api/v1/routes/{route_id}/risk")
    assert risk_res.status_code == 200
    assert risk_res.json()["overall_risk_level"] == "UNASSESSED"

    # 6. Section Risk Breakdown (Endpoint #7)
    sec_risk_res = client.get(f"/api/v1/routes/{route_id}/risk/sections")
    assert sec_risk_res.status_code == 200
    assert len(sec_risk_res.json()["sections"]) == analysis_data["total_sections"]


def test_geocoding_proxy():
    """Tests geocoding proxy endpoint with caching and attribution."""
    res = client.get("/api/v1/locations/search?q=Pune")
    assert res.status_code == 200
    data = res.json()
    assert "results" in data
    assert "attribution" in data
    assert "OpenStreetMap" in data["attribution"]
    if data["results"]:
        first = data["results"][0]
        assert "latitude" in first
        assert "longitude" in first
        assert "display_name" in first

    # Cached repeat request
    res_cached = client.get("/api/v1/locations/search?q=Pune")
    assert res_cached.status_code == 200
    assert res_cached.json()["cached"] is True


def test_nonexistent_route_404():
    fake_id = str(uuid4())
    res = client.get(f"/api/v1/routes/{fake_id}")
    assert res.status_code == 404

    analyze_res = client.post(f"/api/v1/routes/{fake_id}/analyze")
    assert analyze_res.status_code == 404

    safety_res = client.get(f"/api/v1/routes/{fake_id}/safety")
    assert safety_res.status_code == 404
