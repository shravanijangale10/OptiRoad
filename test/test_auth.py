import pytest
from fastapi.testclient import TestClient
from main import app
from scripts.seed_admin_person1 import seed_admin_person1
from scripts.seed_admin_person2 import seed_admin_person2

client = TestClient(app)


@pytest.fixture(scope="module", autouse=True)
def setup_admins():
    import asyncio
    from sqlalchemy import text
    from app.core.database import AsyncSessionLocal

    async def _setup_and_cleanup():
        async with AsyncSessionLocal() as session:
            # Clean up test user if previously created
            await session.execute(text("DELETE FROM users WHERE email = 'citizen.user@example.com'"))
            await session.commit()
        await seed_admin_person1()
        await seed_admin_person2()

    asyncio.run(_setup_and_cleanup())


def test_auth_registration_success():
    req = {
        "full_name": "Test Citizen User",
        "phone_number": "+919876543299",
        "email": "citizen.user@example.com",
        "date_of_birth": "1995-08-20",
        "password": "securepassword123",
        "confirm_password": "securepassword123"
    }
    res = client.post("/api/v1/auth/register", json=req)
    assert res.status_code == 201
    data = res.json()
    assert data["full_name"] == "Test Citizen User"
    assert data["email"] == "citizen.user@example.com"
    assert data["role"] == "USER"
    assert "password_hash" not in data


def test_auth_registration_duplicate_email_rejected():
    req = {
        "full_name": "Duplicate User",
        "phone_number": "+919876543299",
        "email": "citizen.user@example.com",
        "date_of_birth": "1995-08-20",
        "password": "securepassword123",
        "confirm_password": "securepassword123"
    }
    res = client.post("/api/v1/auth/register", json=req)
    assert res.status_code == 409
    assert "already exists" in res.json()["detail"]


def test_auth_registration_mismatched_password_rejected():
    req = {
        "full_name": "Mismatch User",
        "phone_number": "+919876543299",
        "email": "mismatch@example.com",
        "date_of_birth": "1995-08-20",
        "password": "password123",
        "confirm_password": "password999"
    }
    res = client.post("/api/v1/auth/register", json=req)
    assert res.status_code == 422


def test_auth_registration_invalid_phone_rejected():
    req = {
        "full_name": "Bad Phone User",
        "phone_number": "not_a_phone",
        "email": "badphone@example.com",
        "date_of_birth": "1995-08-20",
        "password": "password123",
        "confirm_password": "password123"
    }
    res = client.post("/api/v1/auth/register", json=req)
    assert res.status_code == 422


def test_auth_normal_user_login_success():
    login_req = {
        "email": "citizen.user@example.com",
        "password": "securepassword123"
    }
    res = client.post("/api/v1/auth/login", json=login_req)
    assert res.status_code == 200
    data = res.json()
    assert "access_token" in data
    assert data["token_type"] == "bearer"
    assert data["role"] == "USER"
    assert data["user"]["email"] == "citizen.user@example.com"


def test_auth_login_invalid_password_rejected():
    login_req = {
        "email": "citizen.user@example.com",
        "password": "wrong_password"
    }
    res = client.post("/api/v1/auth/login", json=login_req)
    assert res.status_code == 401
    assert "Invalid email or password" in res.json()["detail"]


def test_auth_admin1_login_shared_endpoint():
    login_req = {
        "email": "person1.admin@optiroad.com",
        "password": "pass1234"
    }
    res = client.post("/api/v1/auth/login", json=login_req)
    assert res.status_code == 200
    data = res.json()
    assert data["role"] == "ADMIN"
    assert data["user"]["email"] == "person1.admin@optiroad.com"


def test_auth_admin2_login_shared_endpoint():
    login_req = {
        "email": "person2.admin@optiroad.com",
        "password": "pass1234"
    }
    res = client.post("/api/v1/auth/login", json=login_req)
    assert res.status_code == 200
    data = res.json()
    assert data["role"] == "ADMIN"
    assert data["user"]["email"] == "person2.admin@optiroad.com"


def test_auth_admin_role_enforcement():
    # 1. Login as normal user
    user_res = client.post("/api/v1/auth/login", json={
        "email": "citizen.user@example.com",
        "password": "securepassword123"
    })
    user_token = user_res.json()["access_token"]

    # 2. Normal user tries to access protected admin endpoint -> 403 Forbidden
    admin_res = client.get("/api/v1/admin/risk-summary", headers={
        "Authorization": f"Bearer {user_token}"
    })
    assert admin_res.status_code == 403
    assert "Administrative privileges required" in admin_res.json()["detail"]

    # 3. Login as admin 1
    admin_login = client.post("/api/v1/auth/login", json={
        "email": "person1.admin@optiroad.com",
        "password": "pass1234"
    })
    admin_token = admin_login.json()["access_token"]

    # 4. Admin accesses protected admin endpoint -> 200 OK
    admin_success = client.get("/api/v1/admin/risk-summary", headers={
        "Authorization": f"Bearer {admin_token}"
    })
    assert admin_success.status_code == 200
    assert "total_routes_analyzed" in admin_success.json()


def test_auth_me_and_logout_lifecycle():
    # 1. Login
    login_res = client.post("/api/v1/auth/login", json={
        "email": "citizen.user@example.com",
        "password": "securepassword123"
    })
    token = login_res.json()["access_token"]

    # 2. Get profile via /auth/me
    me_res = client.get("/api/v1/auth/me", headers={
        "Authorization": f"Bearer {token}"
    })
    assert me_res.status_code == 200
    assert me_res.json()["email"] == "citizen.user@example.com"

    # 3. Logout
    logout_res = client.post("/api/v1/auth/logout", headers={
        "Authorization": f"Bearer {token}"
    })
    assert logout_res.status_code == 200
    assert logout_res.json()["status"] == "logged_out"

    # 4. Attempt to use revoked token -> 401 Unauthorized
    revoked_res = client.get("/api/v1/auth/me", headers={
        "Authorization": f"Bearer {token}"
    })
    assert revoked_res.status_code == 401
