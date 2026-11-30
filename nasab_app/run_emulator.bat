@echo off
rem ============================================================================
rem  Runs the Nasab app (debug build) on the Android emulator, connected to the
rem  live server.
rem
rem    run_emulator.bat [AVD name]
rem
rem   1. uses the emulator that is already running, or starts one: the argument, or
rem      NASAB_AVD, or Medium_Phone_API_36 when it exists, or the first AVD that
rem      "flutter emulators" lists
rem   2. finds the address of the server and checks that the server answers
rem   3. flutter run, with API_BASE_URL set to that address
rem
rem  The app talks to the LIVE server, so what you save in the emulator is real data.
rem  Log in with a real account (an admin creates the accounts on the server).
rem
rem  The address of the server API comes from, in this order:
rem    the NASAB_API_URL variable (use it to try another server, for example a local one)
rem    the file api_url.txt next to this script: one line with the address. It is kept
rem      out of git. The first time, the script asks for the address and saves it there.
rem
rem  Settings (set them before running):
rem    NASAB_API_URL     the API address, for example https://api.example.com/api/v1
rem    NASAB_AVD         emulator to start when none is running
rem    NASAB_NO_PAUSE=1  do not wait for a key when something fails
rem
rem  Windows needs Developer Mode switched on for Flutter plugins (symlinks):
rem  Settings > System > For developers.
rem ============================================================================
setlocal EnableExtensions
cd /d "%~dp0"

set "AVD=%~1"
if not defined AVD set "AVD=%NASAB_AVD%"
set "SAVE_URL="
set "API_URL=%NASAB_API_URL%"
if not defined API_URL if exist "api_url.txt" set /p "API_URL=" < "api_url.txt"
if not defined API_URL goto ask_url
:url_known
for /f "tokens=*" %%u in ("%API_URL%") do set "API_URL=%%u"
if "%API_URL:~-1%"=="/" set "API_URL=%API_URL:~0,-1%"
if /i "%API_URL:~0,7%"=="http://" goto url_ok
if /i "%API_URL:~0,8%"=="https://" goto url_ok
goto bad_url
:url_ok
if defined SAVE_URL >"api_url.txt" echo(%API_URL%
set "HEALTH_URL=%API_URL%/health"
if defined NASAB_HEALTH_URL set "HEALTH_URL=%NASAB_HEALTH_URL%"
set "LOGIN_FILE=dev_login.json"
if defined NASAB_LOGIN_FILE set "LOGIN_FILE=%NASAB_LOGIN_FILE%"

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

rem ---- 2. the server ------------------------------------------------------------
echo [2/3] Checking the server at %HEALTH_URL%
powershell -NoProfile -ExecutionPolicy Bypass -Command "try { $r = Invoke-RestMethod -TimeoutSec 15 -Uri '%HEALTH_URL%'; if ($r.status -eq 'ok') { exit 0 } } catch { }; exit 1"
if errorlevel 1 goto no_api
echo The server answers. The app will use it, so what you save in the emulator is real data.

rem ---- 3. packages and the app ---------------------------------------------------
echo [3/3] Getting the packages, then starting the app on %DEVICE% ...
call flutter pub get > "%TEMP%\nasab_pubget.log" 2>&1
set "PUBGET=%errorlevel%"
type "%TEMP%\nasab_pubget.log"
if not "%PUBGET%"=="0" goto pub_failed
if not exist "%LOGIN_FILE%" powershell -NoProfile -ExecutionPolicy Bypass -File tools\make-dev-login.ps1
set "LOGIN_ARG="
if exist "%LOGIN_FILE%" set "LOGIN_ARG=--dart-define-from-file=%LOGIN_FILE%"
call flutter run -d %DEVICE% --dart-define=API_BASE_URL=%API_URL% %LOGIN_ARG%
if errorlevel 1 goto fail

:done
endlocal
exit /b 0

:ask_url
echo The app needs the address of the server API, for example https://api.example.com/api/v1
set /p "API_URL=API address: "
if not defined API_URL goto no_url
set "SAVE_URL=1"
goto url_known

:no_url
echo No API address was given. Set NASAB_API_URL, or put the address in api_url.txt next to this script.
goto fail

:bad_url
echo The API address must start with http:// or https:// . It was: %API_URL%
goto fail

:no_avd
echo No Android emulator exists on this computer. Create one in Android Studio ^(Device Manager^).
goto fail

:no_emulator
echo The emulator did not come up in time. Start it from Android Studio, then run this again.
goto fail

:no_api
echo.
echo The server does not answer at %HEALTH_URL%
echo Check the internet connection and that the server is running.
echo ^(to try another server, set NASAB_API_URL; to change the saved address, edit api_url.txt^)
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
