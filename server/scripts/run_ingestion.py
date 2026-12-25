#!/usr/bin/env python3
"""
OptiRoad Verified Data Ingestion Runner.
Loads verified road safety datasets (Accident Types, Western Ghats sections,
NASA GLC Landslides, MoRTH Hotspots, MSRDC Road Hazards) into PostgreSQL/PostGIS.
"""

import sys
import os
import asyncio
from datetime import datetime

# Add server directory to path
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '..')))

from app.core.database import AsyncSessionLocal
from app.data_ingestion.ingestion_pipeline import IngestionPipeline
from app.data_ingestion.provenance import DATASET_PROVENANCE
from sqlalchemy import text


async def main():
    print("=" * 70)
    print("OptiRoad Phase 2A — Verified Real-World Road Safety Data Ingestion")
    print(f"Timestamp: {datetime.now().isoformat()}")
    print("=" * 70)

    pipeline = IngestionPipeline()

    async with AsyncSessionLocal() as session:
        print("\n[1/5] Ingesting MoRTH Accident Classification Taxonomy...")
        acc_stats = await pipeline.ingest_accident_types(session)
        print(f"      -> Imported: {acc_stats['imported']}, Updated: {acc_stats['updated']}, Skipped: {acc_stats['skipped']}, Rejected: {acc_stats['rejected']}")

        print("\n[2/5] Ingesting Verified Western Ghats Mountain Passes...")
        ghat_stats = await pipeline.ingest_ghat_sections(session)
        print(f"      -> Imported: {ghat_stats['imported']}, Updated: {ghat_stats['updated']}, Skipped: {ghat_stats['skipped']}, Rejected: {ghat_stats['rejected']}")

        print("\n[3/5] Ingesting NASA Global Landslide Catalog (GLC) Events...")
        ls_stats = await pipeline.ingest_landslides(session)
        print(f"      -> Imported: {ls_stats['imported']}, Updated: {ls_stats['updated']}, Skipped: {ls_stats['skipped']}, Rejected: {ls_stats['rejected']}")

        print("\n[4/5] Ingesting MoRTH / Maharashtra Highway Police Accident Black Spots...")
        hs_stats = await pipeline.ingest_hotspots(session)
        print(f"      -> Imported: {hs_stats['imported']}, Updated: {hs_stats['updated']}, Skipped: {hs_stats['skipped']}, Rejected: {hs_stats['rejected']}")

        print("\n[5/5] Ingesting Field-Verified MSRDC Highway Road Conditions...")
        rc_stats = await pipeline.ingest_road_conditions(session)
        print(f"      -> Imported: {rc_stats['imported']}, Updated: {rc_stats['updated']}, Skipped: {rc_stats['skipped']}, Rejected: {rc_stats['rejected']}")

        print("\n" + "=" * 70)
        print("DATABASE ROW COUNT VERIFICATION")
        print("=" * 70)
        tables = [
            "accident_types",
            "ghat_sections",
            "landslide_records",
            "hotspots",
            "hotspot_statistics",
            "road_condition_reports"
        ]
        for tbl in tables:
            cnt = (await session.execute(text(f"SELECT count(*) FROM {tbl}"))).scalar()
            print(f"  {tbl:25}: {cnt} rows")

        print("\nINGESTION COMPLETED SUCCESSFULLY!")


if __name__ == "__main__":
    asyncio.run(main())
