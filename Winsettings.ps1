# Saves and restores Windows settings, and removes unwanted Windows apps.
# Start it by double-clicking Winsettings.bat.
param(
    [ValidateSet('', 'Backup', 'Apply', 'Preview')][string]$Action = '',
    [string]$BackupDir = (Join-Path $PSScriptRoot 'backup'),
    # Used internally by the administrator process:
    [string]$AdminSteps,
    [string]$ResultFile
)

# ---------------------------------------------------------------------------
# Windows apps to remove. Delete a line to keep that app.
# "App Installer" must stay: it is winget, which install.bat needs.
# ---------------------------------------------------------------------------
$RemoveApps = [ordered]@{
    'Get Help'             = 'Microsoft.GetHelp'
    'Quick Assist'         = 'MicrosoftCorporationII.QuickAssist'
    'Feedback Hub'         = 'Microsoft.WindowsFeedbackHub'
    'Microsoft To Do'      = 'Microsoft.Todos'
    'Outlook (new)'        = 'Microsoft.OutlookForWindows'
    'Mail and Calendar'    = 'microsoft.windowscommunicationsapps'
    'Power Automate'       = 'Microsoft.PowerAutomateDesktop'
    'Microsoft Teams'      = 'MSTeams'
    'Copilot (Store)'      = 'Microsoft.Copilot'
    'Solitaire Collection' = 'Microsoft.MicrosoftSolitaireCollection'
    'Weather'              = 'Microsoft.BingWeather'
    'Bing News'            = 'Microsoft.BingNews'
    'Bing Search'          = 'Microsoft.BingSearch'
    'Clipchamp'            = 'Clipchamp.Clipchamp'
    'Get Started'          = 'Microsoft.Getstarted'
    'Family Safety'        = 'MicrosoftCorporationII.MicrosoftFamily'
    'People'               = 'Microsoft.People'
    'Skype'                = 'Microsoft.SkypeApp'
    'Maps'                 = 'Microsoft.WindowsMaps'
    'Mixed Reality Portal' = 'Microsoft.MixedReality.Portal'
    'Dev Home'             = 'Microsoft.Windows.DevHome'
    'OneNote (Store)'      = 'Microsoft.Office.OneNote'
    'Sticky Notes'         = 'Microsoft.MicrosoftStickyNotes'
}

# Settings to apply.
$CV = 'HKCU:\Software\Microsoft\Windows\CurrentVersion'
$Settings = @(
    @{ Name = 'Dark mode (apps)';            Key = "$CV\Themes\Personalize"; Value = 'AppsUseLightTheme';    Data = 0 }
    @{ Name = 'Dark mode (Windows)';         Key = "$CV\Themes\Personalize"; Value = 'SystemUsesLightTheme'; Data = 0 }
    @{ Name = 'Taskbar: hide Task View';     Key = "$CV\Explorer\Advanced";  Value = 'ShowTaskViewButton';   Data = 0 }
    @{ Name = 'Taskbar: search icon + text'; Key = "$CV\Search";             Value = 'SearchboxTaskbarMode'; Data = 3 }
    @{ Name = 'Taskbar: End Task on right-click'; Key = "$CV\Explorer\Advanced\TaskbarDeveloperSettings"; Value = 'TaskbarEndTask'; Data = 1 }
    @{ Name = 'Lock screen: no Spotlight';   Key = "$CV\ContentDeliveryManager"; Value = 'RotatingLockScreenEnabled'; Data = 0 }
    @{ Name = 'Lock screen: no widgets';     Key = "$CV\Lock Screen";        Value = 'LockScreenWidgetsEnabled'; Data = 0 }
    @{ Name = 'Clipboard history (Win+V)';   Key = 'HKCU:\Software\Microsoft\Clipboard'; Value = 'EnableClipboardHistory'; Data = 1 }
    @{ Name = 'Sticky Keys shortcut off';    Key = 'HKCU:\Control Panel\Accessibility\StickyKeys'; Value = 'Flags'; Data = '506' }
)

