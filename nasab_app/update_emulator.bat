@echo off
rem Installs the release app (the one phones run) on the emulator, so both get the same
rem published updates. See tools\update-emulator.ps1.   update_emulator.bat [emulator-serial]
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File tools\update-emulator.ps1 %*
set "RC=%errorlevel%"
if not "%NASAB_NO_PAUSE%"=="1" if not "%RC%"=="0" pause
exit /b %RC%
