"""
Phase 2A Regression Test Suite:
1. Hazard Freshness & Status Boundaries (30-day window, timezone-awareness, pending/rejected/missing-timestamp exclusion)
2. Real Admin Metrics (Database-backed aggregates for hotspots, verified reports, ghats, null average risk score)
3. Health Diagnostics (Separate DB connectivity and PostGIS availability checks, safe failure handling without credential leakage)
"""

import os
import sys
from uuid import uuid4
from datetime import datetime, timedelta, timezone
import pytest
from unittest.mock import AsyncMock, MagicMock
from fastapi.testclient import TestClient
from sqlalchemy import select, func, delete, text

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '../server')))
from main import app
from app.core.config import settings
from app.core.database import AsyncSessionLocal
from app.models.route import Route
from app.models.route_analysis import RouteAnalysis
from app.models.road_condition import RoadConditionReport
from app.models.hotspot import Hotspot
from app.models.terrain import GhatSection
from app.services.route_analysis_service import RouteAnalysisService
from app.api.routes.health import health_check, api_health_check

client = TestClient(app)
VALID_REVIEWER_HEADERS = {"Authorization": f"Bearer {settings.REVIEWER_SECRET_KEY}"}


def _create_isolated_route() -> tuple[str, float, float]:
    """Helper to create a short isolated test route in Pune via API."""
    resp = client.post("/api/v1/routes", json={
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.5300,
        "dest_lng": 73.8600,
        "origin_name": "Pune Center A",
        "destination_name": "Pune Center B",
    })
    assert resp.status_code == 201, f"Failed to create route: {resp.text}"
    data = resp.json()
    coords = data["route_geometry"]["coordinates"]
    mid_coord = coords[len(coords) // 2]
    return data["id"], float(mid_coord[0]), float(mid_coord[1])


async def _cleanup_isolated_route(route_id):
    """Helper to clean up test route and any associated analyses."""
    async with AsyncSessionLocal() as session:
        await session.execute(delete(RouteAnalysis).where(RouteAnalysis.route_id == route_id))
        await session.execute(delete(Route).where(Route.id == route_id))
        await session.commit()


# ==============================================================================
# SECTION 1: Hazard Freshness & Status Boundaries
# ==============================================================================

@pytest.mark.asyncio
async def test_fresh_verified_report_included_in_hazard_alerts():
    """
    Verified report within 30 days (5 days old) MUST generate a safety alert.
    """
    route_id, mid_lng, mid_lat = _create_isolated_route()
    now_utc = datetime.now(timezone.utc)
    report_time = now_utc - timedelta(days=5)

    async with AsyncSessionLocal() as session:
        rep = RoadConditionReport(
            location=f"SRID=4326;POINT({mid_lng} {mid_lat})",
            hazard_type="POTHOLE",
            severity="HIGH",
            description="Active deep pothole fresh",
            status="VERIFIED",
            reported_at=report_time,
            verified_at=report_time
        )
        session.add(rep)
        await session.commit()
        await session.refresh(rep)
        rep_id = rep.id

    try:
        service = RouteAnalysisService()
        async with AsyncSessionLocal() as session:
            analysis = await service.run_analysis(session, route_id)

            assert analysis.status in ["PARTIAL", "COMPLETED"]
            assert analysis.total_alerts >= 1

            # Verify alert details
            alerts = client.get(f"/api/v1/routes/{route_id}/alerts").json()
            hazard_alerts = [a for a in alerts if "Active deep pothole fresh" in a.get("message", "")]
            assert len(hazard_alerts) == 1
            assert hazard_alerts[0]["severity"] == "HIGH"
    finally:
        async with AsyncSessionLocal() as session:
            await session.execute(delete(RoadConditionReport).where(RoadConditionReport.id == rep_id))
            await session.commit()
        await _cleanup_isolated_route(route_id)


@pytest.mark.asyncio
async def test_boundary_verified_report_included_in_hazard_alerts():
    """
    Verified report right on the 30-day cutoff boundary MUST be treated deterministically
    as fresh (inclusive >= boundary) and contribute to active alerts.
    """
    route_id, mid_lng, mid_lat = _create_isolated_route()
    fixed_now = datetime.now(timezone.utc)
    # Exactly 30 days ago relative to fixed_now
    boundary_time = fixed_now - timedelta(days=30)

    async with AsyncSessionLocal() as session:
        rep = RoadConditionReport(
            location=f"SRID=4326;POINT({mid_lng} {mid_lat})",
            hazard_type="WATERLOGGING",
            severity="MEDIUM",
            description="Boundary waterlogging hazard",
            status="VERIFIED",
            reported_at=boundary_time,
            verified_at=boundary_time
        )
        session.add(rep)
        await session.commit()
        await session.refresh(rep)
        rep_id = rep.id

    try:
        service = RouteAnalysisService(hazard_recency_days=30)
        async with AsyncSessionLocal() as session:
            analysis = await service.run_analysis(session, route_id, current_time=fixed_now)

            alerts = client.get(f"/api/v1/routes/{route_id}/alerts").json()
            hazard_alerts = [a for a in alerts if "Boundary waterlogging hazard" in a.get("message", "")]
            assert len(hazard_alerts) == 1
    finally:
        async with AsyncSessionLocal() as session:
            await session.execute(delete(RoadConditionReport).where(RoadConditionReport.id == rep_id))
            await session.commit()
        await _cleanup_isolated_route(route_id)


@pytest.mark.asyncio
async def test_expired_verified_report_excluded_from_hazard_alerts():
    """
    Verified report older than 30 days (31 days ago) MUST NOT generate active alerts.
    Candidate C invariants MUST hold: unassessed status preserved, missing evidence != safe.
    """
    route_id, mid_lng, mid_lat = _create_isolated_route()
    now_utc = datetime.now(timezone.utc)
    expired_time = now_utc - timedelta(days=31)

    async with AsyncSessionLocal() as session:
        rep = RoadConditionReport(
            location=f"SRID=4326;POINT({mid_lng} {mid_lat})",
            hazard_type="POTHOLE",
            severity="HIGH",
            description="Expired pothole from last month",
            status="VERIFIED",
            reported_at=expired_time,
            verified_at=expired_time
        )
        session.add(rep)
        await session.commit()
        await session.refresh(rep)
        rep_id = rep.id

    try:
        service = RouteAnalysisService(hazard_recency_days=30)
        async with AsyncSessionLocal() as session:
            analysis = await service.run_analysis(session, route_id)

            # Alerts must not contain the expired hazard
            alerts = client.get(f"/api/v1/routes/{route_id}/alerts").json()
            expired_alerts = [a for a in alerts if "Expired pothole from last month" in a.get("message", "")]
            assert len(expired_alerts) == 0

            # Candidate C safety invariants unconditionally preserved
            assert analysis.overall_risk_score is None
            assert analysis.overall_risk_level == "UNASSESSED"
            assert analysis.unassessed_sections > 0
            assert analysis.low_risk_sections == 0
    finally:
        async with AsyncSessionLocal() as session:
            await session.execute(delete(RoadConditionReport).where(RoadConditionReport.id == rep_id))
            await session.commit()
        await _cleanup_isolated_route(route_id)


@pytest.mark.asyncio
async def test_pending_and_rejected_reports_never_generate_alerts():
    """
    Fresh reports with status PENDING or REJECTED must remain strictly excluded.
    """
    route_id, mid_lng, mid_lat = _create_isolated_route()
    now_utc = datetime.now(timezone.utc)
    fresh_time = now_utc - timedelta(days=2)

    async with AsyncSessionLocal() as session:
        rep_pending = RoadConditionReport(
            location=f"SRID=4326;POINT({mid_lng} {mid_lat})",
            hazard_type="LANDSLIDE",
            severity="HIGH",
            description="Unverified pending report",
            status="PENDING",
            reported_at=fresh_time,
        )
        rep_rejected = RoadConditionReport(
            location=f"SRID=4326;POINT({mid_lng} {mid_lat})",
            hazard_type="CONSTRUCTION",
            severity="HIGH",
            description="Rejected spam report",
            status="REJECTED",
            reported_at=fresh_time,
            verified_at=None
        )
        session.add_all([rep_pending, rep_rejected])
        await session.commit()
        await session.refresh(rep_pending)
        await session.refresh(rep_rejected)
        p_id, r_id = rep_pending.id, rep_rejected.id

    try:
        service = RouteAnalysisService()
        async with AsyncSessionLocal() as session:
            await service.run_analysis(session, route_id)

            alerts = client.get(f"/api/v1/routes/{route_id}/alerts").json()
            pending_alerts = [a for a in alerts if "Unverified pending report" in a.get("message", "")]
            rejected_alerts = [a for a in alerts if "Rejected spam report" in a.get("message", "")]
            assert len(pending_alerts) == 0
            assert len(rejected_alerts) == 0
    finally:
        async with AsyncSessionLocal() as session:
            await session.execute(delete(RoadConditionReport).where(RoadConditionReport.id.in_([p_id, r_id])))
            await session.commit()
        await _cleanup_isolated_route(route_id)


@pytest.mark.asyncio
async def test_missing_timestamp_report_excluded():
    """
    A report missing trustworthy timestamp information (verified_at and reported_at both NULL)
    must NOT be guessed or treated as fresh.
    """
    route_id, mid_lng, mid_lat = _create_isolated_route()
    async with AsyncSessionLocal() as session:
        rep = RoadConditionReport(
            location=f"SRID=4326;POINT({mid_lng} {mid_lat})",
            hazard_type="POTHOLE",
            severity="HIGH",
            description="Missing timestamp report",
            status="VERIFIED",
            verified_at=None
        )
        session.add(rep)
        await session.commit()
        await session.refresh(rep)
        rep_id = rep.id

    try:
        service = RouteAnalysisService()
        async with AsyncSessionLocal() as session:
            await service.run_analysis(session, route_id)

            alerts = client.get(f"/api/v1/routes/{route_id}/alerts").json()
            missing_ts_alerts = [a for a in alerts if "Missing timestamp report" in a.get("message", "")]
            assert len(missing_ts_alerts) == 0
    finally:
        async with AsyncSessionLocal() as session:
            await session.execute(delete(RoadConditionReport).where(RoadConditionReport.id == rep_id))
            await session.commit()
        await _cleanup_isolated_route(route_id)


@pytest.mark.asyncio
async def test_configurable_recency_days_boundary():
    """
    Verifies that the freshness recency cutoff parameter is respected:
    With hazard_recency_days=7, a 10-day-old report is excluded.
    With hazard_recency_days=15, the same 10-day-old report is included.
    """
    route_id, mid_lng, mid_lat = _create_isolated_route()
    now_utc = datetime.now(timezone.utc)
    report_time = now_utc - timedelta(days=10)

    async with AsyncSessionLocal() as session:
        rep = RoadConditionReport(
            location=f"SRID=4326;POINT({mid_lng} {mid_lat})",
            hazard_type="POTHOLE",
            severity="HIGH",
            description="Configurable cutoff pothole",
            status="VERIFIED",
            reported_at=report_time,
            verified_at=report_time
        )
        session.add(rep)
        await session.commit()
        await session.refresh(rep)
        rep_id = rep.id

    try:
        # Case 1: 7-day cutoff (10-day old report should be EXCLUDED)
        strict_service = RouteAnalysisService(hazard_recency_days=7)
        async with AsyncSessionLocal() as session:
            await strict_service.run_analysis(session, route_id)
            alerts_strict = client.get(f"/api/v1/routes/{route_id}/alerts").json()
            assert not any("Configurable cutoff pothole" in a.get("message", "") for a in alerts_strict)

        # Case 2: 15-day cutoff (10-day old report should be INCLUDED)
        relaxed_service = RouteAnalysisService(hazard_recency_days=15)
        async with AsyncSessionLocal() as session:
            await relaxed_service.run_analysis(session, route_id)
            alerts_relaxed = client.get(f"/api/v1/routes/{route_id}/alerts").json()
            assert any("Configurable cutoff pothole" in a.get("message", "") for a in alerts_relaxed)
    finally:
        async with AsyncSessionLocal() as session:
            await session.execute(delete(RoadConditionReport).where(RoadConditionReport.id == rep_id))
            await session.commit()
        await _cleanup_isolated_route(route_id)


# ==============================================================================
# SECTION 2: Real Admin Metrics
# ==============================================================================

def test_admin_risk_summary_requires_authorization():
    """
    Endpoint #20 must require reviewer authorization. Missing or bad secret key returns 401/403.
    """
    res_no_auth = client.get("/api/v1/admin/risk-summary")
    assert res_no_auth.status_code in [401, 403]

    res_bad_auth = client.get("/api/v1/admin/risk-summary", headers={"Authorization": "Bearer invalid_key"})
    assert res_bad_auth.status_code == 403


@pytest.mark.asyncio
async def test_admin_risk_summary_exact_database_counts():
    """
    Verifies that get_admin_risk_summary replaces hardcoded counts with real database aggregates:
    - total_routes_analyzed >= 0
    - average_risk_score is None (Candidate C invariant)
    - high_risk_cluster_count counts only Hotspots with risk_level IN ('HIGH', 'CRITICAL')
    - verified_reports_count counts only RoadConditionReports with status == 'VERIFIED'
    - monitored_ghats_count counts GhatSection rows
    - data_status == 'OPERATIONAL'
    """
    # 1. Query current baseline counts directly from DB
    async with AsyncSessionLocal() as session:
        expected_routes = (await session.execute(select(func.count(RouteAnalysis.id)))).scalar() or 0
        expected_high_clusters = (await session.execute(
            select(func.count(Hotspot.id)).where(Hotspot.risk_level.in_(["HIGH", "CRITICAL"]))
        )).scalar() or 0
        expected_verified = (await session.execute(
            select(func.count(RoadConditionReport.id)).where(RoadConditionReport.status == "VERIFIED")
        )).scalar() or 0
        expected_ghats = (await session.execute(select(func.count(GhatSection.id)))).scalar() or 0

    # 2. Call admin risk summary endpoint
    res = client.get("/api/v1/admin/risk-summary", headers=VALID_REVIEWER_HEADERS)
    assert res.status_code == 200
    data = res.json()

    # 3. Assert exact matches
    assert data["total_routes_analyzed"] == expected_routes
    assert data["average_risk_score"] is None
    assert data["high_risk_cluster_count"] == expected_high_clusters
    assert data["verified_reports_count"] == expected_verified
    assert data["monitored_ghats_count"] == expected_ghats
    assert data["data_status"] == "OPERATIONAL"

    # 4. Insert isolated records of different statuses / risk levels to prove filtering correctness
    async with AsyncSessionLocal() as session:
        hs_high = Hotspot(
            center_point="SRID=4326;POINT(73.85 18.52)",
            radius_meters=300.0,
            risk_level="HIGH",
            total_accidents=10
        )
        hs_low = Hotspot(
            center_point="SRID=4326;POINT(73.86 18.53)",
            radius_meters=300.0,
            risk_level="LOW",  # Should NOT be counted in high_risk_cluster_count
            total_accidents=1
        )
        rep_verified = RoadConditionReport(
            location="SRID=4326;POINT(73.87 18.54)",
            hazard_type="POTHOLE",
            severity="MEDIUM",
            status="VERIFIED"
        )
        rep_pending = RoadConditionReport(
            location="SRID=4326;POINT(73.88 18.55)",
            hazard_type="POTHOLE",
            severity="MEDIUM",
            status="PENDING"  # Should NOT be counted in verified_reports_count
        )
        ghat_new = GhatSection(
            geometry="SRID=4326;LINESTRING(73.80 18.50, 73.81 18.51)",
            name="Test Pass Ghat",
            sharp_turn_count=5
        )
        session.add_all([hs_high, hs_low, rep_verified, rep_pending, ghat_new])
        await session.commit()
        await session.refresh(hs_high)
        await session.refresh(hs_low)
        await session.refresh(rep_verified)
        await session.refresh(rep_pending)
        await session.refresh(ghat_new)

        cleanup_ids = (hs_high.id, hs_low.id, rep_verified.id, rep_pending.id, ghat_new.id)

    try:
        res2 = client.get("/api/v1/admin/risk-summary", headers=VALID_REVIEWER_HEADERS)
        assert res2.status_code == 200
        data2 = res2.json()

        # High cluster count should increment by exactly 1 (only hs_high, not hs_low)
        assert data2["high_risk_cluster_count"] == expected_high_clusters + 1
        # Verified reports count should increment by exactly 1 (only rep_verified, not rep_pending)
        assert data2["verified_reports_count"] == expected_verified + 1
        # Ghat count should increment by exactly 1
        assert data2["monitored_ghats_count"] == expected_ghats + 1
        # Average risk score must remain None under Candidate C
        assert data2["average_risk_score"] is None
    finally:
        async with AsyncSessionLocal() as session:
            await session.execute(delete(Hotspot).where(Hotspot.id.in_([cleanup_ids[0], cleanup_ids[1]])))
            await session.execute(delete(RoadConditionReport).where(RoadConditionReport.id.in_([cleanup_ids[2], cleanup_ids[3]])))
            await session.execute(delete(GhatSection).where(GhatSection.id == cleanup_ids[4]))
            await session.commit()


@pytest.mark.asyncio
async def test_admin_risk_summary_query_failure_handling():
    """
    When a database query fails inside get_admin_risk_summary, it must:
    - Return HTTP 500 honestly (no fabricated zeroes or fake fallback data).
    - Provide a safe, generic error message without leaking DB credentials or queries.
    """
    mock_db = AsyncMock()
    mock_db.execute.side_effect = Exception("psycopg2.OperationalError: server closed the connection unexpectedly")

    from app.api.routes.admin import get_admin_risk_summary
    from fastapi import HTTPException

    with pytest.raises(HTTPException) as exc_info:
        await get_admin_risk_summary(reviewer="authorized_reviewer", db=mock_db)

    assert exc_info.value.status_code == 500
    assert "Failed to retrieve administrative risk summary metrics." in exc_info.value.detail
    # Credentials or raw connection strings must not be leaked in exception detail
    assert "password" not in exc_info.value.detail
    assert "OperationalError" not in exc_info.value.detail


# ==============================================================================
# SECTION 3: Health Diagnostics & PostGIS Availability
# ==============================================================================

@pytest.mark.asyncio
async def test_health_check_healthy_with_postgis():
    """
    Normal operation: database is reachable and PostGIS extension is installed.
    Status is healthy, database is connected, postgis is available with version string.
    """
    async with AsyncSessionLocal() as session:
        result = await health_check(session)

    assert result["status"] == "healthy"
    assert result["database"] == "connected"
    assert result["postgis"] == "available"
    assert result["postgis_version"] is not None
    assert result["service"] == "OptiRoad API"


@pytest.mark.asyncio
async def test_health_check_degraded_when_postgis_unavailable():
    """
    When the database is reachable but PostGIS is missing or fails:
    Status must be DEGRADED (service is not fully healthy without spatial capability).
    PostGIS status must be 'unavailable' and postgis_version None.
    """
    mock_db = AsyncMock()

    async def mock_execute(query):
        sql = str(query)
        mock_result = MagicMock()
        if "SELECT 1" in sql:
            mock_result.scalar.return_value = 1
            return mock_result
        elif "PostGIS_Version" in sql:
            raise Exception("function postgis_version() does not exist")
        return mock_result

    mock_db.execute.side_effect = mock_execute

    result = await health_check(mock_db)

    assert result["status"] == "degraded"
    assert result["database"] == "connected"
    assert result["postgis"] == "unavailable"
    assert result["postgis_version"] is None
    assert result["service"] == "OptiRoad API"


@pytest.mark.asyncio
async def test_health_check_degraded_when_database_unreachable():
    """
    When the database fails connectivity:
    Status must be DEGRADED, database must be 'unreachable', postgis must be 'unreachable'.
    No sensitive connection strings or exception traces leaked.
    """
    mock_db = AsyncMock()
    mock_db.execute.side_effect = Exception("connection to server at 'db.internal', port 5432 failed: FATAL: password authentication failed")

    result = await health_check(mock_db)

    assert result["status"] == "degraded"
    assert result["database"] == "unreachable"
    assert result["postgis"] == "unreachable"
    assert result["postgis_version"] is None
    # No credentials or connection details leaked in response
    assert "password" not in str(result)
    assert "db.internal" not in str(result)


@pytest.mark.asyncio
async def test_api_health_alias_consistent():
    """
    The /api/health alias must return the same diagnostic structure as /health.
    """
    async with AsyncSessionLocal() as session:
        result = await api_health_check(session)

    assert "status" in result
    assert "database" in result
    assert "postgis" in result
    assert "service" in result
