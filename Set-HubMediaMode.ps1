#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Switches a Surface Hub (Teams Rooms on Windows) into media mode and back.

.DESCRIPTION
  The Teams Rooms account "Skype" is left unchanged. The script creates a local
  non-admin account "Media", signs it in automatically and starts Edge
  with a tile launcher.

.EXAMPLE
  .\Set-HubMediaMode.ps1              # Enable media mode
  .\Set-HubMediaMode.ps1 -Rollback    # Back to Teams Rooms
#>
param([switch]$Rollback, [string[]]$AllowSite)

$ErrorActionPreference = 'Stop'
$User     = 'Media'
$Task     = 'HubMediaStart'
$Dir      = "$env:ProgramData\HubMedia"
$Winlogon = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'

# Exceptions to an Edge blocklist (value names from 900 so nothing gets overwritten)
$AllowKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge\URLAllowlist'
$AllowUrls = @(
    "file:///$($Dir.Replace('\','/'))/index.html",
    'netflix.com', 'disneyplus.com', 'primevideo.com', 'amazon.de', 'amazon.com',
    'youtube.com', 'accounts.google.com', 'ardmediathek.de', 'ard.de', 'zdf.de',
    'excalidraw.com', 'hubshutdown:*', 'hubboard:*', 'hubrestart:*'
)

# Additional domains for tiles added in the settings page
if ($AllowSite) { $AllowUrls += $AllowSite -split ',' }

function Set-AutoLogon([string]$Name) {
    Set-ItemProperty $Winlogon -Name DefaultUserName   -Value $Name
    Set-ItemProperty $Winlogon -Name DefaultDomainName -Value $env:COMPUTERNAME
    Set-ItemProperty $Winlogon -Name AutoAdminLogon    -Value '1'
    Remove-ItemProperty $Winlogon -Name DefaultPassword, AutoLogonCount -ErrorAction SilentlyContinue
}

if (-not (Get-LocalUser -Name 'Skype' -ErrorAction SilentlyContinue)) {
    throw 'Account "Skype" not found. This does not look like a Teams Rooms device. Aborting.'
}

if ($Rollback) {
    Set-AutoLogon 'Skype'
    Unregister-ScheduledTask -TaskName 'HubMediaHome' -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item 'HKLM:\SOFTWARE\Classes\hubshutdown', 'HKLM:\SOFTWARE\Classes\hubboard', 'HKLM:\SOFTWARE\Classes\hubrestart' -Recurse -ErrorAction SilentlyContinue
    $p = Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -ErrorAction SilentlyContinue
    if ($p.AutoLaunchProtocolsFromOrigins -like '*hubshutdown*') {
        Remove-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name AutoLaunchProtocolsFromOrigins
    }
    $Key = Get-Item $AllowKey -ErrorAction SilentlyContinue
    if ($Key) {
        $Key.Property | Where-Object { $_ -match '^9\d\d$' } |
            ForEach-Object { Remove-ItemProperty $AllowKey -Name $_ }
    }
    Write-Host 'Teams Rooms is active again. Please restart: Restart-Computer' -ForegroundColor Green
    return
}

$Edge = @(
    "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
    "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $Edge) { throw 'Microsoft Edge was not found.' }

# 1) Local non-admin account (blank password, like the Skype account)
if (-not (Get-LocalUser -Name $User -ErrorAction SilentlyContinue)) {
    New-LocalUser -Name $User -NoPassword -Description 'Media mode' | Out-Null
    Set-LocalUser -Name $User -Password (New-Object System.Security.SecureString)
    Set-LocalUser -Name $User -PasswordNeverExpires $true
}

# On every run: ensure "Users" group membership (by SID) and logon right
try { Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $User }
catch [Microsoft.PowerShell.Commands.MemberExistsException] { }

$Sid = (Get-LocalUser -Name $User).SID.Value
$Cfg = "$env:TEMP\rights.inf"
$Db  = "$env:TEMP\rights.sdb"
secedit /export /cfg $Cfg /areas USER_RIGHTS | Out-Null
$Alt = Get-Content $Cfg

function Get-Right([string]$Name) {
    $Line = $Alt | Where-Object { $_ -match "^$Name\s*=" }
    if ($Line) { ($Line -split '=', 2)[1].Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ } }
}
$Self  = @("*$Sid", $User, "$env:COMPUTERNAME\$User")
$Allow = @(Get-Right 'SeInteractiveLogonRight' | Where-Object { $_ -notin $Self }) + "*$Sid"
$Deny  = @(Get-Right 'SeDenyInteractiveLogonRight' | Where-Object { $_ -notin $Self })

