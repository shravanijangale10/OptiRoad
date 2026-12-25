import os
import sys
import pytest

# Force test environment variables before importing app or settings
TEST_DB_NAME = "saferoute_test_db"
TEST_DATABASE_URL = f"postgresql+asyncpg://postgres:postgres@localhost:5434/{TEST_DB_NAME}"
TEST_DATABASE_URL_SYNC = f"postgresql://postgres:postgres@localhost:5434/{TEST_DB_NAME}"

os.environ["ENVIRONMENT"] = "test"
os.environ["DEBUG"] = "true"
os.environ["DATABASE_URL"] = TEST_DATABASE_URL
os.environ["DATABASE_URL_SYNC"] = TEST_DATABASE_URL_SYNC

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "../server")))

from app.core.config import settings
from app.core.database import Base, engine
import app.models  # register all models


@pytest.fixture(scope="session", autouse=True)
def verify_test_database_isolation():
    """
    Task 5.5 Safety Gate:
    Verifies that all automated test executions run strictly against the isolated 'saferoute_test_db'.
    Fails immediately if the database URL points to development or production databases.
    """
    assert TEST_DB_NAME in settings.DATABASE_URL, (
        f"FATAL DATA-INTEGRITY VIOLATION: Automated tests attempted to run against non-test database: "
        f"'{settings.DATABASE_URL}'. Must contain '{TEST_DB_NAME}'. Execution aborted."
    )
    assert "saferoute_db" != settings.DATABASE_URL.split("/")[-1], (
        "FATAL: Tests must never execute against development database 'saferoute_db'."
    )
