# One-click app installer. Start it by double-clicking install.bat.
#   install.bat            install everything that is missing
#   install.bat -Preview   only show what would be installed
param(
    [switch]$Preview,
    # Used internally by the administrator process:
    [switch]$Worker,
    [string]$Only,
    [string]$ResultFile
)

# ---------------------------------------------------------------------------
# App list. Add or remove a line to change what gets installed.
# Find an ID with:  winget search "app name"
# Admin = $true : needs administrator rights (all of these share one UAC prompt)
# Admin = $false: installs for your user only (Spotify refuses to run as admin)
# ---------------------------------------------------------------------------
$Apps = @(
    # Apps
    @{ Name = 'Google Chrome';       Id = 'Google.Chrome';                   Admin = $true  }
    @{ Name = 'Discord';             Id = 'Discord.Discord';                 Admin = $false }
    @{ Name = 'Spotify';             Id = 'Spotify.Spotify';                 Admin = $false }
    @{ Name = 'WinRAR';              Id = 'RARLab.WinRAR';                   Admin = $true  }
    @{ Name = 'Steam';               Id = 'Valve.Steam';                     Admin = $true  }
    @{ Name = 'NVIDIA App';          Id = 'XP8CLZL93F5Z4P'; Source = 'msstore'; Admin = $true }
    @{ Name = 'Logitech G HUB';      Id = 'Logitech.GHUB';                   Admin = $true  }
    @{ Name = 'Epic Games Launcher'; Id = 'EpicGames.EpicGamesLauncher';     Admin = $true  }
    @{ Name = 'Brave Browser';       Id = 'Brave.Brave';                     Admin = $true  }
    @{ Name = 'Visual Studio Code';  Id = 'Microsoft.VisualStudioCode';      Admin = $false }
    # Not the "BatteryHub" in winget: that is a different app with the same name.
    @{ Name = 'BatteryHub'; Admin = $false
       Url    = 'https://github.com/krisgfx9/Wireless-Device-Battery-Monitor/releases/download/v1.1.4/BatteryHub-Setup-1.1.4.exe'
       Sha256 = '1f75cb9e64ef43a82742a0410e0859f91410d2d225b081b660aa76df420ea9f8'
       Args   = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CURRENTUSER'
       RegKey = '{7E0B5C2A-3F4D-4C8E-9B61-2D5A8F1C4E93}_is1' }
    @{ Name = 'Revo Uninstaller';    Id = 'RevoUninstaller.RevoUninstaller'; Admin = $true  }
    @{ Name = 'Discord Canary';      Id = 'Discord.Discord.Canary';          Admin = $false }
    @{ Name = 'Moonfin';             Id = 'Moonfin.Moonfin';                 Admin = $false }
    # Developer tools
    @{ Name = 'Git';                 Id = 'Git.Git';                         Admin = $true  }
    @{ Name = 'Python 3.13';         Id = 'Python.Python.3.13';              Admin = $false }
    @{ Name = 'Node.js LTS';         Id = 'OpenJS.NodeJS.LTS';               Admin = $true  }
    @{ Name = 'FFmpeg';              Id = 'Gyan.FFmpeg';                     Admin = $false }
    # npm tools (need Node.js, so keep them last)
    @{ Name = 'Claude Code';         Npm = '@anthropic-ai/claude-code';      Admin = $false }
    @{ Name = 'Gemini CLI';          Npm = '@google/gemini-cli';             Admin = $false }
    @{ Name = 'Claude RPC';          Npm = 'claude-rpc';                     Admin = $false }
    @{ Name = 'opencode';            Npm = 'opencode-ai';                    Admin = $false }
    @{ Name = 'pnpm';                Npm = 'pnpm';                           Admin = $false }
    @{ Name = 'ui-ux-pro-max CLI';   Npm = 'ui-ux-pro-max-cli';              Admin = $false }
)

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'
$TimeoutMinutes = 20
$Attempts       = 2
$NotFound       = -1978335212   # winget: no matching package
$LogFile        = Join-Path $PSScriptRoot 'install.log'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

function Write-Log([string]$Text) {
    [IO.File]::AppendAllText($LogFile, "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Text`r`n")
}

