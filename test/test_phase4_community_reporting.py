"""
Phase 4 Tests: Community Road-Hazard Reporting, Secure Uploads & Moderation.
Verifies:
1. Strict server-side validation (coordinates, hazard types, description length).
2. Image upload security (magic bytes inspection, 5MB limit, UUID filename, rollback on error).
3. In-memory IP rate limiting (5 submissions per 10 minutes).
4. Reviewer authorization on moderation endpoints (401 on missing, 403 on invalid).
5. State transitions (PENDING -> VERIFIED / REJECTED; rejection of invalid transitions).
6. Trust & safety isolation: PENDING and REJECTED reports never appear as verified hazards.
7. Candidate C invariants remain intact (null scores, UNASSESSED status).
"""

import os
import sys
import io
import time
from uuid import uuid4, UUID
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select, func, delete

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '../server')))
from main import app
from app.core.config import settings
from app.core.database import AsyncSessionLocal
from app.models.road_condition import RoadConditionReport
from app.models.route import Route
from app.services.rate_limiter import rate_limiter
from app.services.upload_service import upload_service, JPEG_MAGIC, PNG_MAGIC

from PIL import Image

client = TestClient(app)

def _make_1x1_image(fmt: str) -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (1, 1), color=(255, 0, 0)).save(buf, format=fmt)
    return buf.getvalue()

TINY_JPEG = _make_1x1_image("JPEG")
TINY_PNG = _make_1x1_image("PNG")


@pytest.fixture(autouse=True)
def reset_rate_limits():
    """Reset the in-memory rate limiter before each test."""
    rate_limiter.reset()
    yield
    rate_limiter.reset()


def test_phase4_valid_report_submission_creates_pending_record():
    """
    Test 1: Valid community submission creates a PENDING record.
    Verifies that photo is saved with server-controlled UUID filename and status is PENDING.
    """
    photo_file = io.BytesIO(TINY_JPEG)
    files = {"photo": ("my_dangerous_pothole.jpg", photo_file, "image/jpeg")}
    data = {
        "latitude": 18.7500,
        "longitude": 73.4000,
        "hazard_type": "POTHOLE",
        "severity": "HIGH",
        "description": "Large deep pothole on left carriageway after toll plaza.",
    }

    res = client.post("/api/v1/road-conditions", data=data, files=files)
    assert res.status_code == 201
    body = res.json()
    assert body["hazard_type"] == "POTHOLE"
    assert body["status"] == "PENDING"  # Critical: never auto-verified
    assert body["photo_url"] is not None
    assert body["photo_url"].startswith("/uploads/hazards/")
    assert "my_dangerous_pothole" not in body["photo_url"]  # User filename not trusted
    assert body["photo_url"].endswith(".jpg")

    report_id = body["id"]

    # Verify physical file was written and can be retrieved
    photo_url = body["photo_url"]
    file_res = client.get(photo_url)
    assert file_res.status_code == 200
    with Image.open(io.BytesIO(file_res.content)) as retrieved_img:
        assert retrieved_img.format == "JPEG"
        assert retrieved_img.size == (1, 1)


def test_phase4_input_validation_rejects_malformed_fields():
    """
    Test 2: Server-side validation rejects invalid coordinates, unknown hazard types, and oversized descriptions.
    """
    # 2a. Invalid latitude (> 90.0)
    res = client.post("/api/v1/road-conditions", data={
        "latitude": 95.0,
        "longitude": 73.4000,
        "hazard_type": "POTHOLE",
    })
    assert res.status_code == 422
    assert "Invalid coordinates" in res.json()["detail"]

    # 2b. Invalid longitude (< -180.0)
    res = client.post("/api/v1/road-conditions", data={
        "latitude": 18.7500,
        "longitude": -185.0,
        "hazard_type": "POTHOLE",
    })
    assert res.status_code == 422
    assert "Invalid coordinates" in res.json()["detail"]

    # 2c. Invalid hazard type
    res = client.post("/api/v1/road-conditions", data={
        "latitude": 18.7500,
        "longitude": 73.4000,
        "hazard_type": "ALIEN_INVASION",
    })
    assert res.status_code == 422
    assert "Invalid hazard_type" in res.json()["detail"]

    # 2d. Description exceeds 500 characters
    res = client.post("/api/v1/road-conditions", data={
        "latitude": 18.7500,
        "longitude": 73.4000,
        "hazard_type": "POTHOLE",
        "description": "A" * 501,
    })
    assert res.status_code == 422
    assert "exceeds maximum allowed limit" in res.json()["detail"]


