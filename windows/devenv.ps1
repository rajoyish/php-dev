# ─────────────────────────────────────────────────────────────────────────────
# devenv for Windows — switch the local PHP stack between Laravel Herd and Flock
#
#   herd     Herd (nginx, php-cgi) + DBngin MySQL
#   flock    Flock daemon (web, php, mail, dumps) + Flock MySQL/MariaDB
#   toggle   switch to whichever one isn't active
#   status   show what's active, what's on the ports, and which php runs
#
# Only one stack can run at a time: both use ports 80/443, 2525 (mail) and 3306
# (MySQL). Both write their .test names to the hosts file. Projects live in
# $env:DEVENV_SITES (default ~\Herd), which is parked in both apps.
#
# This is the Windows counterpart of shell/devenv.zsh. Dot-source it; every
# path lives in $PD so tests can point them elsewhere.
# ─────────────────────────────────────────────────────────────────────────────

if (-not $env:DEVENV_SITES) { $env:DEVENV_SITES = Join-Path $env:USERPROFILE 'Herd' }
if (-not $env:DEVENV_STATE) { $env:DEVENV_STATE = Join-Path $env:USERPROFILE '.config\devenv\active' }

$PD = @{
  Root          = Split-Path $PSScriptRoot -Parent
  StateFile     = $env:DEVENV_STATE
  Sites         = $env:DEVENV_SITES
  # Herd installs for all users by default, or per user.
  HerdApp       = @((Join-Path $env:ProgramFiles 'Herd\Herd.exe'), (Join-Path $env:LOCALAPPDATA 'Programs\Herd\Herd.exe')) |
                    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1

  HerdHome      = Join-Path $env:USERPROFILE '.config\herd'
  HerdBin       = Join-Path $env:USERPROFILE '.config\herd\bin'
  HerdCli       = Join-Path $env:USERPROFILE '.config\herd\bin\herd.bat'
  HerdValet     = Join-Path $env:USERPROFILE '.config\herd\config\valet\config.json'
  HerdLogs      = Join-Path $env:USERPROFILE '.config\herd\Log'
  HerdApiPort   = 9001
  FlockApp      = Join-Path $env:LOCALAPPDATA 'Programs\Flock\FlockTray.exe'
  FlockHome     = Join-Path $env:APPDATA 'Flock'
  FlockBin      = Join-Path $env:APPDATA 'Flock\bin'
  FlockCli      = Join-Path $env:APPDATA 'Flock\bin\flock.exe'
  FlockApi      = 'http://127.0.0.1:53531'
  FlockTask     = 'Flock Daemon'
  DbnginHome    = Join-Path $env:LOCALAPPDATA 'com.tinyapp.DBngin'
  DbnginApp     = Join-Path $env:APPDATA 'DBngin\dbngin-go.exe'
  Hosts         = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
  UserEnvKey    = 'Environment'
  NoColor       = [bool]$env:NO_COLOR -or [Console]::IsOutputRedirected
}
if (-not $PD.HerdApp) { $PD.HerdApp = Join-Path $env:ProgramFiles 'Herd\Herd.exe' }
$PD.Version = (Get-Content -LiteralPath (Join-Path $PD.Root 'VERSION') -Raw -ErrorAction SilentlyContinue)
$PD.Version = if ($PD.Version) { $PD.Version.Trim() } else { 'unknown' }
$PD.Tagline = 'Switch local PHP stacks and run Laravel project commands'

# ── output ───────────────────────────────────────────────────────────────────

$PD.Colors = @{
  red = 31; green = 32; yellow = 33; blue = 34; cyan = 36; gray = 90
}

function Format-DeColor([string]$Color, [string]$Text) { "`e[$($PD.Colors[$Color])m$Text`e[39m" }
function Format-DeBold([string]$Text) { "`e[1m$Text`e[22m" }

# Print a line, dropping colour when piped or when NO_COLOR is set.
function Write-DeLine([string]$Text = '', [switch]$Err, [switch]$NoNewline) {
  if ($PD.NoColor) { $Text = $Text -replace "`e\[[0-9;]*m", '' }
  $w = if ($Err) { [Console]::Error } else { [Console]::Out }
  if ($NoNewline) { $w.Write($Text) } else { $w.WriteLine($Text) }
}

# Shorten the user's home directory to ~.
function Format-DePath([string]$Path) {
  if ($Path -and $Path.StartsWith($env:USERPROFILE, [StringComparison]::OrdinalIgnoreCase)) {
    return '~' + $Path.Substring($env:USERPROFILE.Length)
  }
  $Path
}

