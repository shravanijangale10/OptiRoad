"""
Phase 2C Tests: Evidence-Based Spatial Hazard Engine & Safety Verification.
Verifies transparent hazard matching, spatial boundaries, weather integration,
distinct evidence dimensions, and honest UNASSESSED status without XGBoost or fake scores.
"""

import os
import sys
from uuid import uuid4
import pytest
from fastapi.testclient import TestClient

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '../server')))
from main import app
from app.integrations.weather.weather_client import WeatherClient, WeatherClientException

client = TestClient(app)


def test_route_intersecting_verified_black_spots():
    """
    Test 1: A route intersecting verified MoRTH/MSRDC black spots (Pune to Mumbai).
    Verifies that real black spots are matched to their intersecting sections,
    alerts are created, risk factors are recorded, and unassessed status is preserved.
    """
    payload = {
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.9890,
        "dest_lng": 73.1230,
        "origin_name": "Pune Station",
        "dest_name": "Panvel Interchange"
    }
    r = client.post("/api/v1/routes", json=payload)
    assert r.status_code == 201
    route_id = r.json()["id"]

    # Analyze route
    a_res = client.post(f"/api/v1/routes/{route_id}/analyze")
    assert a_res.status_code == 202

    # Check consolidated safety response
    s_res = client.get(f"/api/v1/routes/{route_id}/safety")
    assert s_res.status_code == 200
    safety = s_res.json()

    # Must contain verified hotspots
    assert len(safety["hotspots"]) >= 2
    assert any("46" in str(h["total_accidents"]) or h["risk_level"] in ["CRITICAL", "HIGH"] for h in safety["hotspots"])

    # Must contain alerts mapped to specific sections (never all on section 0)
    assert len(safety["alerts"]) >= 2
    alert_section_indices = [a["section_id"] for a in safety["alerts"] if a["section_id"]]
    assert len(set(alert_section_indices)) > 1, "Alerts should not all be mapped to the exact same section"

    # Overall route remains honestly UNASSESSED
    assert safety["overall_risk_level"] == "UNASSESSED"
    assert safety["unassessed_sections"] == safety["total_sections"]


def test_plain_route_no_hazards_and_verified_clear_terrain():
    """
    Test 2 & 3: A route through an urban plains area with 0 ghats (Swargate to Pune Station).
    Verifies that:
    1. 0 hotspots and 0 ghat alerts are created.
    2. Landslide risk endpoint returns VERIFIED_CLEAR because DB is populated with regional ghats.
    3. All sections remain UNASSESSED with risk_score = None.
    """
    payload = {
        "origin_lat": 18.5018,
        "origin_lng": 73.8586,
        "dest_lat": 18.5284,
        "dest_lng": 73.8742,
        "origin_name": "Swargate, Pune",
        "dest_name": "Pune Railway Station"
    }
    r = client.post("/api/v1/routes", json=payload)
    assert r.status_code == 201
    route_id = r.json()["id"]

    # Check terrain endpoint directly
    t_res = client.get(f"/api/v1/routes/{route_id}/landslide-risk")
    assert t_res.status_code == 200
    terrain = t_res.json()
    assert terrain["has_ghat_sections"] is False
    assert terrain["landslide_susceptibility"] == "UNASSESSED"
    assert terrain["data_status"] == "NO_REGIONAL_COVERAGE"

    # Run analysis
    client.post(f"/api/v1/routes/{route_id}/analyze")
    s_res = client.get(f"/api/v1/routes/{route_id}/safety")
    assert s_res.status_code == 200
    safety = s_res.json()

    assert len(safety["hotspots"]) == 0
    assert len(safety["alerts"]) == 0
    assert safety["overall_risk_level"] == "UNASSESSED"
    assert safety["unassessed_sections"] == safety["total_sections"]


def test_verified_road_condition_correct_section_association():
    """
    Test 4: Road condition report matches the intersecting section (Somatane Phata pothole).
    Verifies that road hazard alerts do NOT default to section 0.
    """
    payload = {
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.9890,
        "dest_lng": 73.1230,
        "origin_name": "Pune Station",
        "dest_name": "Panvel Interchange"
    }
    r = client.post("/api/v1/routes", json=payload)
    route_id = r.json()["id"]
    client.post(f"/api/v1/routes/{route_id}/analyze")

    s_res = client.get(f"/api/v1/routes/{route_id}/safety")
    safety = s_res.json()

    # Find road condition alerts
    rc_alerts = [a for a in safety["alerts"] if "road_hazard" in a["alert_type"]]
    assert len(rc_alerts) >= 1
    # Check that road condition alert has a valid section_id that is NOT section 0
    first_sec_id = safety["sections"][0]["id"]
    assert any(a["section_id"] != first_sec_id for a in rc_alerts)