# Programs that must not start with Windows. Everything else is left alone.
$StartupOff = 'Steam', 'EpicGamesLauncher', 'Spotify', 'RobloxPlayerBeta', 'Lunar Client', 'VoicemodV3', 'Mozilla-Firefox-308046B0AF4A39CB'
$StartupOffPatterns = 'MicrosoftEdgeAutoLaunch_*', 'Mozilla-Firefox-*'   # names that differ per PC
$StartupFolderOff   = 'Ollama.lnk'

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'
$LogFile      = Join-Path $PSScriptRoot 'Winsettings.log'
$ProfileDir   = $env:USERPROFILE
$OneDriveDir  = $env:OneDrive
$ClaudeDir    = Join-Path $ProfileDir '.claude'
$TerminalFile = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
$WidgetPolicy = 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh'

function Write-Log([string]$Text) {
    [IO.File]::AppendAllText($LogFile, "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Text`r`n")
}

function Get-Reg($Key, $Value) {
    $item = Get-Item -LiteralPath $Key -ErrorAction SilentlyContinue
    if ($item) { $item.GetValue($Value) }
}

function Set-Reg($Key, $Value, $Data, $Type) {
    if (-not (Test-Path -LiteralPath $Key)) { New-Item -Path $Key -Force | Out-Null }
    Set-ItemProperty -LiteralPath $Key -Name $Value -Value $Data -Type $Type
}

# Finds a classic uninstall entry; returns its command, or nothing.
function Get-Uninstaller([string]$KeyName, [string[]]$Hives) {
    foreach ($hive in $Hives) {
        foreach ($sub in 'Software', 'Software\WOW6432Node') {
            $cmd = Get-Reg "${hive}:\$sub\Microsoft\Windows\CurrentVersion\Uninstall\$KeyName" 'UninstallString'
            if ($cmd) { return $cmd }
        }
    }
}

function Invoke-Uninstaller([string]$KeyName, [string[]]$Hives, [string]$ExtraArgs) {
    $cmd = Get-Uninstaller $KeyName $Hives
    if (-not $cmd) { return }
    if ($cmd -notmatch '^\s*(?:"([^"]+)"|(\S+))\s*(.*)$') { throw "Unexpected uninstall command: $cmd" }
    $exe = "$($Matches[1])$($Matches[2])"
    $p = Start-Process $exe "$($Matches[3]) $ExtraArgs" -PassThru
    if (-not $p.WaitForExit(300000)) { throw 'The uninstaller did not finish within 5 minutes' }
    for ($i = 0; $i -lt 30; $i++) {     # some uninstallers finish in the background
        if (-not (Get-Uninstaller $KeyName $Hives)) { return }
        Start-Sleep 1
    }
    throw 'It is still installed after running its uninstaller'
}

# --- Administrator process ---------------------------------------------------
$AdminActions = @{
    'Taskbar: hide Widgets' = {
        Set-Reg $WidgetPolicy 'AllowNewsAndInterests' 0 DWord
    }
    'Remove OneDrive' = { Invoke-Uninstaller 'OneDriveSetup.exe' 'HKLM' '' }
    'Remove Copilot'  = { Invoke-Uninstaller 'Microsoft Copilot' 'HKLM' '--force-uninstall' }
    'Stop removed apps from coming back' = {
        $ids = @($RemoveApps.Values)
        Get-AppxProvisionedPackage -Online | Where-Object { $ids -contains $_.DisplayName } |
            ForEach-Object { Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName | Out-Null }
    }
}
if ($AdminSteps) {
    foreach ($name in $AdminSteps -split ';') {
        $reason = ''
        try { & $AdminActions[$name] } catch { $reason = ($_.Exception.Message -replace '\s+', ' ').Trim() }
        [IO.File]::AppendAllText($ResultFile, "$name|$reason`n")
    }
    exit 0
}

# --- Reporting ---------------------------------------------------------------
$Count   = @{ Done = 0; Already = 0 }
$Failed  = [ordered]@{}
$IsPreview = $false

