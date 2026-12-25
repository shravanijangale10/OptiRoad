#!/usr/bin/env bash
# ==============================================================================
# OptiRoad - Mobile Application Launcher (Linux / macOS)
# ==============================================================================

set -e

# 1. Resolve script's absolute directory and repository root
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
APP_DIR="$PROJECT_ROOT/app"

echo "============================================================"
echo "      OptiRoad - Flutter Mobile Application Launcher        "
echo "============================================================"
echo "Project Root:      $PROJECT_ROOT"
echo "Flutter Directory: $APP_DIR"
echo ""

# 2. Check Flutter is installed and available
if ! command -v flutter >/dev/null 2>&1; then
    echo "[ERROR] Flutter SDK was not found in system PATH."
    echo "Please install Flutter SDK and add it to your PATH."
    echo "Documentation: https://docs.flutter.dev/get-started/install"
    exit 1
fi

# 3. Check expected Flutter project configuration exists
if [ ! -d "$APP_DIR" ]; then
    echo "[ERROR] Mobile application directory does not exist: $APP_DIR"
    exit 1
fi

if [ ! -f "$APP_DIR/pubspec.yaml" ]; then
    echo "[ERROR] pubspec.yaml not found in Flutter project directory: $APP_DIR"
    exit 1
fi

# 4. Display useful Flutter version information
echo "[1/3] Checking Flutter environment..."
flutter --version | head -n 2
echo ""

# Optional: Configure Android ADB reverse port forwarding if ADB is present
if command -v adb >/dev/null 2>&1; then
    DEVICE_COUNT=$(adb devices 2>/dev/null | grep -v "List of devices" | grep "device$" | wc -l || true)
    if [ "$DEVICE_COUNT" -gt 0 ]; then
        echo "[INFO] Detected $DEVICE_COUNT active Android device(s) via ADB."
        echo "Forwarding host port 8000 to device loopback (adb reverse tcp:8000 tcp:8000)..."
        adb reverse tcp:8000 tcp:8000 2>/dev/null || echo "[NOTE] adb reverse returned code $?"
    fi
fi

# 5. Run flutter pub get before launching the app; stop immediately on failure
echo "[2/3] Installing Flutter dependencies (flutter pub get)..."
cd "$APP_DIR"
if ! flutter pub get; then
    echo "[ERROR] Dependency installation (flutter pub get) failed."
    echo "Stopping immediately. Application will not be launched."
    exit 1
fi
echo "[SUCCESS] Flutter dependencies verified."
echo ""

# 6. Launch the app using flutter run and forward user-supplied arguments
echo "[3/3] Launching OptiRoad Flutter Application..."

# Check if user already supplied an explicit --dart-define=API_BASE_URL
HAS_API_URL=false
for arg in "$@"; do
    if [[ "$arg" == *"--dart-define=API_BASE_URL="* ]] || [[ "$arg" == *"API_BASE_URL="* ]]; then
        HAS_API_URL=true
        break
    fi
done

if [ "$HAS_API_URL" = true ]; then
    echo "Using custom API configuration from arguments."
    flutter run "$@"
else
    echo "Using default local development API: http://127.0.0.1:8000/api/v1"
    flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1 "$@"
fi

EXIT_CODE=$?
echo ""
echo "[INFO] Flutter process exited with code $EXIT_CODE"
exit $EXIT_CODE