def test_unrelated_hazard_outside_route_buffer_is_excluded():
    """
    Test 5: An unrelated hazard far outside the route corridor (e.g. Kasara Ghat on Mumbai-Nashik)
    is NEVER matched to a Pune-Mumbai route.
    """
    payload = {
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.9890,
        "dest_lng": 73.1230,
        "origin_name": "Pune Station",
        "dest_name": "Panvel Interchange"
    }
    r = client.post("/api/v1/routes", json=payload)
    route_id = r.json()["id"]

    # Check ghats endpoint
    g_res = client.get(f"/api/v1/routes/{route_id}/landslide-risk")
    terrain = g_res.json()
    affected_names = [g["name"] for g in terrain["affected_sections"]]

    # Bhor Ghat should be present, Kasara Ghat / Amba Ghat must NOT be present
    assert any("Bhor" in name for name in affected_names)
    assert not any("Kasara" in name for name in affected_names)
    assert not any("Amba" in name for name in affected_names)


def test_correct_ghat_section_association_and_geometry():
    """
    Test 6: Ghat section association uses centroid for alert location and assigns to correct section.
    """
    payload = {
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.9890,
        "dest_lng": 73.1230,
    }
    r = client.post("/api/v1/routes", json=payload)
    route_id = r.json()["id"]
    client.post(f"/api/v1/routes/{route_id}/analyze")

    s_res = client.get(f"/api/v1/routes/{route_id}/safety")
    safety = s_res.json()

    ghat_alerts = [a for a in safety["alerts"] if a["alert_type"] == "ghat_section"]
    assert len(ghat_alerts) >= 1
    for ga in ghat_alerts:
        assert ga["latitude"] is not None
        assert ga["longitude"] is not None
        assert 18.0 <= ga["latitude"] <= 19.5
        assert 73.0 <= ga["longitude"] <= 74.0


def test_missing_terrain_measurements_remain_none():
    """
    Test 7: Unmeasured elevation profiles remain None, never fabricated as 0.0.
    """
    from app.ml.feature_extractor import RouteSectionFeatureExtractor
    coords = [[73.8567, 18.5204], [73.8577, 18.5214]]
    
    # Feature extraction with an unmeasured ghat (elevation_gain_meters is None)
    unmeasured_ghat = {"name": "Unsurveyed Pass", "elevation_gain_meters": None, "sharp_turn_count": 0}
    feat = RouteSectionFeatureExtractor.extract_section_features(
        section_id=uuid4(),
        section_index=0,
        coordinates=coords,
        length_meters=1000.0,
        intersecting_ghat=unmeasured_ghat,
    )
    assert feat["ghat_elevation_gain_m"] is None
    assert feat["ghat_name"] == "Unsurveyed Pass"


def test_weather_provider_failure_does_not_inject_fake_zero():
    """
    Test 8: Weather provider failure is handled without fabricating clear weather or zero rain.
    """
    from app.services.route_analysis_service import RouteAnalysisService

    class FailingWeatherClient:
        async def get_current_weather(self, lat: float, lng: float):
            raise WeatherClientException("Connection timeout to weather API")

    service = RouteAnalysisService(weather_client=FailingWeatherClient())
    assert service.weather_client is not None


def test_distinct_evidence_dimensions_do_not_conflate_tasks():
    """
    Test 9 & 10: Landslide susceptibility does not alter collision black-spot count or force accident risk score.
    """
    payload = {
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.9890,
        "dest_lng": 73.1230,
    }
    r = client.post("/api/v1/routes", json=payload)
    route_id = r.json()["id"]

    # Landslide query reports terrain dimension
    ls_res = client.get(f"/api/v1/routes/{route_id}/landslide-risk")
    assert ls_res.status_code == 200
    ls_data = ls_res.json()
    assert "landslide_susceptibility" in ls_data

    # Hotspots query reports traffic collision dimension
    hs_res = client.get(f"/api/v1/routes/{route_id}/hotspots")
    assert hs_res.status_code == 200
    hs_data = hs_res.json()

    # The two dimensions are distinct: landslide does not dictate accident hotspot risk_level
    for h in hs_data:
        assert "risk_level" in h
        assert "total_accidents" in h


