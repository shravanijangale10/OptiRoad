@echo off
rem ==============================================================================
rem OptiRoad - FastAPI Server Launcher (Windows Command Prompt)
rem ==============================================================================

setlocal EnableDelayedExpansion

rem 1. Resolve script directory and project root independently of caller working directory
set "SCRIPT_DIR=%~dp0"
for %%i in ("%SCRIPT_DIR%..\..") do set "PROJECT_ROOT=%%~fi"
set "SERVER_DIR=%PROJECT_ROOT%\server"

echo ============================================================
echo          OptiRoad - FastAPI Server Launcher (Windows)
echo ============================================================
echo Project Root:     "%PROJECT_ROOT%"
echo Server Directory: "%SERVER_DIR%"
echo.

rem 2. Check backend directory and requirements.txt
if not exist "%SERVER_DIR%" (
    echo [ERROR] Backend directory does not exist: "%SERVER_DIR%"
    exit /b 1
)

if not exist "%SERVER_DIR%\requirements.txt" (
    echo [ERROR] requirements.txt not found in "%SERVER_DIR%"
    exit /b 1
)

rem 3. Locate Python executable in system PATH
where python >nul 2>&1
if %ERRORLEVEL% equ 0 (
    set "SYSTEM_PYTHON=python"
) else (
    where py >nul 2>&1
    if %ERRORLEVEL% equ 0 (
        set "SYSTEM_PYTHON=py -3"
    ) else (
        echo [ERROR] Python was not found in your system PATH.
        echo Please install Python 3.10 or newer: https://www.python.org/downloads/
        exit /b 1
    )
)

echo [1/4] Found Python interpreter. Checking version...
call %SYSTEM_PYTHON% -c "import sys; assert sys.version_info >= (3, 10), 'Python 3.10+ required'; print('Python version:', sys.version.split()[0])"
if %ERRORLEVEL% neq 0 (
    echo [ERROR] OptiRoad requires Python 3.10 or newer.
    exit /b 1
)
echo.

rem 4. Check / initialize environment configuration (.env)
echo [2/4] Checking environment configuration (.env)...
if not exist "%SERVER_DIR%\.env" (
    if exist "%SERVER_DIR%\.env.example" (
        echo Initializing server\.env from template server\.env.example...
        copy "%SERVER_DIR%\.env.example" "%SERVER_DIR%\.env" >nul
        echo [SUCCESS] Created server\.env
    ) else (
        echo [ERROR] Neither .env nor .env.example exists in "%SERVER_DIR%".
        exit /b 1
    )
)
echo [SUCCESS] Environment file validated.
echo.

rem 5. Virtual environment setup and dependency verification
echo [3/4] Checking Python virtual environment...
set "VENV_DIR=%SERVER_DIR%\venv"
set "VENV_PYTHON=%VENV_DIR%\Scripts\python.exe"

if not exist "%VENV_PYTHON%" (
    echo Creating Python virtual environment at "%VENV_DIR%"...
    call %SYSTEM_PYTHON% -m venv "%VENV_DIR%"
    if %ERRORLEVEL% neq 0 (
        echo [ERROR] Failed to create virtual environment at "%VENV_DIR%".
        exit /b %ERRORLEVEL%
    )
    echo Upgrading pip...
    call "%VENV_PYTHON%" -m pip install --upgrade pip >nul 2>&1
)

echo Virtual environment ready at: "%VENV_DIR%"
echo Installing/verifying backend dependencies from requirements.txt...
call "%VENV_PYTHON%" -m pip install -r "%SERVER_DIR%\requirements.txt"
if %ERRORLEVEL% neq 0 (
    echo [ERROR] Dependency installation from requirements.txt failed with exit code %ERRORLEVEL%.
    echo Stopping immediately. Backend will NOT start after a failed dependency installation.
    exit /b %ERRORLEVEL%
)
echo [SUCCESS] Backend dependencies verified.
echo.

rem 6. Verify FastAPI ASGI entrypoint
echo [4/4] Verifying FastAPI ASGI application entrypoint (main:app)...
cd /d "%SERVER_DIR%"
set "PYTHONPATH=%SERVER_DIR%"

call "%VENV_PYTHON%" -c "import main; assert hasattr(main, 'app'), 'main.app missing'; print('[OK] ASGI app verified:', main.app.title)"
if %ERRORLEVEL% neq 0 (
    echo [ERROR] Failed to import FastAPI application 'main:app' from "%SERVER_DIR%".
    exit /b %ERRORLEVEL%
)
echo.

if "%PORT%"=="" set "PORT=8000"
if "%HOST%"=="" set "HOST=0.0.0.0"

echo ============================================================
echo   OptiRoad Backend starting on http://%HOST%:%PORT%
echo   Interactive OpenAPI Docs: http://localhost:%PORT%/docs
echo   Health Check Endpoint:    http://localhost:%PORT%/health
echo ============================================================
echo.

rem Launch Uvicorn development server
call "%VENV_PYTHON%" -m uvicorn main:app --host %HOST% --port %PORT% --reload %*
set "SERVER_EXIT_CODE=%ERRORLEVEL%"
echo.
echo [INFO] Server process exited with code %SERVER_EXIT_CODE%
exit /b %SERVER_EXIT_CODE%
