#!/usr/bin/env python3
"""
OptiRoad ML Section Dataset Generation & Quality Audit CLI.
Extracts reproducible features for route sections and generates leakage-blocked datasets.
"""

import argparse
import asyncio
import json
import sys
from uuid import UUID
from pathlib import Path

# Add server directory to path
server_dir = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(server_dir))

from sqlalchemy import select, desc
from app.core.database import AsyncSessionLocal
from app.models.route_analysis import RouteAnalysis, RouteSection
from app.ml.dataset_generator import SectionDatasetGenerator
from app.ml.methodology import RiskMethodologyEvaluator


async def run_dataset_generation(analysis_id: UUID = None, output_file: str = None):
    print("=" * 80)
    print("OptiRoad Phase 2B — ML Section Dataset Generation & Quality Audit")
    print("=" * 80)

    async with AsyncSessionLocal() as session:
        # If no analysis_id provided, pick the latest completed/partial analysis
        if not analysis_id:
            stmt = select(RouteAnalysis).order_by(desc(RouteAnalysis.analyzed_at)).limit(1)
            res = await session.execute(stmt)
            analysis = res.scalar_one_or_none()
            if not analysis:
                print("[ERROR] No RouteAnalysis records found in database. Run route creation first.")
                return
            analysis_id = analysis.id

        print(f"[INFO] Processing RouteAnalysis ID: {analysis_id}")
        generator = SectionDatasetGenerator(session)
        dataset = await generator.extract_features_for_analysis(analysis_id)

        print(f"[INFO] Extracted features for {len(dataset)} route sections.")

        audit = SectionDatasetGenerator.audit_dataset_quality(dataset)
        print("\n=== DATASET QUALITY & COVERAGE AUDIT ===")
        print(f"Total Sections:             {audit['total_sections']}")
        print(f"Independent Spatial Groups: {audit['spatial_group_count']}")
        print(f"Unassessed Ratio:           {audit['unassessed_ratio'] * 100:.1f}%")
        print(f"Verified Hotspot Ratio:     {audit['verified_hotspot_ratio'] * 100:.1f}%")

        print("\nLabel Distribution:")
        for lbl, count in audit["label_distribution"].items():
            print(f"  - {lbl}: {count} sections")

        print("\nSpatial Groups Distribution:")
        for grp, count in list(audit["spatial_groups"].items())[:5]:
            print(f"  - {grp}: {count} sections")
        if len(audit["spatial_groups"]) > 5:
            print(f"  - ... and {len(audit['spatial_groups']) - 5} more spatial groups")

        print("\nMissing Fields Count (Unobserved data properly identified):")
        for field, count in audit["missing_field_counts"].items():
            print(f"  - {field}: {count} sections with None (not defaulted to 0.0)")

        # Evaluate ML Decision
        print("\n" + "=" * 80)
        decision = RiskMethodologyEvaluator.evaluate_training_decision()
        print(f"[DECISION] {decision.verdict}")
        print("Primary Reasons:")
        for r in decision.primary_reasons:
            print(f"  * {r}")
        print("=" * 80)

        if output_file:
            with open(output_file, "w") as f:
                json.dump(dataset, f, indent=2)
            print(f"\n[INFO] Full dataset exported to: {output_file}")


def main():
    parser = argparse.ArgumentParser(description="OptiRoad ML Section Dataset Generator")
    parser.add_argument("--analysis-id", type=str, help="UUID of the RouteAnalysis to process")
    parser.add_argument("--output", type=str, help="Optional output JSON file path")

    args = parser.parse_args()
    analysis_uuid = UUID(args.analysis_id) if args.analysis_id else None

    asyncio.run(run_dataset_generation(analysis_uuid, args.output))


if __name__ == "__main__":
    main()
