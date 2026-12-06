@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0check-fixture-left.ps1"
echo.
echo This window closes by itself in 90 seconds. No key is needed.
ping -n 91 127.0.0.1 >nul
