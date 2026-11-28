@echo off
rem Publishes release\ (built by build_apk_release.bat) so every installed phone updates itself.
rem   publish_update.bat ["what is new"] [-Optional] [-DryRun]
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File tools\publish-update.ps1 %*
exit /b %errorlevel%