function Show-Line($Name, $Text, $Color) {
    Write-Host ('  {0,-38}' -f $Name) -NoNewline
    Write-Host $Text -ForegroundColor $Color
    Write-Log "$Name - $Text"
}
function Add-Failure($Name, $Reason) { $Failed[$Name] = $Reason; Show-Line $Name 'FAILED' Red; Write-Log "    $Reason" }

# Runs one step: skips it if already in place, only announces it in preview.
function Invoke-Step($Name, [bool]$Already, [scriptblock]$Do) {
    if ($Already) { $Count.Already++; Show-Line $Name 'already done' DarkGray; return }
    if ($IsPreview) { $Count.Done++; Show-Line $Name 'would change' Cyan; return }
    try { & $Do; $Count.Done++; Show-Line $Name 'done' Green }
    catch { Add-Failure $Name (($_.Exception.Message -replace '\s+', ' ').Trim()) }
}

function Show-Summary($DoneText) {
    $lines = @("${DoneText}: $($Count.Done)", "Already done: $($Count.Already)", "Failed: $($Failed.Count)")
    Write-Host "`n  ----------------------------------------"
    foreach ($line in $lines) { Write-Host "  $line"; Write-Log $line }
    if ($Failed.Count) { Write-Host '' }
    foreach ($name in $Failed.Keys) {
        Write-Host "  FAILED $name" -ForegroundColor Red
        Write-Host "         $($Failed[$name])" -ForegroundColor DarkGray
    }
    Write-Host '  See Winsettings.log'
}

# --- Files -------------------------------------------------------------------
function Test-SameFile($A, $B) {
    (Test-Path -LiteralPath $A) -and (Test-Path -LiteralPath $B) -and
    (Get-FileHash -LiteralPath $A).Hash -eq (Get-FileHash -LiteralPath $B).Hash
}

# Copies a folder into another one. Never overwrites: a different file with the
# same name is kept, and the incoming one gets the given suffix.
function Copy-Merge($From, $To, $Suffix) {
    $root = (Get-Item -LiteralPath $From -Force).FullName.TrimEnd('\')
    foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -File -Force | Where-Object { $_.Name -ne 'desktop.ini' }) {
        $target = Join-Path $To $file.FullName.Substring($root.Length + 1)
        if (Test-SameFile $file.FullName $target) { continue }
        if (Test-Path -LiteralPath $target) {
            $target = Join-Path (Split-Path $target) ($file.BaseName + $Suffix + $file.Extension)
            if (Test-SameFile $file.FullName $target) { continue }
            if (Test-Path -LiteralPath $target) { throw "Cannot copy $($file.FullName): $target already exists" }
        }
        New-Item -ItemType Directory (Split-Path $target) -Force | Out-Null
        Copy-Item -LiteralPath $file.FullName $target
        if (-not (Test-SameFile $file.FullName $target)) { throw "Copy check failed: $($file.FullName)" }
    }
}

# Puts OneDrive's folders (Pictures, Desktop, ...) into the normal user folders.
function Copy-OneDriveFiles($From) {
    foreach ($item in Get-ChildItem -LiteralPath $From -Force) {
        if ($item.PSIsContainer) { Copy-Merge $item.FullName (Join-Path $ProfileDir $item.Name) ' (OneDrive)' }
    }
    $loose = @(Get-ChildItem -LiteralPath $From -File -Force | Where-Object { $_.Name -ne 'desktop.ini' })
    if ($loose) {
        $dir = Join-Path $ProfileDir 'Documents\From OneDrive'
        New-Item -ItemType Directory $dir -Force | Out-Null
        foreach ($f in $loose) { if (-not (Test-SameFile $f.FullName (Join-Path $dir $f.Name))) { Copy-Item -LiteralPath $f.FullName $dir } }
    }
}