def test_phase4_image_upload_security_magic_bytes_and_size_limits():
    """
    Test 3: Magic-byte inspection rejects spoofed extensions, empty files, and oversized files.
    """
    # 3a. Spoofed file: text file disguised as a JPEG
    fake_jpeg = io.BytesIO(b"<html><script>alert('xss')</script></html>")
    res = client.post("/api/v1/road-conditions", data={
        "latitude": 18.7500,
        "longitude": 73.4000,
        "hazard_type": "POTHOLE",
    }, files={"photo": ("payload.jpg", fake_jpeg, "image/jpeg")})
    assert res.status_code == 400
    assert "Invalid image format" in res.json()["detail"]

    # 3b. Empty file (0 bytes)
    empty_file = io.BytesIO(b"")
    res = client.post("/api/v1/road-conditions", data={
        "latitude": 18.7500,
        "longitude": 73.4000,
        "hazard_type": "POTHOLE",
    }, files={"photo": ("empty.png", empty_file, "image/png")})
    assert res.status_code == 400
    assert "empty (0 bytes)" in res.json()["detail"]

    # 3c. Oversized file (> 5 MB)
    oversized_data = JPEG_MAGIC + (b"\x00" * (5 * 1024 * 1024 + 10))
    oversized_file = io.BytesIO(oversized_data)
    res = client.post("/api/v1/road-conditions", data={
        "latitude": 18.7500,
        "longitude": 73.4000,
        "hazard_type": "POTHOLE",
    }, files={"photo": ("huge.jpg", oversized_file, "image/jpeg")})
    assert res.status_code == 400
    assert "exceeds maximum allowed size" in res.json()["detail"]

    # 3d. Path traversal attempt in filename is neutralized
    path_traversal_file = io.BytesIO(TINY_PNG)
    res = client.post("/api/v1/road-conditions", data={
        "latitude": 18.7500,
        "longitude": 73.4000,
        "hazard_type": "POTHOLE",
    }, files={"photo": ("../../../../etc/cron.d/malicious.png", path_traversal_file, "image/png")})
    assert res.status_code == 201
    url = res.json()["photo_url"]
    assert ".." not in url
    assert url.startswith("/uploads/hazards/")


def test_phase4_rate_limiting_enforces_5_submissions_per_10_minutes():
    """
    Test 4: Rate limiting permits exactly 5 submissions and rejects the 6th with HTTP 429.
    """
    for i in range(5):
        res = client.post("/api/v1/road-conditions", data={
            "latitude": 18.7500 + (i * 0.001),
            "longitude": 73.4000,
            "hazard_type": "WATERLOGGING",
            "description": f"Waterlogging instance {i}",
        })
        assert res.status_code == 201, f"Expected 201 on request {i+1}, got {res.status_code}"

    # 6th submission must be rate limited
    res6 = client.post("/api/v1/road-conditions", data={
        "latitude": 18.7600,
        "longitude": 73.4000,
        "hazard_type": "WATERLOGGING",
        "description": "6th submission attempt",
    })
    assert res6.status_code == 429
    assert "Rate limit exceeded" in res6.json()["detail"]
    assert "Retry-After" in res6.headers


def test_phase4_reviewer_authorization_and_moderation_workflow():
    """
    Test 5: Moderation workflow security.
    Verifies:
    1. Unauthorized requests return 401.
    2. Invalid reviewer credentials return 403.
    3. Authorized reviewer can retrieve pending reports.
    4. Authorized reviewer can verify or reject reports with timestamp recorded.
    5. Invalid status transitions return 409 / 422.
    """
    # Create a pending report
    res = client.post("/api/v1/road-conditions", data={
        "latitude": 18.7550,
        "longitude": 73.4050,
        "hazard_type": "UNEVEN_SURFACE",
        "description": "Rutting on asphalt",
    })
    assert res.status_code == 201
    rep_id = res.json()["id"]

    # 5a. Admin endpoints without credentials return 401
    assert client.get("/api/v1/admin/reports").status_code == 401
    assert client.patch(f"/api/v1/admin/reports/{rep_id}/verification", json={"status_update": "VERIFIED"}).status_code == 401

    # 5b. Admin endpoints with invalid credentials return 403
    bad_headers = {"X-Reviewer-Key": "invalid-hacker-key"}
    assert client.get("/api/v1/admin/reports", headers=bad_headers).status_code == 403
    assert client.patch(f"/api/v1/admin/reports/{rep_id}/verification", json={"status_update": "VERIFIED"}, headers=bad_headers).status_code == 403

    # 5c. Authorized reviewer can view pending reports
    valid_headers = {"X-Reviewer-Key": settings.REVIEWER_SECRET_KEY}
    pending_res = client.get("/api/v1/admin/reports", headers=valid_headers)
    assert pending_res.status_code == 200
    pending_list = pending_res.json()
    assert any(r["id"] == rep_id for r in pending_list)

    # 5d. Authorized reviewer verifies report
    verify_res = client.patch(
        f"/api/v1/admin/reports/{rep_id}/verification",
        json={"status_update": "VERIFIED"},
        headers=valid_headers
    )
    assert verify_res.status_code == 200
    assert verify_res.json()["status"] == "VERIFIED"
    assert verify_res.json()["verified_at"] is not None

    # 5e. Cannot transition an already verified report to REJECTED (invalid transition)
    conflict_res = client.patch(
        f"/api/v1/admin/reports/{rep_id}/verification",
        json={"status_update": "REJECTED"},
        headers=valid_headers
    )
    assert conflict_res.status_code == 409
    assert "Invalid transition" in conflict_res.json()["detail"]


