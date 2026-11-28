@echo off
setlocal
chcp 65001 >nul
cd /d "%~dp0"

echo [1/4] Raising the build number...
set "BUILD="
set "VNAME="
for /f "tokens=1,2" %%a in ('powershell -NoProfile -ExecutionPolicy Bypass -File tools\bump-build.ps1') do (
    set "BUILD=%%a"
    set "VNAME=%%b"
)
if "%BUILD%"=="" goto fail
echo Build %BUILD%  version %VNAME%

echo [2/4] Getting dependencies...
call flutter pub get
if errorlevel 1 goto fail

echo [3/4] Building release APKs (64-bit + 32-bit)...
call flutter build apk --release --split-per-abi --target-platform android-arm,android-arm64 --build-name=%VNAME% --build-number=%BUILD% --dart-define=APP_BUILD=%BUILD%
if errorlevel 1 goto fail

echo [4/4] Copying APKs...
if not exist "release" mkdir "release"
del /q "release\Nasab-64.apk" "release\Nasab-32.apk" 2>nul
copy /y "build\app\outputs\flutter-apk\app-arm64-v8a-release.apk" "release\Nasab-64.apk" >nul
if errorlevel 1 goto fail
copy /y "build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk" "release\Nasab-32.apk" >nul
if errorlevel 1 goto fail
powershell -NoProfile -Command "[IO.File]::WriteAllText('release\build.json', (@{build=%BUILD%; versionName='%VNAME%'; builtAt=(Get-Date).ToString('o')} | ConvertTo-Json))"

echo.
echo Done. Build %BUILD% (%VNAME%):
echo   %~dp0release\Nasab-64.apk   (64-bit phones: almost all)
echo   %~dp0release\Nasab-32.apk   (old 32-bit phones)
echo To update every installed phone by itself: publish_update.bat
endlocal
exit /b 0

:fail
echo.
echo Build failed. See the errors above.
endlocal
exit /b 1
