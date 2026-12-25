"""
Phase 2B Tests: ML Dataset Engineering, Spatial Leakage Prevention & Risk Methodology.
Verifies dataset determinism, missing vs zero values, spatial grouping,
honest label generation, and the justified decision not to train XGBoost on N=9.
"""

import pytest
import numpy as np
from uuid import uuid4
from app.ml.feature_extractor import RouteSectionFeatureExtractor
from app.ml.dataset_generator import SpatialLeakageBlocker, SectionDatasetGenerator
from app.ml.methodology import RiskMethodologyEvaluator, TrainingDecision


def test_feature_extractor_determinism():
    """Verify that feature extraction is deterministic and produces identical results on identical inputs."""
    coords = [
        [73.3450, 18.7840],
        [73.3512, 18.7815],
        [73.3580, 18.7790],
        [73.3640, 18.7750],
    ]
    length_m = 1000.0

    feat1 = RouteSectionFeatureExtractor.extract_section_features(
        section_id=uuid4(),
        section_index=0,
        coordinates=coords,
        length_meters=length_m,
    )

    feat2 = RouteSectionFeatureExtractor.extract_section_features(
        section_id=uuid4(),
        section_index=0,
        coordinates=coords,
        length_meters=length_m,
    )

    # Core geometric values must match exactly
    assert feat1["sinuosity"] == feat2["sinuosity"]
    assert feat1["vertex_density"] == feat2["vertex_density"]
    assert feat1["bearing_change_deg"] == feat2["bearing_change_deg"]
    assert feat1["sinuosity"] >= 1.0


def test_feature_extractor_distinguishes_missing_from_zero():
    """Verify that unmeasured/missing features remain None and are NEVER defaulted to 0.0."""
    coords = [[73.0, 18.0], [73.01, 18.01]]
    
    # Extraction with NO weather or ghat metadata
    features = RouteSectionFeatureExtractor.extract_section_features(
        section_id=uuid4(),
        section_index=1,
        coordinates=coords,
        length_meters=1000.0,
        intersecting_ghat=None,
        weather_observation=None,
    )

    # Elevation must be None (not 0.0 m)
    assert features["ghat_elevation_gain_m"] is None
    # Weather must be None (not 0.0 mm/hr or 0.0 m visibility)
    assert features["precipitation_rate_mm_hr"] is None
    assert features["visibility_meters"] is None
    assert features["wind_speed_kmh"] is None

    # But verified counts can be 0 (e.g. 0 active hazards)
    assert features["active_road_hazards_count"] == 0
    assert features["is_ghat_section"] == 0


def test_spatial_grouping_prevents_leakage():
    """
    Verify that sections in the vicinity of the same black spot or within the same ghat
    are grouped into the same spatial block, preventing train/eval autocorrelation leakage.
    """
    # 1. Sections near Borghat descent hotspot (< 2500m)
    group1 = SpatialLeakageBlocker.assign_spatial_group(
        coords=[[73.345, 18.784]],
        intersecting_ghat_name=None,
        nearest_hotspot_id="1fc300b2-f8c7-403f-8e11-bffa05892ca6",
        nearest_hotspot_dist_m=350.0,
    )
    group2 = SpatialLeakageBlocker.assign_spatial_group(
        coords=[[73.348, 18.781]],
        intersecting_ghat_name=None,
        nearest_hotspot_id="1fc300b2-f8c7-403f-8e11-bffa05892ca6",
        nearest_hotspot_dist_m=800.0,
    )
    # Both adjacent sections MUST share the exact same spatial group
    assert group1 == group2
    assert "HOTSPOT_CLUSTER" in group1

    # 2. Sections traversing Bhor Ghat pass
    ghat_group1 = SpatialLeakageBlocker.assign_spatial_group(
        coords=[[73.355, 18.780]],
        intersecting_ghat_name="Bhor Ghat (Khandala Ghat)",
    )
    ghat_group2 = SpatialLeakageBlocker.assign_spatial_group(
        coords=[[73.390, 18.760]],
        intersecting_ghat_name="Bhor Ghat (Khandala Ghat)",
    )
    assert ghat_group1 == ghat_group2
    assert "CORRIDOR_GHAT_BHOR_GHAT" in ghat_group1


