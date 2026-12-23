@echo off
title Windows Settings
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Winsettings.ps1" %*
echo.
pause
