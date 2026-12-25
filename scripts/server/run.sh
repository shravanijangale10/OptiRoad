#!/usr/bin/env bash
# ==============================================================================
# OptiRoad - FastAPI Server Launcher (Linux / macOS)
# ==============================================================================

set -e

# 1. Resolve script's absolute location and repository root
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
SERVER_DIR="$PROJECT_ROOT/server"
DATABASE_DIR="$PROJECT_ROOT/database"

echo "============================================================"
echo "          OptiRoad - FastAPI Server Launcher                "
echo "============================================================"
echo "Project Root:     $PROJECT_ROOT"
echo "Server Directory: $SERVER_DIR"
echo ""

# 2. Verify backend directory exists
if [ ! -d "$SERVER_DIR" ]; then
    echo "[ERROR] Backend directory does not exist: $SERVER_DIR"
    exit 1
fi

if [ ! -f "$SERVER_DIR/requirements.txt" ]; then
    echo "[ERROR] requirements.txt not found in $SERVER_DIR"
    exit 1
fi

# 3. Locate supported Python 3 interpreter
PYTHON_CMD=""
if command -v python3 >/dev/null 2>&1; then
    PYTHON_CMD="python3"
elif command -v python >/dev/null 2>&1; then
    PYTHON_CMD="python"
else
    echo "[ERROR] No Python interpreter found in system PATH."
    echo "Please install Python 3.10 or newer: https://www.python.org/downloads/"
    exit 1
fi

# Validate Python version >= 3.10
PY_VER=$($PYTHON_CMD -c "import sys; print(f'{sys.version_info.major}.{sys.version_info.minor}')")
PY_MAJOR=$($PYTHON_CMD -c "import sys; print(sys.version_info.major)")
PY_MINOR=$($PYTHON_CMD -c "import sys; print(sys.version_info.minor)")
if [ "$PY_MAJOR" -lt 3 ] || ([ "$PY_MAJOR" -eq 3 ] && [ "$PY_MINOR" -lt 10 ]); then
    echo "[ERROR] OptiRoad requires Python 3.10+, but detected Python $PY_VER."
    exit 1
fi
echo "[1/5] Python interpreter verified: $PYTHON_CMD (v$PY_VER)"

# 4. Check/Start PostGIS Database Container if Docker is available
echo ""
echo "[2/5] Checking PostGIS Database..."
if command -v docker >/dev/null 2>&1; then
    if docker ps 2>/dev/null | grep -q "saferoute_postgres_postgis"; then
        echo "PostGIS database container (saferoute_postgres_postgis) is active."
    elif [ -f "$DATABASE_DIR/docker-compose.yml" ]; then
        echo "Starting local PostGIS container via Docker Compose..."
        docker compose -f "$DATABASE_DIR/docker-compose.yml" up -d 2>/dev/null || true
        sleep 1
    fi
else
    echo "[NOTE] Docker not found. Assuming external PostgreSQL/PostGIS instance is active."
fi

# 5. Check and validate environment configuration (.env)
echo ""
echo "[3/5] Checking environment configuration (.env)..."
if [ ! -f "$SERVER_DIR/.env" ]; then
    if [ -f "$SERVER_DIR/.env.example" ]; then
        echo "Initializing local server/.env from server/.env.example template..."
        cp "$SERVER_DIR/.env.example" "$SERVER_DIR/.env"
        echo "[SUCCESS] Created server/.env"
    else
        echo "[ERROR] No .env or .env.example found in $SERVER_DIR."
        exit 1
    fi
fi

# Validate essential configuration keys without printing secrets
MISSING_KEYS=0
for KEY in DATABASE_URL PORT HOST; do
    if ! grep -q "^${KEY}=" "$SERVER_DIR/.env" 2>/dev/null && [ -z "${!KEY}" ]; then
        echo "[WARNING] Expected configuration key '$KEY' is missing in .env and environment."
        MISSING_KEYS=$((MISSING_KEYS + 1))
    fi
done
if [ "$MISSING_KEYS" -gt 0 ]; then
    echo "[INFO] Using fallback defaults for missing configuration keys."
fi
echo "[SUCCESS] Environment configuration validated."

# 6. Virtual environment setup and dependency verification
echo ""
echo "[4/5] Checking Python virtual environment..."
VENV_DIR="$SERVER_DIR/venv"
if [ ! -d "$VENV_DIR" ] && [ -d "$SERVER_DIR/.venv" ]; then
    VENV_DIR="$SERVER_DIR/.venv"
fi

VENV_PYTHON="$VENV_DIR/bin/python"

# If venv is missing or broken, recreate cleanly
if [ ! -d "$VENV_DIR" ] || ! "$VENV_PYTHON" -c "import sys" >/dev/null 2>&1; then
    echo "Creating Python virtual environment at $VENV_DIR..."
    rm -rf "$VENV_DIR"
    $PYTHON_CMD -m venv "$VENV_DIR"
    VENV_PYTHON="$VENV_DIR/bin/python"
    echo "Upgrading pip in virtual environment..."
    "$VENV_PYTHON" -m pip install --upgrade pip >/dev/null 2>&1 || true
fi

echo "Virtual environment ready at: $VENV_DIR"

# Install project dependencies from requirements.txt
echo "Verifying backend dependencies from requirements.txt..."
if ! "$VENV_PYTHON" -m pip install -r "$SERVER_DIR/requirements.txt"; then
    echo "[ERROR] Dependency installation from requirements.txt failed."
    echo "Stopping immediately. Server will NOT start after a failed dependency installation."
    exit 1
fi
echo "[SUCCESS] Dependencies installed and up to date."

# 7. Verify FastAPI ASGI application entrypoint
echo ""
echo "[5/5] Verifying FastAPI ASGI application entry point (main:app)..."
export PYTHONPATH="$SERVER_DIR"
cd "$SERVER_DIR"

if ! "$VENV_PYTHON" -c "import main; assert hasattr(main, 'app'), 'main.app missing'" >/dev/null 2>&1; then
    echo "[ERROR] Failed to import FastAPI application 'main:app' from $SERVER_DIR."
    exit 1
fi
echo "[SUCCESS] FastAPI ASGI application verified (main:app)."

# Determine server port from environment or fallback
SERVER_PORT="${PORT:-8000}"
SERVER_HOST="${HOST:-0.0.0.0}"

# Free local port if occupied (safe convenience for local development)
if command -v fuser >/dev/null 2>&1; then
    if ss -tulpn 2>/dev/null | grep -q ":${SERVER_PORT} "; then
        echo "[INFO] Port $SERVER_PORT is currently occupied. Terminating previous process..."
        fuser -k "${SERVER_PORT}/tcp" 2>/dev/null || true
        sleep 1
    fi
fi

echo ""
echo "============================================================"
echo "  OptiRoad Backend is starting on http://${SERVER_HOST}:${SERVER_PORT}"
echo "  Interactive OpenAPI Docs: http://localhost:${SERVER_PORT}/docs"
echo "  Health Check Endpoint:    http://localhost:${SERVER_PORT}/health"
echo "============================================================"
echo ""

# Launch Uvicorn development server
exec "$VENV_PYTHON" -m uvicorn main:app --host "$SERVER_HOST" --port "$SERVER_PORT" --reload "$@"
