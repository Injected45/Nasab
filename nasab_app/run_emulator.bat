@echo off
rem ============================================================================
rem  Runs the Nasab app (debug build) on the Android emulator, against the local API.
rem
rem    run_emulator.bat [AVD name]
rem
rem   1. uses the emulator that is already running, or starts one: the argument, or
rem      NASAB_AVD, or Medium_Phone_API_36 when it exists, or the first AVD that
rem      "flutter emulators" lists
rem   2. checks that the API answers; start it first with backend\run_backend.bat
rem   3. flutter run, with API_BASE_URL pointing at the API (http://10.0.2.2:PORT/api/v1:
rem      10.0.2.2 is how the emulator sees this computer)
rem
rem  Log in with a dev account (password "password"), for example +218910000000.
rem
rem  Settings (set them before running):
rem    NASAB_PORT        port of the local API (default 8300); must match run_backend.bat
rem    NASAB_API_URL     use this API instead, for example https://api.example.com/api/v1
rem    NASAB_AVD         emulator to start when none is running
rem    NASAB_NO_PAUSE=1  do not wait for a key when something fails
rem
rem  Windows needs Developer Mode switched on for Flutter plugins (symlinks):
rem  Settings > System > For developers.
rem ============================================================================
setlocal EnableExtensions
cd /d "%~dp0"

if not defined NASAB_PORT set "NASAB_PORT=8300"
set "AVD=%~1"
if not defined AVD set "AVD=%NASAB_AVD%"
set "API_URL=http://10.0.2.2:%NASAB_PORT%/api/v1"
set "HEALTH_URL=http://127.0.0.1:%NASAB_PORT%/api/v1/health"
if defined NASAB_API_URL set "API_URL=%NASAB_API_URL%"
if defined NASAB_API_URL set "HEALTH_URL=%NASAB_API_URL%/health"

where adb >nul 2>&1
if errorlevel 1 (
    echo adb was not found. Add the Android SDK platform-tools folder to the PATH.
    goto fail
)
where flutter >nul 2>&1
if errorlevel 1 (
    echo flutter was not found. Add the Flutter bin folder to the PATH.
    goto fail
)

rem ---- 1. emulator ------------------------------------------------------------
call :find_emulator
if defined DEVICE goto have_device

echo [1/3] No emulator is running.
if not defined AVD call :pick_avd
if not defined AVD goto no_avd
echo Starting the emulator %AVD% ...
call flutter emulators --launch %AVD%
set /a TRIES=0
:wait_device
call :find_emulator
if defined DEVICE goto wait_boot
set /a TRIES+=1
if %TRIES% GEQ 90 goto no_emulator
ping -n 3 127.0.0.1 >nul
goto wait_device

:wait_boot
echo Waiting for Android to finish starting ...
set /a TRIES=0
:wait_boot_loop
set "BOOTED="
for /f "delims=" %%b in ('adb -s %DEVICE% shell getprop sys.boot_completed 2^>nul') do set "BOOTED=%%b"
if "%BOOTED:~0,1%"=="1" goto have_device
set /a TRIES+=1
if %TRIES% GEQ 60 goto no_emulator
ping -n 3 127.0.0.1 >nul
goto wait_boot_loop

:have_device
echo [1/3] Emulator: %DEVICE%

rem ---- 2. the API ---------------------------------------------------------------
echo [2/3] Checking the API at %HEALTH_URL%
powershell -NoProfile -ExecutionPolicy Bypass -Command "try { $r = Invoke-RestMethod -TimeoutSec 5 -Uri '%HEALTH_URL%'; if ($r.status -eq 'ok') { exit 0 } } catch { }; exit 1"
if errorlevel 1 goto no_api

rem ---- 3. packages and the app ---------------------------------------------------
echo [3/3] Getting the packages, then starting the app on %DEVICE% ...
call flutter pub get > "%TEMP%\nasab_pubget.log" 2>&1
set "PUBGET=%errorlevel%"
type "%TEMP%\nasab_pubget.log"
if not "%PUBGET%"=="0" goto pub_failed
call flutter run -d %DEVICE% --dart-define=API_BASE_URL=%API_URL%
if errorlevel 1 goto fail

:done
endlocal
exit /b 0

:no_avd
echo No Android emulator exists on this computer. Create one in Android Studio ^(Device Manager^).
goto fail

:no_emulator
echo The emulator did not come up in time. Start it from Android Studio, then run this again.
goto fail

:no_api
echo.
echo The API does not answer at %HEALTH_URL%
echo Start it first with backend\run_backend.bat
echo ^(if it runs on another port, set NASAB_PORT the same way for both; for a remote server set NASAB_API_URL^)
goto fail

:pub_failed
findstr /i "symlink" "%TEMP%\nasab_pubget.log" >nul && (
    echo.
    echo Flutter needs Developer Mode to link its plugins. Turn it on in
    echo Settings ^> System ^> For developers ^> Developer Mode  ^(open it with: start ms-settings:developers^)
    echo then run this again.
)
goto fail

:fail
echo.
echo The app was not started. Read the messages above.
if not defined NASAB_NO_PAUSE pause
endlocal
exit /b 1

rem ---- subroutines ---------------------------------------------------------------
rem  DEVICE = the first running emulator that is ready, or empty
:find_emulator
set "DEVICE="
for /f "tokens=1,2" %%a in ('adb devices') do if "%%b"=="device" echo %%a| findstr /b /c:"emulator-" >nul && if not defined DEVICE set "DEVICE=%%a"
exit /b 0

rem  AVD = Medium_Phone_API_36 when it is listed, else the first emulator flutter lists
:pick_avd
set "AVD="
for /f "tokens=1" %%i in ('flutter emulators 2^>nul ^| findstr /C:" android"') do (
    if not defined AVD set "AVD=%%i"
    if /i "%%i"=="Medium_Phone_API_36" set "AVD=%%i"
)
exit /b 0
