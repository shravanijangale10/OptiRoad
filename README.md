# OptiRoad — AI-Based Road Accident Hotspot & Risk Assessment System

OptiRoad is an evidence-based road accident hotspot identification and route safety assessment platform. It correlates live route geometry against field-verified black spots, road hazard reports, surveyed mountain passes, and real-time atmospheric observations to provide transparent, explainable road-safety assessments.

---

## 1. Quick Start Run Scripts

OptiRoad includes dedicated, cross-platform launcher scripts that automatically resolve project paths, verify prerequisites, install dependencies, and launch services.

### Linux / macOS

```bash
# Launch FastAPI Backend & PostGIS (from any working directory)
./scripts/server/run.sh

# Launch Flutter Mobile Application
./scripts/mobile/run.sh
```

### Windows Command Prompt

```cmd
:: Launch FastAPI Backend & PostGIS (from any working directory)
scripts\server\run.bat

:: Launch Flutter Mobile Application
scripts\mobile\run.bat
```

All four scripts:
- Function reliably regardless of the caller's working directory.
- Verify dependency files and install prerequisites before service startup.
- Stop immediately with clear diagnostics if dependency installation fails.
- Never clear caches, destroy database records, or leak secret keys to console output.
- Forward additional arguments (e.g., `./scripts/mobile/run.sh -d emulator-5554` or `./scripts/server/run.sh --port 8080`).

---

## 2. Core Architecture & Risk Methodology

Unlike speculative machine-learning models trained on sparse crash data, OptiRoad employs **Candidate C: Hierarchical Spatial Hazard Engine**:
- **Evidence-Based Evaluation**: Sections with verified hazard evidence attach explicit `RiskFactor` records (e.g., MoRTH-audited black spots, surveyed ghat hairpins, verified potholes).
- **Honest `UNASSESSED` States**: Road segments lacking sufficient empirical accident records and exposure baselines remain strictly `UNASSESSED` (`risk_score: null`, `risk_level: UNASSESSED`). OptiRoad **never** interprets an absence of recorded hazards as proof that a road is safe, and never assigns a false green "Low Risk" label to unassessed sections.
- **Independent Evidence Dimensions**: Historical black spots, field-reported road conditions, terrain slope/landslide history, and live weather observations remain semantically distinct.
- **Machine Learning Scope**: Supervised model training (e.g., XGBoost) is deferred until multi-year vehicle volume, exposure, and comprehensive crash micro-data become available across all monitored corridors.

---

## 3. Technology Stack

| Layer | Technology | Purpose |
| :--- | :--- | :--- |
| **Mobile Client** | Flutter 3.27+ / Dart 3.6+ | Cross-platform mobile navigation, multi-activity tabs, and interactive safety map |
| **Backend API** | FastAPI / Python 3.10-3.14 / Uvicorn | Asynchronous REST API serving the frozen 22-endpoint contract |
| **Database** | PostgreSQL 15+ + PostGIS 3.3+ | Geospatial indexing, geodesic buffers, and spatial containment queries |
| **Routing Service** | OSRM (Open Source Routing Machine) | LineString route generation and step-by-step turn coordinates |
| **Geocoding** | Nominatim (OpenStreetMap) | Location search and reverse geocoding proxy with attribution |
| **Atmospheric Data** | Open-Meteo API | Live temperature, precipitation, wind speed, and visibility observations |
| **Offline Cache** | SQLite (sqflite) | Local cache for routes, hotspots, and hazard reports |

---

## 4. Repository Structure

```
project/
├── app/                  # Flutter mobile application
│   ├── android/          # Android platform configuration & network security
│   ├── lib/              # Source code (activities, controllers, models, widgets)
│   └── test/             # Flutter unit, widget, and integration tests (72 tests)
├── server/               # FastAPI backend
│   ├── alembic/          # Database migrations (PostGIS + Auth schemas)
│   ├── app/              # API routers, models, schemas, and hazard engine
│   ├── data_ingestion/   # Real-world data ingestion pipelines and provenance registry
│   ├── scripts/          # Ingestion runners, ML evaluation, and admin seed scripts
│   ├── requirements.txt  # Python package dependencies
│   ├── runtime.txt       # Python runtime version for Render (3.11.9)
│   └── venv/             # Local Python virtual environment
├── database/             # PostgreSQL + PostGIS Docker Compose configuration
├── render.yaml           # Render Blueprint deployment specification
├── scripts/              # Unified cross-platform launcher scripts
│   ├── mobile/
│   │   ├── run.sh        # Linux/macOS Flutter launcher
│   │   └── run.bat       # Windows Flutter launcher
│   └── server/
│       ├── run.sh        # Linux/macOS Backend launcher
│       └── run.bat       # Windows Backend launcher
├── docs/                 # Audit reports, architectural plans, and specifications
└── test/                 # Pytest backend regression suite (96 tests)
```

---

## 5. Render Backend Deployment Guide