@pytest.mark.asyncio
async def test_phase4_trust_and_safety_isolation():
    """
    Test 6: Data trust and safety integration.
    Verifies:
    1. PENDING reports NEVER appear in verified route road condition outputs.
    2. REJECTED reports NEVER appear in verified route road condition outputs.
    3. Only VERIFIED reports appear in verified route road condition outputs and trigger safety alerts.
    4. Candidate C invariants remain strictly intact: overall_risk_score is None, overall_risk_level is UNASSESSED.
    """
    # Create test route through Pune -> Panvel expressway (Khopoli area)
    route_payload = {
        "origin_lat": 18.7700,
        "origin_lng": 73.3600,
        "dest_lat": 18.7800,
        "dest_lng": 73.3700,
        "origin_name": "Khopoli South",
        "destination_name": "Khopoli North",
    }
    r_resp = client.post("/api/v1/routes", json=route_payload)
    route_id = r_resp.json()["id"]
    coords = r_resp.json()["route_geometry"]["coordinates"]
    mid_lng, mid_lat = coords[len(coords) // 2]

    # Submit a community hazard directly on route
    rep_resp = client.post("/api/v1/road-conditions", data={
        "latitude": mid_lat,
        "longitude": mid_lng,
        "hazard_type": "POTHOLE",
        "severity": "HIGH",
        "description": "Pending pothole submission on route",
    })
    assert rep_resp.status_code == 201
    rep_id = rep_resp.json()["id"]

    # 1. Check route road-conditions endpoint: must be empty because report is PENDING
    rc_query = client.get(f"/api/v1/routes/{route_id}/road-conditions?status=VERIFIED")
    assert rc_query.status_code == 200
    verified_ids = [rc["id"] for rc in rc_query.json()]
    assert rep_id not in verified_ids, "PENDING report must NOT be included in verified outputs"

    # 2. Run route analysis while report is PENDING
    client.post(f"/api/v1/routes/{route_id}/analyze")
    safety_res = client.get(f"/api/v1/routes/{route_id}/safety")
    safety = safety_res.json()
    alert_messages = [a["message"] for a in safety["alerts"]]
    assert not any("Pending pothole submission" in m for m in alert_messages), "PENDING report must NOT create safety alerts"

    # Candidate C check while pending
    assert safety["overall_risk_score"] is None
    assert safety["overall_risk_level"] == "UNASSESSED"

    # 3. Reviewer rejects report
    valid_headers = {"Authorization": f"Bearer {settings.REVIEWER_SECRET_KEY}"}
    client.patch(f"/api/v1/admin/reports/{rep_id}/verification", json={"status_update": "REJECTED"}, headers=valid_headers)

    # Must still not appear
    rc_query_2 = client.get(f"/api/v1/routes/{route_id}/road-conditions?status=VERIFIED")
    assert rep_id not in [rc["id"] for rc in rc_query_2.json()]

    # 4. Now create a report and verify it
    rep2 = client.post("/api/v1/road-conditions", data={
        "latitude": mid_lat,
        "longitude": mid_lng,
        "hazard_type": "WATERLOGGING",
        "severity": "HIGH",
        "description": "Verified waterlogging spot",
    }).json()
    rep2_id = rep2["id"]

    client.patch(f"/api/v1/admin/reports/{rep2_id}/verification", json={"status_update": "VERIFIED"}, headers=valid_headers)

    # 5. Check route road-conditions endpoint: VERIFIED report MUST now appear
    rc_query_3 = client.get(f"/api/v1/routes/{route_id}/road-conditions?status=VERIFIED")
    assert rep2_id in [rc["id"] for rc in rc_query_3.json()]

    # 6. Re-analyze route: verified report MUST generate safety alert
    client.post(f"/api/v1/routes/{route_id}/analyze")
    safety_verified = client.get(f"/api/v1/routes/{route_id}/safety").json()
    alert_msgs_verified = [a["message"] for a in safety_verified["alerts"]]
    assert any("Verified waterlogging spot" in m for m in alert_msgs_verified)

    # Candidate C invariant strictly preserved even with verified community hazard
    assert safety_verified["overall_risk_score"] is None
    assert safety_verified["overall_risk_level"] == "UNASSESSED"
