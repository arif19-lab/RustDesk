@echo off
:: Self-elevate to Administrator if not already elevated
net session >nul 2>&1
if %errorLevel% neq 0 (
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process cmd.exe -ArgumentList '/c \"\"%~dp0dev.bat\"\"' -Verb RunAs"
    exit /b
)

echo ========================================================
echo   RustDesk + Gemini Live Fast Dev Runner (Admin Mode)
echo ========================================================
echo.
echo [1/2] Cleaning up background RustDesk service and instances...
powershell -Command "Stop-Service RustDesk -ErrorAction SilentlyContinue; taskkill /F /IM RustDesk.exe /T 2>$null; taskkill /F /IM rustdesk.exe /T 2>$null" >nul 2>&1

echo [2/2] Starting Flutter Desktop in Debug Mode...
echo.
cd /d "%~dp0flutter"
flutter run -d windows