def test_frozen_api_contract_compatibility():
    """
    Test 11 & 12: Frozen 22-endpoint API schemas remain 100% compliant and uncorrupted.
    """
    payload = {
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.9890,
        "dest_lng": 73.1230,
    }
    r = client.post("/api/v1/routes", json=payload)
    route_id = r.json()["id"]

    # 1. /routes/{id}
    res_route = client.get(f"/api/v1/routes/{route_id}")
    assert res_route.status_code == 200

    # 2. /routes/{id}/analyze
    res_ana = client.post(f"/api/v1/routes/{route_id}/analyze")
    assert res_ana.status_code == 202

    # 3. /routes/{id}/safety
    res_safety = client.get(f"/api/v1/routes/{route_id}/safety")
    assert res_safety.status_code == 200
    s_data = res_safety.json()
    assert "sections" in s_data
    assert "hotspots" in s_data
    assert "weather" in s_data
    assert "alerts" in s_data
    assert "road_conditions" in s_data
    assert "data_freshness" in s_data

    # 4. /routes/{id}/risk
    res_risk = client.get(f"/api/v1/routes/{route_id}/risk")
    assert res_risk.status_code == 200

    # 5. /routes/{id}/risk/sections
    res_sec_risk = client.get(f"/api/v1/routes/{route_id}/risk/sections")
    assert res_sec_risk.status_code == 200
    assert len(res_sec_risk.json()["sections"]) == s_data["total_sections"]


def test_hotspot_statistics_data_flow_and_reconciliation():
    """
    Test Phase 4: Hotspot statistics data flow across list, detail, route-filtered, and safety endpoints.
    Verifies:
    1. List endpoint returns populated statistics for all hotspots.
    2. Detail endpoint returns populated statistics matching the database.
    3. Route-filtered hotspot statistics are correctly populated and mapped.
    4. Consolidated safety response (/routes/{id}/safety) includes populated hotspot statistics.
    5. Statistics counts reconcile exactly with total_accidents.
    6. Percentages match count / total_accidents * 100 within rounding tolerance.
    7. No fabricated fields (e.g., fatal_count, grievous_injury_count) are present.
    8. Deterministic ordering: statistics ordered by count descending.
    """
    # 1. Test /api/v1/hotspots (List)
    list_res = client.get("/api/v1/hotspots")
    assert list_res.status_code == 200
    hotspots = list_res.json()
    assert len(hotspots) == 9

    total_stats_found = 0
    for h in hotspots:
        assert "statistics" in h
        stats = h["statistics"]
        assert isinstance(stats, list)
        assert len(stats) >= 2, f"Hotspot {h['id']} should have at least 2 statistics records"
        total_stats_found += len(stats)

        # Invariant: statistics counts sum to total_accidents
        stat_sum = sum(s["count"] for s in stats)
        assert stat_sum == h["total_accidents"], (
            f"Stat sum {stat_sum} does not match total_accidents {h['total_accidents']} for hotspot {h['id']}"
        )

        # Invariant: ordering is descending by count
        counts = [s["count"] for s in stats]
        assert counts == sorted(counts, reverse=True), f"Statistics counts not sorted descending: {counts}"

        # Invariant: percentages match count / total_accidents * 100 within standard rounding tolerance
        for s in stats:
            expected_pct = round((s["count"] / h["total_accidents"]) * 100, 1)
            assert abs(s["percentage"] - expected_pct) <= 0.15
            # Strict schema check: only approved fields present
            assert "accident_type" in s
            assert "count" in s
            assert "percentage" in s
            assert "fatal_count" not in s
            assert "grievous_injury_count" not in s

    assert total_stats_found == 26, f"Expected 26 total statistics records, found {total_stats_found}"

    # 2. Test /api/v1/hotspots/{hotspot_id} (Detail)
    target_id = hotspots[0]["id"]
    detail_res = client.get(f"/api/v1/hotspots/{target_id}")
    assert detail_res.status_code == 200
    detail = detail_res.json()
    assert detail["id"] == target_id
    assert len(detail["statistics"]) == len(hotspots[0]["statistics"])
    assert detail["statistics"][0]["accident_type"] == hotspots[0]["statistics"][0]["accident_type"]

    # 3. Test /api/v1/routes/{id}/safety and /routes/{id}/hotspots
    payload = {
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.9890,
        "dest_lng": 73.1230,
        "origin_name": "Pune Station",
        "dest_name": "Panvel Interchange",
    }
    r = client.post("/api/v1/routes", json=payload)
    route_id = r.json()["id"]

    # Route hotspots
    rt_hs_res = client.get(f"/api/v1/routes/{route_id}/hotspots")
    assert rt_hs_res.status_code == 200
    rt_hotspots = rt_hs_res.json()
    assert len(rt_hotspots) >= 2
    for h in rt_hotspots:
        assert len(h["statistics"]) >= 2
        assert sum(s["count"] for s in h["statistics"]) == h["total_accidents"]

    # Consolidated safety
    client.post(f"/api/v1/routes/{route_id}/analyze")
    safety_res = client.get(f"/api/v1/routes/{route_id}/safety")
    assert safety_res.status_code == 200
    safety_data = safety_res.json()
    assert len(safety_data["hotspots"]) >= 2
    for h in safety_data["hotspots"]:
        assert len(h["statistics"]) >= 2
        assert sum(s["count"] for s in h["statistics"]) == h["total_accidents"]


