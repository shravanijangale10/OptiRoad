import time
import httpx
from datetime import datetime, timezone
from typing import Optional, Dict, Any

WMO_CODE_MAP: Dict[int, str] = {
    0: "Clear sky",
    1: "Mainly clear",
    2: "Partly cloudy",
    3: "Overcast",
    45: "Fog",
    48: "Depositing rime fog",
    51: "Light drizzle",
    53: "Moderate drizzle",
    55: "Dense drizzle",
    56: "Light freezing drizzle",
    57: "Dense freezing drizzle",
    61: "Slight rain",
    62: "Moderate rain",
    63: "Moderate rain",
    65: "Heavy rain",
    66: "Light freezing rain",
    67: "Heavy freezing rain",
    71: "Slight snow fall",
    73: "Moderate snow fall",
    75: "Heavy snow fall",
    77: "Snow grains",
    80: "Slight rain showers",
    81: "Moderate rain showers",
    82: "Violent rain showers",
    85: "Slight snow showers",
    86: "Heavy snow showers",
    95: "Thunderstorm",
    96: "Thunderstorm with slight hail",
    99: "Thunderstorm with heavy hail",
}


class WeatherClientException(Exception):
    pass


def classify_visibility(visibility_meters: Optional[float]) -> Dict[str, Optional[str]]:
    """
    Classify visibility into NORMAL, LOW (< 1000m), SEVERE (< 200m), or UNKNOWN
    and generate an actionable driver safety warning when reduced.
    """
    if visibility_meters is None:
        return {"level": "UNKNOWN", "warning": None}
    vis = float(visibility_meters)
    if vis < 200.0:
        return {
            "level": "SEVERE",
            "warning": (
                f"Severe low visibility ({int(round(vis))}m). Dense fog or heavy "
                "precipitation ahead — reduce speed immediately and use fog lamps."
            ),
        }
    if vis < 1000.0:
        return {
            "level": "LOW",
            "warning": (
                f"Low visibility ({int(round(vis))}m). Exercise caution, "
                "use low-beam headlights, and increase following distance."
            ),
        }
    return {"level": "NORMAL", "warning": None}


class WeatherClient:
    def __init__(self, base_url: str = "https://api.open-meteo.com/v1/forecast", timeout: float = 3.0):
        self.base_url = base_url
        self.timeout = timeout
        # In-memory coordinate cache: (rounded_lat, rounded_lng) -> (timestamp, data)
        self._cache: Dict[tuple[float, float], tuple[float, Dict[str, Any]]] = {}
        self.cache_ttl = 3600  # 60 minutes max freshness window

    async def get_current_weather(self, lat: float, lng: float) -> Dict[str, Any]:
        """
        Fetches live current weather from Open-Meteo API.
        Caches results per ~1 km grid (2 decimal places) for up to 60 minutes.
        Enforces a 3.0s request timeout and strict error isolation.
        """
        cache_key = (round(lat, 2), round(lng, 2))
        now = time.time()

        if cache_key in self._cache:
            cached_time, cached_data = self._cache[cache_key]
            # Valid observation timestamp within max 60-minute freshness
            if 0 <= (now - cached_time) < self.cache_ttl:
                return cached_data

        params = {
            "latitude": lat,
            "longitude": lng,
            "current": "temperature_2m,relative_humidity_2m,precipitation,weather_code,wind_speed_10m,visibility",
            "timezone": "UTC",
        }

        try:
            async with httpx.AsyncClient(timeout=self.timeout) as client:
                response = await client.get(self.base_url, params=params)
        except httpx.TimeoutException as e:
            raise WeatherClientException(f"Weather service timed out after {self.timeout}s") from e
        except httpx.RequestError as e:
            raise WeatherClientException(f"Failed to connect to weather service: {str(e)}") from e

        if response.status_code != 200:
            raise WeatherClientException(f"Weather API returned HTTP {response.status_code}: {response.text}")

        data = response.json()
        current = data.get("current")
        if not current:
            raise WeatherClientException("Weather API returned response with missing 'current' observations")

        # Parse model-valid timestamp from upstream Open-Meteo NWP payload.
        # Note: Open-Meteo current.time represents the model forecast/analysis time-slice,
        # not a real-time physical ground sensor observation and not the server fetch time.
        obs_time_str = current.get("time")
        if obs_time_str:
            try:
                if obs_time_str.endswith("Z"):
                    obs_dt = datetime.fromisoformat(obs_time_str.replace("Z", "+00:00"))
                else:
                    parsed_dt = datetime.fromisoformat(obs_time_str)
                    if parsed_dt.tzinfo is None:
                        obs_dt = parsed_dt.replace(tzinfo=timezone.utc)
                    else:
                        obs_dt = parsed_dt.astimezone(timezone.utc)
            except Exception:
                obs_dt = datetime.now(timezone.utc)
        else:
            obs_dt = datetime.now(timezone.utc)

        # Validate that upstream model data is fresh (not older than cache_ttl and not in the distant future)
        obs_timestamp = obs_dt.timestamp()
        obs_age = now - obs_timestamp
        if obs_age > self.cache_ttl:
            raise WeatherClientException(f"Upstream weather observation is stale ({int(obs_age)}s old > {self.cache_ttl}s max age)")
        if obs_age < -300:  # Allow max 5 min clock skew
            raise WeatherClientException(f"Upstream weather observation has future timestamp: {obs_time_str}")

        weather_code = current.get("weather_code")
        condition_str = WMO_CODE_MAP.get(weather_code, "Unknown") if weather_code is not None else "Unknown"

        # Truthful parameter extraction: preserve nulls, never substitute fake zeros or synthetic heuristics
        raw_visibility = current.get("visibility")
        visibility_meters = float(raw_visibility) if raw_visibility is not None else None

        raw_precip = current.get("precipitation")
        precipitation_mm = float(raw_precip) if raw_precip is not None else None

        raw_temp = current.get("temperature_2m")
        temperature_c = float(raw_temp) if raw_temp is not None else None

        raw_wind = current.get("wind_speed_10m")
        wind_speed_kmh = float(raw_wind) if raw_wind is not None else None

        vis_info = classify_visibility(visibility_meters)

        result = {
            "latitude": float(lat),
            "longitude": float(lng),
            "temperature_c": temperature_c,
            "condition": condition_str,
            "visibility_meters": visibility_meters,
            "precipitation_mm": precipitation_mm,
            "wind_speed_kmh": wind_speed_kmh,
            "visibility_level": vis_info["level"],
            "visibility_warning": vis_info["warning"],
            "recorded_at": obs_dt,
        }

        # Cache key stores observation timestamp so cache age reflects actual observation freshness
        self._cache[cache_key] = (obs_timestamp, result)
        return result

