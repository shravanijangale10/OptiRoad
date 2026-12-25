import asyncio
import uuid
from datetime import date

from sqlalchemy import select
from geoalchemy2.elements import WKTElement

from app.core.database import AsyncSessionLocal, engine
from app.models import (
    AccidentType,
    AccidentRecord,
    GhatSection,
    LandslideRecord,
    Hotspot,
)

DEMO_SOURCE = "SYNTHETIC DEMO DATA"

# Fixed IDs prevent duplicate records when the script is run again.
GHAT_ID = uuid.UUID("11111111-1111-4111-8111-111111111111")
LANDSLIDE_ID = uuid.UUID("22222222-2222-4222-8222-222222222222")
HOTSPOT_ID = uuid.UUID("33333333-3333-4333-8333-333333333333")

ACCIDENT_IDS = [
    uuid.UUID("44444444-4444-4444-8444-444444444441"),
    uuid.UUID("44444444-4444-4444-8444-444444444442"),
    uuid.UUID("44444444-4444-4444-8444-444444444443"),
]


async def seed_data():
    async with AsyncSessionLocal() as session:

        # 1. Accident types
        type_names = [
            ("Collision", "Synthetic demonstration collision category."),
            ("Rollover", "Synthetic demonstration rollover category."),
            ("Single Vehicle", "Synthetic demonstration single vehicle category."),
        ]

        type_map = {}

        for name, description in type_names:
            result = await session.execute(
                select(AccidentType).where(AccidentType.name == name)
            )
            accident_type = result.scalar_one_or_none()

            if accident_type is None:
                accident_type = AccidentType(
                    name=name,
                    description=description
                )
                session.add(accident_type)
                await session.flush()

            type_map[name] = accident_type.id

        # 2. Synthetic accident records near Kolhapur.
        accident_data = [
            ("Collision", 74.2433, 16.7050, "MINOR"),
            ("Rollover", 74.2500, 16.7100, "GRIEVOUS"),
            ("Single Vehicle", 74.2600, 16.7000, "MINOR"),
        ]

        for index, (kind, lon, lat, severity) in enumerate(accident_data):
            if await session.get(AccidentRecord, ACCIDENT_IDS[index]) is None:
                session.add(
                    AccidentRecord(
                        id=ACCIDENT_IDS[index],
                        location=WKTElement(
                            f"POINT({lon} {lat})", srid=4326
                        ),
                        accident_type_id=type_map[kind],
                        accident_date=date(2026, 11, 10 + index),
                        severity=severity,
                        description=(
                            "SYNTHETIC DEMONSTRATION RECORD - "
                            "not a verified real-world accident."
                        ),
                        source=DEMO_SOURCE,
                        source_date=date(2026, 12, 15),
                    )
                )

        # 3. Synthetic ghat section
        if await session.get(GhatSection, GHAT_ID) is None:
            session.add(
                GhatSection(
                    id=GHAT_ID,
                    name="DEMO - Panhala Ghat Section",
                    region="Kolhapur, Maharashtra",
                    geometry=WKTElement(
                        "LINESTRING(74.0500 16.8100, "
                        "74.0600 16.8150, 74.0700 16.8200)",
                        srid=4326,
                    ),
                    elevation_gain_meters=250,
                    sharp_turn_count=8,
                    poor_visibility_prone=True,
                    source=DEMO_SOURCE,
                )
            )

        # 4. Synthetic landslide record
        if await session.get(LandslideRecord, LANDSLIDE_ID) is None:
            session.add(
                LandslideRecord(
                    id=LANDSLIDE_ID,
                    ghat_section_id=GHAT_ID,
                    location=WKTElement(
                        "POINT(74.0600 16.8150)", srid=4326
                    ),
                    event_date=date(2026, 7, 15),
                    severity="MODERATE",
                    description=(
                        "SYNTHETIC DEMONSTRATION LANDSLIDE RECORD. "
                        "Not a verified historical event."
                    ),
                )
            )

        # 5. Synthetic hotspot
        if await session.get(Hotspot, HOTSPOT_ID) is None:
            session.add(
                Hotspot(
                    id=HOTSPOT_ID,
                    center_point=WKTElement(
                        "POINT(74.2433 16.7050)", srid=4326
                    ),
                    radius_meters=500,
                    risk_level="MEDIUM",
                    total_accidents=3,
                )
            )

        await session.commit()

        print("\nDemo seeding completed successfully!")
        print("Accident types: 3")
        print("Accident records: 3")
        print("Ghat sections: 1")
        print("Landslide records: 1")
        print("Hotspots: 1")
        print("\nAll inserted records are SYNTHETIC DEMO DATA.")


async def main():
    try:
        await seed_data()
    finally:
        await engine.dispose()


if __name__ == "__main__":
    asyncio.run(main())