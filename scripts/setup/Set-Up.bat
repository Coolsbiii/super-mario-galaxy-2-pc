@echo off
rem Starts Set-Up.ps1 without changing any system setting; arguments are passed on to it.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Set-Up.ps1" %*
echo.
pause
