import csv
import io
import uuid
from datetime import datetime, date

from fastapi import APIRouter, Depends, File, HTTPException, UploadFile
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from geoalchemy2.elements import WKTElement

from app.api.dependencies import get_db, get_current_reviewer
from app.models.accident import AccidentType, AccidentRecord
from app.models.hotspot import Hotspot
from app.models.terrain import GhatSection, LandslideRecord
from app.models.road_condition import RoadConditionReport

csv_import_router = APIRouter(tags=["CSV Import"])


def clean(value):
    return value.strip() if value else None


def parse_date(value):
    if not value:
        return None
    for fmt in ("%Y-%m-%d", "%d-%m-%Y", "%d/%m/%Y"):
        try:
            return datetime.strptime(value.strip(), fmt).date()
        except ValueError:
            pass
    raise ValueError(f"Invalid date: {value}. Use YYYY-MM-DD.")


def get_coordinates(row):
    lat = float(row.get("latitude") or row.get("lat"))
    lon = float(row.get("longitude") or row.get("lon") or row.get("lng"))

    if not (-90 <= lat <= 90 and -180 <= lon <= 180):
        raise ValueError("Invalid latitude or longitude.")

    return lat, lon


def detect_dataset(headers):
    h = set(headers)

    if {"name"} <= h and "description" in h and not ({"latitude", "lat"} & h):
        return "accident_types"

    if {"name", "geometry_wkt"} <= h:
        return "ghat_sections"

    if {"ghat_section_id", "event_date"} <= h:
        return "landslide_records"

    if {"hazard_type", "severity"} <= h and (
        {"latitude", "lat"} & h
    ):
        return "road_condition_reports"

    if {"risk_level"} <= h and (
        {"latitude", "lat"} & h
    ):
        return "hotspots"

    if {"severity"} <= h and (
        {"latitude", "lat"} & h
    ):
        return "accident_records"

    raise ValueError(
        "Could not identify CSV type. Check the required column names."
    )