def test_label_generation_integrity_never_labels_unmapped_as_safe():
    """Verify that sections with no black spot are labeled UNASSESSED with None accidents, not 0/LOW."""
    dataset = [
        {
            "section_id": "sec-1",
            "ground_truth_label": "CRITICAL",
            "ground_truth_accidents": 46,
            "label_status": "VERIFIED_HOTSPOT",
        },
        {
            "section_id": "sec-2",
            "ground_truth_label": "UNASSESSED",
            "ground_truth_accidents": None,  # NOT 0!
            "label_status": "UNOBSERVED_OUTCOME",
        },
    ]

    audit = SectionDatasetGenerator.audit_dataset_quality(dataset)
    assert audit["total_sections"] == 2
    assert audit["label_distribution"]["CRITICAL"] == 1
    assert audit["label_distribution"]["UNASSESSED"] == 1
    assert audit["unassessed_ratio"] == 0.5


def test_methodology_comparison_recommends_candidate_c():
    """Verify that candidate comparison rejects Candidate A (XGBoost 4-class) and approves Candidate C."""
    comparisons = RiskMethodologyEvaluator.compare_candidates()

    assert "candidate_a" in comparisons
    assert "candidate_b" in comparisons
    assert "candidate_c" in comparisons

    # Candidate A must fail Gate 1
    assert "REJECTED" in comparisons["candidate_a"].gate1_status
    assert comparisons["candidate_a"].recommendation_verdict == "NOT RECOMMENDED"

    # Candidate B must fail Gate 1 (missing AADT exposure denominator)
    assert "REJECTED" in comparisons["candidate_b"].gate1_status

    # Candidate C must pass both gates
    assert "PASSED" in comparisons["candidate_c"].gate1_status
    assert "PASSED" in comparisons["candidate_c"].gate2_status
    assert "STRONGLY RECOMMENDED" in comparisons["candidate_c"].recommendation_verdict


def test_training_decision_is_justified_no_train():
    """Verify the formal decision NOT to train XGBoost on N=9 samples."""
    decision: TrainingDecision = RiskMethodologyEvaluator.evaluate_training_decision()

    assert decision.should_train is False
    assert "DO NOT TRAIN XGBOOST" in decision.verdict
    assert len(decision.primary_reasons) >= 4
    # Requires minimum 500 sections and AADT exposure before training
    assert decision.minimum_acceptance_criteria["minimum_positive_sections"] >= 500
    assert "AADT" in decision.minimum_acceptance_criteria["exposure_metric_required"]


import os
import sys
from fastapi.testclient import TestClient

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '../server')))
from main import app

client = TestClient(app)


def test_api_contract_preserves_unassessed_safety_status():
    """
    Verify that the existing frozen API (/api/v1/routes/{id}/safety) continues to return
    truthful UNASSESSED risk levels and does not crash or return synthetic scores.
    """
    # Create test route (Pune to Mumbai)
    payload = {
        "origin_lat": 18.5204,
        "origin_lng": 73.8567,
        "dest_lat": 18.9220,
        "dest_lng": 72.8347,
        "origin_name": "Pune Station",
        "dest_name": "Gateway of India, Mumbai"
    }
    route_resp = client.post("/api/v1/routes", json=payload)
    assert route_resp.status_code == 201, route_resp.text
    route_id = route_resp.json()["id"]

    # Analyze route (returns 202 Accepted)
    analysis_resp = client.post(f"/api/v1/routes/{route_id}/analyze")
    assert analysis_resp.status_code == 202, analysis_resp.text

    # Fetch consolidated safety
    safety_resp = client.get(f"/api/v1/routes/{route_id}/safety")
    assert safety_resp.status_code == 200, safety_resp.text
    data = safety_resp.json()

    # Route safety status must have unassessed_sections > 0
    assert "overall_risk_level" in data
    assert data["unassessed_sections"] > 0
    # Every section should have a valid risk_level (e.g. UNASSESSED)
    for sec in data["sections"]:
        assert sec["risk_level"] in ["UNASSESSED", "LOW", "MEDIUM", "HIGH", "CRITICAL"]
        if sec["risk_level"] == "UNASSESSED":
            assert sec["risk_score"] is None
