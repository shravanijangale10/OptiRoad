from app.api.routes.health import router as health_router
from app.api.routes.routes import router as routes_router
from app.api.routes.safety import router as safety_router
from app.api.routes.risk import router as risk_router
from app.api.routes.hotspots import router as hotspots_router
from app.api.routes.weather import router as weather_router
from app.api.routes.terrain import router as terrain_router
from app.api.routes.road_conditions import router as road_conditions_router
from app.api.routes.alerts import router as alerts_router
from app.api.routes.admin import router as admin_router
from app.api.routes.geocoding import router as geocoding_router
from app.api.routes.auth import router as auth_router

__all__ = [
    "health_router",
    "routes_router",
    "safety_router",
    "risk_router",
    "hotspots_router",
    "weather_router",
    "terrain_router",
    "road_conditions_router",
    "alerts_router",
    "admin_router",
    "geocoding_router",
    "auth_router",
]

