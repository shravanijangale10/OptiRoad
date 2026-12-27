import time
import asyncio
import logging
from typing import List, Dict, Any, Optional
from fastapi import APIRouter, Query, HTTPException
import httpx
from app.core.config import settings

logger = logging.getLogger(__name__)

router = APIRouter(tags=["Geocoding"])

# In-memory cache: query -> (timestamp, results)
_CACHE: Dict[str, tuple[float, List[Dict[str, Any]]]] = {}
CACHE_TTL = 7 * 86400  # 7 days

# Token bucket / rate limiter: last outbound dispatch timestamp (monotonic)
_LAST_DISPATCH_TIME = 0.0
_DISPATCH_LOCK = asyncio.Lock()

# Single-flight / coalescing for concurrent in-flight requests: query -> asyncio.Future
_IN_FLIGHT: Dict[str, asyncio.Future] = {}


async def _pace_dispatch(interval: float = 1.0) -> None:
    """
    Serializes and paces outbound dispatches to Nominatim so that every outbound
    HTTP call (initial or retry) is separated by at least `interval` seconds,
    complying strictly with OpenStreetMap Nominatim usage policy.
    Uses time.monotonic() to be immune to system clock shifts.
    """
    global _LAST_DISPATCH_TIME
    async with _DISPATCH_LOCK:
        now = time.monotonic()
        elapsed = now - _LAST_DISPATCH_TIME
        if elapsed < interval:
            await asyncio.sleep(interval - elapsed)
        _LAST_DISPATCH_TIME = time.monotonic()


async def _fetch_from_nominatim(q: str) -> List[Dict[str, Any]]:
    """
    Performs outbound request to Nominatim with guaranteed 1 req/sec rate limit pacing,
    timeout handling, Retry-After header compliance, and 1 bounded retry.
    Every attempt (attempt 0 and attempt 1) goes through the dispatch pacer.
    """
    headers = {
        "User-Agent": settings.NOMINATIM_USER_AGENT,
        "Accept-Language": "en"
    }
    params = {
        "q": q,
        "format": "json",
        "limit": 6,
        "countrycodes": "in"  # Focus on India / Maharashtra
    }

    # Up to 2 attempts (1 initial + 1 bounded retry on transient timeout/5xx/429)
    for attempt in range(2):
        # Guarantee rate-limit dispatch pacing before every outbound network call
        await _pace_dispatch(1.0)

        try:
            async with httpx.AsyncClient(timeout=10.0) as client:
                resp = await client.get(settings.NOMINATIM_URL, params=params, headers=headers)
                logger.warning(
                    "Nominatim response: status=%s, query=%s, response=%s",
                    resp.status_code,
                    q,
                    resp.text[:500]
                )
                if resp.status_code == 200:
                    raw_data = resp.json()
                    results = []
                    for item in raw_data:
                        try:
                            lat = float(item.get("lat"))
                            lon = float(item.get("lon"))
                            # Validate coordinate boundaries and non-empty display name
                            if not (-90.0 <= lat <= 90.0 and -180.0 <= lon <= 180.0):
                                continue
                            display_name = (item.get("display_name") or "").strip()
                            if not display_name:
                                continue

                            results.append({
                                "display_name": display_name,
                                "latitude": lat,
                                "longitude": lon,
                                "type": item.get("type", "location")
                            })
                        except (TypeError, ValueError):
                            continue
                    return results

                elif resp.status_code == 429:
                    # Respect Retry-After header if provided by provider
                    retry_after = 1.5
                    retry_header = resp.headers.get("Retry-After")
                    if retry_header:
                        try:
                            retry_after = max(1.0, min(float(retry_header), 10.0))
                        except ValueError:
                            pass

                    if attempt == 0:
                        await asyncio.sleep(retry_after)
                        continue
                    raise HTTPException(status_code=504, detail="Upstream geocoding rate limit exceeded. Please retry shortly.")

                elif resp.status_code in (502, 503, 504):
                    if attempt == 0:
                        await asyncio.sleep(1.2)
                        continue
                    raise HTTPException(status_code=504, detail="Upstream geocoding service temporarily unavailable")
                else:
                    raise HTTPException(status_code=502, detail="Upstream geocoding service error")

        except httpx.TimeoutException:
            if attempt == 0:
                await asyncio.sleep(1.0)
                continue
            raise HTTPException(status_code=504, detail="Geocoding upstream connection timed out. Please retry.")
        except httpx.RequestError as e:
            if attempt == 0:
                await asyncio.sleep(1.0)
                continue
            raise HTTPException(status_code=504, detail=f"Geocoding connection error: {str(e)}")

    raise HTTPException(status_code=504, detail="Geocoding service unavailable after retry.")



@router.get("/locations/search")
@router.get("/geocoding/search")
async def search_locations(q: str = Query(..., min_length=2, description="Location search query")):
    normalized_q = q.strip().lower()
    if len(normalized_q) < 2:
        return {
            "results": [],
            "cached": False,
            "attribution": "Data © OpenStreetMap contributors, ODbL 1.0"
        }

    now = time.time()

    # 1. Check in-memory cache first (Zero waiting, instant response)
    if normalized_q in _CACHE:
        cached_time, cached_results = _CACHE[normalized_q]
        if now - cached_time < CACHE_TTL:
            return {
                "results": cached_results,
                "cached": True,
                "attribution": "Data © OpenStreetMap contributors, ODbL 1.0"
            }

    # 2. Check if a request for the exact query is already in-flight (Single-flight coalescing)
    loop = asyncio.get_running_loop()
    if normalized_q in _IN_FLIGHT:
        try:
            results = await _IN_FLIGHT[normalized_q]
            return {
                "results": results,
                "cached": False,
                "attribution": "Data © OpenStreetMap contributors, ODbL 1.0"
            }
        except Exception:
            pass  # Fall through to retry fresh if earlier one failed

    future = loop.create_future()
    _IN_FLIGHT[normalized_q] = future

    try:
        results = await _fetch_from_nominatim(q.strip())
        _CACHE[normalized_q] = (time.time(), results)
        if not future.done():
            future.set_result(results)
        return {
            "results": results,
            "cached": False,
            "attribution": "Data © OpenStreetMap contributors, ODbL 1.0"
        }
    except Exception as e:
        if not future.done():
            future.set_exception(e)
        raise
    finally:
        _IN_FLIGHT.pop(normalized_q, None)