# Runs a program without a window, logs its output, returns its exit code.
function Invoke-Program([string]$File, [string]$Arguments, [switch]$Quiet) {
    $out = [IO.Path]::GetTempFileName()
    $err = [IO.Path]::GetTempFileName()
    try {
        $p = Start-Process $File $Arguments -PassThru -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err
        $null = $p.Handle   # without this, PowerShell 5.1 loses the exit code
        if (-not $p.WaitForExit($TimeoutMinutes * 60000)) {
            & "$env:SystemRoot\System32\taskkill.exe" /PID $p.Id /T /F | Out-Null
            throw "Timed out after $TimeoutMinutes minutes"
        }
        $p.WaitForExit()
        if (-not $Quiet) {
            foreach ($line in [IO.File]::ReadAllLines($out) + [IO.File]::ReadAllLines($err)) {
                # keep real messages, drop spinner and progress-bar lines
                $line = ($line -split "`r")[-1].Trim()
                if ($line -match '[A-Za-z]{3}' -and $line -notmatch '[\u2580-\u259F]') { Write-Log "    $line" }
            }
        }
        return $p.ExitCode
    } finally {
        Remove-Item $out, $err -Force -ErrorAction SilentlyContinue
    }
}

function Get-Source($App) { if ($App.Source) { $App.Source } else { 'winget' } }

# Node.js may have been installed a moment ago, so this window does not know it yet.
function Update-Path {
    $env:Path = (@($env:Path) + [Environment]::GetEnvironmentVariable('Path', 'Machine') + [Environment]::GetEnvironmentVariable('Path', 'User')) -join ';'
}

function Test-Installed($App) {
    if ($App.Npm) { return Test-Path -LiteralPath (Join-Path $env:APPDATA "npm\node_modules\$($App.Npm)\package.json") }
    if ($App.Url) {
        foreach ($root in 'HKCU:\Software', 'HKLM:\Software', 'HKLM:\Software\WOW6432Node') {
            if (Test-Path -LiteralPath "$root\Microsoft\Windows\CurrentVersion\Uninstall\$($App.RegKey)") { return $true }
        }
        return $false
    }
    $code = Invoke-Program 'winget' "list --id $($App.Id) -e --source $(Get-Source $App) --accept-source-agreements --disable-interactivity" -Quiet
    if ($code -ne 0 -and $code -ne $NotFound) { Write-Log "  Could not check $($App.Name) (code $code), treating it as missing" }
    return $code -eq 0
}

function Get-ErrorText([int]$Code) {
    $text = ''
    try { $text = (& winget error --disable-interactivity -- $Code 2>$null | Where-Object { $_ -match '[A-Za-z]{3}' } | Select-Object -Last 1) } catch { }
    if ($text) { "$("$text".Trim()) (code $Code)" } else { "code $Code" }
}

# Throws if the app could not be installed.
function Install-Once($App) {
    if ($App.Npm) {
        Update-Path
        if (-not (Get-Command npm.cmd -ErrorAction SilentlyContinue)) { throw 'npm was not found, Node.js is not installed' }
        $code = Invoke-Program 'npm.cmd' "install -g $($App.Npm) --no-fund --no-audit"
        if ($code -ne 0) { throw "npm exited with code $code" }
        return
    }
    if ($App.Url) {
        $dir = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid())
        New-Item -ItemType Directory $dir | Out-Null
        try {
            $setup = Join-Path $dir 'setup.exe'
            Invoke-WebRequest $App.Url -OutFile $setup -UseBasicParsing
            if ((Get-FileHash $setup -Algorithm SHA256).Hash -ne $App.Sha256) { throw 'Downloaded file does not match the expected SHA256' }
            $code = Invoke-Program $setup $App.Args
            if ($code -ne 0) { throw "Setup exited with code $code" }
        } finally {
            Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
        }
        return
    }
    $code = Invoke-Program 'winget' "install --id $($App.Id) -e --source $(Get-Source $App) --silent --no-upgrade --accept-package-agreements --accept-source-agreements --disable-interactivity"
    # Some installers return a non-zero code (e.g. "restart needed") although they worked.
    if ($code -ne 0 -and -not (Test-Installed $App)) { throw (Get-ErrorText $code) }
}

# Returns '' on success, otherwise the reason it failed.
function Install-App($App) {
    $reason = ''
    for ($i = 1; $i -le $Attempts; $i++) {
        Write-Log "Installing $($App.Name) (attempt $i of $Attempts)"
        try {
            Install-Once $App
            Write-Log "OK      $($App.Name)"
            return ''
        } catch {
            $reason = ($_.Exception.Message -replace '\s+', ' ').Trim()
            Write-Log "FAILED  $($App.Name): $reason"
            if ($i -lt $Attempts) { Start-Sleep -Seconds 5 }
        }
    }
    return $reason
}

# --- Administrator process: install the requested apps and report back -------
if ($Worker) {
    foreach ($name in $Only -split ';') {
        $app = $Apps | Where-Object { $_.Name -eq $name }
        if (-not $app) { continue }
        [IO.File]::AppendAllText($ResultFile, "START|$name`n")
        $reason = Install-App $app
        [IO.File]::AppendAllText($ResultFile, "DONE|$name|$reason`n")
    }
    exit 0
}

