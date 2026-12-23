@echo off
title Windows Apps Installer
color 0A

echo ============================================
echo      Installing Applications...
echo ============================================

:: Check for Winget
winget --version >nul 2>&1
if %errorlevel% neq 0 (
    echo Winget is not installed.
    pause
    exit
)

:: Chrome
winget install --id Google.Chrome -e --accept-package-agreements --accept-source-agreements

:: Discord
winget install --id Discord.Discord -e --accept-package-agreements --accept-source-agreements

:: Spotify
winget install --id Spotify.Spotify -e --accept-package-agreements --accept-source-agreements

:: WinRAR
winget install --id RARLab.WinRAR -e --accept-package-agreements --accept-source-agreements

:: Steam
winget install --id Valve.Steam -e --accept-package-agreements --accept-source-agreements

:: NVIDIA App
winget install --id Nvidia.NVIDIAApp -e --accept-package-agreements --accept-source-agreements

:: Logitech G HUB
winget install --id Logitech.GHUB -e --accept-package-agreements --accept-source-agreements

:: Epic Games Launcher
winget install --id EpicGames.EpicGamesLauncher -e --accept-package-agreements --accept-source-agreements

:: Brave Browser
winget install --id Brave.Brave -e --accept-package-agreements --accept-source-agreements

:: Visual Studio Code
winget install --id Microsoft.VisualStudioCode -e --accept-package-agreements --accept-source-agreements

echo.
echo ============================================
echo     All applications have been installed.
echo ============================================
pause