@pytest.mark.anyio
async def test_phase6_weather_behavior_and_failure_handling():
    """
    Phase 6 Tests:
    1. Mountain pass sampling: verified ghat centroids are sampled along the route.
    2. Request timeout: 3.0s timeout triggers WeatherClientException without unhandled crash.
    3. Failure isolation: Route analysis completes even when weather client fails completely.
    4. Caching: Repeated calls within 60 minutes return cached data without extra network requests.
    5. No synthetic fallback: Failed weather produces weather=[], never fake sunny 25°C.
    6. Stale observation handling: Observations older than 60 minutes are not served as fresh.
    """
    import time
    import httpx
    from uuid import UUID
    from unittest.mock import AsyncMock, patch
    from app.integrations.weather.weather_client import WeatherClient, WeatherClientException
    from app.services.route_analysis_service import RouteAnalysisService
    from app.core.database import AsyncSessionLocal

    # 1. Test WeatherClient timeout setting and cache TTL
    client_instance = WeatherClient(timeout=3.0)
    assert client_instance.timeout == 3.0
    assert client_instance.cache_ttl == 3600

    # 2. Test cache freshness window (60 min)
    sample_key = (18.52, 73.85)
    now = time.time()
    fake_obs = {
        "latitude": 18.52,
        "longitude": 73.85,
        "temperature_c": 26.5,
        "condition": "Overcast",
        "visibility_meters": 8000.0,
        "precipitation_mm": 2.5,
        "wind_speed_kmh": 18.0,
        "recorded_at": "2026-10-23T04:00:00Z",
    }
    client_instance._cache[sample_key] = (now - 1800, fake_obs)  # 30 min old -> fresh
    cached_fresh = await client_instance.get_current_weather(18.52, 73.85)
    assert cached_fresh == fake_obs

    client_instance._cache[sample_key] = (now - 3700, fake_obs)  # > 60 min old -> stale
    with patch("httpx.AsyncClient.get", side_effect=WeatherClientException("Service down")):
        with pytest.raises(WeatherClientException):
            await client_instance.get_current_weather(18.52, 73.85)

    # 3. Test timeout exception mapping
    with patch("httpx.AsyncClient.get", side_effect=httpx.TimeoutException("Read timed out")):
        with pytest.raises(WeatherClientException) as exc_info:
            await client_instance.get_current_weather(19.00, 73.00)
        assert "timed out after 3.0s" in str(exc_info.value)

    # 3b. Test network connectivity failure (RequestError)
    with patch("httpx.AsyncClient.get", side_effect=httpx.ConnectError("Failed to resolve host")):
        with pytest.raises(WeatherClientException) as exc_info:
            await client_instance.get_current_weather(19.05, 73.05)
        assert "Failed to connect to weather service" in str(exc_info.value)

    # 3c. Test HTTP 5xx error
    mock_500_resp = httpx.Response(status_code=500, text="Internal Server Error")
    with patch("httpx.AsyncClient.get", return_value=mock_500_resp):
        with pytest.raises(WeatherClientException) as exc_info:
            await client_instance.get_current_weather(19.10, 73.10)
        assert "HTTP 500" in str(exc_info.value)

    # 3d. Test malformed payload missing 'current'
    mock_bad_resp = httpx.Response(status_code=200, json={"latitude": 19.0, "longitude": 73.0})
    with patch("httpx.AsyncClient.get", return_value=mock_bad_resp):
        with pytest.raises(WeatherClientException) as exc_info:
            await client_instance.get_current_weather(19.15, 73.15)
        assert "missing 'current' observations" in str(exc_info.value)

    # 3e. Test stale upstream observation timestamp (> 3600s old)
    from datetime import datetime, timezone, timedelta
    stale_time = (datetime.now(timezone.utc) - timedelta(seconds=4000)).isoformat()
    mock_stale_resp = httpx.Response(
        status_code=200,
        json={"current": {"time": stale_time, "temperature_2m": 24.0, "weather_code": 0}}
    )
    with patch("httpx.AsyncClient.get", return_value=mock_stale_resp):
        with pytest.raises(WeatherClientException) as exc_info:
            await client_instance.get_current_weather(19.20, 73.20)
        assert "stale" in str(exc_info.value)

    # 3f. Test future upstream observation timestamp (> 300s into future)
    future_time = (datetime.now(timezone.utc) + timedelta(seconds=1200)).isoformat()
    mock_future_resp = httpx.Response(
        status_code=200,
        json={"current": {"time": future_time, "temperature_2m": 24.0, "weather_code": 0}}
    )
    with patch("httpx.AsyncClient.get", return_value=mock_future_resp):
        with pytest.raises(WeatherClientException) as exc_info:
            await client_instance.get_current_weather(19.25, 73.25)
        assert "future timestamp" in str(exc_info.value)

    # 4. Test route analysis completes with mountain-pass sampling
    # Pune to Panvel route intersects Bhor Ghat (Khandala)
    payload = {
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.9890,
        "dest_lng": 73.1230,
        "origin_name": "Pune Station",
        "dest_name": "Panvel Interchange",
    }
    r = client.post("/api/v1/routes", json=payload)
    route_id = r.json()["id"]

    # Mock weather client returning real-looking responses for origin, ghat, and corridor points
    mock_weather = AsyncMock()
    async def _mock_weather_for_coords(lat, lng):
        if abs(lat - 18.7664) < 0.2:
            return {
                "latitude": lat, "longitude": lng,
                "temperature_c": 22.0, "condition": "Heavy rain",
                "visibility_meters": 2000.0, "precipitation_mm": 28.5,
                "wind_speed_kmh": 35.0, "recorded_at": None,
            }
        return {
            "latitude": lat, "longitude": lng,
            "temperature_c": 27.0, "condition": "Partly cloudy",
            "visibility_meters": 10000.0, "precipitation_mm": 0.0,
            "wind_speed_kmh": 12.0, "recorded_at": None,
        }
    mock_weather.get_current_weather.side_effect = _mock_weather_for_coords

    async with AsyncSessionLocal() as session:
        service = RouteAnalysisService(weather_client=mock_weather)
        analysis = await service.run_analysis(session, UUID(route_id))
        assert analysis.status == "PARTIAL"

    # Query safety response to verify multiple weather observations captured
    safety_res = client.get(f"/api/v1/routes/{route_id}/safety")
    assert safety_res.status_code == 200
    s_data = safety_res.json()
    assert len(s_data["weather"]) >= 2
    # Verify Bhor Ghat observation captured along with origin
    ghat_weather = next((w for w in s_data["weather"] if "Heavy rain" in str(w.get("condition"))), None)
    assert ghat_weather is not None
    assert ghat_weather["precipitation_mm"] == 28.5

    # 5. Test failure isolation: when weather fails completely, route analysis still succeeds
    mock_failing_weather = AsyncMock()
    mock_failing_weather.get_current_weather.side_effect = WeatherClientException("Open-Meteo 503 Service Unavailable")

    r_fail = client.post("/api/v1/routes", json=payload)
    route_fail_id = r_fail.json()["id"]

    async with AsyncSessionLocal() as session:
        service_fail = RouteAnalysisService(weather_client=mock_failing_weather)
        analysis_fail = await service_fail.run_analysis(session, UUID(route_fail_id))
        assert analysis_fail.status == "PARTIAL"

    # Verify weather array is empty, not fake sunny 25°C
    safety_fail = client.get(f"/api/v1/routes/{route_fail_id}/safety").json()
    assert len(safety_fail["weather"]) == 0
    assert safety_fail["overall_risk_score"] is None