function Write-DeSay([string]$m)  { Write-DeLine "$($PD.I.wait)$m" }
function Write-DeOk([string]$m)   { Write-DeLine "$($PD.I.ok)$m" }
function Write-DeWarn([string]$m) { Write-DeLine "$($PD.I.warn)$m" }
function Write-DeErr([string]$m)  { Write-DeLine "$($PD.I.err)$m" -Err }

. (Join-Path $PSScriptRoot 'icons.ps1')
Import-DeIcons

function Get-DeActive {
  if (Test-Path -LiteralPath $PD.StateFile -PathType Leaf) {
    $v = Get-Content -LiteralPath $PD.StateFile -Raw -ErrorAction SilentlyContinue
    if ($v) { return $v.Trim() }
  }
  ''
}

function Set-DeActive([string]$Stack) {
  New-Item -ItemType Directory -Force -Path (Split-Path $PD.StateFile -Parent) | Out-Null
  Set-Content -LiteralPath $PD.StateFile -Value $Stack -Encoding utf8NoBOM
}

function Get-DeTitle([string]$s) { if ($s) { $s.Substring(0, 1).ToUpper() + $s.Substring(1) } else { '' } }

# ── ports and processes ──────────────────────────────────────────────────────

# PID listening on a TCP port (empty if none)
function Get-DePortPid([int]$Port) {
  $c = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($c) { $c.OwningProcess }
}

function Test-DeUnder([string]$Path, [string]$Dir) {
  $Path -and $Dir -and $Path.StartsWith($Dir.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)
}

# Which app a process belongs to, from its executable path.
function Get-DeProcessOwner($Process) {
  $path = $Process.Path
  $name = $Process.ProcessName
  if ((Test-DeUnder $path $PD.FlockHome) -or (Test-DeUnder $path (Split-Path $PD.FlockApp -Parent)) -or $name -in 'flockd', 'flock') { return 'Flock' }
  if (Test-DeUnder $path $PD.DbnginHome) { return 'DBngin' }
  if ((Test-DeUnder $path (Split-Path $PD.HerdApp -Parent)) -or (Test-DeUnder $path $PD.HerdHome) -or $name -in 'Herd', 'HerdHelper') { return 'Herd' }
  if ($Process.Id -eq 4) { return 'System (http.sys)' }
  $name
}

# "Flock (pid 123)", or "free"
function Get-DePortOwner([int]$Port) {
  $id = Get-DePortPid $Port
  if (-not $id) { return 'free' }
  $p = Get-Process -Id $id -ErrorAction SilentlyContinue
  if (-not $p) { return "pid $id" }
  "$(Get-DeProcessOwner $p) (pid $id)"
}

# Wait-DePort <port> <up|down> [seconds]. Shows a spinner in a terminal while it waits.
function Wait-DePort([int]$Port, [string]$Want, [int]$Seconds = 20) {
  $frames = '⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'.ToCharArray()
  $spin = -not [Console]::IsOutputRedirected
  for ($i = 0; $i -lt $Seconds * 4; $i++) {
    $pidNow = Get-DePortPid $Port
    if (($Want -eq 'up' -and $pidNow) -or ($Want -eq 'down' -and -not $pidNow)) {
      if ($spin -and $i) { [Console]::Out.Write("`r`e[K") }
      return $true
    }
    if ($spin) { [Console]::Out.Write("`r   $($frames[$i % 10]) waiting for :$Port to come $Want ($([math]::Floor($i / 4))s)") }
    Start-Sleep -Milliseconds 250
  }
  if ($spin) { [Console]::Out.Write("`r`e[K") }
  $false
}

# Wait-DePortFreeOf <port> <owner> [seconds]: true once <owner> no longer
# listens on the port (it may be free, or already the other stack's).
function Wait-DePortFreeOf([int]$Port, [string]$Owner, [int]$Seconds = 20) {
  for ($i = 0; $i -lt $Seconds * 4; $i++) {
    if ((Get-DePortOwner $Port) -notlike "$Owner*") { return $true }
    Start-Sleep -Milliseconds 250
  }
  $false
}

function Test-DeProcess([string]$Name) { [bool](Get-Process -Name $Name -ErrorAction SilentlyContinue) }

# Run a program on this console (not through the PowerShell pipeline, so it
# keeps the terminal and streams its output); returns its exit code.
function Invoke-DeNative([string]$File, [string[]]$Arguments) {
  $psi = [Diagnostics.ProcessStartInfo]::new($File)
  foreach ($a in $Arguments) { $psi.ArgumentList.Add($a) }
  $psi.UseShellExecute = $false
  $psi.WorkingDirectory = (Get-Location).ProviderPath
  try { $p = [Diagnostics.Process]::Start($psi) } catch { Write-DeErr "Could not start $File"; return 1 }
  $p.WaitForExit()
  $p.ExitCode
}