$Off   = @(Get-Right 'SeShutdownPrivilege' | Where-Object { $_ -notin $Self }) + "*$Sid"

Write-Host "Allow log on locally: $($Allow -join ', ')"
Write-Host "Deny log on locally:  $($Deny -join ', ')"

@"
[Unicode]
Unicode=yes
[Version]
signature="`$CHICAGO`$"
Revision=1
[Privilege Rights]
SeInteractiveLogonRight = $($Allow -join ',')
SeDenyInteractiveLogonRight = $($Deny -join ',')
SeShutdownPrivilege = $($Off -join ',')
"@ | Set-Content $Cfg -Encoding Unicode
secedit /configure /db $Db /cfg $Cfg /areas USER_RIGHTS | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Could not set user rights (secedit $LASTEXITCODE)." }
Remove-Item $Cfg, $Db -ErrorAction SilentlyContinue

# 2) Tile launcher
New-Item -ItemType Directory -Path $Dir -Force | Out-Null
$Html = @'
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Media Hub</title>
<style>
  * { box-sizing: border-box; margin: 0; }
  html, body { height: 100%; overflow: hidden; }
  body { color: #fff; font-family: "Segoe UI Variable Display", "Segoe UI", sans-serif;
         display: flex; flex-direction: column; padding: 5vh 5vw; gap: 3.5vh; user-select: none;
         background: linear-gradient(130deg, #0b1020, #1b1740, #0a2b38, #0b1020);
         background-size: 300% 300%; animation: drift 40s ease-in-out infinite alternate; }
  @keyframes drift { to { background-position: 100% 100%; } }
  header { display: flex; justify-content: space-between; align-items: flex-start; }
  #time { font-size: 11vh; font-weight: 200; line-height: 1; }
  #greet { font-size: 3vh; opacity: .7; margin-top: 1vh; }
  button { font: inherit; color: #fff; border: 1px solid #ffffff2e; background: #ffffff14;
           border-radius: 99px; font-size: 3vh; padding: 2vh 4vh; }
  #power { width: 9vh; height: 9vh; padding: 0; font-size: 4vh; }
  .row { display: grid; gap: 3vh; }
  #big { flex: 3; grid-template-columns: repeat(auto-fit, minmax(19vw, 1fr)); }
  #small { flex: 1.4; grid-template-columns: repeat(auto-fit, minmax(25vw, 1fr)); }
  .tile { display: flex; flex-direction: column; align-items: center; justify-content: center;
          gap: 2.5vh; min-height: 0; color: #fff; text-decoration: none; font-size: 3.4vh;
          border-radius: 4vh; border: 1px solid #ffffff26; backdrop-filter: blur(20px);
          background: radial-gradient(circle at 50% 0%, rgb(var(--c) / .55), transparent 75%), #ffffff10;
          box-shadow: 0 2vh 5vh #0006; transition: transform .25s cubic-bezier(.3, 1.8, .5, 1); }
  #small .tile { flex-direction: row; }
  .tile:active { transform: scale(.94); }
  .tile img, .tile svg { width: 13vh; height: 13vh; border-radius: 3vh; }
  #small img, #small svg { width: 7vh; height: 7vh; border-radius: 1.5vh; }
  .overlay { position: fixed; inset: 0; display: none; align-items: center;
             justify-content: center; gap: 3vh; }
  .overlay.on { display: flex; }
  #menu { background: #000b; }
  .tools { display: flex; gap: 2vh; }
  #gear { width: 9vh; height: 9vh; padding: 0; font-size: 4vh; }
  #settings { background: #0b1020f2; }
  .panel { width: 80vw; max-height: 88vh; overflow: auto; display: grid; gap: 2vh; font-size: 2.6vh; }
  .line { display: grid; grid-template-columns: 2fr 3fr 8vh 1.4fr auto; gap: 1.5vh; align-items: center; }
  input, select { font: inherit; color: #fff; background: #1d2540; border: 1px solid #ffffff2e;
                  border-radius: 1.5vh; padding: 1.5vh; min-width: 0; height: 8vh; }
  .actions { display: flex; gap: 2vh; justify-content: flex-end; }
  #ambient { background: #000; }
  #big-time { font-size: 22vh; font-weight: 100; opacity: .55; transition: transform 2s; }
</style>
</head>
<body>
<header>
  <div><div id="time"></div><div id="greet"></div></div>
  <div class="tools">
    <button id="gear" aria-label="Settings">&#x2699;</button>
    <button id="power" aria-label="Power">&#x23FB;</button>
  </div>
</header>
<div class="row" id="big"></div>
<div class="row" id="small"></div>
<div class="overlay" id="menu">
  <button data-go="hubshutdown:">Shut down</button>
  <button data-go="hubrestart:">Restart</button>
  <button>Cancel</button>
</div>
<div class="overlay" id="settings">
  <div class="panel">
    <h2>Settings &middot; Tiles</h2>
    <div id="list" class="panel"></div>
    <div class="actions">
      <button id="add">Add tile</button><button id="reset">Reset</button>
      <button id="cancel">Cancel</button><button id="save">Save</button>
    </div>
  </div>
</div>
<div class="overlay" id="ambient"><div id="big-time"></div></div>
<script>
  const $ = id => document.getElementById(id);
  const icon = d => `<img src="https://www.google.com/s2/favicons?domain=${d}&sz=128" alt=""
      onerror="this.style.visibility='hidden'">`;
  const defaults = [
    ['Netflix', 'https://www.netflix.com', '#e50914', 'big'],
    ['Disney+', 'https://www.disneyplus.com', '#285adc', 'big'],
    ['Prime Video', 'https://www.primevideo.com', '#00a8e1', 'big'],
    ['YouTube', 'https://www.youtube.com', '#ff3c32', 'big'],
    ['ARD Mediathek', 'https://www.ardmediathek.de', '#4678c8', 'small'],
    ['ZDF', 'https://www.zdf.de', '#fa7d19', 'small']
  ].map(([name, url, color, row]) => ({ name, url, color, row }));

  function load() {
    try { return JSON.parse(localStorage.getItem('tiles')) || defaults; }
    catch { return defaults; }
  }
  const rgb = hex => [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16)).join(' ');
  const pen = `<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="1.6">
    <rect x="2" y="4" width="20" height="14" rx="2"/><path d="M7 14l2-4 3 3 5-6M8 21h8"/></svg>`;
  const board = __BOARD__;

  function render() {
    $('big').textContent = $('small').textContent = '';
    for (const t of load()) {
      let host;
      try { host = new URL(t.url).hostname; } catch { continue; }
      tile(t.row, t.name, t.url, rgb(t.color), icon(host));
    }
    tile('small', 'Whiteboard', board ? 'hubboard:' : 'https://excalidraw.com', '60 180 120', pen);
  }
  // Names and URLs are set as text/attributes, never as HTML
  function tile(row, name, href, color, art) {
    const a = document.createElement('a');
    a.className = 'tile'; a.href = href; a.style.setProperty('--c', color);
    if (href.startsWith('https')) a.target = 'media';
    a.innerHTML = art + '<span></span>';
    const label = a.querySelector('span');
    label.textContent = name;
    a.onclick = () => {
      label.textContent = 'Opening \u2026';
      setTimeout(() => label.textContent = name, 2500);
    };
    $(row).append(a);
  }

  function line(t) {
    const d = document.createElement('div');
    d.className = 'line';
    d.innerHTML = `<input placeholder="Name"><input type="url" placeholder="https://..."><input type="color">
      <select><option value="big">Large</option><option value="small">Small</option></select>
      <button>Remove</button>`;
    const [name, url, color] = d.querySelectorAll('input');
    name.value = t.name; url.value = t.url; color.value = t.color;
    d.querySelector('select').value = t.row;
    d.querySelector('button').onclick = () => d.remove();
    $('list').append(d);
  }
  const fill = tiles => { $('list').textContent = ''; tiles.forEach(line); };
  $('gear').onclick = () => { fill(load()); $('settings').classList.add('on'); };
  $('add').onclick = () => line({ name: '', url: 'https://', color: '#7a5cff', row: 'small' });
  $('reset').onclick = () => fill(defaults);
  $('cancel').onclick = () => $('settings').classList.remove('on');
  $('save').onclick = () => {
    const tiles = [];
    for (const d of $('list').children) {
      const [name, url, color] = d.querySelectorAll('input');
      let ok = false;
      try { ok = new URL(url.value).protocol === 'https:'; } catch {}
      if (!name.value.trim() || !ok) { alert('Each tile needs a name and an https:// address.'); return; }
      tiles.push({ name: name.value.trim(), url: url.value, color: color.value,
                   row: d.querySelector('select').value });
    }
    try { localStorage.setItem('tiles', JSON.stringify(tiles)); }
    catch { alert('Settings could not be saved.'); return; }
    $('settings').classList.remove('on');
    render();
  };
  render();

  $('power').onclick = () => $('menu').classList.add('on');
  $('menu').onclick = e => {
    $('menu').classList.remove('on');
    if (e.target.dataset.go) location.href = e.target.dataset.go;
  };

  function tick() {
    const now = new Date(), h = now.getHours();
    const time = now.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' });
    $('time').textContent = $('big-time').textContent = time;
    const hello = h < 5 ? 'Good night' : h < 12 ? 'Good morning' : h < 18 ? 'Good afternoon' : 'Good evening';
    $('greet').textContent = hello + ' \u00B7 ' +
      now.toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long' });
  }
  tick(); setInterval(tick, 5000);

  // Ambient mode after 3 minutes without input; the clock moves to protect the display
  let idle;
  function wake() {
    clearTimeout(idle);
    idle = setTimeout(() => $('ambient').classList.add('on'), 180000);
  }
  setInterval(() => $('big-time').style.transform =
    `translate(${Math.random() * 40 - 20}vw, ${Math.random() * 40 - 20}vh)`, 30000);
  $('ambient').onclick = () => $('ambient').classList.remove('on');
  ['pointerdown', 'keydown', 'visibilitychange'].forEach(e => document.addEventListener(e, wake));
  wake();
</script>
</body>
</html>
'@

# Look for OpenBoard; without it the tile opens Excalidraw in the browser
function Find-Board([string[]]$Paths) {
    Get-ChildItem $Paths -Recurse -Filter 'OpenBoard.exe' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
}
$Global = "$env:ProgramFiles\OpenBoard*", "${env:ProgramFiles(x86)}\OpenBoard*"
$Board = Find-Board $Global
if (-not $Board) {
    # Installed for one user only: copy to "Program Files"
    $Local = Find-Board "$env:SystemDrive\Users\*\AppData\Local\Programs\OpenBoard*",
        "$env:SystemDrive\Users\*\AppData\Local\OpenBoard*", "$env:SystemDrive\OpenBoard*"
    if ($Local) {
        Write-Host "Found OpenBoard in $($Local.DirectoryName), copying to Program Files ..."
        Copy-Item $Local.DirectoryName "$env:ProgramFiles\OpenBoard" -Recurse -Force
        $Board = Find-Board $Global
    }
}
if ($Board) {
    # Start menu entry for all accounts
    $Lnk = (New-Object -ComObject WScript.Shell).CreateShortcut(
        "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\OpenBoard.lnk")
    $Lnk.TargetPath = $Board.FullName
    $Lnk.WorkingDirectory = $Board.DirectoryName
    $Lnk.Save()
    Write-Host "OpenBoard: $($Board.FullName)" -ForegroundColor Green
} else {
    Write-Warning 'OpenBoard.exe not found. The tile opens Excalidraw.'
}
$Html = $Html.Replace('__BOARD__', $(if ($Board) { 'true' } else { 'false' }))
Set-Content -Path "$Dir\index.html" -Value $Html -Encoding UTF8

# Custom protocols for the buttons (fixed commands, no parameters from the page)
function Register-Protocol([string]$Name, [string]$Command) {
    $Key = "HKLM:\SOFTWARE\Classes\$Name"
    New-Item "$Key\shell\open\command" -Force | Out-Null
    Set-ItemProperty $Key -Name '(default)' -Value "URL:$Name"
    Set-ItemProperty $Key -Name 'URL Protocol' -Value ''
    Set-ItemProperty "$Key\shell\open\command" -Name '(default)' -Value $Command
}
Register-Protocol 'hubshutdown' "`"$env:SystemRoot\System32\shutdown.exe`" /s /t 0"

# Start OpenBoard through a helper: sets the working directory, prefers the user's own
# installation, brings the window to the front and logs errors
$BoardScript = @'
$log = "$env:LOCALAPPDATA\HubMedia-board.log"
try {
    $exe = $null
    foreach ($path in "$env:LOCALAPPDATA\Programs\OpenBoard*", "$env:LOCALAPPDATA\OpenBoard*",
                      "$env:ProgramFiles\OpenBoard*", "${env:ProgramFiles(x86)}\OpenBoard*") {
        $exe = Get-ChildItem $path -Recurse -Filter OpenBoard.exe -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($exe) { break }
    }
    if (-not $exe) { throw 'OpenBoard.exe not found' }
    "$(Get-Date) starting $($exe.FullName)" | Set-Content $log
    $p = Get-Process OpenBoard -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $p) { $p = Start-Process $exe.FullName -WorkingDirectory $exe.DirectoryName -PassThru }
    $ws = New-Object -ComObject WScript.Shell
    foreach ($try in 1..20) {
        Start-Sleep -Milliseconds 500
        if ($p.HasExited) { throw "OpenBoard exited with code $($p.ExitCode)" }
        if ($ws.AppActivate($p.Id)) { break }
    }
} catch { "$(Get-Date) $_" | Add-Content $log }
'@
Set-Content -Path "$Dir\board.ps1" -Value $BoardScript -Encoding UTF8
if ($Board) {
    Register-Protocol 'hubboard' "powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$Dir\board.ps1`""
}

