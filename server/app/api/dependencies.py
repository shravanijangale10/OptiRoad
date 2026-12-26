import secrets
from datetime import datetime, timezone
from typing import AsyncGenerator, Optional
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select
from fastapi import Depends, Request, HTTPException, status
from app.core.database import get_db
from app.core.config import settings
from app.models.user import User, UserSession
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials

bearer_scheme = HTTPBearer(auto_error=False)


def get_current_session_token(request: Request) -> str:
    """
    Extracts bearer token from Authorization header or X-Auth-Token header.
    """
    auth_header = request.headers.get("Authorization")
    alt_header = request.headers.get("X-Auth-Token")

    token = None
    if auth_header:
        parts = auth_header.split()
        if len(parts) == 2 and parts[0].lower() == "bearer":
            token = parts[1].strip()
    elif alt_header:
        token = alt_header.strip()

    if not token:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentication token required. Provide 'Authorization: Bearer <token>' header.",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return token


async def get_current_user(
    request: Request,
    db: AsyncSession = Depends(get_db),
    credentials: Optional[HTTPAuthorizationCredentials] = Depends(bearer_scheme),
) -> User:
    """
    Retrieves the currently authenticated user from PostgreSQL via their session token.
    Enforces active status and session expiry.
    """
    token = get_current_session_token(request)
    now = datetime.now(timezone.utc)

    stmt = (
        select(User)
        .join(UserSession, UserSession.user_id == User.id)
        .where(
            UserSession.token == token,
            UserSession.expires_at > now,
            User.is_active == True,
        )
    )
    res = await db.execute(stmt)
    user = res.scalar_one_or_none()

    if not user:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired session. Please log in again.",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return user


async def get_current_reviewer(
    request: Request,
    db: AsyncSession = Depends(get_db),
    credentials: Optional[HTTPAuthorizationCredentials] = Depends(bearer_scheme),
) -> str:
    """
    Reviewer/Administrator Authorization Dependency.
    Authorizes operations via:
    1. Direct admin user session token (User with role='ADMIN' in PostgreSQL)
    2. Legacy pre-shared key in 'X-Reviewer-Key' or 'Authorization: Bearer <secret_key>'
    """
    auth_header = request.headers.get("Authorization")
    reviewer_key = request.headers.get("X-Reviewer-Key")

    token = None
    if reviewer_key:
        token = reviewer_key.strip()
    elif auth_header:
        parts = auth_header.split()
        if len(parts) == 2 and parts[0].lower() == "bearer":
            token = parts[1].strip()

    if not token:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Reviewer authorization required. Provide 'X-Reviewer-Key' or 'Authorization: Bearer <token>' header.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    # 1. Check legacy reviewer secret key (constant-time comparison)
    expected = settings.REVIEWER_SECRET_KEY.strip() if settings.REVIEWER_SECRET_KEY else ""
    if expected and secrets.compare_digest(token, expected):
        return "authorized_reviewer"

    # 2. Check user session with ADMIN role in database
    now = datetime.now(timezone.utc)
    stmt = (
        select(User)
        .join(UserSession, UserSession.user_id == User.id)
        .where(
            UserSession.token == token,
            UserSession.expires_at > now,
            User.is_active == True,
        )
    )
    res = await db.execute(stmt)
    user = res.scalar_one_or_none()

    if user and user.role in ("ADMIN", "REVIEWER"):
        return f"authorized_admin_{user.id}"

    raise HTTPException(
        status_code=status.HTTP_403_FORBIDDEN,
        detail="Forbidden: Administrative privileges required.",
    )


__all__ = [
    "get_db",
    "get_current_session_token",
    "get_current_user",
    "get_current_reviewer",
]