# --- Main window -------------------------------------------------------------
$Failed    = [ordered]@{}
$Installed = @()

function Show-Start($Name) { Write-Host ('  {0,-22}' -f $Name) -NoNewline }
function Show-Result($Name, $Reason) {
    if ($Reason) { $Failed[$Name] = $Reason; Write-Host 'FAILED' -ForegroundColor Red }
    else { $script:Installed += $Name; Write-Host 'installed' -ForegroundColor Green }
}

function Install-Elevated($List) {
    $file = [IO.Path]::GetTempFileName()
    $names = ($List | ForEach-Object { $_.Name }) -join ';'
    $arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Worker -Only `"$names`" -ResultFile `"$file`""
    try {
        try {
            $p = Start-Process powershell.exe $arguments -Verb RunAs -WindowStyle Hidden -PassThru
        } catch {
            Write-Host '  Administrator prompt declined. Windows may now ask once per app.' -ForegroundColor Yellow
            Write-Log 'Administrator prompt declined, installing without it'
            Install-Here $List
            return
        }
        $seen = 0; $done = @{}; $current = ''
        do {
            $exited = $p.HasExited      # read before the file, so the last lines are not missed
            $text  = [string](Get-Content -LiteralPath $file -Raw)
            $lines = @($text -split "`n")
            for (; $seen -lt $lines.Count - 1; $seen++) {
                $part = $lines[$seen] -split '\|', 3
                if ($part[0] -eq 'START') { $current = $part[1]; Show-Start $current }
                else { $done[$part[1]] = $true; $current = ''; Show-Result $part[1] $part[2] }
            }
            if (-not $exited) { Start-Sleep -Milliseconds 500 }
        } until ($exited)
        foreach ($app in $List | Where-Object { -not $done[$_.Name] }) {
            if ($app.Name -ne $current) { Show-Start $app.Name }
            Show-Result $app.Name 'The administrator process stopped early'
            Write-Log "FAILED  $($app.Name): the administrator process stopped early"
        }
    } finally {
        Remove-Item $file -Force -ErrorAction SilentlyContinue
    }
}

function Install-Here($List) {
    foreach ($app in $List) {
        Show-Start $app.Name
        Show-Result $app.Name (Install-App $app)
    }
}

[IO.File]::WriteAllText($LogFile, '')
Write-Log "Started on $env:COMPUTERNAME"
Write-Host "`n  App installer`n  =============`n"

# A fresh Windows sometimes has winget but has not registered it for the user yet.
if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    try { Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe } catch { Write-Log "winget: $($_.Exception.Message)" }
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-Host '  winget is missing. Update "App Installer" in the Microsoft Store, then run this again.' -ForegroundColor Red
        Write-Log 'Stopped: winget is missing'
        exit 1
    }
}

Write-Host '  Checking what is already installed...'
$missing = @(); $present = @()
foreach ($app in $Apps) {
    if (Test-Installed $app) { $present += $app; Write-Log "Already there: $($app.Name)" }
    else { $missing += $app; Write-Log "Missing: $($app.Name)" }
}
Write-Host "  $($present.Count) already there, $($missing.Count) to install`n"

if ($Preview) {
    foreach ($app in $missing) { Write-Host "  would install  $($app.Name)" -ForegroundColor Cyan }
    foreach ($app in $present) { Write-Host "  already there  $($app.Name)" -ForegroundColor DarkGray }
    Write-Host "`n  Preview only, nothing was changed."
    exit 0
}

$adminApps = @($missing | Where-Object { $_.Admin })
$userApps  = @($missing | Where-Object { -not $_.Admin })
if ($adminApps) { Install-Elevated $adminApps }   # first, so the UAC prompt comes right away
if ($userApps)  { Install-Here $userApps }

$summary = @("Installed: $($Installed.Count)", "Already there: $($present.Count)", "Failed: $($Failed.Count)")
Write-Host "`n  ----------------------------------------"
foreach ($line in $summary) { Write-Host "  $line"; Write-Log $line }
if ($Failed.Count) {
    Write-Host ''
    foreach ($name in $Failed.Keys) {
        Write-Host "  FAILED $name" -ForegroundColor Red
        Write-Host "         $($Failed[$name])" -ForegroundColor DarkGray
        Write-Log "FAILED $name - $($Failed[$name])"
    }
    Write-Host "  See install.log"
    exit 1
}
Write-Host '  Details: install.log'
exit 0
