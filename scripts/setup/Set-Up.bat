@echo off
rem Opens the setup window. A folder dragged onto this file is passed on as the dump folder.
powershell -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Set-Up.ps1" %*
if errorlevel 1 pause
