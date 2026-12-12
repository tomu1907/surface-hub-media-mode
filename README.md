# surface-hub-media-mode

Turns a Surface Hub 2 running Microsoft Teams Rooms on Windows into a media device: instead of Teams, a full-screen tile launcher starts. Teams Rooms stays installed and can be re-enabled.

> **Disclaimer:** Unofficial project, not affiliated with Microsoft or any streaming service mentioned. Teams Rooms devices are intended for meetings. This use is not supported by Microsoft and may not be covered by the Windows IoT licence. Use at your own risk.

![Media Hub dashboard with streaming tiles](screenshots/dashboard.png)

## Features

- Automatic sign-in with a dedicated non-admin account `Media`
- Tiles for Netflix, Disney+, Prime Video, YouTube, ARD Mediathek, ZDF, a whiteboard and any local HTML page
- Services open in a second tab; a floating home button brings you back
- Settings page to add, edit and remove tiles
- Power menu with shut down and restart
- Clock, greeting and an ambient mode after 3 minutes of inactivity
- Return to Teams Rooms with `-Rollback`

## Screenshots

| Power menu | Ambient mode |
|---|---|
| ![Power menu with shut down and restart](screenshots/dashboard_power.png) | ![Ambient mode showing a large clock](screenshots/dashboard_ambient.png) |
| Shut down or restart without administrator access | Starts after 3 minutes without input; the clock moves to protect the display |

### Settings

![Settings page for adding, editing and removing tiles](screenshots/dashboard_settings.png)

## Requirements

- Surface Hub 2 with Teams Rooms on Windows (Windows 11 IoT Enterprise)
- Access to the local administrator account
- Microsoft Edge and an internet connection

## Whiteboard

The Whiteboard tile opens `C:\surface_script\whiteboard.html`. Put your own `whiteboard.html` next to `Set-HubMediaMode.ps1` and the script copies it to that folder, or copy it there yourself. Without the file the tile stays empty.

## Installation

Open PowerShell as administrator in the script's folder:

```powershell
powershell -ExecutionPolicy Bypass -File .\Set-HubMediaMode.ps1
Restart-Computer
```

On first use, sign in to your services in Edge.

## Customising tiles

Tap the gear icon to add, edit or remove tiles. Changes are stored in the Edge profile of the `Media` account.

To show your own HTML pages, copy them into `C:\surface_script` (created by the script, read-only for the `Media` account) and enter the file name in the tile's address field, for example `timer.html` or `kids\math.html`. Only files inside this folder can be used.

If the device uses an Edge blocklist, new sites must also be allowed once by an administrator:

```powershell
powershell -ExecutionPolicy Bypass -File .\Set-HubMediaMode.ps1 -AllowSite "arte.tv,twitch.tv"
```

Pass all additional domains each time you run the script after a rollback.

## Back to Teams Rooms

Sign in as administrator and run:

```powershell
powershell -ExecutionPolicy Bypass -File .\Set-HubMediaMode.ps1 -Rollback
Restart-Computer
```

## What the script changes

| Area | Change | Removed by `-Rollback` |
|---|---|---|
| Auto-logon | Account `Media` instead of `Skype` | Yes |
| Scheduled tasks | `HubMediaStart`, `HubMediaHome` | Yes |
| Registry | Protocols `hubshutdown:` and `hubrestart:` | Yes |
| Edge policies | `URLAllowlist`, `AutoLaunchProtocolsFromOrigins` | Yes |
| Account `Media` | New, no password | No |
| User rights | Log on locally and shut down for `Media` | No |
| Files | `C:\ProgramData\HubMedia`, `C:\surface_script` | No |

## Security

- The `Media` account has **no password**. Anyone at the device can use it and the services signed in there.
- Change the default password of the administrator account.
- The Edge policies apply to all accounts on the device.
- Not intended for publicly accessible rooms.

## Troubleshooting

| Problem | Solution |
|---|---|
| Sign-in method not allowed | Run the script again as administrator |
| Page is blocked | Check `edge://policy`, add the domain to `$AllowUrls` if needed |
| Teams starts again | Run the script again after updates or maintenance |
