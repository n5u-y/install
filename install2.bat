@echo off
title Developer Tools Installer
color 0A

echo ============================================
echo     Installing Developer Tools...
echo ============================================

:: Check if Winget is installed
winget --version >nul 2>&1
if %errorlevel% neq 0 (
    echo Winget is not installed on this computer.
    pause
    exit
)

:: Git
echo Installing Git...
winget install --id Git.Git -e --accept-package-agreements --accept-source-agreements

:: Python 3
echo Installing Python...
winget install --id Python.Python.3.13 -e --accept-package-agreements --accept-source-agreements

:: Node.js LTS
echo Installing Node.js LTS...
winget install --id OpenJS.NodeJS.LTS -e --accept-package-agreements --accept-source-agreements

echo.
echo ============================================
echo Installation Complete!
echo ============================================
echo.

git --version
python --version
node --version
npm --version

pause