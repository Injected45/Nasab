@echo off
rem ============================================================================
rem  One click, no questions: starts the LOCAL API (the backend in ..\backend on
rem  port 8765, with the shared seed data), the Android emulator, and the app,
rem  signed in by itself with the local dev account (dev_login.local.json).
rem  Nothing here touches the live server.
rem
rem  First time only: in ..\backend run   php artisan migrate:fresh --seed
rem ============================================================================
setlocal EnableExtensions
cd /d "%~dp0"

netstat -ano | findstr /r /c:":8765 .*LISTENING" >nul
if errorlevel 1 (
    echo Starting the local API on port 8765 ...
    start "Nasab local API" /min cmd /c "cd /d %~dp0..\backend && php artisan serve --host=0.0.0.0 --port=8765"
)

set "NASAB_API_URL=http://10.0.2.2:8765/api/v1"
set "NASAB_HEALTH_URL=http://127.0.0.1:8765/api/v1/health"
set "NASAB_LOGIN_FILE=dev_login.local.json"
set "NASAB_NO_PAUSE=1"
call run_emulator.bat %*
endlocal
