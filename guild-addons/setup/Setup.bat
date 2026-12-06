@echo off
rem Sets up this PC for the guild add-ons and the Forge. Double-click it. Safe to run again.
echo Setting up the guild add-ons and the Forge link.
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" %*
echo.
pause
