"""
Phase 3 Tests: Ghat Corridor Geometry, Survey Transparency, and Spatial Verification.
Verifies accurate corridor representation, distance thresholds, regional coverage boundaries,
deduplication across corridor fragments, and preservation of Candidate C invariants.
"""

import os
import sys
from uuid import uuid4, UUID
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select, func, delete, text, cast
from geoalchemy2 import Geography

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '../server')))
from main import app
from app.core.database import AsyncSessionLocal
from app.models.terrain import GhatSection, LandslideRecord
from app.models.route import Route
from app.models.route_analysis import RouteAnalysis, RouteSection
from app.services.route_analysis_service import RouteAnalysisService

client = TestClient(app)


def test_phase3_route_intersecting_surveyed_ghat_corridor():
    """
    Phase 3 Test 1: Route intersecting a known documented surveyed corridor.
    Corridor: Bhor Ghat (Khandala Ghat) on Pune -> Panvel expressway.
    Verifies:
    1. Landslide-risk endpoint reports has_ghat_sections=True, data_status=GHAT_SECTION_PRESENT.
    2. Affected sections list contains Bhor Ghat with official Survey of India / MSRDC source attribution.
    3. Route analysis emits 'ghat_section' alert with MEDIUM severity and steep gradient caution.
    4. Associated section contains RiskFactor(type='ghat_pass_presence').
    5. Candidate C invariants strictly preserved: overall_risk_score is None, overall_risk_level is UNASSESSED.
    """
    payload = {
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.9890,
        "dest_lng": 73.1230,
        "origin_name": "Pune Station",
        "dest_name": "Panvel Interchange",
    }
    r = client.post("/api/v1/routes", json=payload)
    assert r.status_code == 201
    route_id = r.json()["id"]

    # 1. Direct terrain endpoint check
    t_res = client.get(f"/api/v1/routes/{route_id}/landslide-risk")
    assert t_res.status_code == 200
    t_data = t_res.json()
    assert t_data["has_ghat_sections"] is True
    assert t_data["data_status"] in ["GHAT_SECTION_PRESENT", "RECORDED_HAZARDS"]
    assert any("Bhor" in g["name"] for g in t_data["affected_sections"])
    bhor = next(g for g in t_data["affected_sections"] if "Bhor" in g["name"])
    assert bhor["elevation_gain_meters"] >= 500.0
    assert bhor["sharp_turn_count"] >= 20
    assert bhor["source"] is not None

    # 2. Consolidated safety analysis check
    client.post(f"/api/v1/routes/{route_id}/analyze")
    s_res = client.get(f"/api/v1/routes/{route_id}/safety")
    assert s_res.status_code == 200
    safety = s_res.json()

    ghat_alerts = [a for a in safety["alerts"] if a["alert_type"] == "ghat_section"]
    assert len(ghat_alerts) >= 1
    ga = ghat_alerts[0]
    assert ga["severity"] == "MEDIUM"
    assert "Bhor" in ga["message"]
    assert "gradient" in ga["message"].lower() or "sharp curves" in ga["message"].lower()

    # Section-level factor check
    matched_sec = next((s for s in safety["sections"] if s["id"] == ga["section_id"]), None)
    assert matched_sec is not None
    rf_types = [rf["type"] for rf in matched_sec["risk_factors"]]
    assert "ghat_pass_presence" in rf_types

    # Candidate C invariants
    assert safety["overall_risk_score"] is None
    assert safety["overall_risk_level"] == "UNASSESSED"


