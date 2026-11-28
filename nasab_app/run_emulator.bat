@echo off
setlocal
chcp 65001 >nul
cd /d "%~dp0"

rem Emulator id (change here or pass as first argument). See: flutter emulators
set "EMULATOR_ID=Medium_Phone_API_36"
if not "%~1"=="" set "EMULATOR_ID=%~1"

echo [0/3] Checking symlink support ^(Windows Developer Mode^)...
set "LNK_T=%TEMP%\nasab_symtest_%RANDOM%"
mkdir "%LNK_T%" >nul 2>&1
mklink /d "%LNK_T%\l" "%LNK_T%" >nul 2>&1
if errorlevel 1 (
    rmdir /s /q "%LNK_T%" >nul 2>&1
    echo.
    echo ERROR: Symlinks are not allowed. Flutter plugins need Windows Developer Mode.
    echo Turn ON "Developer Mode" in the Settings window that is about to open,
    echo then run this file again.
    start ms-settings:developers
    goto fail
)
rmdir "%LNK_T%\l" >nul 2>&1
rmdir /s /q "%LNK_T%" >nul 2>&1

echo [1/3] Checking for a running Android emulator...
flutter devices 2>nul | findstr /i "emulator-" >nul
if errorlevel 1 (
    echo Starting emulator %EMULATOR_ID% ...
    call flutter emulators --launch %EMULATOR_ID%
    echo Waiting for the emulator to boot ^(this can take a minute^)...
    :wait_loop
    timeout /t 5 /nobreak >nul
    flutter devices 2>nul | findstr /i "emulator-" >nul
    if errorlevel 1 goto wait_loop
    timeout /t 10 /nobreak >nul
) else (
    echo Emulator already running.
)

echo [2/3] Getting dependencies...
call flutter pub get
if errorlevel 1 goto fail

echo [3/3] Running the app on the emulator...
call flutter run -d emulator
if errorlevel 1 goto fail

endlocal
exit /b 0

:fail
echo.
echo Failed. See the errors above.
pause
endlocal
exit /b 1
