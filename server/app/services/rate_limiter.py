import time
import logging
from typing import Dict, List, Optional
from fastapi import Request, HTTPException, status
from app.core.config import settings

logger = logging.getLogger(__name__)


class InMemoryRateLimiter:
    """
    In-memory sliding-window rate limiter for client IP addresses.
    Enforces maximum submissions per configured time window.
    
    Architectural & Deployment Note:
    This rate limiter operates strictly within process memory for single-server academic demonstration.
    Independent ASGI workers (e.g., Gunicorn with multiple Uvicorn workers) do not synchronize
    in-memory counters across processes. In multi-worker or multi-region production deployments,
    a distributed coordinator (such as Redis with atomic token-bucket operations) is required.
    """

    def __init__(
        self,
        max_requests: int = settings.RATE_LIMIT_MAX_REQUESTS,
        window_seconds: int = settings.RATE_LIMIT_WINDOW_SECONDS,
        max_tracked_ips: int = settings.RATE_LIMIT_MAX_TRACKED_IPS,
        cleanup_interval_seconds: int = 60,
    ):
        self.max_requests = max_requests
        self.window_seconds = window_seconds
        self.max_tracked_ips = max_tracked_ips
        self.cleanup_interval_seconds = cleanup_interval_seconds
        self._ip_history: Dict[str, List[float]] = {}
        self._last_cleanup_time: float = time.time()

    def get_client_ip(self, request: Request) -> str:
        """
        Extracts client IP. Prioritizes direct socket address to prevent spoofing.
        Only inspects 'X-Forwarded-For' when the direct connection originates
        from an explicitly configured trusted reverse proxy (settings.TRUSTED_PROXIES).
        """
        direct_ip = request.client.host if request.client else "127.0.0.1"

        if direct_ip in settings.TRUSTED_PROXIES:
            forwarded = request.headers.get("X-Forwarded-For")
            if forwarded:
                # Left-most IP represents the client before intermediate proxies
                candidate = forwarded.split(",")[0].strip()
                if candidate:
                    return candidate

        return direct_ip

    def _purge_dormant_keys(self, now: float) -> None:
        """
        Removes IP entries that have no timestamps within the active sliding window,
        preventing unbounded memory growth from one-off scanner/crawler requests.
        """
        cutoff = now - self.window_seconds
        stale_ips = [
            ip for ip, timestamps in self._ip_history.items()
            if not timestamps or timestamps[-1] <= cutoff
        ]
        for ip in stale_ips:
            del self._ip_history[ip]

        # Enforce hard capacity ceiling if still over capacity
        if len(self._ip_history) >= self.max_tracked_ips:
            # Evict oldest 10% of tracked IPs
            sorted_ips = sorted(
                self._ip_history.keys(),
                key=lambda ip: self._ip_history[ip][-1] if self._ip_history[ip] else 0.0
            )
            evict_count = max(1, len(self._ip_history) // 10)
            for ip in sorted_ips[:evict_count]:
                del self._ip_history[ip]

        self._last_cleanup_time = now

    def check_rate_limit(self, request: Request) -> None:
        """
        Checks if the client has exceeded the submission rate limit.
        Raises HTTP 429 if limit exceeded.
        """
        now = time.time()

        # Periodic global sweep for dormant keys
        if now - self._last_cleanup_time >= self.cleanup_interval_seconds or len(self._ip_history) >= self.max_tracked_ips:
            self._purge_dormant_keys(now)

        client_ip = self.get_client_ip(request)
        cutoff = now - self.window_seconds

        # Prune old records for this client
        history = [ts for ts in self._ip_history.get(client_ip, []) if ts > cutoff]

        if len(history) >= self.max_requests:
            oldest_active = min(history)
            retry_after = max(1, int(oldest_active + self.window_seconds - now))
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail=f"Rate limit exceeded: maximum {self.max_requests} submissions per {self.window_seconds // 60} minutes.",
                headers={"Retry-After": str(retry_after)},
            )

        # Record this request
        history.append(now)
        self._ip_history[client_ip] = history

    def reset(self) -> None:
        """Clears all tracking history (primarily for automated testing)."""
        self._ip_history.clear()
        self._last_cleanup_time = time.time()


# Global singleton instance
rate_limiter = InMemoryRateLimiter()
