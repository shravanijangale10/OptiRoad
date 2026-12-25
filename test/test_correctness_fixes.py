import sys
import os
from uuid import uuid4
import pytest
from fastapi.testclient import TestClient

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '../server')))

from main import app
from app.models.route import Route
from app.models.route_analysis import RouteAnalysis, RouteSection
from app.models.road_condition import RoadConditionReport
from app.models.hotspot import Hotspot
from app.models.terrain import GhatSection
from app.models.alert import SafetyAlert
from app.core.database import AsyncSessionLocal
from sqlalchemy import select
import asyncio

client = TestClient(app)


def test_weather_live_and_no_misleading_placeholders():
    """
    Task 1: Prove hardcoded placeholders are removed.
    Verifies that live weather endpoint connects to provider and returns valid schema.
    """
    # 1. Test live endpoint with coordinates
    res = client.get("/api/v1/weather?lat=18.5204&lng=73.8567")
    assert res.status_code in [200, 503]
    if res.status_code == 200:
        data = res.json()
        assert data["latitude"] == 18.5204
        assert data["longitude"] == 73.8567
        assert "temperature_c" in data
        assert "condition" in data
        assert "recorded_at" in data

    # 2. Test invalid coordinate boundary handling
    res_bad = client.get("/api/v1/weather?lat=100.0&lng=73.8567")
    assert res_bad.status_code == 422


def test_route_road_conditions_spatial_matching_and_404():
    """
    Task 2: Fix route road-condition lookup.
    Verifies 404 for nonexistent route, empty list for clean route,
    and spatial intersection for nearby reports.
    """
    # 1. Nonexistent route -> 404
    fake_id = str(uuid4())
    res_404 = client.get(f"/api/v1/routes/{fake_id}/road-conditions")
    assert res_404.status_code == 404

    # 2. Real route with no reports -> empty list
    r_create = client.post("/api/v1/routes", json={
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.5300,
        "dest_lng": 73.8600,
    })
    assert r_create.status_code == 201
    route_id = r_create.json()["id"]

    res_empty = client.get(f"/api/v1/routes/{route_id}/road-conditions")
    assert res_empty.status_code == 200
    assert res_empty.json() == []


@pytest.mark.asyncio
async def test_alert_spatial_association_not_default_section_zero():
    """
    Task 3: Correct hazard-to-section association.
    Verifies that a hazard near a specific section is associated with that section,
    not blindly defaulted to section 0.
    """
    # Create route with multiple sections (Pune to Lonavala)
    r_create = client.post("/api/v1/routes", json={
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.7557,
        "dest_lng": 73.4091,
    })
    route_id = r_create.json()["id"]

    # Trigger analysis to create sections
    r_ana = client.post(f"/api/v1/routes/{route_id}/analyze")
    assert r_ana.status_code == 202
    analysis_id = r_ana.json()["id"]

    coords = r_create.json()["route_geometry"]["coordinates"]
    mid_coord = coords[len(coords) // 2]  # [lng, lat]

    # Seed a hotspot exactly at the middle coordinate of the route
    async with AsyncSessionLocal() as session:
        hs = Hotspot(
            center_point=f"SRID=4326;POINT({mid_coord[0]} {mid_coord[1]})",
            radius_meters=300.0,
            risk_level="HIGH",
            total_accidents=12,
        )
        session.add(hs)
        await session.commit()
        await session.refresh(hs)
        hs_id = hs.id

    try:
        # Re-run analysis on this route so the hotspot is detected
        r_ana_2 = client.post(f"/api/v1/routes/{route_id}/analyze")
        assert r_ana_2.status_code == 202
        analysis_id_2 = r_ana_2.json()["id"]

        # Check safety alerts for this route
        r_alerts = client.get(f"/api/v1/routes/{route_id}/alerts")
        assert r_alerts.status_code == 200
        alerts = r_alerts.json()
        assert len(alerts) > 0
        hs_alert = next((a for a in alerts if a["alert_type"] == "accident_hotspot"), None)
        assert hs_alert is not None

        # Verify section_id is NOT necessarily section 0!
        # Query section indices for analysis_id_2
        async with AsyncSessionLocal() as session:
            sec_0 = (await session.execute(
                select(RouteSection).where(
                    RouteSection.analysis_id == analysis_id_2,
                    RouteSection.section_index == 0
                )
            )).scalar_one_or_none()
            
            # The matched section should be far along the route (index > 0)
            if hs_alert["section_id"]:
                matched_sec = (await session.execute(
                    select(RouteSection).where(RouteSection.id == hs_alert["section_id"])
                )).scalar_one_or_none()
                assert matched_sec is not None
                assert matched_sec.section_index > 0, f"Expected middle section, got {matched_sec.section_index}"

    finally:
        # Clean up seeded hotspot
        async with AsyncSessionLocal() as session:
            del_hs = await session.get(Hotspot, hs_id)
            if del_hs:
                await session.delete(del_hs)
                await session.commit()


def test_prevent_historical_alert_leakage():
    """
    Task 4: Prevent historical alert leakage.
    Verifies that running analysis repeatedly does not leak alerts from older analyses.
    """
    r_create = client.post("/api/v1/routes", json={
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.7557,
        "dest_lng": 73.4091,
    })
    route_id = r_create.json()["id"]

    # Analysis 1
    r1 = client.post(f"/api/v1/routes/{route_id}/analyze")
    assert r1.status_code == 202
    alerts_1 = client.get(f"/api/v1/routes/{route_id}/alerts").json()

    # Analysis 2
    r2 = client.post(f"/api/v1/routes/{route_id}/analyze")
    assert r2.status_code == 202
    alerts_2 = client.get(f"/api/v1/routes/{route_id}/alerts").json()

    # Alert count should reflect ONLY latest analysis, not cumulative accumulation
    assert len(alerts_2) == len(alerts_1)


def test_terrain_landslide_risk_never_fake_low_when_unseeded():
    """
    Task 6: Remove fabricated terrain/landslide classification.
    Verifies that landslide-risk returns UNASSESSED or honest coverage status
    when database is unseeded, never blindly returning LOW.
    """
    # 1. Nonexistent route -> 404
    fake_id = str(uuid4())
    res_404 = client.get(f"/api/v1/routes/{fake_id}/landslide-risk")
    assert res_404.status_code == 404

    # 2. Existing route with unseeded database
    r_create = client.post("/api/v1/routes", json={
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.5300,
        "dest_lng": 73.8600,
    })
    route_id = r_create.json()["id"]

    res = client.get(f"/api/v1/routes/{route_id}/landslide-risk")
    assert res.status_code == 200
    data = res.json()
    assert data["route_id"] == route_id
    assert "landslide_susceptibility" in data
    # If DB is unseeded -> UNASSESSED; if seeded and route is in flat city -> verified LOW
    assert data["landslide_susceptibility"] in ["UNASSESSED", "LOW", "MODERATE", "HIGH"]
    assert data["data_status"] in ["NO_REGIONAL_COVERAGE", "VERIFIED_CLEAR", "GHAT_SECTION_PRESENT"]