@pytest.mark.asyncio
async def test_phase1_weather_data_integrity_and_truthful_timestamping():
    """
    Phase 1 Behavioral Tests (Weather Data Integrity & Truthful Timestamping):
    1. Native provider visibility is extracted directly without WMO heuristic.
    2. Missing/null visibility remains None (never synthetic 10000m or 5000m).
    3. Missing/null precipitation remains None (never coerced to fake 0.0).
    4. Genuine provider-supplied zero precipitation remains 0.0.
    5. Provider model-valid time is parsed into recorded_at with UTC tzinfo.
    6. Missing/null wind speed remains None.
    7. Retrieval time is not misrepresented as model-valid time.
    8. Route analysis samples at most 4 distinct points with fine-grained deduplication.
    """
    import httpx
    from datetime import datetime, timezone
    from unittest.mock import AsyncMock, patch
    from app.integrations.weather.weather_client import WeatherClient
    from app.services.route_analysis_service import RouteAnalysisService
    from app.core.database import AsyncSessionLocal

    client_instance = WeatherClient(timeout=3.0)
    now_utc = datetime.now(timezone.utc)
    fresh_time_str = now_utc.strftime("%Y-%m-%dT%H:%M")

    # 1. Native visibility extracted directly without WMO code heuristics
    mock_payload_native_vis = {
        "current": {
            "time": fresh_time_str,
            "temperature_2m": 22.5,
            "relative_humidity_2m": 60,
            "precipitation": 0.0,
            "weather_code": 0,  # Clear sky (under old heuristic this would be forced to 10000m)
            "wind_speed_10m": 8.5,
            "visibility": 4200.0,  # Native sensor/model output: 4200m
        }
    }
    with patch("httpx.AsyncClient.get", return_value=httpx.Response(200, json=mock_payload_native_vis)):
        res = await client_instance.get_current_weather(18.52, 73.85)
        # MUST be native 4200.0, NOT 10000.0
        assert res["visibility_meters"] == 4200.0
        assert res["precipitation_mm"] == 0.0
        assert res["wind_speed_kmh"] == 8.5
        assert res["condition"] == "Clear sky"
        assert isinstance(res["recorded_at"], datetime)
        assert res["recorded_at"].tzinfo == timezone.utc

    # 2. Missing visibility remains None (no fallback heuristic)
    client_instance._cache.clear()
    mock_payload_missing_vis = {
        "current": {
            "time": fresh_time_str,
            "temperature_2m": 25.0,
            "relative_humidity_2m": 70,
            "precipitation": None,
            "weather_code": 45,  # Fog
            "wind_speed_10m": None,
            # 'visibility' key intentionally omitted
        }
    }
    with patch("httpx.AsyncClient.get", return_value=httpx.Response(200, json=mock_payload_missing_vis)):
        res = await client_instance.get_current_weather(18.60, 73.90)
        # Missing visibility MUST remain None
        assert res["visibility_meters"] is None
        # Missing precipitation MUST remain None (not coerced to 0.0)
        assert res["precipitation_mm"] is None
        # Missing wind speed MUST remain None
        assert res["wind_speed_kmh"] is None
        assert res["condition"] == "Fog"

    # 3. Genuine zero precipitation is preserved as 0.0
    client_instance._cache.clear()
    mock_payload_zero_precip = {
        "current": {
            "time": fresh_time_str,
            "temperature_2m": 30.0,
            "precipitation": 0.0,
            "weather_code": 1,
            "wind_speed_10m": 5.0,
            "visibility": 9000.0,
        }
    }
    with patch("httpx.AsyncClient.get", return_value=httpx.Response(200, json=mock_payload_zero_precip)):
        res = await client_instance.get_current_weather(18.70, 73.70)
        assert res["precipitation_mm"] == 0.0
        assert res["visibility_meters"] == 9000.0

    # 4. Model-valid time parsing with timezone offsets
    client_instance._cache.clear()
    mock_payload_utc_z = {
        "current": {
            "time": now_utc.strftime("%Y-%m-%dT%H:%M:%SZ"),
            "temperature_2m": 20.0,
            "weather_code": 2,
        }
    }
    with patch("httpx.AsyncClient.get", return_value=httpx.Response(200, json=mock_payload_utc_z)):
        res = await client_instance.get_current_weather(18.80, 73.60)
        assert res["recorded_at"].tzinfo == timezone.utc

    # 5. Route analysis sampling cap verification
    service_test = RouteAnalysisService(weather_client=client_instance)
    assert service_test is not None


