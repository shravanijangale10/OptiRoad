import pytest
import asyncio
import time
from unittest.mock import patch, AsyncMock
from fastapi.testclient import TestClient
from main import app
from app.api.routes import geocoding

client = TestClient(app)


def test_geocoding_short_query_returns_empty_or_422():
    # FastAPI schema enforces min_length=2, returning 422
    res_short = client.get("/api/v1/locations/search?q=a")
    assert res_short.status_code == 422

    # Whitespace padding that normalizes to < 2 chars returns empty results (200)
    res_ws = client.get("/api/v1/locations/search?q=%20%20a%20%20")
    assert res_ws.status_code == 200
    assert res_ws.json()["results"] == []


def test_geocoding_route_alias_consistency():
    res1 = client.get("/api/v1/locations/search?q=pune")
    res2 = client.get("/api/v1/geocoding/search?q=pune")
    assert res1.status_code == 200
    assert res2.status_code == 200
    assert "results" in res1.json()
    assert "results" in res2.json()


@pytest.mark.asyncio
async def test_geocoding_pacer_enforces_interval():
    # Test that _pace_dispatch enforces >= 0.2s spacing
    geocoding._LAST_DISPATCH_TIME = 0.0
    start = time.monotonic()
    await geocoding._pace_dispatch(0.2)
    t1 = time.monotonic()
    await geocoding._pace_dispatch(0.2)
    t2 = time.monotonic()

    assert (t2 - t1) >= 0.19  # Paced by at least ~0.2s


@pytest.mark.asyncio
async def test_geocoding_coordinate_validation():
    from unittest.mock import Mock
    mock_resp = Mock()
    mock_resp.status_code = 200
    mock_resp.json.return_value = [
        {"display_name": "Valid Place", "lat": "18.52", "lon": "73.85", "type": "city"},
        {"display_name": "Invalid Lat", "lat": "95.0", "lon": "73.85", "type": "city"},
        {"display_name": "Invalid Lon", "lat": "18.52", "lon": "190.0", "type": "city"},
        {"display_name": "Non Numeric", "lat": "bad", "lon": "73.85", "type": "city"},
        {"display_name": "   ", "lat": "18.52", "lon": "73.85", "type": "city"},
    ]

    with patch("httpx.AsyncClient.get", new_callable=AsyncMock, return_value=mock_resp), \
         patch.object(geocoding, "_pace_dispatch", new_callable=AsyncMock):
        results = await geocoding._fetch_from_nominatim("test_coords_audit")
        assert len(results) == 1
        assert results[0]["display_name"] == "Valid Place"
        assert results[0]["latitude"] == 18.52
        assert results[0]["longitude"] == 73.85



@pytest.mark.asyncio
async def test_geocoding_single_flight_coalescing():
    # Verify that concurrent identical queries share one in-flight execution
    call_count = 0

    async def mock_fetch(q):
        nonlocal call_count
        call_count += 1
        await asyncio.sleep(0.05)
        return [{"display_name": f"{q} City", "latitude": 18.5, "longitude": 73.8, "type": "city"}]

    geocoding._CACHE.clear()
    geocoding._IN_FLIGHT.clear()

    with patch.object(geocoding, "_fetch_from_nominatim", side_effect=mock_fetch):
        # Fire 3 concurrent queries for the same term
        t1 = asyncio.create_task(geocoding.search_locations("coalesce_query"))
        t2 = asyncio.create_task(geocoding.search_locations("coalesce_query"))
        t3 = asyncio.create_task(geocoding.search_locations("coalesce_query"))

        res1, res2, res3 = await asyncio.gather(t1, t2, t3)

        assert call_count == 1
        assert res1["results"] == res2["results"] == res3["results"]
        assert len(res1["results"]) == 1
