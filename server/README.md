# Server (FastAPI Backend)

## Tech Stack
- **Framework:** FastAPI
- **Web Server:** Uvicorn
- **Database ORM:** SQLAlchemy / asyncpg / GeoAlchemy2
- **ML / Data Processing:** Pandas, NumPy, Scikit-learn, XGBoost, Joblib
- **APIs & Tools:** OpenStreetMap, Routing (OSRM), Weather API

## Setup Instructions

1. **Activate Virtual Environment:**
   ```bash
   source venv/bin/activate
   ```

2. **Install Dependencies:**
   ```bash
   pip install -r requirements.txt
   ```

3. **Configure Environment:**
   ```bash
   cp .env.example .env
   ```

4. **Run Server:**
   ```bash
   uvicorn main:app --reload --port 8000
   ```
   Interactive API documentation will be available at: `http://localhost:8000/docs`