OptiRoad is prepared for automated or manual deployment on **Render** as a Python Web Service. The Flutter mobile application runs on client devices and is **not** deployed to Render.

### Prerequisites on Render
1. A Render account with access to Web Services.
2. A PostgreSQL instance with the **PostGIS** extension enabled.
   - *Note on PostGIS Support:* Render Managed PostgreSQL supports PostGIS on paid (Starter and above) instances where extensions can be installed. Free Render PostgreSQL instances do not support custom spatial C-extensions and expire after 30 days. For production PostGIS databases, use a Render Starter PostgreSQL instance or an external managed PostGIS provider (e.g., Supabase, Neon with PostGIS, or AWS RDS PostGIS).
   - Once provisioned, execute: `CREATE EXTENSION IF NOT EXISTS postgis;`

### Option A: Deploy via Blueprint (`render.yaml`)
1. Connect your Git repository in the Render Dashboard.
2. Select **Blueprints** -> **New Blueprint Instance**.
3. Render reads `render.yaml` and provisions the `optiroad-backend` web service.
4. Set the `DATABASE_URL` environment variable to your PostGIS database connection string.

### Option B: Manual Web Service Setup
1. In Render Dashboard, click **New +** -> **Web Service**.
2. Connect your repository.
3. Configure settings:
   - **Name:** `optiroad-backend`
   - **Region:** Ohio, Oregon, or Frankfurt (choose nearest to database)
   - **Root Directory:** `server`
   - **Environment:** `Python`
   - **Build Command:** `pip install -r requirements.txt`
   - **Start Command:** `uvicorn main:app --host 0.0.0.0 --port $PORT`
   - **Health Check Path:** `/health`
4. Add Environment Variables:
   | Variable | Value / Description | Required? |
   | :--- | :--- | :--- |
   | `PYTHON_VERSION` | `3.11.9` | Recommended |
   | `ENVIRONMENT` | `production` | **Yes** |
   | `DEBUG` | `false` | **Yes** |
   | `PORT` | `10000` (Render binds automatically) | **Yes** |
   | `HOST` | `0.0.0.0` | **Yes** |
   | `DATABASE_URL` | `postgresql+asyncpg://...` or `postgres://...` (auto-normalized) | **Yes** |
   | `REVIEWER_SECRET_KEY` | High-entropy string (>= 16 characters) | **Yes** (enforced in prod) |
   | `WEATHER_API_KEY` | `mock_dev_key` or Open-Meteo commercial key | Optional |
   | `OSRM_SERVER_URL` | `http://router.project-osrm.org` | Optional |
   | `NOMINATIM_URL` | `https://nominatim.openstreetmap.org/search` | Optional |
   | `NOMINATIM_USER_AGENT` | `OptiRoad-Backend/1.0 (academic-project)` | **Yes** |

### Database Migrations on Render
After connecting the database, apply Alembic migrations from the Render Shell or deployment step:
```bash
cd server
alembic upgrade head
```

### Administrative Seeding (Idempotent & Safe)
To provision initial reviewer/administrator accounts on the production database without hardcoding plain-text passwords:
```bash
cd server
python scripts/seed_admin_person1.py
python scripts/seed_admin_person2.py
```
Both seed scripts use PBKDF2-HMAC-SHA256 password hashing, verify existing accounts idempotently, and never overwrite existing user records.

### Persistent Storage for Uploaded Media
Render Web Service instances use an **ephemeral filesystem**. Images uploaded to `server/uploads/hazards` will be cleared when the service restarts unless:
- A **Render Persistent Disk** is mounted at `/opt/render/project/src/server/uploads` (Starter plan or higher), OR
- An external cloud storage adapter (e.g. AWS S3, Cloudinary) is connected.

---

## 6. Flutter Mobile App Configuration for Production

The Flutter mobile application does **not** hardcode a backend URL. It centrally resolves the backend via `ApiConstants.baseUrl`:

- **Local Development**: Defaults to `http://127.0.0.1:8000/api/v1` (with ADB reverse port forwarding for physical USB devices).
- **Production Builds**: Requires an explicit compile-time flag:
  ```bash
  flutter build apk --dart-define=API_BASE_URL=https://<your-render-service>.onrender.com/api/v1
  ```
- **Safety Protection**: In release mode (`--release`), `ApiConstants` strictly refuses to silently fall back to localhost or loopback IP addresses, throwing a descriptive `StateError` if `API_BASE_URL` is omitted.

---

## 7. Testing & Verification Evidence

OptiRoad maintains complete test suites across both tiers:

### Backend Test Suite (Pytest)
```bash
server/venv/bin/python -m pytest test/ -q
```
**Result**: `96 passed, 9 warnings in 60.60s` (100% passing across 96 tests).

### Flutter Test Suite
```bash
cd app && flutter test
```
**Result**: `72 passed` (100% passing across 72 widget, unit, and integration tests).

### Flutter Static Analysis
```bash
cd app && flutter analyze
```
**Result**: `No issues found! (0 lint/type issues)`.
