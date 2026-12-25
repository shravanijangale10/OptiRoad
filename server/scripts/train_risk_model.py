#!/usr/bin/env python3
"""
OptiRoad Random Forest Risk Classifier Training & Evaluation CLI.
Trains the RandomForestClassifier on verified corridor/hazard datasets,
prints evaluation metrics, and persists model artifacts.
"""

import json
import sys
from pathlib import Path

server_dir = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(server_dir))

from app.ml.risk_classifier import RiskClassifier, MODEL_PATH, EVAL_PATH


def main():
    classifier = RiskClassifier()
    report = classifier.train_and_evaluate(save_artifacts=True)

    print("=" * 72)
    print("OptiRoad Random Forest Risk Classifier — Training & Evaluation Report")
    print("=" * 72)
    print(f"Model: {report['model_type']} ({report['model_version']})")
    print(f"Samples: {report['dataset_summary']['total_samples']} "
          f"(Train: {report['dataset_summary']['train_samples']}, "
          f"Test: {report['dataset_summary']['test_samples']})")
    print(f"Class Distribution: {report['dataset_summary']['class_distribution']}")
    print("\nHoldout Metrics:")
    hm = report["holdout_metrics"]
    print(f"  Accuracy:    {hm['accuracy']:.4f}")
    print(f"  Macro F1:    {hm['macro_f1']:.4f}")
    print(f"  Weighted F1: {hm['weighted_f1']:.4f}")
    print(f"  ROC AUC OVR: {hm['roc_auc_ovr']}")
    print(f"  Confusion Matrix ({hm['confusion_matrix_labels']}):")
    for row in hm["confusion_matrix"]:
        print(f"    {row}")
    print("\nCross-Validation:")
    cv = report["cross_validation"]
    print(f"  {cv['strategy']} Accuracy: {cv['cv_accuracy_mean']:.4f} +/- {cv['cv_accuracy_std']:.4f}")
    print(f"  {cv['strategy']} Macro F1: {cv['cv_macro_f1_mean']:.4f} +/- {cv['cv_macro_f1_std']:.4f}")
    print("\nTop Feature Importances:")
    for item in report["feature_importances"][:6]:
        print(f"  - {item['feature']}: {item['importance']:.4f}")
    print(f"\nSaved model to: {MODEL_PATH}")
    print(f"Saved evaluation to: {EVAL_PATH}")


if __name__ == "__main__":
    main()