@csv_import_router.post("/admin/import-csv")
async def import_csv(
    file: UploadFile = File(...),
    db: AsyncSession = Depends(get_db),
    reviewer=Depends(get_current_reviewer),
):
    if not file.filename or not file.filename.lower().endswith(".csv"):
        raise HTTPException(400, "Please upload a .csv file.")

    try:
        content = await file.read()
        text = content.decode("utf-8-sig")
        reader = csv.DictReader(io.StringIO(text))

        if not reader.fieldnames:
            raise ValueError("CSV file is empty or has no header row.")

        headers = {
            h.strip().lower() for h in reader.fieldnames if h
        }
        dataset = detect_dataset(headers)

        rows = list(reader)
        if not rows:
            raise ValueError("CSV contains no data rows.")

        inserted = 0
        updated = 0
        errors = []

        for line_number, raw in enumerate(rows, start=2):
            row = {
                (k.strip().lower() if k else ""): clean(v)
                for k, v in raw.items()
            }

            try:
                record_id = row.get("id")

                if dataset == "accident_types":
                    name = row.get("name")
                    if not name:
                        raise ValueError("name is required.")

                    result = await db.execute(
                        select(AccidentType).where(
                            AccidentType.name == name
                        )
                    )
                    obj = result.scalar_one_or_none()

                    if obj:
                        updated += 1
                    else:
                        obj = AccidentType(name=name)
                        db.add(obj)
                        inserted += 1

                    obj.description = row.get("description")

                elif dataset == "accident_records":
                    lat, lon = get_coordinates(row)
                    severity = row.get("severity")
                    if not severity:
                        raise ValueError("severity is required.")

                    obj = None
                    if record_id:
                        obj = await db.get(
                            AccidentRecord, uuid.UUID(record_id)
                        )

                    if obj:
                        updated += 1
                    else:
                        obj = AccidentRecord(
                            id=uuid.UUID(record_id) if record_id else uuid.uuid4()
                        )
                        db.add(obj)
                        inserted += 1

                    obj.location = WKTElement(
                        f"POINT({lon} {lat})", srid=4326
                    )
                    obj.severity = severity.upper()
                    obj.accident_date = parse_date(
                        row.get("accident_date")
                    )
                    obj.description = row.get("description")
                    obj.source = row.get("source")
                    obj.source_date = parse_date(
                        row.get("source_date")
                    )

                    type_id = row.get("accident_type_id")
                    if type_id:
                        obj.accident_type_id = int(type_id)
                    elif row.get("accident_type"):
                        result = await db.execute(
                            select(AccidentType).where(
                                AccidentType.name
                                == row["accident_type"]
                            )
                        )
                        accident_type = result.scalar_one_or_none()
                        if not accident_type:
                            raise ValueError(
                                f"Unknown accident_type: "
                                f"{row['accident_type']}"
                            )
                        obj.accident_type_id = accident_type.id

                elif dataset == "ghat_sections":
                    name = row.get("name")
                    geometry = row.get("geometry_wkt")

                    if not name or not geometry:
                        raise ValueError(
                            "name and geometry_wkt are required."
                        )

                    obj = None
                    if record_id:
                        obj = await db.get(
                            GhatSection, uuid.UUID(record_id)
                        )

                    if not obj:
                        result = await db.execute(
                            select(GhatSection).where(
                                GhatSection.name == name
                            )
                        )
                        obj = result.scalars().first()

                    if obj:
                        updated += 1
                    else:
                        obj = GhatSection()
                        db.add(obj)
                        inserted += 1

                    obj.name = name
                    obj.geometry = WKTElement(geometry, srid=4326)
                    obj.region = row.get("region")
                    obj.elevation_gain_meters = (
                        float(row["elevation_gain_meters"])
                        if row.get("elevation_gain_meters") else None
                    )
                    obj.sharp_turn_count = int(
                        row.get("sharp_turn_count") or 0
                    )
                    obj.poor_visibility_prone = (
                        (row.get("poor_visibility_prone") or "").lower()
                        in ("true", "1", "yes")
                    )
                    obj.source = row.get("source")

                elif dataset == "landslide_records":
                    lat, lon = get_coordinates(row)

                    section_id = row.get("ghat_section_id")

                    obj = None
                    if record_id:
                        obj = await db.get(
                            LandslideRecord, uuid.UUID(record_id)
                        )

                    if obj:
                        updated += 1
                    else:
                        obj = LandslideRecord()
                        db.add(obj)
                        inserted += 1

                    obj.ghat_section_id = (
                        uuid.UUID(section_id) if section_id else None
                    )

                    obj.location = WKTElement(
                        f"POINT({lon} {lat})", srid=4326
                    )
                    obj.event_date = parse_date(row.get("event_date"))
                    obj.severity = row.get("severity")
                    obj.description = row.get("description")

                elif dataset == "road_condition_reports":
                    lat, lon = get_coordinates(row)
                    if not row.get("hazard_type") or not row.get("severity"):
                        raise ValueError(
                            "hazard_type and severity are required."
                        )

                    obj = None
                    if record_id:
                        obj = await db.get(
                            RoadConditionReport, uuid.UUID(record_id)
                        )

                    if obj:
                        updated += 1
                    else:
                        obj = RoadConditionReport()
                        db.add(obj)
                        inserted += 1

                    obj.location = WKTElement(
                        f"POINT({lon} {lat})", srid=4326
                    )
                    obj.location_name = row.get("location_name")
                    obj.hazard_type = row["hazard_type"]
                    obj.severity = row["severity"].upper()
                    obj.description = row.get("description")
                    obj.photo_url = row.get("photo_url")
                    obj.status = (
                        row.get("status") or "PENDING"
                    ).upper()
                    obj.reporter_id = row.get("reporter_id")

                elif dataset == "hotspots":
                    lat, lon = get_coordinates(row)
                    if not row.get("risk_level"):
                        raise ValueError("risk_level is required.")

                    obj = None
                    if record_id:
                        obj = await db.get(
                            Hotspot, uuid.UUID(record_id)
                        )

                    if obj:
                        updated += 1
                    else:
                        obj = Hotspot()
                        db.add(obj)
                        inserted += 1

                    obj.center_point = WKTElement(
                        f"POINT({lon} {lat})", srid=4326
                    )
                    obj.risk_level = row["risk_level"].upper()
                    obj.radius_meters = float(
                        row.get("radius_meters") or 500
                    )
                    obj.total_accidents = int(
                        row.get("total_accidents") or 0
                    )

            except Exception as exc:
                errors.append({
                    "row": line_number,
                    "error": str(exc),
                })

        if errors:
            await db.rollback()
            raise HTTPException(
                status_code=400,
                detail={
                    "message": "Import cancelled. Fix the listed CSV errors and upload again.",
                    "dataset": dataset,
                    "inserted": 0,
                    "updated": 0,
                    "failed": len(errors),
                    "errors": errors,
                },
            )

        await db.flush()

        return {
            "message": "CSV imported successfully.",
            "dataset": dataset,
            "total_rows": len(rows),
            "inserted": inserted,
            "updated": updated,
            "failed": 0,
            "errors": [],
        }

    except HTTPException:
        raise
    except Exception as exc:
        await db.rollback()
        raise HTTPException(status_code=400, detail=str(exc))