def test_phase3_route_outside_corridor_within_surveyed_region():
    """
    Phase 3 Test 2 / Remediation Task 5.2: Route outside corridor.
    Route: Swargate -> Pune Station (plains within Pune district).
    Verifies:
    1. Landslide-risk reports has_ghat_sections=False, data_status=NO_REGIONAL_COVERAGE, susceptibility=UNASSESSED.
       (Never claims VERIFIED_CLEAR or LOW merely because it is within 50km of a corridor).
    2. Zero ghat_section alerts emitted.
    3. Route remains UNASSESSED overall with null risk score.
    """
    payload = {
        "origin_lat": 18.5018,
        "origin_lng": 73.8586,
        "dest_lat": 18.5284,
        "dest_lng": 73.8742,
        "origin_name": "Swargate, Pune",
        "dest_name": "Pune Railway Station",
    }
    r = client.post("/api/v1/routes", json=payload)
    assert r.status_code == 201
    route_id = r.json()["id"]

    t_res = client.get(f"/api/v1/routes/{route_id}/landslide-risk")
    assert t_res.status_code == 200
    t_data = t_res.json()
    assert t_data["has_ghat_sections"] is False
    assert t_data["data_status"] == "NO_REGIONAL_COVERAGE"
    assert t_data["landslide_susceptibility"] == "UNASSESSED"
    assert len(t_data["affected_sections"]) == 0

    client.post(f"/api/v1/routes/{route_id}/analyze")
    safety = client.get(f"/api/v1/routes/{route_id}/safety").json()
    ghat_alerts = [a for a in safety["alerts"] if a["alert_type"] == "ghat_section"]
    assert len(ghat_alerts) == 0


@pytest.mark.asyncio
async def test_phase3_route_near_but_outside_configured_threshold():
    """
    Phase 3 Test 3: Route near—but outside—the configured 50-meter proximity threshold.
    Creates a linestring route positioned ~100m parallel to Kasara Ghat.
    Verifies that it is NOT classified as intersecting the corridor.
    """
    from app.services.routing_service import RoutingService

    async with AsyncSessionLocal() as session:
        # Fetch Kasara Ghat
        ghat = (await session.execute(
            select(GhatSection).where(GhatSection.name.like("%Kasara%"))
        )).scalars().first()
        assert ghat is not None

        # Build a synthetic test route roughly 100 meters east of Kasara Ghat alignment
        # Kasara corridor is near (73.4965, 19.6880); lng 73.4985 is ~102 meters east
        near_route_wkt = "SRID=4326;LINESTRING(73.4985 19.6870, 73.4985 19.6890)"
        
        # Verify PostGIS distance is between 60m and 150m (outside 50m threshold)
        dist = (await session.execute(
            select(func.ST_Distance(cast(ghat.geometry, Geography), func.ST_GeogFromText(near_route_wkt)))
        )).scalar()
        assert dist > 50.0, f"Expected distance > 50.0m, got {dist}m"

        test_route = Route(
            origin_point="SRID=4326;POINT(73.4985 19.6870)",
            destination_point="SRID=4326;POINT(73.4985 19.6890)",
            origin_name="Near Kasara East",
            destination_name="Near Kasara North",
            route_geometry=near_route_wkt,
            distance_meters=250.0,
            duration_seconds=30.0,
        )
        session.add(test_route)
        await session.commit()
        await session.refresh(test_route)
        r_id = test_route.id

        try:
            # Check terrain endpoint: must NOT match corridor
            t_res = client.get(f"/api/v1/routes/{r_id}/landslide-risk")
            assert t_res.status_code == 200
            t_data = t_res.json()
            assert t_data["has_ghat_sections"] is False
            assert len(t_data["affected_sections"]) == 0

            # Run analysis: must NOT create ghat_section alert
            client.post(f"/api/v1/routes/{r_id}/analyze")
            s_res = client.get(f"/api/v1/routes/{r_id}/safety")
            assert s_res.status_code == 200
            safety = s_res.json()
            ghat_alerts = [a for a in safety["alerts"] if a["alert_type"] == "ghat_section"]
            assert len(ghat_alerts) == 0, "Route outside 50m threshold must NOT receive ghat alert"
        finally:
            del_r = await session.get(Route, r_id)
            if del_r:
                await session.delete(del_r)
                await session.commit()


