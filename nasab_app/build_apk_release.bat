@echo off
rem ============================================================================
rem  Builds the release APKs of the app (64-bit and 32-bit), connected to the live
rem  server, into release\ , where publish_update.bat picks them up.
rem
rem    build_apk_release.bat [https://your-server/api/v1]
rem
rem  The address of the server API is built into the app. It comes from, in this order:
rem    the argument
rem    the NASAB_API_URL variable
rem    the file api_url.txt next to this script: one line with the address. It is kept
rem      out of git. The first time, the script asks for the address and saves it there.
rem  It must start with https:// because release builds refuse plain http.
rem
rem  The build number is raised for every build (tools\bump-build.ps1) and put back
rem  when the build fails, so a failed attempt does not use up a number.
rem
rem  Needs Windows Developer Mode (Flutter plugins use symlinks), android\key.properties
rem  (the permanent signing key, kept outside git: never lose it) and the Android SDK.
rem
rem  Try the APK on a phone against the live server before publishing it: an app that
rem  cannot reach its server stays on the login screen.
rem
rem    NASAB_NO_PAUSE=1  do not wait for a key when something fails
rem ============================================================================
setlocal EnableExtensions
cd /d "%~dp0"

set "SAVE_URL="
set "API_URL=%~1"
if not defined API_URL set "API_URL=%NASAB_API_URL%"
if not defined API_URL if exist "api_url.txt" set /p "API_URL=" < "api_url.txt"
if not defined API_URL goto ask_url
:url_known
for /f "tokens=*" %%u in ("%API_URL%") do set "API_URL=%%u"
if "%API_URL:~-1%"=="/" set "API_URL=%API_URL:~0,-1%"
if /i not "%API_URL:~0,8%"=="https://" goto bad_url
if defined SAVE_URL >"api_url.txt" echo(%API_URL%
if not exist "android\key.properties" goto no_key
where flutter >nul 2>&1
if errorlevel 1 (
    echo flutter was not found. Add the Flutter bin folder to the PATH.
    goto fail
)

echo [1/4] Getting the packages...
call flutter pub get > "%TEMP%\nasab_pubget.log" 2>&1
set "PUBGET=%errorlevel%"
type "%TEMP%\nasab_pubget.log"
if not "%PUBGET%"=="0" goto pub_failed

echo [2/4] Raising the build number...
copy /y "pubspec.yaml" "%TEMP%\nasab_pubspec_before_build.yaml" >nul
if errorlevel 1 goto fail
set "BUILD="
set "VNAME="
for /f "tokens=1,2" %%a in ('powershell -NoProfile -ExecutionPolicy Bypass -File tools\bump-build.ps1') do (
    set "BUILD=%%a"
    set "VNAME=%%b"
)
if not defined BUILD goto fail
echo Build %BUILD%  version %VNAME%  for the server %API_URL%

echo [3/4] Building the release APKs (64-bit and 32-bit), this takes a few minutes...
call flutter build apk --release --split-per-abi --obfuscate --split-debug-info=buildsymbols --target-platform android-arm,android-arm64 --build-name=%VNAME% --build-number=%BUILD% --dart-define=APP_BUILD=%BUILD% --dart-define=APP_VERSION=%VNAME% --dart-define=API_BASE_URL=%API_URL%
if errorlevel 1 goto build_failed

echo [4/4] Copying the APKs...
if not exist "release" mkdir "release"
copy /y "build\app\outputs\flutter-apk\app-arm64-v8a-release.apk" "release\Nasab-64-%VNAME%.apk" >nul
if errorlevel 1 goto build_failed
copy /y "build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk" "release\Nasab-32-%VNAME%.apk" >nul
if errorlevel 1 goto build_failed
powershell -NoProfile -Command "[IO.File]::WriteAllText('release\build.json', (@{build=%BUILD%; versionName='%VNAME%'; builtAt=(Get-Date).ToString('o')} | ConvertTo-Json))"
if errorlevel 1 goto build_failed

echo.
echo Done. Build %BUILD% (%VNAME%), built for %API_URL%
echo   %~dp0release\Nasab-64-%VNAME%.apk   (64-bit phones: almost all)
echo   %~dp0release\Nasab-32-%VNAME%.apk   (old 32-bit phones)
echo Install one on a phone and log in before you run publish_update.bat.
endlocal
exit /b 0

:ask_url
echo The release app needs the address of the server API, for example https://api.example.com/api/v1
set /p "API_URL=API address: "
if not defined API_URL goto no_url
set "SAVE_URL=1"
goto url_known

:no_url
echo No API address was given. Pass it as the argument, set NASAB_API_URL, or put it in api_url.txt next to this script.
goto fail

:bad_url
echo The API address must start with https:// ^(release builds refuse plain http^). It was: %API_URL%
goto fail

:no_key
echo android\key.properties is missing: it points at the permanent signing key, and without it
echo the build cannot be signed so that phones accept it as an update. See ..\docs\release.md
goto fail

:pub_failed
findstr /i "symlink" "%TEMP%\nasab_pubget.log" >nul && (
    echo.
    echo Flutter needs Developer Mode to link its plugins. Turn it on in
    echo Settings ^> System ^> For developers ^> Developer Mode  ^(open it with: start ms-settings:developers^)
    echo then run this again.
)
goto fail

:build_failed
copy /y "%TEMP%\nasab_pubspec_before_build.yaml" "pubspec.yaml" >nul
echo The build number was put back to what it was before this attempt.
goto fail

:fail
echo.
echo Build failed. Read the messages above.
if not defined NASAB_NO_PAUSE pause
endlocal
exit /b 1