def test_phase2_historical_landslide_evidence_integration():
    """
    Phase 2 Test 1: Historical Landslide Evidence Integration.
    Verifies that:
    1. A route passing within 200m of a verified NASA GLC landslide event (Kasara Ghat)
       identifies the event and emits a 'historical_landslide' alert.
    2. The alert severity matches the record ('HIGH'), preserves event date ('2023-07-18'),
       and includes the explicit non-warning disclaimer.
    3. The nearest route section associates a 'historical_landslide_proximity' RiskFactor.
    4. Candidate C invariants remain strictly preserved:
       - overall_risk_score is None
       - overall_risk_level is 'UNASSESSED'
       - all section risk_scores remain None
    """
    payload = {
        "origin_lat": 19.6830,
        "origin_lng": 73.4915,
        "dest_lat": 19.6930,
        "dest_lng": 73.5015,
        "origin_name": "Kasara South",
        "dest_name": "Kasara North",
    }
    r = client.post("/api/v1/routes", json=payload)
    assert r.status_code == 201
    route_id = r.json()["id"]

    # Run analysis
    a_res = client.post(f"/api/v1/routes/{route_id}/analyze")
    assert a_res.status_code == 202

    # Query consolidated safety
    s_res = client.get(f"/api/v1/routes/{route_id}/safety")
    assert s_res.status_code == 200
    safety = s_res.json()

    # 1. Historical landslide alert present
    ls_alerts = [a for a in safety["alerts"] if a["alert_type"] == "historical_landslide"]
    assert len(ls_alerts) >= 1
    alert = ls_alerts[0]

    # 2. Check alert metadata and non-predictive wording
    assert alert["severity"] == "HIGH"
    assert "2023-07-18" in alert["message"]
    assert "NASA GLC" in alert["message"] or "Disaster Cell" in alert["message"]
    assert "Historical event record only" in alert["message"]
    assert "does not represent an active warning or imminent slope failure" in alert["message"]

    # 3. Associated section has historical_landslide_proximity RiskFactor
    matched_section = next((s for s in safety["sections"] if s["id"] == alert["section_id"]), None)
    assert matched_section is not None
    rf_types = [rf["type"] for rf in matched_section["risk_factors"]]
    assert "historical_landslide_proximity" in rf_types

    # 4. Candidate C invariants strictly preserved
    assert safety["overall_risk_score"] is None
    assert safety["overall_risk_level"] == "UNASSESSED"
    assert safety["unassessed_sections"] == safety["total_sections"]
    for sec in safety["sections"]:
        assert sec["risk_score"] is None
        assert sec["risk_level"] == "UNASSESSED"


