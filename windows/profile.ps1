# php-dev shell integration for PowerShell. php-dev install dot-sources this
# from your profile: . '<root>\windows\profile.ps1' '<bin directory>'
#
# - Puts php-dev's bin first on PATH, so php-dev and phpd work.
# - Puts the selected stack's PHP and Composer first on PATH, and follows a
#   switch made in another terminal at the next prompt.
# - Registers Tab completion for php-dev and phpd.
# - Adds the shortcuts use-herd, use-flock, devswitch, devstatus, use-dbngin
#   and use-flock-mysql.

param([string]$PhpDevBin)

$global:PhpDevShell = @{
  Root     = Split-Path $PSScriptRoot -Parent
  State    = $(if ($env:DEVENV_STATE) { $env:DEVENV_STATE } else { Join-Path $env:USERPROFILE '.config\devenv\active' })
  HerdBin  = Join-Path $env:USERPROFILE '.config\herd\bin'
  FlockBin = Join-Path $env:APPDATA 'Flock\bin'
  Applied  = ''
}
if (-not $PhpDevBin) { $PhpDevBin = Join-Path $global:PhpDevShell.Root 'bin' }

function global:Update-PhpDevPath([string]$Stack) {
  $s = $global:PhpDevShell
  if (-not $Stack -and (Test-Path -LiteralPath $s.State)) { $Stack = (Get-Content -LiteralPath $s.State -Raw).Trim() }
  if ($Stack -notin 'herd', 'flock') { return }
  $first, $other = if ($Stack -eq 'herd') { $s.HerdBin, $s.FlockBin } else { $s.FlockBin, $s.HerdBin }
  $norm = { param($p) $p.TrimEnd('\').ToLowerInvariant() }
  $keep = @(); $sawOther = $false
  foreach ($p in ($env:Path -split ';')) {
    if (-not $p) { continue }
    $key = & $norm $p
    if ($key -eq (& $norm $first)) { continue }
    if ($key -eq (& $norm $other)) { $sawOther = $true; continue }
    $keep += $p
  }
  $env:Path = ((@($first) + $(if ($sawOther) { @($other) } else { @() }) + $keep) -join ';')
  $s.Applied = $Stack
}

# php-dev's own bin directory first
$env:Path = (@($PhpDevBin) + @($env:Path -split ';' | Where-Object { $_ -and $_.TrimEnd('\') -ne $PhpDevBin.TrimEnd('\') })) -join ';'
Update-PhpDevPath

# Other open terminals follow a switch at their next prompt.
if (-not $global:PhpDevPreviousPrompt) {
  $global:PhpDevPreviousPrompt = $function:prompt
  function global:prompt {
    $s = $global:PhpDevShell
    if (Test-Path -LiteralPath $s.State) {
      $active = (Get-Content -LiteralPath $s.State -Raw -ErrorAction SilentlyContinue)
      if ($active -and $active.Trim() -ne $s.Applied) { Update-PhpDevPath $active.Trim() }
    }
    & $global:PhpDevPreviousPrompt
  }
}

# ── Tab completion ───────────────────────────────────────────────────────────

$global:PhpDevShell.Commands = [ordered]@{
  menu = 'Open the interactive menu'; install = 'Configure php-dev in PowerShell'
  status = 'Show stack, ports, DNS, PHP and Composer'; doctor = 'Check apps, setup and stack health'
  herd = 'Switch to Laravel Herd and DBngin MySQL'; flock = 'Switch to Flock and Flock MySQL'
  toggle = 'Switch to the stack that is not active'; mysql = 'Inspect or switch MySQL'
  icons = 'Show or save the icon style'; version = 'Show the php-dev version'; logs = "Show the active stack's service logs"
  sites = 'List the parked sites'; open = 'Open a site in the browser'; db = 'Open a MySQL shell'
  php = 'Run PHP from the selected stack'; composer = 'Run Composer from the selected stack'
  artisan = 'Run Artisan in this project'; serve = 'Run artisan serve'; tinker = 'Run artisan tinker'
  test = 'Run artisan test'; dev = 'Run composer run dev'; help = 'Show usage'
}

$global:PhpDevShell.Complete = {
  param($wordToComplete, $commandAst, $cursorPosition)
  $s = $global:PhpDevShell
  $words = @($commandAst.CommandElements | Select-Object -Skip 1 | ForEach-Object { $_.Extent.Text })
  $position = if ($wordToComplete) { $words.Count - 1 } else { $words.Count }
  $candidates = @()
  if ($position -le 0) {
    $candidates = foreach ($k in $s.Commands.Keys) { , @($k, $s.Commands[$k]) }
  } elseif ($position -eq 1) {
    $values = switch ($words[0]) {
      'status' { '--json' }
      'doctor' { '--fix' }
      'icons' { 'emoji', 'nerd' }
      'mysql' { 'status', 'dbngin', 'flock', 'toggle', 'migrate' }
      { $_ -in 'herd', 'flock', 'toggle' } { '--migrate', '--no-migrate' }
      'open' {
        $sites = if ($env:DEVENV_SITES) { $env:DEVENV_SITES } else { Join-Path $env:USERPROFILE 'Herd' }
        Get-ChildItem -LiteralPath $sites -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name.ToLowerInvariant() }
      }
      'logs' {
        $active = if (Test-Path -LiteralPath $s.State) { (Get-Content -LiteralPath $s.State -Raw).Trim() }
        $dir = switch ($active) { 'flock' { Join-Path $env:APPDATA 'Flock\log' } 'herd' { Join-Path $env:USERPROFILE '.config\herd\Log' } }
        if ($dir) { Get-ChildItem -LiteralPath $dir -Filter *.log -ErrorAction SilentlyContinue | ForEach-Object { $_.BaseName } }
        '-f', '-n'
      }
      'artisan' {
        if (Test-Path -LiteralPath artisan) { php artisan list --raw 2>$null | ForEach-Object { ($_ -split '\s+')[0] } }
      }
    }
    $candidates = foreach ($v in @($values)) { , @($v, $v) }
  } elseif ($position -eq 2 -and $words[0] -eq 'mysql' -and $words[1] -eq 'migrate') {
    $candidates = @(@('flock', 'copy DBngin databases into Flock MySQL'), @('dbngin', 'copy Flock MySQL databases into DBngin'))
  } elseif ($words[0] -eq 'logs') {
    $candidates = @(@('-f', 'keep printing new lines'), @('-n', 'number of lines'))
  }
  foreach ($c in $candidates) {
    if ($c[0] -like "$wordToComplete*") {
      [System.Management.Automation.CompletionResult]::new($c[0], $c[0], 'ParameterValue', $c[1])
    }
  }
}
Register-ArgumentCompleter -Native -CommandName php-dev, phpd, php-dev.ps1, phpd.ps1, php-dev.cmd, phpd.cmd -ScriptBlock $global:PhpDevShell.Complete

# ── shortcuts ────────────────────────────────────────────────────────────────

function global:use-herd { php-dev herd }
function global:use-flock { php-dev flock }
function global:devswitch { php-dev toggle }
function global:devstatus { php-dev status @args }
function global:use-dbngin { php-dev mysql dbngin }
function global:use-flock-mysql { php-dev mysql flock }