# --- Pictures ----------------------------------------------------------------
function Wait-WinRt($Operation, $ResultType) {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $methods = [WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 }
    if ($ResultType) {
        $m = $methods | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
        $m = $m.MakeGenericMethod($ResultType)
    } else {
        $m = $methods | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' } | Select-Object -First 1
    }
    $task = $m.Invoke($null, @($Operation))
    if (-not $task.Wait(30000)) { throw 'Windows did not answer in time' }
    if ($ResultType) { $task.Result }
}

function Get-LockImage {
    $null = [Windows.System.UserProfile.LockScreen, Windows.System.UserProfile, ContentType = WindowsRuntime]
    $uri = [Windows.System.UserProfile.LockScreen]::OriginalImageFile
    if ($uri -and $uri.IsFile) { $uri.LocalPath }
}

function Set-LockImage($Path) {
    $null = [Windows.System.UserProfile.LockScreen, Windows.System.UserProfile, ContentType = WindowsRuntime]
    $null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
    $file = Wait-WinRt ([Windows.Storage.StorageFile]::GetFileFromPathAsync($Path)) ([Windows.Storage.StorageFile])
    Wait-WinRt ([Windows.System.UserProfile.LockScreen]::SetImageFileAsync($file))
}

Add-Type -Namespace WinSettings -Name Native -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern bool SystemParametersInfo(uint action, uint param, string value, uint flags);
[DllImport("user32.dll", CharSet = CharSet.Unicode)]
public static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint msg, UIntPtr w, string l, uint flags, uint timeout, out UIntPtr result);
'@

function Set-Wallpaper($Path) {
    Set-Reg 'HKCU:\Control Panel\Desktop' 'WallpaperStyle' '10' String    # fill
    Set-Reg 'HKCU:\Control Panel\Desktop' 'TileWallpaper' '0' String
    if (-not [WinSettings.Native]::SystemParametersInfo(20, 0, $Path, 3)) { throw 'Windows refused the wallpaper' }
}

function Send-SettingsChanged {
    foreach ($topic in 'ImmersiveColorSet', 'TraySettings') {
        $r = [UIntPtr]::Zero
        $null = [WinSettings.Native]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, $topic, 2, 2000, [ref]$r)
    }
}

# --- Backup ------------------------------------------------------------------
function Invoke-Backup {
    Write-Host "`n  Saving to $BackupDir`n"
    # Build the new backup next to the old one, and replace the old one only at the end.
    $new = "$BackupDir.new"
    if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new -Recurse -Force }
    New-Item -ItemType Directory $new | Out-Null

    $wall = Get-Reg 'HKCU:\Control Panel\Desktop' 'WallPaper'
    if ($wall) { Invoke-Step 'Wallpaper' $false { Copy-Item -LiteralPath $wall (Join-Path $new "wallpaper$([IO.Path]::GetExtension($wall))") } }

    Invoke-Step 'Lock screen picture' $false {
        $lock = Get-LockImage
        if ($lock) { Copy-Item -LiteralPath $lock (Join-Path $new "lockscreen$([IO.Path]::GetExtension($lock))") }
    }
    if ($OneDriveDir -and (Test-Path -LiteralPath $OneDriveDir)) {
        Invoke-Step 'Files inside OneDrive' $false { Copy-Merge $OneDriveDir (Join-Path $new 'OneDrive') ' (2)' }
    }
    if (Test-Path -LiteralPath $ClaudeDir) {
        # Logins (.credentials.json) and conversations are left out on purpose.
        Invoke-Step 'Claude Code settings' $false {
            $dest = Join-Path $new 'claude'
            New-Item -ItemType Directory $dest | Out-Null
            Get-ChildItem -LiteralPath $ClaudeDir -File | Where-Object { $_.Name -in 'settings.json', 'CLAUDE.md', 'keybindings.json' -or $_.Extension -eq '.ps1' } |
                ForEach-Object { Copy-Item -LiteralPath $_.FullName $dest }
            $skills = Join-Path $ClaudeDir 'skills'
            if (Test-Path -LiteralPath $skills) {
                # "synced" comes back by itself from the Claude account
                Get-ChildItem -LiteralPath $skills -Directory | Where-Object { $_.Name -ne 'synced' } |
                    ForEach-Object { Copy-Merge $_.FullName (Join-Path $dest "skills\$($_.Name)") ' (2)' }
            }
            Get-ChildItem -Path (Join-Path $ClaudeDir 'projects\*\memory') -Directory -ErrorAction SilentlyContinue |
                ForEach-Object { Copy-Merge $_.FullName (Join-Path $dest "projects\$($_.Parent.Name)\memory") ' (2)' }
        }
    }
    if (Test-Path -LiteralPath $TerminalFile) {
        Invoke-Step 'Windows Terminal settings' $false { Copy-Item -LiteralPath $TerminalFile (Join-Path $new 'terminal-settings.json') }
    }

    if ($Failed.Count) {
        Write-Host "`n  Not everything could be saved, so the previous backup was kept." -ForegroundColor Yellow
        Write-Host "  The incomplete one is in $new" -ForegroundColor Yellow
    } else {
        if (Test-Path -LiteralPath $BackupDir) { Remove-Item -LiteralPath $BackupDir -Recurse -Force }
        Move-Item -LiteralPath $new $BackupDir
    }
    Show-Summary 'Saved'
    Write-Host "`n  Now copy this whole folder to a USB drive before you format:" -ForegroundColor Yellow
    Write-Host "  $PSScriptRoot"
}