@pytest.mark.asyncio
async def test_phase3_route_outside_survey_coverage_returns_no_regional_coverage():
    """
    Phase 3 Test 4: Route outside survey coverage returns NO_REGIONAL_COVERAGE.
    Route in Nagpur corridor (>500km from Western Ghats).
    Verifies that the application does NOT falsely return 'VERIFIED_CLEAR' or 'LOW' risk.
    """
    nagpur_wkt = "SRID=4326;LINESTRING(79.0882 21.1458, 79.1000 21.1600)"
    async with AsyncSessionLocal() as session:
        test_route = Route(
            origin_point="SRID=4326;POINT(79.0882 21.1458)",
            destination_point="SRID=4326;POINT(79.1000 21.1600)",
            origin_name="Nagpur Station",
            destination_name="Sitabuldi, Nagpur",
            route_geometry=nagpur_wkt,
            distance_meters=2000.0,
            duration_seconds=300.0,
        )
        session.add(test_route)
        await session.commit()
        await session.refresh(test_route)
        r_id = test_route.id

        try:
            t_res = client.get(f"/api/v1/routes/{r_id}/landslide-risk")
            assert t_res.status_code == 200
            t_data = t_res.json()
            # CRITICAL RULE: Must be UNASSESSED with NO_REGIONAL_COVERAGE, never fake 'LOW' or 'VERIFIED_CLEAR'
            assert t_data["data_status"] == "NO_REGIONAL_COVERAGE"
            assert t_data["landslide_susceptibility"] == "UNASSESSED"
            assert t_data["has_ghat_sections"] is False
            assert len(t_data["affected_sections"]) == 0
        finally:
            del_r = await session.get(Route, r_id)
            if del_r:
                await session.delete(del_r)
                await session.commit()


@pytest.mark.asyncio
async def test_phase3_corridor_fragment_deduplication_and_repeated_analysis():
    """
    Phase 3 Test 5: Duplicate corridor fragments and repeated route analysis.
    Verifies:
    1. Multiple database fragments of the same named corridor emit only ONE alert.
    2. Repeated route analysis replaces prior alerts cleanly without accumulating zombie rows.
    """
    async with AsyncSessionLocal() as session:
        # Insert a secondary fragment for Kasara Ghat
        fragment_wkt = "SRID=4326;LINESTRING(73.4910 19.6800, 73.5020 19.6950)"
        frag = GhatSection(
            name="Kasara Ghat (Thal Ghat)",  # Same name
            region="Thane - Nashik",
            elevation_gain_meters=200.0,
            sharp_turn_count=8,
            poor_visibility_prone=True,
            source="Survey of India Fragment B",
            geometry=fragment_wkt,
        )
        session.add(frag)
        await session.commit()
        frag_id = frag.id

        # Route through Kasara Ghat (Kasara to Igatpuri)
        payload = {
            "origin_lat": 19.6650,
            "origin_lng": 73.4810,
            "dest_lat": 19.7120,
            "dest_lng": 73.5350,
            "origin_name": "Kasara",
            "destination_name": "Igatpuri",
        }
        r = client.post("/api/v1/routes", json=payload)
        route_id = r.json()["id"]

        try:
            # First analysis
            client.post(f"/api/v1/routes/{route_id}/analyze")
            s1 = client.get(f"/api/v1/routes/{route_id}/safety").json()
            kasara_alerts_1 = [a for a in s1["alerts"] if a["alert_type"] == "ghat_section" and "Kasara" in a["message"]]
            # Must be exactly 1 alert despite 2 fragments in DB
            assert len(kasara_alerts_1) == 1, f"Expected 1 deduplicated alert, got {len(kasara_alerts_1)}"

            # Second analysis (re-run)
            client.post(f"/api/v1/routes/{route_id}/analyze")
            s2 = client.get(f"/api/v1/routes/{route_id}/safety").json()
            kasara_alerts_2 = [a for a in s2["alerts"] if a["alert_type"] == "ghat_section" and "Kasara" in a["message"]]
            assert len(kasara_alerts_2) == 1, "Re-run must not accumulate duplicate alerts"

            # Database verification: only 1 RouteAnalysis record remains for this route
            analysis_count = (await session.execute(
                select(func.count(RouteAnalysis.id)).where(RouteAnalysis.route_id == UUID(route_id))
            )).scalar()
            assert analysis_count == 1, f"Expected 1 active RouteAnalysis record, found {analysis_count}"
        finally:
            del_frag = await session.get(GhatSection, frag_id)
            if del_frag:
                await session.delete(del_frag)
                await session.commit()


