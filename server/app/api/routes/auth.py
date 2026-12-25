from datetime import datetime, timedelta, timezone
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, delete

from app.core.database import get_db
from app.core.security import hash_password, verify_password, generate_session_token
from app.models.user import User, UserSession
from app.schemas.auth import RegisterRequest, LoginRequest, AuthResponse, UserResponse
from app.api.dependencies import get_current_user, get_current_session_token

router = APIRouter(prefix="/auth", tags=["Authentication"])


@router.post("/register", response_model=UserResponse, status_code=status.HTTP_201_CREATED)
async def register_user(
    req: RegisterRequest,
    db: AsyncSession = Depends(get_db),
):
    """
    Registers a new normal user account.
    Public registration always assigns role='USER' (server-enforced security invariant).
    """
    normalized_email = req.email.strip().lower()

    # Check for existing email
    stmt = select(User).where(User.email == normalized_email)
    res = await db.execute(stmt)
    if res.scalar_one_or_none():
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An account with this email address already exists.",
        )

    # Securely hash password on the server
    pw_hash = hash_password(req.password)

    new_user = User(
        full_name=req.full_name.strip(),
        phone_number=req.phone_number,
        email=normalized_email,
        date_of_birth=req.date_of_birth,
        password_hash=pw_hash,
        role="USER",  # Strictly enforce USER role
        is_active=True,
    )
    db.add(new_user)
    await db.commit()
    await db.refresh(new_user)

    return new_user


@router.post("/login", response_model=AuthResponse)
async def login(
    req: LoginRequest,
    db: AsyncSession = Depends(get_db),
):
    """
    Shared login endpoint for both ordinary users and administrators.
    Validates credentials against PostgreSQL, returns session token and backend-authorized role.
    """
    normalized_email = req.email.strip().lower()

    stmt = select(User).where(User.email == normalized_email)
    res = await db.execute(stmt)
    user = res.scalar_one_or_none()

    if not user or not user.is_active or not verify_password(req.password, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email or password.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    # Create session (30-day expiry)
    session_token = generate_session_token()
    session_expiry = datetime.now(timezone.utc) + timedelta(days=30)

    user_session = UserSession(
        user_id=user.id,
        token=session_token,
        expires_at=session_expiry,
    )
    db.add(user_session)
    await db.commit()

    return AuthResponse(
        access_token=session_token,
        token_type="bearer",
        role=user.role,
        user=UserResponse.model_validate(user),
    )


@router.get("/me", response_model=UserResponse)
async def get_current_user_profile(
    current_user: User = Depends(get_current_user),
):
    """
    Returns the currently authenticated user's profile and backend role.
    """
    return current_user


@router.post("/logout")
async def logout(
    token: str = Depends(get_current_session_token),
    db: AsyncSession = Depends(get_db),
):
    """
    Invalidates the current session token on the server.
    """
    stmt = delete(UserSession).where(UserSession.token == token)
    await db.execute(stmt)
    await db.commit()
    return {"status": "logged_out", "detail": "Session successfully invalidated."}