# Run a console program quietly; returns its exit code.
function Invoke-DeQuiet([string]$File, [string[]]$Arguments) {
  & $File @Arguments *> $null
  $LASTEXITCODE
}

function Read-DeJson([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
  try { Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json } catch { $null }
}

# ── PATH: put the active stack's bin directory first ─────────────────────────

function Get-DeStackBin([string]$Stack) {
  switch ($Stack) { 'herd' { $PD.HerdBin } 'flock' { $PD.FlockBin } default { '' } }
}

function Format-DePathEntry([string]$p) { [Environment]::ExpandEnvironmentVariables($p).TrimEnd('\').ToLowerInvariant() }

# Reorder a ;-separated PATH so the active stack's bin comes first. The other
# stack's bin stays (later), so its own CLI (flock, herd) keeps working.
function Get-DeOrderedPath([string]$PathValue, [string]$Stack) {
  $first = Get-DeStackBin $Stack
  if (-not $first) { return $PathValue }
  $other = Get-DeStackBin ($(if ($Stack -eq 'herd') { 'flock' } else { 'herd' }))
  $firstKey = Format-DePathEntry $first
  $otherKey = Format-DePathEntry $other
  $keep = @(); $sawOther = $false
  foreach ($p in ($PathValue -split ';')) {
    if (-not $p) { continue }
    $key = Format-DePathEntry $p
    if ($key -eq $firstKey) { continue }
    if ($key -eq $otherKey) { $sawOther = $true; continue }
    $keep += $p
  }
  $result = @($first)
  if ($sawOther) { $result += $other }
  ($result + $keep) -join ';'
}

# Tell running programs (Explorer, new terminals) that the environment changed.
function Send-DeSettingChange {
  if (-not ('PhpDev.Native' -as [type])) {
    Add-Type -Namespace PhpDev -Name Native -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
'@
  }
  $result = [UIntPtr]::Zero
  [PhpDev.Native]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'Environment', 2, 2000, [ref]$result) | Out-Null
}

# Put the stack's bin first in the User PATH (registry), keeping the value's type.
function Update-DeUserPath([string]$Stack) {
  $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($PD.UserEnvKey)
  try {
    $raw = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    $kind = if ($key.GetValueNames() -contains 'Path') { $key.GetValueKind('Path') } else { [Microsoft.Win32.RegistryValueKind]::ExpandString }
    $new = Get-DeOrderedPath $raw $Stack
    if ($new -eq $raw) { return $false }
    $key.SetValue('Path', $new, $kind)
  } finally { $key.Close() }
  if ($PD.UserEnvKey -eq 'Environment') { Send-DeSettingChange }
  $true
}

# Apply the stack to this process's PATH (and its children).
function Set-DeProcessPath([string]$Stack) {
  $env:Path = Get-DeOrderedPath $env:Path $Stack
}

# ── DBngin ───────────────────────────────────────────────────────────────────

# The DBngin MySQL instance (from DBngin's DBEngines.json), or $null
function Get-DeDbngin {
  $engines = Read-DeJson (Join-Path $PD.DbnginHome 'Data\DBEngines.json')
  $engine = @($engines) | Where-Object { $_.Type -in 'mysql', 'mariadb' } | Select-Object -First 1
  if (-not $engine) { return $null }
  $daemon = @('mysqld.exe', 'mariadbd.exe') | ForEach-Object { Join-Path $engine.BinPath "bin\$_" } |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
  [pscustomobject]@{
    Name        = $engine.Name
    Type        = $engine.Type
    Version     = $engine.Version
    Port        = [int]($engine.Port | ForEach-Object { if ($_) { $_ } else { 3306 } })
    DataDir     = $engine.DBPath
    LogDir      = $engine.LogPath
    BinPath     = $engine.BinPath
    Daemon      = $daemon
    NoBinLog    = [bool]$engine.DisableBinLog
    # DBngin downloads MySQL and initialises the data directory the first time it starts the instance.
    Ready       = [bool]($daemon -and $engine.DBPath -and (Test-Path -LiteralPath (Join-Path $engine.DBPath 'mysql')))
  }
}

function Start-DeDbngin {
  $db = Get-DeDbngin
  if (-not $db) { Write-DeWarn 'No DBngin MySQL instance found. Create one in DBngin.'; return $false }
  if (-not $db.Ready) {
    Write-DeWarn "Start '$($db.Name)' once in DBngin to finish setting it up"
    return $false
  }
  if (Get-DePortPid $db.Port) {
    $owner = Get-DePortOwner $db.Port
    if ($owner -like 'DBngin*') { return $true }
    Write-DeWarn "Port $($db.Port) is held by $owner"; return $false
  }
  $arguments = @("--datadir=`"$($db.DataDir)`"", "--port=$($db.Port)", "--log-error=`"$(Join-Path $db.LogDir 'mysql-error.log')`"")
  if ($db.NoBinLog) { $arguments += '--skip-log-bin' }
  Start-Process -FilePath $db.Daemon -ArgumentList $arguments -WindowStyle Hidden | Out-Null
  if (Wait-DePort $db.Port up 20) { return $true }
  Write-DeWarn "DBngin MySQL didn't start (see $(Format-DePath $db.LogDir))"
  $false
}

function Stop-DeDbngin {
  $db = Get-DeDbngin
  $port = if ($db) { $db.Port } else { 3306 }
  $id = Get-DePortPid $port
  if (-not $id) { return $true }
  $p = Get-Process -Id $id -ErrorAction SilentlyContinue
  if (-not $p -or (Get-DeProcessOwner $p) -ne 'DBngin') { return $true }
  # A clean shutdown first (DBngin's root has no password), then the process.
  $admin = Join-Path (Split-Path $p.Path -Parent) 'mysqladmin.exe'
  if (Test-Path -LiteralPath $admin) {
    Invoke-DeQuiet $admin @('-uroot', '-h127.0.0.1', "-P$port", '--connect-timeout=3', 'shutdown') | Out-Null
  }
  if (-not (Wait-DePort $port down 10)) {
    Stop-Process -Id $id -Force -ErrorAction SilentlyContinue
    return (Wait-DePort $port down 5)
  }
  $true
}

# ── Flock ────────────────────────────────────────────────────────────────────

# Name and port of Flock's MySQL-compatible service: mysql or mariadb
function Get-DeFlockDb {
  $config = Read-DeJson (Join-Path $PD.FlockHome 'config.json')
  foreach ($group in @($config.services, $config.services.extras)) {
    if (-not $group) { continue }
    foreach ($name in 'mysql', 'mariadb') {
      $svc = $group.$name
      if ($svc) { return [pscustomobject]@{ Name = $name; Port = [int]($svc.port | ForEach-Object { if ($_) { $_ } else { 3306 } }) } }
    }
  }
  [pscustomobject]@{ Name = 'mysql'; Port = 3306 }
}

# Invoke-DeFlockService <name> <start|stop>. Uses the daemon's API, whose
# address and token the running daemon writes to api.json.
function Invoke-DeFlockService([string]$Name, [string]$Action) {
  $api = Read-DeJson (Join-Path $PD.FlockHome 'api.json')
  if (-not $api -or -not $api.token) { return $false }
  $url = if ($api.url) { $api.url.TrimEnd('/') } else { $PD.FlockApi }
  try {
    Invoke-RestMethod -Method Post -Uri "$url/v1/services/$Name/$Action" -Headers @{ Authorization = "Bearer $($api.token)" } -TimeoutSec 30 | Out-Null
    $true
  } catch { $false }
}

function Test-DeFlockParked {
  $config = Read-DeJson (Join-Path $PD.FlockHome 'config.json')
  $want = Format-DePathEntry $PD.Sites
  [bool](@($config.parked) | Where-Object { $_ -and (Format-DePathEntry $_) -eq $want })
}

function Test-DeHerdParked {
  $config = Read-DeJson $PD.HerdValet
  $want = Format-DePathEntry $PD.Sites
  [bool](@($config.paths) | Where-Object { $_ -and (Format-DePathEntry $_) -eq $want })
}

# ── stop / start each stack ──────────────────────────────────────────────────

function Stop-DeFlock {
  Write-DeSay 'Stopping Flock…'
  # flock stop keeps the daemon and its services off (also at login) until flock start.
  if (Test-Path -LiteralPath $PD.FlockCli) { Invoke-DeQuiet $PD.FlockCli @('stop') | Out-Null }
  Stop-Process -Name FlockTray -ErrorAction SilentlyContinue
  if (-not (Wait-DePortFreeOf 80 Flock 15)) { Write-DeErr 'Port 80 still busy after stopping Flock'; return $false }
  Write-DeOk 'Flock stopped'
  $true
}

function Stop-DeHerd {
  Write-DeSay 'Stopping Herd…'
  if (Test-DeProcess Herd) {
    if (Test-Path -LiteralPath $PD.HerdCli) { Invoke-DeQuiet $PD.HerdCli @('stop') | Out-Null }
    Get-Process -Name Herd -ErrorAction SilentlyContinue | Stop-Process -ErrorAction SilentlyContinue
  }
  Stop-DeDbngin | Out-Null
  # Port 80 may already be Flock's (switching to the stack that is active).
  if (-not (Wait-DePortFreeOf 80 Herd 10)) {
    # Herd's nginx and php-cgi outlive the app when herd stop can't reach it.
    Get-Process -Name nginx, php-cgi -ErrorAction SilentlyContinue |
      Where-Object { (Get-DeProcessOwner $_) -eq 'Herd' } | Stop-Process -Force -ErrorAction SilentlyContinue
    if (-not (Wait-DePortFreeOf 80 Herd 5)) { Write-DeErr 'Port 80 still busy after stopping Herd'; return $false }
  }
  if (-not (Wait-DePortFreeOf 3306 DBngin 10)) { Write-DeWarn 'Port 3306 still busy (DBngin MySQL)' }
  Write-DeOk 'Herd + DBngin MySQL stopped'
  $true
}

# flock stop disables the "Flock Daemon" scheduled task, and flock start (1.3.0)
# runs it without enabling it again, so it fails with "the task is disabled".
# The task belongs to the user, so enabling it needs no elevation.
function Enable-DeFlockTask {
  $task = Get-ScheduledTask -TaskName $PD.FlockTask -ErrorAction SilentlyContinue
  if ($task -and $task.State -eq 'Disabled') {
    $task | Enable-ScheduledTask -ErrorAction SilentlyContinue | Out-Null
  }
}

function Start-DeFlock {
  Write-DeSay 'Starting Flock…'
  Enable-DeFlockTask
  $out = & $PD.FlockCli start 2>&1 | ForEach-Object { "$_" }
  if ($LASTEXITCODE -ne 0) {
    $why = ($out | Where-Object { $_ -match '\S' } | Select-Object -Last 1)
    Write-DeErr "flock start failed$(if ($why) { ": $($why -replace '^Error:\s*', '')" })"
    return $false
  }
  if (Test-Path -LiteralPath $PD.FlockApp) { Start-Process -FilePath $PD.FlockApp | Out-Null }
  if (-not (Wait-DePort 80 up 30)) { Write-DeErr "Flock didn't come up (see: flock logs daemon)"; return $false }

  $db = Get-DeFlockDb
  Write-DeSay "Starting Flock $(if ($db.Name -eq 'mariadb') { 'MariaDB' } else { 'MySQL' })…"
  if ((Get-DePortPid $db.Port) -or (Invoke-DeFlockService $db.Name start)) {
    if (Wait-DePort $db.Port up 30) { Write-DeOk "Flock MySQL on :$($db.Port)" }
    else { Write-DeWarn "Flock MySQL didn't start (try: flock services)" }
  } elseif (Wait-DePort $db.Port up 30) {
    Write-DeOk "Flock MySQL on :$($db.Port)"
  } else {
    Write-DeWarn "Flock MySQL didn't start (try: flock services)"
  }

  if ((Test-Path -LiteralPath $PD.Sites -PathType Container) -and -not (Test-DeFlockParked)) {
    if ((Invoke-DeQuiet $PD.FlockCli @('park', $PD.Sites)) -eq 0) { Write-DeOk "Parked $(Format-DePath $PD.Sites) in Flock" }
  }
  Write-DeOk 'Flock running'
  $true
}

function Start-DeHerd {
  # Launch Herd first: the app takes longest, so it boots while MySQL starts.
  Write-DeSay 'Starting Herd and DBngin MySQL…'
  Start-Process -FilePath $PD.HerdApp | Out-Null
  if (Start-DeDbngin) { Write-DeOk 'DBngin MySQL on :3306' }

  if (-not (Wait-DePort $PD.HerdApiPort up 40)) { Write-DeErr "Herd app didn't come up"; return $false }
  Invoke-DeQuiet $PD.HerdCli @('start') | Out-Null
  if (-not (Wait-DePort 80 up 20)) { Write-DeWarn "Herd nginx isn't listening on :80 yet" }

  if ((Test-Path -LiteralPath $PD.Sites -PathType Container) -and -not (Test-DeHerdParked)) {
    if ((Invoke-DeQuiet $PD.HerdCli @('park', $PD.Sites)) -eq 0) { Write-DeOk "Parked $(Format-DePath $PD.Sites) in Herd" }
  }
  Write-DeOk 'Herd running'
  $true
}

# ── status ───────────────────────────────────────────────────────────────────

# State of something that should belong to <expected>: ok, warn (someone else) or off (free)
function Get-DeOwned([string]$Value, [string]$Expected) {
  if ($Value -in 'free', 'none') { return 'off' }
  if ($Expected -and $Value.StartsWith($Expected, [StringComparison]::OrdinalIgnoreCase)) { return 'ok' }
  'warn'
}

function Get-DeDot([string]$State) {
  if ($State -in 'ok', 'warn', 'bad') { $PD.I["dot_$State"] } else { $PD.I.dot_off }
}

# Row spacing: a blank line between the rows of a group, none before the first.
function Start-DeGroup { $PD.Gap = $false }
function Write-DeGap { if ($PD.Gap) { Write-DeLine '' }; $PD.Gap = $true }

function Write-DeRow([string]$Icon, [string]$Label, [string]$State, [string]$Value, [string]$Hint) {
  Write-DeGap
  $h = if ($Hint) { '  ' + (Format-DeColor gray $Hint) } else { '' }
  Write-DeLine "  $Icon$($Label.PadRight(10))$(Get-DeDot $State)$Value$h"
}

# The .test host name a stack gives a site directory. Flock turns dots into dashes.
function Get-DeSiteHost([string]$Name, [string]$Stack) {
  $n = $Name.ToLowerInvariant()
  if ($Stack -eq 'flock') { $n = $n.Replace('.', '-') }
  "$n.test"
}

# Host names in the hosts file that point at this machine
function Get-DeHostsEntries {
  $names = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  if (Test-Path -LiteralPath $PD.Hosts) {
    foreach ($line in Get-Content -LiteralPath $PD.Hosts -ErrorAction SilentlyContinue) {
      $line = ($line -replace '#.*$', '').Trim()
      $parts = $line -split '\s+'
      if ($parts.Count -ge 2 -and $parts[0] -in '127.0.0.1', '::1') { $parts[1..($parts.Count - 1)] | ForEach-Object { [void]$names.Add($_) } }
    }
  }
  , $names
}

# Host names the stack should have registered in the hosts file
function Get-DeExpectedHosts([string]$Stack) {
  if ($Stack -eq 'flock') {
    $list = Join-Path $PD.FlockHome 'hosts.txt'
    if (Test-Path -LiteralPath $list) { return @(Get-Content -LiteralPath $list | Where-Object { $_.Trim() } | ForEach-Object { $_.Trim() }) }
  }
  if (-not (Test-Path -LiteralPath $PD.Sites -PathType Container)) { return @() }
  @(Get-ChildItem -LiteralPath $PD.Sites -Directory -ErrorAction SilentlyContinue | ForEach-Object { Get-DeSiteHost $_.Name $Stack })
}

# The command a name resolves to on PATH (an .exe, .bat or .cmd), or ''
function Get-DeCommandPath([string]$Name) {
  $c = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($c) { $c.Source } else { '' }
}

# Gathers the stack's health into $PD.Status:
#   Active, Checks (ordered names), State/Value/Hint (per check),
#   Issues (messages) and Fixes (php-dev arguments that repair each issue).
function Get-DeCollect {
  $active = Get-DeActive
  $s = @{
    Active = $active
    Checks = @('web', 'mail', 'mysql', 'dns', 'php', 'composer', 'sites')
    State = @{}; Value = @{}; Hint = @{}
    Issues = [System.Collections.Generic.List[string]]::new()
    Fixes = [System.Collections.Generic.List[string]]::new()
  }
  $stack = Get-DeTitle $active
  $db = ''; $bin = ''
  switch ($active) {
    'herd'  { $db = 'DBngin'; $bin = $PD.HerdBin }
    'flock' { $db = 'Flock'; $bin = $PD.FlockBin }
    default { $s.Issues.Add('No stack is selected'); $s.Fixes.Add('') }
  }

  foreach ($pair in @(@('web', 80), @('mail', 2525), @('mysql', 3306))) {
    $name = $pair[0]; $port = $pair[1]
    $v = Get-DePortOwner $port
    $s.Value[$name] = $v; $s.Hint[$name] = ":$port"
    $s.State[$name] = Get-DeOwned $v $(if ($name -eq 'mysql') { $db } else { $stack })
  }
  # Mail is optional (Herd's mail needs Herd Pro); only a foreign owner is a problem.
  if ($s.State.mail -eq 'off') { $s.State.mail = 'ok'; $s.Value.mail = 'not running' }

  # Herd and Flock both write their .test names to the hosts file.
  $s.Hint.dns = Format-DePath $PD.Hosts
  if ($active) {
    $have = Get-DeHostsEntries
    $missing = @(Get-DeExpectedHosts $active | Where-Object { -not $have.Contains($_) })
    if ($missing.Count) {
      $s.State.dns = 'warn'
      $s.Value.dns = "$($missing.Count) site$(if ($missing.Count -ne 1) { 's' }) missing ($($missing[0])$(if ($missing.Count -gt 1) { ', …' }))"
    } else { $s.State.dns = 'ok'; $s.Value.dns = 'hosts file' }
  } else { $s.State.dns = 'off'; $s.Value.dns = 'none' }

  $v = Get-DeCommandPath php
  $s.Hint.php = Format-DePath $v
  $s.Value.php = if ($v) { (& $v -r 'echo PHP_VERSION;' 2>$null) -join '' } else { '' }
  $s.State.php = if ($bin -and $v -and (Format-DePathEntry (Split-Path $v -Parent)) -eq (Format-DePathEntry $bin)) { 'ok' } else { 'warn' }
  if (-not $v) { $s.State.php = 'bad'; $s.Value.php = 'not found' }

  $v = Get-DeCommandPath composer
  $s.Value.composer = if ($v) { Format-DePath $v } else { 'not found' }
  $s.State.composer = if ($bin -and $v -and (Format-DePathEntry (Split-Path $v -Parent)) -eq (Format-DePathEntry $bin)) { 'ok' } else { 'warn' }
  if (-not $v) { $s.State.composer = 'bad' }

  $s.Value.sites = Format-DePath $PD.Sites
  if (Test-Path -LiteralPath $PD.Sites -PathType Container) { $s.State.sites = 'ok' }
  else { $s.State.sites = 'bad'; $s.Hint.sites = 'not found' }

  $PD.Status = $s
  if (-not $active) { return }
  if ($s.State.web -ne 'ok') { $s.Issues.Add("Port :80 isn't served by $stack ($($s.Value.web))"); $s.Fixes.Add($active) }
  # When the web stack is wrong, its mail port is too; one switch fixes both.
  if ($s.State.mail -ne 'ok' -and $s.State.web -eq 'ok') { $s.Issues.Add("Port :2525 is held by $($s.Value.mail)"); $s.Fixes.Add($active) }
  if ($s.State.mysql -ne 'ok') {
    $s.Issues.Add("MySQL on :3306 isn't $db ($($s.Value.mysql))"); $s.Fixes.Add("mysql $(if ($active -eq 'herd') { 'dbngin' } else { 'flock' })")
  }
  if ($s.State.dns -ne 'ok') { $s.Issues.Add("The hosts file lacks $stack's .test names: $($s.Value.dns)"); $s.Fixes.Add($active) }
  if ($s.State.php -ne 'ok' -or $s.State.composer -ne 'ok') {
    $s.Issues.Add("php or composer doesn't come from $stack's bin directory"); $s.Fixes.Add('path')
  }
  if ($s.State.sites -ne 'ok') {
    $s.Issues.Add("$(Format-DePath $PD.Sites) isn't available — create it or set DEVENV_SITES"); $s.Fixes.Add('')
  }
}

# Describe a fix as the command a person would type.
function Get-DeFixText([string]$Fix) {
  switch ($Fix) {
    '' { '' }
    'path' { 'open a new terminal (or run: php-dev doctor --fix)' }
    default { "php-dev $Fix" }
  }
}

function Get-DeStatusJson {
  $s = $PD.Status
  $checks = [ordered]@{}
  foreach ($n in $s.Checks) { $checks[$n] = [ordered]@{ state = $s.State[$n]; value = [string]$s.Value[$n]; detail = [string]$s.Hint[$n] } }
  $issues = @(for ($i = 0; $i -lt $s.Issues.Count; $i++) { [ordered]@{ message = $s.Issues[$i]; fix = (Get-DeFixText $s.Fixes[$i]) } })
  [ordered]@{ stack = $s.Active; healthy = ($s.Issues.Count -eq 0); checks = $checks; issues = $issues } |
    ConvertTo-Json -Depth 5 -Compress
}

# List issues with the command that fixes each
function Write-DeIssues {
  $s = $PD.Status
  for ($i = 0; $i -lt $s.Issues.Count; $i++) {
    $fix = Get-DeFixText $s.Fixes[$i]
    $fix = if ($fix) { '  ' + (Format-DeColor gray "→ $fix") } else { '' }
    Write-DeGap
    Write-DeLine "  $($PD.I.dot_warn)$($s.Issues[$i])$fix"
  }
}

function Invoke-DeStatus([string]$Option) {
  Get-DeCollect
  if ($Option -eq '--json') { [Console]::Out.WriteLine((Get-DeStatusJson)); return 0 }
  $s = $PD.Status
  $name = if ($s.Active) { Get-DeTitle $s.Active } else { 'none set' }
  Write-DeLine "$($PD.I.switch)$(Format-DeBold 'Active stack:') $name"
  Write-DeLine ''
  Start-DeGroup
  foreach ($n in $s.Checks) { Write-DeRow $PD.I[$n] $n $s.State[$n] $s.Value[$n] $s.Hint[$n] }
  if ($s.Issues.Count) {
    Write-DeLine ''
    Start-DeGroup
    Write-DeIssues
  }
  0
}

function Invoke-DeMysqlStatus {
  Start-DeGroup
  $owner = Get-DePortOwner 3306
  Write-DeRow $PD.I.mysql mysql (Get-DeOwned $owner ($owner -split ' ')[0]) $owner ':3306'
  0
}

# ── main command ─────────────────────────────────────────────────────────────

# Invoke-DeSwitch <herd|flock|toggle> [yes|ask|no]: the second argument says
# whether to copy the MySQL databases of the stack being left to the new one.
function Invoke-DeSwitch([string]$Target, [string]$Migrate = 'no') {
  $current = Get-DeActive
  if ($Target -eq 'toggle') { $Target = if ($current -eq 'herd') { 'flock' } else { 'herd' } }

  if ($Target -eq 'herd' -and -not ((Test-Path -LiteralPath $PD.HerdApp) -and (Test-Path -LiteralPath $PD.HerdCli))) {
    Write-DeErr 'Install and open Laravel Herd before switching to it.'
    return 1
  }
  if ($Target -eq 'flock' -and -not (Test-Path -LiteralPath $PD.FlockCli)) {
    Write-DeErr 'Install and open Flock before switching to it.'
    return 1
  }
  if (-not (Test-Path -LiteralPath $PD.Sites -PathType Container)) { Write-DeWarn "$(Format-DePath $PD.Sites) isn't available" }

  Write-DeLine "$($PD.I.switch)$(Format-DeBold "Switching to $(Get-DeTitle $Target)")"
  # Dump the databases while the old stack's MySQL still runs; import them once the new one is up.
  $copy = $null
  if ($Migrate -ne 'no' -and $current -in 'herd', 'flock' -and $current -ne $Target) {
    $copy = Start-DeMysqlCopy (Get-DeMysqlSideOf $current) $Migrate
  }
  if ($Target -eq 'herd') {
    if (-not (Stop-DeFlock)) { return 1 }
    if (-not (Start-DeHerd)) { return 1 }
  } else {
    if (-not (Stop-DeHerd)) { return 1 }
    if (-not (Start-DeFlock)) { return 1 }
  }
  $copyFailed = if ($copy) { Complete-DeMysqlCopy $copy } else { 0 }

  Set-DeActive $Target
  if (Update-DeUserPath $Target) { Write-DeOk "User PATH now puts $(Get-DeTitle $Target)'s PHP first" }
  Set-DeProcessPath $Target
  Write-DeLine ''
  $code = Invoke-DeStatus
  if ($copyFailed) { 1 } else { $code }
}

# Give port 3306 to DBngin or Flock's MySQL. True when it is up.
function Set-DeMysql([string]$Side) {
  if ($Side -eq 'dbngin') {
    $db = Get-DeFlockDb
    if ((Get-DePortOwner $db.Port) -like 'Flock*' -and -not (Invoke-DeFlockService $db.Name stop)) {
      Write-DeWarn "Couldn't stop Flock's $($db.Name); stop it in the Flock app"
    }
    Wait-DePortFreeOf 3306 Flock 10 | Out-Null
    if (-not (Start-DeDbngin)) { return $false }
  } else {
    Stop-DeDbngin | Out-Null
    $db = Get-DeFlockDb
    if (-not (Invoke-DeFlockService $db.Name start)) {
      Write-DeWarn "Couldn't start Flock's $($db.Name); is Flock running?"
      return $false
    }
  }
  Wait-DePort 3306 up 30
}

# MySQL-only switch, without touching the web stack
function Invoke-DeSwitchMysql([string]$Action) {
  if ($Action -notin 'dbngin', 'flock') { $Action = if ((Get-DePortOwner 3306) -like 'DBngin*') { 'flock' } else { 'dbngin' } }
  Set-DeMysql $Action | Out-Null
  Invoke-DeMysqlStatus
}

. (Join-Path $PSScriptRoot 'tools.ps1')
. (Join-Path $PSScriptRoot 'mysql.ps1')

# First run: record whichever stack is actually serving right now.
if (-not (Test-Path -LiteralPath $PD.StateFile) -and -not $env:PHP_DEV_NO_DETECT) {
  if ((Get-DePortOwner 80) -like 'Herd*') { Set-DeActive herd } else { Set-DeActive flock }
}