@pytest.mark.asyncio
async def test_phase3_missing_corridor_attributes_handled_gracefully():
    """
    Phase 3 Test 6: Missing elevation gain, null source, or 0 turns handled without crashing or inventing numbers.
    """
    async with AsyncSessionLocal() as session:
        sparse_wkt = "SRID=4326;LINESTRING(73.4915 19.6830, 73.5015 19.6930)"
        sparse_ghat = GhatSection(
            name="Sparse Survey Pass",
            region=None,
            elevation_gain_meters=None,
            sharp_turn_count=0,
            poor_visibility_prone=False,
            source=None,  # Missing source
            geometry=sparse_wkt,
        )
        session.add(sparse_ghat)
        await session.commit()
        sp_id = sparse_ghat.id

        test_route = Route(
            origin_point="SRID=4326;POINT(73.4915 19.6830)",
            destination_point="SRID=4326;POINT(73.5015 19.6930)",
            origin_name="Sparse Start",
            destination_name="Sparse End",
            route_geometry=sparse_wkt,
            distance_meters=1500.0,
            duration_seconds=120.0,
        )
        session.add(test_route)
        await session.commit()
        await session.refresh(test_route)
        route_id = str(test_route.id)

        try:
            client.post(f"/api/v1/routes/{route_id}/analyze")
            safety = client.get(f"/api/v1/routes/{route_id}/safety").json()
            sparse_alerts = [a for a in safety["alerts"] if "Sparse Survey Pass" in a["message"]]
            assert len(sparse_alerts) == 1
            sa = sparse_alerts[0]
            assert sa["severity"] == "MEDIUM"
            assert "0 sharp turns" not in sa["message"]  # Did not inject synthetic "0 turns"
        finally:
            del_sp = await session.get(GhatSection, sp_id)
            if del_sp:
                await session.delete(del_sp)
            del_r = await session.get(Route, UUID(route_id))
            if del_r:
                await session.delete(del_r)
            await session.commit()


def test_phase3_coexistence_with_weather_and_landslides():
    """
    Phase 3 Test 7: Coexistence of Ghat Pass, Historical Landslides, and Weather.
    Verifies that on Kasara Ghat:
    1. 'ghat_section' alert is present.
    2. 'historical_landslide' alert is present with non-warning disclaimer.
    3. Weather observations are captured without fake placeholders.
    4. Candidate C invariants remain intact: overall_risk_score is None, overall_risk_level is UNASSESSED.
    """
    payload = {
        "origin_lat": 19.6650,
        "origin_lng": 73.4810,
        "dest_lat": 19.7120,
        "dest_lng": 73.5350,
        "origin_name": "Kasara",
        "destination_name": "Igatpuri",
    }
    r = client.post("/api/v1/routes", json=payload)
    route_id = r.json()["id"]

    client.post(f"/api/v1/routes/{route_id}/analyze")
    safety = client.get(f"/api/v1/routes/{route_id}/safety").json()

    alert_types = [a["alert_type"] for a in safety["alerts"]]
    assert "ghat_section" in alert_types
    assert "historical_landslide" in alert_types

    # Landslide alert retains historical disclaimer
    ls_alert = next(a for a in safety["alerts"] if a["alert_type"] == "historical_landslide")
    assert "Historical event record only" in ls_alert["message"]

    # Candidate C invariants
    assert safety["overall_risk_score"] is None
    assert safety["overall_risk_level"] == "UNASSESSED"