Register-Protocol 'hubrestart' "`"$env:SystemRoot\System32\shutdown.exe`" /r /t 0"

# Keep Edge from prompting (local pages only)
$EdgeKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
if (-not (Test-Path $EdgeKey)) { New-Item $EdgeKey -Force | Out-Null }
$Current = (Get-ItemProperty $EdgeKey).AutoLaunchProtocolsFromOrigins
if (-not $Current -or $Current -like '*hubshutdown*') {
    $Json = '[{"protocol":"hubshutdown","allowed_origins":["file://*"]},{"protocol":"hubboard","allowed_origins":["file://*"]},{"protocol":"hubrestart","allowed_origins":["file://*"]}]'
    New-ItemProperty $EdgeKey -Name AutoLaunchProtocolsFromOrigins -Value $Json -PropertyType String -Force | Out-Null
}

# Floating home button (full screen has no tab bar)
$HomeScript = @'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$f = New-Object Windows.Forms.Form
$f.FormBorderStyle = 'None'; $f.TopMost = $true; $f.ShowInTaskbar = $false
$f.StartPosition = 'Manual'; $f.Opacity = 0.65
$f.Size = New-Object Drawing.Size(110, 110)
$a = [Windows.Forms.Screen]::PrimaryScreen.Bounds
$f.Location = New-Object Drawing.Point(20, ($a.Height - 130))
$b = New-Object Windows.Forms.Button
$b.Dock = 'Fill'; $b.FlatStyle = 'Flat'; $b.Text = [string][char]0x2302
$b.Font = New-Object Drawing.Font('Segoe UI Symbol', 28)
$b.BackColor = 'Black'; $b.ForeColor = 'White'
$b.Add_Click({
    $edge = Get-Process msedge -ErrorAction SilentlyContinue |
        Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
    if (-not $edge) { return }
    $ws = New-Object -ComObject WScript.Shell
    $null = $ws.AppActivate($edge.Id)
    Start-Sleep -Milliseconds 300
    $edge.Refresh()
    if ($edge.MainWindowTitle -notlike 'Media Hub*') { $ws.SendKeys('^w') }
})
$f.Controls.Add($b)
[Windows.Forms.Application]::Run($f)
'@
Set-Content -Path "$Dir\home.ps1" -Value $HomeScript -Encoding UTF8

# 3) Autostart for the Media account only
$Id        = "$env:COMPUTERNAME\$User"
$Url       = ([Uri]"$Dir\index.html").AbsoluteUri
$Action    = New-ScheduledTaskAction -Execute $Edge -Argument "--start-fullscreen --no-first-run --hide-crash-restore-bubble $Url"
$Trigger   = New-ScheduledTaskTrigger -AtLogOn -User $Id
$Principal = New-ScheduledTaskPrincipal -UserId $Id -LogonType Interactive
$Settings  = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) `
             -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskName $Task -Action $Action -Trigger $Trigger `
    -Principal $Principal -Settings $Settings -Force | Out-Null

$HomeAction = New-ScheduledTaskAction -Execute 'powershell.exe' `
    -Argument "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$Dir\home.ps1`""
Register-ScheduledTask -TaskName 'HubMediaHome' -Action $HomeAction -Trigger $Trigger `
    -Principal $Principal -Settings $Settings -Force | Out-Null

# Show Edge policies and allow the media services
foreach ($Name in 'URLBlocklist', 'URLAllowlist') {
    $Key = Get-Item "HKLM:\SOFTWARE\Policies\Microsoft\Edge\$Name" -ErrorAction SilentlyContinue
    $Values = if ($Key) { $Key.Property | ForEach-Object { $Key.GetValue($_) } }
    Write-Host "Edge $Name (before): $($Values -join ', ')"
}
if (-not (Test-Path $AllowKey)) { New-Item $AllowKey -Force | Out-Null }
$i = 900
foreach ($u in $AllowUrls) {
    New-ItemProperty $AllowKey -Name "$i" -Value $u -PropertyType String -Force | Out-Null
    $i++
}

# 4) Switch auto-logon (deliberately the last step)
Set-AutoLogon $User

Write-Host 'Media mode is set up. Please restart: Restart-Computer' -ForegroundColor Green
