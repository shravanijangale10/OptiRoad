@echo off
rem ==============================================================================
rem OptiRoad - Mobile Application Launcher (Windows Command Prompt)
rem ==============================================================================

setlocal DisableDelayedExpansion

rem 1. Resolve script directory and project root independently of caller working directory
set "SCRIPT_DIR=%~dp0"
for %%i in ("%SCRIPT_DIR%..\..") do set "PROJECT_ROOT=%%~fi"
set "APP_DIR=%PROJECT_ROOT%\app"

echo ============================================================
echo       OptiRoad - Flutter Mobile Application Launcher (Win)
echo ============================================================
echo Project Root:      "%PROJECT_ROOT%"
echo Flutter Directory: "%APP_DIR%"
echo.

rem 2. Check Flutter is available in PATH
where flutter >nul 2>&1
if %ERRORLEVEL% neq 0 (
    echo [ERROR] 'flutter' was not found in your system PATH.
    echo Please install the Flutter SDK and ensure its bin folder is added to PATH.
    echo Documentation: https://docs.flutter.dev/get-started/install/windows
    exit /b 1
)

rem 3. Check Flutter project directory and pubspec.yaml exist
if not exist "%APP_DIR%" (
    echo [ERROR] Flutter application directory does not exist: "%APP_DIR%"
    exit /b 1
)

if not exist "%APP_DIR%\pubspec.yaml" (
    echo [ERROR] pubspec.yaml was not found in Flutter project directory: "%APP_DIR%"
    exit /b 1
)

rem 4. Display Flutter version information
echo [1/3] Checking Flutter environment...
call flutter --version
echo.

rem Optional: Configure ADB port forwarding if adb is available
where adb >nul 2>&1
if not errorlevel 1 (
    echo Forwarding host port 8000 to connected Android devices...
    call adb reverse tcp:8000 tcp:8000 >nul 2>&1
)

rem 5. Run flutter pub get before launching; stop on failure
echo [2/3] Installing Flutter dependencies (flutter pub get)...
cd /d "%APP_DIR%"
call flutter pub get

if errorlevel 1 (
    echo [ERROR] Dependency installation failed. Exit code: %ERRORLEVEL%.
    echo Stopping immediately. Application will not be launched.
    exit /b %ERRORLEVEL%
)
echo [SUCCESS] Flutter dependencies verified.
echo.

rem 6. Launch Flutter application and forward user arguments
echo [3/3] Launching OptiRoad Mobile Application...
if "%~1"=="" (
    echo Using default local development API: http://127.0.0.1:8000/api/v1
    call flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1
) else (
    echo Launching with user-provided arguments: %*
    call flutter run %*
)

set "FLUTTER_EXIT_CODE=%ERRORLEVEL%"
echo.
echo [INFO] Flutter process exited with code %FLUTTER_EXIT_CODE%
exit /b %FLUTTER_EXIT_CODE%