# --- Apply -------------------------------------------------------------------
function Restore-File($From, $To) {
    if ((Test-Path -LiteralPath $To) -and -not (Test-SameFile $From $To)) { Copy-Item -LiteralPath $To "$To.before-winsettings" -Force }
    New-Item -ItemType Directory (Split-Path $To) -Force | Out-Null
    Copy-Item -LiteralPath $From $To -Force
}

function Get-RedirectedFolders {
    $map = @{ 'Desktop' = 'Desktop'; 'Personal' = 'Documents'; 'My Pictures' = 'Pictures'
              '{754AC886-DF64-4CBA-86B5-F7FBF4FBCEF5}' = 'Desktop'; '{F42EE2D3-909F-4907-8871-4C22FC0BF756}' = 'Documents'
              '{0DDD015D-B06C-45D5-8C4C-F59713854639}' = 'Pictures' }
    $key = Get-Item "$CV\Explorer\User Shell Folders"
    foreach ($name in $map.Keys) {
        if ("$($key.GetValue($name, '', 'DoNotExpandEnvironmentNames'))" -like '*OneDrive*') { @{ Name = $name; Folder = $map[$name] } }
    }
}

function Invoke-Apply {
    Write-Host "`n  Settings"
    foreach ($s in $Settings) {
        $old = Get-Reg $s.Key $s.Value
        Invoke-Step $s.Name ("$old" -eq "$($s.Data)") {
            Write-Log "    $($s.Value): '$old' -> '$($s.Data)'"
            $type = if ($s.Data -is [string]) { 'String' } else { 'DWord' }
            Set-Reg $s.Key $s.Value $s.Data $type
        }
    }

    Write-Host "`n  Startup programs (off)"
    $runNames = @((Get-Item "$CV\Run" -ErrorAction SilentlyContinue).Property) + @((Get-Item "$CV\Explorer\StartupApproved\Run" -ErrorAction SilentlyContinue).Property)
    $names = $StartupOff + @($runNames | Where-Object { $n = $_; $n -and ($StartupOffPatterns | Where-Object { $n -like $_ }) }) | Select-Object -Unique
    $entries = @($names | ForEach-Object { @{ Name = $_; Key = "$CV\Explorer\StartupApproved\Run" } }) +
               @($StartupFolderOff | ForEach-Object { @{ Name = $_; Key = "$CV\Explorer\StartupApproved\StartupFolder" } })
    foreach ($e in $entries) {
        $old = Get-Reg $e.Key $e.Name
        $label = ($e.Name -replace '_[0-9A-F]{16,}$|-[0-9A-F]{16}$|\.lnk$', '')
        Invoke-Step $label ($old -and ($old[0] -band 1)) {
            Set-Reg $e.Key $e.Name ([byte[]](3, 0, 0, 0) + [BitConverter]::GetBytes([DateTime]::Now.ToFileTime())) Binary
        }
    }

    Write-Host "`n  Saved files"
    if (Test-Path -LiteralPath $BackupDir) {
        $pictures = Join-Path $ProfileDir 'Pictures\Winsettings'
        foreach ($pic in @{ File = 'wallpaper'; Name = 'Wallpaper' }, @{ File = 'lockscreen'; Name = 'Lock screen picture' }) {
            $src = Get-ChildItem -Path (Join-Path $BackupDir "$($pic.File).*") -File | Select-Object -First 1
            if (-not $src) { continue }
            $dst = Join-Path $pictures $src.Name
            $now = if ($pic.File -eq 'wallpaper') { Get-Reg 'HKCU:\Control Panel\Desktop' 'WallPaper' } else { try { Get-LockImage } catch { '' } }
            Invoke-Step $pic.Name ($now -eq $dst -and (Test-SameFile $src.FullName $dst)) {
                New-Item -ItemType Directory $pictures -Force | Out-Null
                Copy-Item -LiteralPath $src.FullName $dst -Force
                if ($pic.File -eq 'wallpaper') { Set-Wallpaper $dst } else { Set-LockImage $dst }
            }
        }
        $files = @()
        $claude = Join-Path $BackupDir 'claude'
        if (Test-Path -LiteralPath $claude) {
            $root = (Get-Item -LiteralPath $claude).FullName.TrimEnd('\')
            $files = @(Get-ChildItem -LiteralPath $root -Recurse -File -Force | ForEach-Object { @{ From = $_.FullName; To = Join-Path $ClaudeDir $_.FullName.Substring($root.Length + 1) } })
            $todo = @($files | Where-Object { -not (Test-SameFile $_.From $_.To) })
            Invoke-Step 'Claude Code settings' ($todo.Count -eq 0) { foreach ($f in $todo) { Restore-File $f.From $f.To } }
        }
        $term = Join-Path $BackupDir 'terminal-settings.json'
        if (Test-Path -LiteralPath $term) {
            Invoke-Step 'Windows Terminal settings' (Test-SameFile $term $TerminalFile) { Restore-File $term $TerminalFile }
        }
        $od = Join-Path $BackupDir 'OneDrive'
        if (Test-Path -LiteralPath $od) { Invoke-Step 'Files that were in OneDrive' $false { Copy-OneDriveFiles $od } }
    } else {
        Write-Host '  No backup folder here, so wallpaper, lock screen, Claude and Terminal are skipped.' -ForegroundColor Yellow
        Write-Log 'No backup folder'
    }

    Write-Host "`n  Windows apps to remove"
    $removed = 0
    foreach ($name in $RemoveApps.Keys) {
        $packages = @(Get-AppxPackage -Name $RemoveApps[$name])
        if ($name -eq 'Sticky Notes' -and $packages -and (Test-Path (Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.MicrosoftStickyNotes_8wekyb3d8bbwe\LocalState\plum.sqlite'))) {
            Show-Line $name 'kept, it may contain notes' Yellow
            continue
        }
        Invoke-Step $name ($packages.Count -eq 0) { $packages | Remove-AppxPackage }
        if ($packages) { $removed++ }
    }

    Write-Host "`n  OneDrive, Copilot and Widgets"
    # OneDrive goes only after its files are safely in the normal folders.
    $safe = $true
    $redirected = @(Get-RedirectedFolders)
    $hasFiles = $OneDriveDir -and (Test-Path -LiteralPath $OneDriveDir)
    if ($hasFiles -or $redirected) {
        Invoke-Step 'Move folders out of OneDrive' (-not $redirected -and -not (Get-Uninstaller 'OneDriveSetup.exe' 'HKCU', 'HKLM')) {
            if ($hasFiles) { Copy-OneDriveFiles $OneDriveDir }
            foreach ($r in $redirected) {
                New-Item -ItemType Directory (Join-Path $ProfileDir $r.Folder) -Force | Out-Null
                Set-Reg "$CV\Explorer\User Shell Folders" $r.Name "%USERPROFILE%\$($r.Folder)" ExpandString
            }
        }
        $safe = -not $Failed.Contains('Move folders out of OneDrive')
    }
    $steps = @()
    $userOneDrive = Get-Uninstaller 'OneDriveSetup.exe' 'HKCU'
    $pcOneDrive   = Get-Uninstaller 'OneDriveSetup.exe' 'HKLM'
    if (-not $safe) { Add-Failure 'Remove OneDrive' 'Skipped, because its files could not be copied first' }
    elseif ($pcOneDrive) { $steps += 'Remove OneDrive' }
    else { Invoke-Step 'Remove OneDrive' (-not $userOneDrive) { Invoke-Uninstaller 'OneDriveSetup.exe' 'HKCU' '' } }

    if (Get-Uninstaller 'Microsoft Copilot' 'HKLM') { $steps += 'Remove Copilot' }
    else { Invoke-Step 'Remove Copilot' $true { } }
    if ("$(Get-Reg "$CV\Explorer\Advanced" 'TaskbarDa')" -eq '0' -or "$(Get-Reg $WidgetPolicy 'AllowNewsAndInterests')" -eq '0') { Invoke-Step 'Taskbar: hide Widgets' $true { } }
    else { $steps += 'Taskbar: hide Widgets' }
    if ($removed) { $steps += 'Stop removed apps from coming back' }

    if ($IsPreview) { foreach ($s in $steps) { Invoke-Step $s $false { } } }
    elseif ($steps) { Invoke-AdminSteps $steps }

    if (-not $IsPreview) { Send-SettingsChanged }
    if ($IsPreview) { Show-Summary 'Would change'; Write-Host "`n  Preview only, nothing was changed." }
    else { Show-Summary 'Changed'; Write-Host "`n  Restart the PC to finish." -ForegroundColor Yellow }
}

function Invoke-AdminSteps($Steps) {
    $file = [IO.Path]::GetTempFileName()
    try {
        $arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -AdminSteps `"$($Steps -join ';')`" -ResultFile `"$file`""
        $problem = 'The administrator process stopped early'
        try { Start-Process powershell.exe $arguments -Verb RunAs -WindowStyle Hidden -Wait }
        catch { $problem = 'The administrator prompt was declined' }
        $results = @{}
        foreach ($line in [IO.File]::ReadAllLines($file)) { $n, $r = $line -split '\|', 2; $results[$n] = $r }
        foreach ($s in $Steps) {
            $reason = if ($results.ContainsKey($s)) { $results[$s] } else { $problem }
            Invoke-Step $s $false { if ($reason) { throw $reason } }
        }
    } finally { Remove-Item $file -Force -ErrorAction SilentlyContinue }
}

# --- Menu --------------------------------------------------------------------
Write-Host "`n  Windows settings`n  ================"
if (-not $Action) {
    Write-Host @"

  1  Save my settings     (before formatting)
  2  Apply my settings    (after formatting, run install.bat first)
     and remove OneDrive, Copilot and the unwanted Windows apps
  3  Preview              (show what 2 would do, change nothing)
  0  Exit

"@
    switch (Read-Host '  Choose') { '1' { $Action = 'Backup' } '2' { $Action = 'Apply' } '3' { $Action = 'Preview' } default { exit 0 } }
}
[IO.File]::WriteAllText($LogFile, '')
Write-Log "$Action on $env:COMPUTERNAME"
$IsPreview = $Action -eq 'Preview'
if ($Action -eq 'Backup') { Invoke-Backup } else { Invoke-Apply }
if ($Failed.Count) { exit 1 }
exit 0
