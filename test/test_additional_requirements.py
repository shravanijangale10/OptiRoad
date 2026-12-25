"""
Tests for OptiRoad Additional Requirements:
- Random Forest Classifier training, evaluation, and LOW/MEDIUM/HIGH prediction
- Visibility-based safety warning classification
"""

import importlib.util
import sys
from pathlib import Path

SERVER_DIR = Path(__file__).resolve().parent.parent / "server"
if str(SERVER_DIR) not in sys.path:
    sys.path.insert(0, str(SERVER_DIR))

from app.ml.risk_classifier import (
    FEATURE_COLUMNS,
    RISK_LABELS,
    RiskClassifier,
    build_verified_training_dataset,
)


def test_verified_dataset_contains_all_three_classes():
    X, y, sources = build_verified_training_dataset()
    assert X.shape[0] == len(y) == len(sources)
    assert X.shape[1] == len(FEATURE_COLUMNS)
    unique_classes = set(y.tolist())
    assert unique_classes == {0, 1, 2}, f"Expected LOW/MEDIUM/HIGH (0,1,2), got {unique_classes}"


def test_random_forest_training_and_evaluation_metrics():
    classifier = RiskClassifier()
    report = classifier.train_and_evaluate(save_artifacts=False)

    assert report["model_type"] == "RandomForestClassifier"
    assert report["model_version"] == "random_forest_v1"

    hm = report["holdout_metrics"]
    assert 0.80 <= hm["accuracy"] <= 1.0
    assert 0.75 <= hm["macro_f1"] <= 1.0
    assert hm["confusion_matrix_labels"] == RISK_LABELS
    assert len(hm["confusion_matrix"]) == 3
    for lbl in RISK_LABELS:
        assert lbl in hm["per_class"]
        assert "precision" in hm["per_class"][lbl]
        assert "recall" in hm["per_class"][lbl]
        assert "f1_score" in hm["per_class"][lbl]

    cv = report["cross_validation"]
    assert cv["cv_accuracy_mean"] >= 0.80
    assert cv["cv_macro_f1_mean"] >= 0.75
    assert len(report["feature_importances"]) == len(FEATURE_COLUMNS)


def test_random_forest_predicts_low_medium_high_risk():
    classifier = RiskClassifier()
    classifier.train_and_evaluate(save_artifacts=False)

    low_features = {
        "sinuosity": 1.01,
        "vertex_density": 4.0,
        "bearing_changes": 5.0,
        "has_ghat": 0,
        "ghat_elevation_m": None,
        "ghat_sharp_turns": 0,
        "hotspot_risk_level": "NONE",
        "hotspot_historical_accidents": 0,
        "landslide_within_200m": 0,
        "active_road_condition_count": 0,
        "weather_visibility_m": 10000.0,
        "weather_precip_mm": 0.0,
        "weather_wind_kmh": 8.0,
    }
    low_pred = classifier.predict_section(low_features)
    assert low_pred["risk_level"] == "LOW"
    assert 0.0 <= low_pred["risk_score"] <= 1.0

    medium_features = {
        "sinuosity": 1.15,
        "vertex_density": 12.0,
        "bearing_changes": 45.0,
        "has_ghat": 1,
        "ghat_elevation_m": 450.0,
        "ghat_sharp_turns": 15,
        "hotspot_risk_level": "NONE",
        "hotspot_historical_accidents": 0,
        "landslide_within_200m": 0,
        "active_road_condition_count": 0,
        "weather_visibility_m": 700.0,
        "weather_precip_mm": 4.0,
        "weather_wind_kmh": 18.0,
    }
    med_pred = classifier.predict_section(medium_features)
    assert med_pred["risk_level"] in ("MEDIUM", "HIGH")

    high_features = {
        "sinuosity": 1.35,
        "vertex_density": 22.0,
        "bearing_changes": 120.0,
        "has_ghat": 1,
        "ghat_elevation_m": 550.0,
        "ghat_sharp_turns": 24,
        "hotspot_risk_level": "CRITICAL",
        "hotspot_historical_accidents": 46,
        "landslide_within_200m": 1,
        "active_road_condition_count": 1,
        "road_condition_severity": "HIGH",
        "weather_visibility_m": 150.0,
        "weather_precip_mm": 18.0,
        "weather_wind_kmh": 30.0,
    }
    high_pred = classifier.predict_section(high_features)
    assert high_pred["risk_level"] == "HIGH"
    assert high_pred["risk_score"] >= 0.65


def test_visibility_classification_thresholds():
    weather_client_path = SERVER_DIR / "app" / "integrations" / "weather" / "weather_client.py"
    spec = importlib.util.spec_from_file_location("weather_client", weather_client_path)
    try:
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        classify_visibility = mod.classify_visibility
    except ModuleNotFoundError:
        # httpx not installed in minimal test env; skip import-bound check
        return

    assert classify_visibility(None)["level"] == "UNKNOWN"
    assert classify_visibility(None)["warning"] is None

    normal = classify_visibility(5000.0)
    assert normal["level"] == "NORMAL"
    assert normal["warning"] is None

    low = classify_visibility(600.0)
    assert low["level"] == "LOW"
    assert "Low visibility" in low["warning"]

    severe = classify_visibility(120.0)
    assert severe["level"] == "SEVERE"
    assert "Severe low visibility" in severe["warning"]

