import pytest
from unittest.mock import AsyncMock, patch, MagicMock
from uuid import uuid4
from datetime import datetime, timezone

from app.services.route_analysis_service import RouteAnalysisService
from app.integrations.weather.weather_client import WeatherClientException


@pytest.fixture
def route_service():
    return RouteAnalysisService()


def test_corridor_sample_points_short_route(route_service):
    """Short route (< 5000m) should produce only 1 sample (origin point)."""
    # 2 points ~1 km apart in Pune (lon, lat)
    coords = [[73.8567, 18.5204], [73.8580, 18.5250]]
    samples = route_service._resolve_weather_sample_points(coords, matched_ghats=[])
    assert len(samples) == 1
    assert samples[0][0] == pytest.approx(18.5204)
    assert samples[0][1] == pytest.approx(73.8567)
    assert samples[0][2] == "corridor:origin"


def test_corridor_sample_points_long_route(route_service):
    """Long route (>50km) should produce multiple samples capped at max_weather_samples."""
    # 20 points spaced ~5 km apart along latitude (0.045 deg lat ~ 5 km)
    coords = [[73.8567, 18.5204 + i * 0.05] for i in range(20)]
    samples = route_service._resolve_weather_sample_points(coords, matched_ghats=[])
    assert 2 <= len(samples) <= 5
    assert samples[0][0] == pytest.approx(coords[0][1])
    assert samples[0][1] == pytest.approx(coords[0][0])
    assert samples[0][2] == "corridor:origin"


def test_corridor_sample_points_max_cap(route_service):
    """A route with hundreds of points must never exceed max_weather_samples (5)."""
    coords = [[73.0 + i * 0.005, 18.0 + i * 0.005] for i in range(300)]
    samples = route_service._resolve_weather_sample_points(coords, matched_ghats=[])
    assert len(samples) <= route_service.max_weather_samples


def test_corridor_sample_points_duplicate_elimination(route_service):
    """Duplicate adjacent coordinates should be safely handled without zero-distance loops."""
    coords = [[73.8567, 18.5204], [73.8567, 18.5204], [73.8567, 18.5204], [73.9567, 18.6204]]
    samples = route_service._resolve_weather_sample_points(coords, matched_ghats=[])
    assert len(samples) >= 1
    # Check that sample coordinates are distinct
    lat_lng_pairs = [(s[0], s[1]) for s in samples]
    assert len(lat_lng_pairs) == len(set(lat_lng_pairs))


def test_corridor_sample_points_empty_coords(route_service):
    """Empty or single coordinate list returns appropriate samples without crashing."""
    assert route_service._resolve_weather_sample_points([], matched_ghats=[]) == []
    single = route_service._resolve_weather_sample_points([[73.8567, 18.5204]], matched_ghats=[])
    assert len(single) == 1
    assert single[0][0] == pytest.approx(18.5204)
    assert single[0][1] == pytest.approx(73.8567)


def test_corridor_sample_points_with_ghat_microclimates(route_service):
    """Intersecting ghat mountain passes are prioritized within sample budget."""
    coords = [[73.40, 18.70], [73.60, 18.80]]
    # Mock a ghat section with geometry centroid
    mock_ghat = MagicMock()
    mock_ghat.name = "Bhor Ghat / Khandala"
    # Create a mock shape with centroid
    mock_ghat.geometry = "SRID=4326;LINESTRING(73.50 18.75, 73.52 18.77)"

    with patch("app.services.route_analysis_service.to_shape") as mock_to_shape:
        mock_shape = MagicMock()
        mock_shape.centroid.x = 73.51
        mock_shape.centroid.y = 18.76
        mock_to_shape.return_value = mock_shape

        samples = route_service._resolve_weather_sample_points(coords, matched_ghats=[mock_ghat])

    # Should contain origin and ghat pass
    assert len(samples) >= 2
    ghat_samples = [s for s in samples if "ghat" in s[2]]
    assert len(ghat_samples) == 1
    assert "Bhor Ghat" in ghat_samples[0][2]


from fastapi.testclient import TestClient
from main import app
from app.core.database import AsyncSessionLocal
from app.models.route import Route
from app.models.route_analysis import RouteAnalysis
from sqlalchemy import delete

client = TestClient(app)


def _create_isolated_route() -> tuple[str, float, float]:
    resp = client.post("/api/v1/routes", json={
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.5300,
        "dest_lng": 73.8600,
        "origin_name": "Pune Test Start",
        "destination_name": "Pune Test End",
    })
    assert resp.status_code == 201, f"Failed to create route: {resp.text}"
    data = resp.json()
    coords = data["route_geometry"]["coordinates"]
    mid_coord = coords[len(coords) // 2]
    return data["id"], float(mid_coord[0]), float(mid_coord[1])


async def _cleanup_isolated_route(route_id):
    async with AsyncSessionLocal() as session:
        await session.execute(delete(RouteAnalysis).where(RouteAnalysis.route_id == route_id))
        await session.execute(delete(Route).where(Route.id == route_id))
        await session.commit()


@pytest.mark.asyncio
async def test_corridor_weather_provider_failure_isolated(route_service):
    """
    When the weather client throws WeatherClientException during corridor sampling,
    the failure is safely logged and does not fail analysis or fabricate fake weather.
    """
    route_id, _, _ = _create_isolated_route()
    try:
        async with AsyncSessionLocal() as session:
            with patch.object(route_service.weather_client, "get_current_weather", side_effect=WeatherClientException("Open-Meteo timeout")):
                analysis = await route_service.run_analysis(session, route_id)

            # Candidate C safety invariants must hold
            assert analysis.overall_risk_score is None
            assert analysis.overall_risk_level == "UNASSESSED"
    finally:
        await _cleanup_isolated_route(route_id)
