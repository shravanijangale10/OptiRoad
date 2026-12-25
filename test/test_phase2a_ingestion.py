import os
import sys
from uuid import uuid4
import pytest
from fastapi.testclient import TestClient

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '../server')))

from main import app
from app.core.database import AsyncSessionLocal
from app.data_ingestion.ingestion_pipeline import IngestionPipeline
from app.data_ingestion.provenance import DATASET_PROVENANCE
from app.models.terrain import GhatSection
from app.models.hotspot import Hotspot
from sqlalchemy import select, text

client = TestClient(app)


def test_provenance_registry_completeness():
    """Verifies that all ingested datasets have documented provenance, license, and citation."""
    expected_keys = ["morth_black_spots", "western_ghats_sections", "nasa_glc_landslides", "msrdc_verified_hazards"]
    for key in expected_keys:
        assert key in DATASET_PROVENANCE, f"Missing provenance record for {key}"
        entry = DATASET_PROVENANCE[key]
        assert "publisher" in entry and len(entry["publisher"]) > 0
        assert "source_url" in entry and entry["source_url"].startswith("http")
        assert "crs" in entry and "4326" in entry["crs"]
        assert "license" in entry and len(entry["license"]) > 0
        assert "confidence_level" in entry


def test_validation_rejects_out_of_bounds_and_malformed_coordinates():
    """Tests coordinate validator against boundary violations and type errors."""
    pipeline = IngestionPipeline()

    # Out of bounds lat
    with pytest.raises(ValueError, match="Latitude out of bounds"):
        pipeline.validate_point_coordinates(91.5, 73.0)

    # Out of bounds lng
    with pytest.raises(ValueError, match="Longitude out of bounds"):
        pipeline.validate_point_coordinates(18.5, 185.0)

    # Malformed types
    with pytest.raises(ValueError, match="Invalid coordinate format"):
        pipeline.validate_point_coordinates("not_a_number", 73.0)

    # Malformed LineString (< 2 points)
    with pytest.raises(ValueError, match="at least 2 coordinate pairs"):
        pipeline.validate_linestring_coordinates([[73.0, 18.0]])

    # Out of bounds pair in LineString
    with pytest.raises(ValueError, match="out of bounds"):
        pipeline.validate_linestring_coordinates([[73.0, 18.0], [250.0, 18.0]])


@pytest.mark.asyncio
async def test_ingestion_idempotency_and_no_duplicates():
    """
    Tests that running ingestion multiple times is strictly idempotent
    and does not inflate database row counts.
    """
    pipeline = IngestionPipeline()

    async with AsyncSessionLocal() as session:
        # Get baseline row counts
        ghat_cnt_1 = (await session.execute(text("SELECT count(*) FROM ghat_sections"))).scalar()
        hs_cnt_1 = (await session.execute(text("SELECT count(*) FROM hotspots"))).scalar()

        # Run ingestion
        ghat_res = await pipeline.ingest_ghat_sections(session)
        hs_res = await pipeline.ingest_hotspots(session)

        # Imported count should be 0 (all updated or skipped)
        assert ghat_res["imported"] == 0
        assert hs_res["imported"] == 0

        # Row counts must remain identical
        ghat_cnt_2 = (await session.execute(text("SELECT count(*) FROM ghat_sections"))).scalar()
        hs_cnt_2 = (await session.execute(text("SELECT count(*) FROM hotspots"))).scalar()
        assert ghat_cnt_2 == ghat_cnt_1
        assert hs_cnt_2 == hs_cnt_1


def test_endpoint_retrieves_real_ingested_ghats():
    """Verifies GET /api/v1/ghat-sections returns verified Maharashtra ghats."""
    res = client.get("/api/v1/ghat-sections")
    assert res.status_code == 200
    ghats = res.json()
    assert len(ghats) >= 6
    names = [g["name"] for g in ghats]
    assert "Bhor Ghat (Khandala Ghat)" in names
    assert "Kasara Ghat (Thal Ghat)" in names
    bhor = next(g for g in ghats if "Bhor" in g["name"])
    assert bhor["elevation_gain_meters"] > 500.0
    assert bhor["sharp_turn_count"] >= 20
    assert bhor["poor_visibility_prone"] is True


def test_endpoint_retrieves_real_ingested_hotspots():
    """Verifies GET /api/v1/hotspots returns verified MoRTH black spots."""
    res = client.get("/api/v1/hotspots")
    assert res.status_code == 200
    hotspots = res.json()
    assert len(hotspots) >= 9
    first = hotspots[0]
    assert "latitude" in first
    assert "longitude" in first
    assert first["risk_level"] in ["HIGH", "CRITICAL", "MEDIUM"]
    assert first["total_accidents"] > 0


def test_route_spatial_intersection_against_real_data():
    """
    Full integration test on Pune -> Mumbai driving corridor:
    - Route crosses Bhor Ghat
    - Checks landslide-risk returns ghat presence
    - Checks route hotspots returns known black spots
    - Checks consolidated safety includes hotspots and alerts
    """
    # 1. Create real route
    r_create = client.post("/api/v1/routes", json={
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.9220,
        "dest_lng": 72.8347,
    })
    assert r_create.status_code == 201
    route_id = r_create.json()["id"]

    # 2. Check landslide risk endpoint
    r_ls = client.get(f"/api/v1/routes/{route_id}/landslide-risk")
    assert r_ls.status_code == 200
    ls_data = r_ls.json()
    assert ls_data["has_ghat_sections"] is True
    assert any("Bhor" in g["name"] for g in ls_data["affected_sections"])

    # 3. Check route hotspots endpoint
    r_hs = client.get(f"/api/v1/routes/{route_id}/hotspots")
    assert r_hs.status_code == 200
    route_hs = r_hs.json()
    assert len(route_hs) >= 2  # Borghat descent, Khandala exit, etc.

    # 4. Trigger analysis & check consolidated safety endpoint
    r_ana = client.post(f"/api/v1/routes/{route_id}/analyze")
    assert r_ana.status_code == 202

    r_safety = client.get(f"/api/v1/routes/{route_id}/safety")
    assert r_safety.status_code == 200
    safety = r_safety.json()
    assert len(safety["hotspots"]) >= 2
    assert len(safety["alerts"]) >= 2
    assert safety["overall_risk_level"] == "UNASSESSED"  # Strictly unassessed until ML phase
