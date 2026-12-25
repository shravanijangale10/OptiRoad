#!/usr/bin/env python3
"""
Seed Script for Administrator Account 1: person1.admin@optiroad.com
Idempotent and safe to rerun without resetting or overwriting credentials.
"""
import os
import sys
import asyncio
from datetime import datetime, timezone

# Ensure project root is in path
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))

from sqlalchemy import select
from app.core.config import settings
from app.core.database import AsyncSessionLocal
from app.core.security import hash_password
from app.models.user import User

ADMIN_EMAIL = os.getenv("ADMIN_PERSON1_EMAIL", "person1.admin@optiroad.com").strip().lower()
INITIAL_PASSWORD = os.getenv("ADMIN_PERSON1_INITIAL_PASSWORD")
if not INITIAL_PASSWORD:
    raise ValueError("ADMIN_PERSON1_INITIAL_PASSWORD environment variable is required.")ADMIN_NAME = "Administrator Person 1"
ADMIN_PHONE = "+919876543210"
ADMIN_DOB = "1990-01-01"


async def seed_admin_person1() -> int:
    async with AsyncSessionLocal() as session:
        try:
            # Check if admin account already exists
            stmt = select(User).where(User.email == ADMIN_EMAIL)
            res = await session.execute(stmt)
            existing_user = res.scalar_one_or_none()

            if existing_user:
                print(f"[INFO] Administrator account '{ADMIN_EMAIL}' already exists (ID: {existing_user.id}). Preserving existing credentials.")
                return 0

            # Provision new admin account
            pw_hash = hash_password(INITIAL_PASSWORD)
            admin_user = User(
                full_name=ADMIN_NAME,
                phone_number=ADMIN_PHONE,
                email=ADMIN_EMAIL,
                date_of_birth=ADMIN_DOB,
                password_hash=pw_hash,
                role="ADMIN",
                is_active=True,
            )
            session.add(admin_user)
            await session.commit()
            await session.refresh(admin_user)

            print(f"[SUCCESS] Administrator account '{ADMIN_EMAIL}' successfully provisioned with role 'ADMIN' (ID: {admin_user.id}).")
            return 0
        except Exception as e:
            await session.rollback()
            print(f"[ERROR] Failed to seed administrator account '{ADMIN_EMAIL}': {str(e)}", file=sys.stderr)
            return 1


if __name__ == "__main__":
    code = asyncio.run(seed_admin_person1())
    sys.exit(code)
