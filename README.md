# Windows setup after a reformat

Two scripts for Windows 11:

- **`install.bat`** installs every app and tool that is missing.
- **`Winsettings.bat`** saves and restores Windows settings, and removes unwanted built-in apps.

## Quick start

Open **PowerShell** (normally, not as administrator) and paste:

```powershell
$user = 'n5u-y'; $repo = 'install'
$zip = "$env:TEMP\$repo.zip"; $dir = "$HOME\$repo-main"
Invoke-WebRequest "https://github.com/$user/$repo/archive/refs/heads/main.zip" -OutFile $zip -UseBasicParsing
Expand-Archive $zip $HOME -Force
Start-Process "$dir\install.bat"
```

This downloads the project to your user folder (for example `C:\Users\NAME\install-main`) and starts installing the apps. The repo must be public.

**Without commands:** click **Code > Download ZIP**, extract it, then double-click `install.bat`. If SmartScreen shows a warning, choose **More info > Run anyway**.

## Full steps

### Before formatting

1. Run `Winsettings.bat` and choose **1** to save your settings to the `backup` folder.
2. Copy the `backup` folder to a USB drive.
3. Copy your personal files yourself (projects, `.env` files, pictures, game saves). The scripts do not back them up.

### After formatting

1. Run the quick start command above and accept the administrator prompt.
2. Copy the `backup` folder from the USB drive into the project folder, next to `Winsettings.bat`.
3. Run `Winsettings.bat` and choose **2**.
4. Restart the PC.

> **Important:** never upload the `backup` folder to GitHub. It contains your private files and settings.

## What gets installed

| Type | Apps |
|---|---|
| **Apps** | Google Chrome, Brave, Discord, Discord Canary, Spotify, WinRAR, Visual Studio Code, NVIDIA App, Logitech G HUB, BatteryHub, Revo Uninstaller, Moonfin |
| **Gaming** | Steam, Epic Games Launcher |
| **Developer tools** | Git, Python 3.13, Node.js LTS, FFmpeg |
| **npm tools** | Claude Code, Gemini CLI, Claude RPC, opencode, pnpm, ui-ux-pro-max CLI |

Apps you already have are skipped, not updated. If an app fails, the script retries it once and moves on. It ends with a summary, and the details are in `install.log`:

```
Installed: 21
Already there: 2
Failed: 1

FAILED Logitech G HUB
See install.log
```

## What `Winsettings.bat` does

| Option | Action |
|---|---|
| **1** | Save settings to the `backup` folder |
| **2** | Apply settings and remove apps |
| **3** | Preview, without changing anything |

**Settings:**

- Dark mode, wallpaper and lock screen picture
- Taskbar: hide Widgets and Task View, add End Task to the right-click menu
- Clipboard history (`Win+V`) on, Sticky Keys shortcut off
- Steam, Epic, Spotify and others no longer start with Windows
- Claude Code and Windows Terminal settings

The wallpaper, lock screen picture, Claude Code settings and Terminal settings come from the `backup` folder. Everything else works without it.

**Removed:** OneDrive, Copilot, and built-in apps such as Teams, Outlook, Solitaire, Clipchamp and Skype. The full list is at the top of `Winsettings.ps1`.

Files in OneDrive are copied to your normal user folders first. If a copy fails, OneDrive is not removed.

## Preview without changes

Run these in PowerShell from the project folder:

```powershell
.\install.bat -Preview
.\Winsettings.bat -Action Preview
```

## Customize

- **Add an app:** find its ID with `winget search "app name"`, then add a line to the list at the top of `install.ps1`:

  ```powershell
  @{ Name = 'VLC'; Id = 'VideoLAN.VLC'; Admin = $true }
  ```

- **Stop installing an app:** delete its entry from `install.ps1`.
- **Keep a built-in Windows app:** delete its line from `$RemoveApps` in `Winsettings.ps1`.

## Troubleshooting

| Problem | Fix |
|---|---|
| `winget is missing` | Update **App Installer** from the Microsoft Store, then run the script again |
| Spotify fails | Do not run `install.bat` as administrator |
| Another app fails | Check the reason in `install.log`, then run the script again. It only installs what is missing |