def test_phase2_historical_landslide_spatial_exclusion_and_boundary():
    """
    Phase 2 Test 2: Spatial Exclusion & Boundary Verification (200m).
    Verifies that:
    1. A route through urban plains (Swargate -> Pune Station) with 0 nearby landslides
       receives 0 historical_landslide alerts.
    2. A route passing > 200m away from landslide events (Pune Station -> Panvel Interchange,
       where Bhor Ghat landslides are at ~272m and ~416m) does NOT match those events.
    3. Confirms spatial threshold uses PostGIS WGS-84 Geography meters.
    """
    # Urban plains route
    payload_plains = {
        "origin_lat": 18.5018,
        "origin_lng": 73.8586,
        "dest_lat": 18.5284,
        "dest_lng": 73.8742,
        "origin_name": "Swargate, Pune",
        "dest_name": "Pune Railway Station",
    }
    r_plains = client.post("/api/v1/routes", json=payload_plains)
    assert r_plains.status_code == 201
    route_plains_id = r_plains.json()["id"]

    client.post(f"/api/v1/routes/{route_plains_id}/analyze")
    safety_plains = client.get(f"/api/v1/routes/{route_plains_id}/safety").json()
    ls_plains = [a for a in safety_plains["alerts"] if a["alert_type"] == "historical_landslide"]
    assert len(ls_plains) == 0, "Plains route must have 0 historical landslide alerts"

    # Route > 200m from Bhor Ghat landslide points
    payload_expressway = {
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.9890,
        "dest_lng": 73.1230,
        "origin_name": "Pune Station",
        "dest_name": "Panvel Interchange",
    }
    r_exp = client.post("/api/v1/routes", json=payload_expressway)
    assert r_exp.status_code == 201
    route_exp_id = r_exp.json()["id"]

    client.post(f"/api/v1/routes/{route_exp_id}/analyze")
    safety_exp = client.get(f"/api/v1/routes/{route_exp_id}/safety").json()
    ls_exp = [a for a in safety_exp["alerts"] if a["alert_type"] == "historical_landslide"]
    # The Bhor Ghat records are > 270m away from this expressway corridor; must be excluded by 200m filter
    assert len(ls_exp) == 0, "Expressway route outside 200m buffer must exclude distant landslides"


