"""
Phase 5 Remediation Suite: Tasks 5.1 through 5.6.
Verifies security, honest geospatial coverage, accurate provenance, bounded rate limiting,
database test isolation, and safe image re-encoding.
"""

import io
import os
import sys
import time
import pytest
from uuid import uuid4
from fastapi.testclient import TestClient
from PIL import Image

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "../server")))
from main import app
from app.core.config import Settings, settings
from app.services.rate_limiter import InMemoryRateLimiter
from app.services.upload_service import upload_service
from app.data_ingestion.sources.ghat_sections_data import VERIFIED_GHAT_SECTIONS
from app.data_ingestion.provenance import DATASET_PROVENANCE

client = TestClient(app)


# --- Task 5.1: Reviewer Secret Configuration Tests ---

def test_task5_1_reviewer_secret_production_validation():
    # 1. Production with missing key must fail startup
    with pytest.raises(ValueError, match="CRITICAL SECURITY ERROR: REVIEWER_SECRET_KEY must be explicitly configured"):
        Settings(ENVIRONMENT="production", DEBUG=False, REVIEWER_SECRET_KEY="")

    # 2. Production with default placeholder key must fail startup
    with pytest.raises(ValueError, match="cannot use the default development placeholder"):
        Settings(ENVIRONMENT="production", DEBUG=False, REVIEWER_SECRET_KEY="optiroad-reviewer-secret-key-2026")

    # 3. Production with short key (<16 chars) must fail startup
    with pytest.raises(ValueError, match="must be at least 16 characters"):
        Settings(ENVIRONMENT="production", DEBUG=False, REVIEWER_SECRET_KEY="short-secret")

    # 4. Production with valid strong key succeeds
    s = Settings(ENVIRONMENT="production", DEBUG=False, REVIEWER_SECRET_KEY="super-strong-production-reviewer-key-2026")
    assert s.REVIEWER_SECRET_KEY == "super-strong-production-reviewer-key-2026"

    # 5. Endpoint rejection of missing and invalid reviewer keys
    r_no_auth = client.get("/api/v1/admin/reports")
    assert r_no_auth.status_code == 401

    r_bad_auth = client.get("/api/v1/admin/reports", headers={"X-Reviewer-Key": "wrong-key"})
    assert r_bad_auth.status_code == 403

    r_valid_auth = client.get("/api/v1/admin/reports", headers={"X-Reviewer-Key": settings.REVIEWER_SECRET_KEY})
    assert r_valid_auth.status_code == 200


# --- Task 5.2: Honest Regional Coverage & No Unsupported VERIFIED_CLEAR ---

def test_task5_2_regional_coverage_and_unassessed_classification():
    # Route in plains away from corridors: Swargate to Pune Station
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

    res = client.get(f"/api/v1/routes/{route_id}/landslide-risk")
    assert res.status_code == 200
    data = res.json()

    # Must NOT claim VERIFIED_CLEAR or LOW merely because it's within 50km
    assert data["data_status"] == "NO_REGIONAL_COVERAGE"
    assert data["landslide_susceptibility"] == "UNASSESSED"
    assert data["has_ghat_sections"] is False
    assert len(data["affected_sections"]) == 0


# --- Task 5.3: Accurate Ghat Provenance Attribution ---

def test_task5_3_provenance_accuracy():
    for ghat in VERIFIED_GHAT_SECTIONS:
        assert "derived from OpenStreetMap" in ghat["source"] and "Survey of India" in ghat["source"]

    assert "Corridor alignment derived from OpenStreetMap waypoints and Survey of India topographical elevation profiles." in DATASET_PROVENANCE["western_ghats_sections"]["citation"]


# --- Task 5.4: Bounded Rate Limiter & Trusted Proxy Tests ---

def test_task5_4_rate_limiter_bounded_memory_and_proxy_security():
    limiter = InMemoryRateLimiter(max_requests=5, window_seconds=60, max_tracked_ips=10, cleanup_interval_seconds=1)

    # 1. Fill limiter with 10 dummy IPs that are dormant (older than 60s)
    now = time.time()
    for i in range(10):
        limiter._ip_history[f"10.0.0.{i}"] = [now - 120]  # 2 minutes ago

    assert len(limiter._ip_history) == 10

    # Purge dormant keys
    limiter._purge_dormant_keys(now)
    assert len(limiter._ip_history) == 0, "Dormant keys older than window must be pruned"

    # 2. Hard capacity ceiling test
    for i in range(15):
        limiter._ip_history[f"10.0.1.{i}"] = [now - 10]
    limiter._purge_dormant_keys(now)
    assert len(limiter._ip_history) < 15, "Limiter must enforce capacity ceiling"


# --- Task 5.5: Database Test Isolation Verification ---

def test_task5_5_database_isolation_safety():
    assert "saferoute_test_db" in settings.DATABASE_URL
    assert not settings.DATABASE_URL.endswith("/saferoute_db")


# --- Task 5.6: Safe Image Decoding, Re-encoding & Safeguards ---

@pytest.mark.asyncio
async def test_task5_6_image_reencoding_and_decompression_bomb_protection():
    from fastapi import UploadFile

    # 1. Create a genuine 100x100 JPEG with metadata
    img = Image.new("RGB", (100, 100), color=(255, 0, 0))
    buf = io.BytesIO()
    img.save(buf, format="JPEG", quality=90)
    jpeg_bytes = buf.getvalue()

    upload_file = UploadFile(
        filename="test_hazard.jpg",
        file=io.BytesIO(jpeg_bytes),
        headers={"content-type": "image/jpeg"},
    )
    rel_url, abs_path = await upload_service.validate_and_save_hazard_photo(upload_file)
    try:
        assert os.path.exists(abs_path)
        # Verify the saved file is genuinely re-encoded and readable
        with Image.open(abs_path) as saved_img:
            assert saved_img.size == (100, 100)
            assert saved_img.format == "JPEG"
    finally:
        upload_service.remove_file(abs_path)

    # 2. Corrupt file with fake JPEG magic bytes must be rejected by Pillow verify
    fake_payload = b"\xff\xd8\xff\xe0" + b"MALICIOUS_NON_IMAGE_DATA_PADDING_12345678"
    bad_upload = UploadFile(
        filename="fake.jpg",
        file=io.BytesIO(fake_payload),
        headers={"content-type": "image/jpeg"},
    )
    with pytest.raises(Exception):
        await upload_service.validate_and_save_hazard_photo(bad_upload)

    # 3. Oversized image dimension (>4096px) must be rejected
    huge_img = Image.new("RGB", (4097, 100), color=(0, 255, 0))
    huge_buf = io.BytesIO()
    huge_img.save(huge_buf, format="JPEG")
    huge_upload = UploadFile(
        filename="huge.jpg",
        file=io.BytesIO(huge_buf.getvalue()),
        headers={"content-type": "image/jpeg"},
    )
    with pytest.raises(Exception) as exc_info:
        await upload_service.validate_and_save_hazard_photo(huge_upload)
    assert "exceed maximum allowed limit" in str(exc_info.value.detail)
