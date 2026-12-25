import re
from typing import Optional
from uuid import UUID
from datetime import datetime
from pydantic import BaseModel, EmailStr, Field, field_validator, ConfigDict


class UserResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    full_name: str
    phone_number: str
    email: EmailStr
    date_of_birth: str
    role: str
    is_active: bool
    created_at: datetime


class RegisterRequest(BaseModel):
    full_name: str = Field(..., min_length=2, max_length=255, description="User full name")
    phone_number: str = Field(..., min_length=7, max_length=50, description="Contact phone number")
    email: EmailStr = Field(..., description="Unique email address")
    date_of_birth: str = Field(..., description="Date of birth in YYYY-MM-DD format")
    password: str = Field(..., min_length=6, max_length=128, description="User password")
    confirm_password: str = Field(..., min_length=6, max_length=128, description="Confirmation password")

    @field_validator("phone_number")
    @classmethod
    def validate_phone(cls, v: str) -> str:
        cleaned = re.sub(r"[\s\-\(\)]", "", v)
        if not re.match(r"^\+?[0-9]{7,15}$", cleaned):
            raise ValueError("Invalid phone number format. Must contain 7 to 15 digits.")
        return cleaned

    @field_validator("confirm_password")
    @classmethod
    def validate_password_match(cls, v: str, info) -> str:
        if "password" in info.data and v != info.data["password"]:
            raise ValueError("Passwords do not match.")
        return v

    @field_validator("date_of_birth")
    @classmethod
    def validate_dob(cls, v: str) -> str:
        v = v.strip()
        if not re.match(r"^\d{4}-\d{2}-\d{2}$", v):
            raise ValueError("Date of birth must be in YYYY-MM-DD format.")
        return v


class LoginRequest(BaseModel):
    email: EmailStr = Field(..., description="Account email address")
    password: str = Field(..., min_length=1, description="Account password")


class AuthResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    role: str
    user: UserResponse