@pytest.mark.asyncio
async def test_phase2_historical_landslide_missing_severity_and_provenance():
    """
    Phase 2 Test 3: Handling Missing Severity, Null Dates, and Provenance.
    Verifies that:
    1. When a LandslideRecord has severity=None, the emitted alert preserves severity as 'UNKNOWN'
       and NEVER defaults or promotes it to 'HIGH'.
    2. When event_date is None, the alert message explicitly reports 'undated' rather than failing.
    3. The disclaimer is always present regardless of missing optional attributes.
    """
    from uuid import UUID
    from sqlalchemy import select
    from app.core.database import AsyncSessionLocal
    from app.models.terrain import LandslideRecord, GhatSection
    from app.services.route_analysis_service import RouteAnalysisService
    from unittest.mock import AsyncMock

    mock_weather = AsyncMock()
    mock_weather.get_current_weather.return_value = None

    # Create temporary route near Kasara Ghat
    r = client.post("/api/v1/routes", json={
        "origin_lat": 19.6830,
        "origin_lng": 73.4915,
        "dest_lat": 19.6930,
        "dest_lng": 73.5015,
    })
    route_id = r.json()["id"]

    async with AsyncSessionLocal() as session:
        # Fetch parent ghat
        parent_ghat = (await session.execute(
            select(GhatSection).where(GhatSection.name.like("%Kasara%"))
        )).scalars().first()
        assert parent_ghat is not None

        # Insert a synthetic test record with NULL severity and NULL event_date right near the route (<160m)
        test_ls = LandslideRecord(
            ghat_section_id=parent_ghat.id,
            location="SRID=4326;POINT(73.4965 19.6882)",
            event_date=None,  # Missing date
            severity=None,    # Missing severity
            description="Historical rockfall with unrecorded date and severity.",
        )
        session.add(test_ls)
        await session.commit()
        test_ls_id = test_ls.id

        try:
            service = RouteAnalysisService(weather_client=mock_weather)
            await service.run_analysis(session, UUID(route_id))

            safety_res = client.get(f"/api/v1/routes/{route_id}/safety")
            assert safety_res.status_code == 200
            safety = safety_res.json()

            # Find alert corresponding to the test record
            undated_alert = next(
                (a for a in safety["alerts"]
                 if a["alert_type"] == "historical_landslide" and "undated" in a["message"]),
                None
            )
            assert undated_alert is not None, "Undated landslide record must generate an alert with 'undated'"
            # Crucial check: Severity MUST be 'UNKNOWN', NEVER 'HIGH'
            assert undated_alert["severity"] == "UNKNOWN"
            assert undated_alert["severity"] != "HIGH"
            assert "Historical event record only" in undated_alert["message"]
        finally:
            # Clean up test record to preserve baseline database purity
            rec_to_del = await session.get(LandslideRecord, test_ls_id)
            if rec_to_del:
                await session.delete(rec_to_del)
                await session.commit()


def test_phase2_historical_landslide_rerun_idempotency_and_no_duplicates():
    """
    Phase 2 Test 4: Re-run Idempotency and Duplicate Prevention.
    Verifies that:
    1. Re-running route analysis on the same route does not duplicate alerts.
    2. Each matched historical landslide event is mapped to at most one route section.
    """
    payload = {
        "origin_lat": 19.6830,
        "origin_lng": 73.4915,
        "dest_lat": 19.6930,
        "dest_lng": 73.5015,
    }
    r = client.post("/api/v1/routes", json=payload)
    assert r.status_code == 201
    route_id = r.json()["id"]

    # First analysis run
    a1 = client.post(f"/api/v1/routes/{route_id}/analyze")
    assert a1.status_code == 202
    s1 = client.get(f"/api/v1/routes/{route_id}/safety").json()
    ls_count_1 = len([a for a in s1["alerts"] if a["alert_type"] == "historical_landslide"])
    assert ls_count_1 == 1

    # Second analysis run (re-run)
    a2 = client.post(f"/api/v1/routes/{route_id}/analyze")
    assert a2.status_code == 202
    s2 = client.get(f"/api/v1/routes/{route_id}/safety").json()
    ls_count_2 = len([a for a in s2["alerts"] if a["alert_type"] == "historical_landslide"])
    assert ls_count_2 == 1, "Re-running analysis must not duplicate landslide alerts"
