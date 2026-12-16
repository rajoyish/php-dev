# php-dev for Windows. Started by bin\php-dev.ps1 (or bin\php-dev.cmd) in its own
# PowerShell 7 process; the counterpart of bin/php-dev on macOS.

$ErrorActionPreference = 'Continue'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

$version = (Get-Content -LiteralPath (Join-Path (Split-Path $PSScriptRoot -Parent) 'VERSION') -Raw -ErrorAction SilentlyContinue)
$version = if ($version) { $version.Trim() } else { 'unknown' }

function Show-PhpDevHelp {
  [Console]::Out.Write("PHP DEV 🐘`nv$version`nSwitch local PHP stacks and run Laravel project commands`n`n")
  [Console]::Out.Write(@'
Usage: php-dev <command> [arguments]
       phpd <command> [arguments]     (short alias)

  menu                          Open the interactive menu
  install                       Configure php-dev in PowerShell

Stack commands
  status [--json]               Show stack, ports, DNS, PHP and Composer
  doctor [--fix]                Check apps, setup and stack; --fix repairs the stack
  herd | flock | toggle [--migrate|--no-migrate]
                                Switch the web and MySQL stack; --migrate copies
                                the databases too (a terminal asks by default)
  mysql [status|dbngin|flock|toggle]
                                Inspect or switch MySQL independently
  mysql migrate <dbngin|flock> [database ...]
                                Copy databases into DBngin or Flock MySQL
  logs [name] [-f] [-n lines]   List or show the active stack's service logs

Site commands
  sites                         List the sites in $env:DEVENV_SITES with their URLs
  open [site]                   Open a site (default: the current one) in the browser
  db [database]                 Open a MySQL shell (uses the project's .env)

Project commands
  php [args]                    Run PHP from the selected stack
  composer [args]               Run Composer from the selected stack
  artisan [args]                Run Artisan from a Laravel project directory
  serve | tinker | test [args]   Run the corresponding Artisan command
  dev [args]                    Run composer run dev

CLI settings
  icons [nerd|emoji]            Show or save php-dev's icon style (default: nerd)
  version                       Show php-dev's version (also --version, -V)

Run php-dev with no arguments to open the menu in an interactive terminal.

'@)
}

function Exit-PhpDevUsage([string]$Message) {
  [Console]::Error.WriteLine("php-dev: $Message. Run php-dev --help for usage.")
  exit 2
}

function Test-PhpDevInteractive { -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected -and $env:TERM -ne 'dumb' }

$argv = @($args | ForEach-Object { [string]$_ })
if ($argv.Count -eq 0) { $argv = @(if (Test-PhpDevInteractive) { 'menu' } else { 'help' }) }

$subcommand = $argv[0]
$rest = @($argv | Select-Object -Skip 1)
$commands = 'menu', 'install', 'status', 'doctor', 'herd', 'flock', 'toggle', 'mysql', 'logs', 'icons', 'sites', 'open', 'db',
  'php', 'composer', 'artisan', 'serve', 'tinker', 'test', 'dev'
if ($subcommand -in 'help', '-h', '--help') { Show-PhpDevHelp; exit 0 }
if ($subcommand -cin 'version', '--version', '-V') {
  if ($rest.Count) { Exit-PhpDevUsage "'$subcommand' takes no arguments" }
  [Console]::Out.WriteLine("php-dev $version"); exit 0
}
if ($subcommand -cnotin $commands) { Exit-PhpDevUsage "unknown command '$subcommand'" }

. (Join-Path $PSScriptRoot 'devenv.ps1')

# Run php or composer with the selected stack's bin directory first on PATH.
function Invoke-PhpDevTool([string]$Name, [string[]]$Arguments) {
  Set-DeProcessPath (Get-DeActive)
  $tool = Get-DeCommandPath $Name
  if (-not $tool) { Write-DeErr "$Name isn't installed for the selected stack."; return 127 }
  Invoke-DeNative $tool $Arguments
}

$code = switch ($subcommand) {
  'menu' {
    if ($rest.Count) { Exit-PhpDevUsage "'menu' takes no arguments" }
    if (-not (Test-PhpDevInteractive)) { Exit-PhpDevUsage 'menu needs an interactive terminal' }
    . (Join-Path $PSScriptRoot 'menu.ps1')
    Invoke-DeMenu
  }
  'install' {
    if ($rest.Count) { Exit-PhpDevUsage "'install' takes no arguments" }
    . (Join-Path $PSScriptRoot 'install.ps1')
    Install-DeProfile
  }
  'status' {
    if ($rest.Count -and -not ($rest.Count -eq 1 -and $rest[0] -eq '--json')) { Exit-PhpDevUsage "'status' takes only --json" }
    Invoke-DeStatus @rest
  }
  'doctor' {
    if ($rest.Count -and -not ($rest.Count -eq 1 -and $rest[0] -eq '--fix')) { Exit-PhpDevUsage "'doctor' takes only --fix" }
    Invoke-DeDoctor @rest
  }
  'sites' {
    if ($rest.Count) { Exit-PhpDevUsage "'sites' takes no arguments" }
    Invoke-DeSites
  }
  { $_ -in 'herd', 'flock', 'toggle' } {
    if ($rest.Count -gt 1 -or ($rest.Count -and $rest[0] -notin '--migrate', '--no-migrate')) {
      Exit-PhpDevUsage "'$subcommand' takes only --migrate or --no-migrate"
    }
    $migrate = switch ($rest) { '--migrate' { 'yes' } '--no-migrate' { 'no' } }
    if (-not $migrate) {
      # In a terminal, ask whether to copy the databases (with the menu's prompts).
      $migrate = if (Test-PhpDevInteractive) { 'ask' } else { 'no' }
      if ($migrate -eq 'ask') { . (Join-Path $PSScriptRoot 'menu.ps1') }
    }
    Invoke-DeSwitch $subcommand $migrate
  }
  { $_ -in 'open', 'db' } {
    if ($rest.Count -gt 1) { Exit-PhpDevUsage "'$subcommand' takes at most one argument" }
    if ($subcommand -eq 'open') { Invoke-DeOpen @rest } else { Invoke-DeDb @rest }
  }
  'logs' { Invoke-DeLogs $rest }
  'icons' {
    if ($rest.Count -gt 1) { Exit-PhpDevUsage "'icons' takes at most one argument" }
    Invoke-DeIcons @rest
  }
  'mysql' {
    $action = if ($rest.Count) { $rest[0] } else { 'status' }
    if ($action -eq 'migrate') {
      if ($rest.Count -lt 2 -or $rest[1] -notin 'dbngin', 'flock') { Exit-PhpDevUsage "'mysql migrate' needs dbngin or flock" }
      Invoke-DeMysqlMigrate $rest[1] @($rest | Select-Object -Skip 2)
      break
    }
    if ($rest.Count -gt 1) { Exit-PhpDevUsage 'mysql takes at most one argument' }
    switch ($action) {
      'status' { Invoke-DeMysqlStatus }
      { $_ -in 'dbngin', 'flock', 'toggle' } { Invoke-DeSwitchMysql $action }
      default { Exit-PhpDevUsage "unknown MySQL action '$action'" }
    }
  }
  { $_ -in 'php', 'composer' } { Invoke-PhpDevTool $subcommand $rest }
  'dev' { Invoke-PhpDevTool composer (@('run', 'dev') + $rest) }
  { $_ -in 'artisan', 'serve', 'tinker', 'test' } {
    if (-not (Test-Path -LiteralPath './artisan' -PathType Leaf)) {
      [Console]::Error.WriteLine('php-dev: run this command from a Laravel project directory containing artisan.')
      1
    } else {
      $arguments = if ($subcommand -eq 'artisan') { $rest } else { @($subcommand) + $rest }
      Invoke-PhpDevTool php (@('artisan') + $arguments)
    }
  }
}

$last = @($code) | Select-Object -Last 1
exit $(if ($last -is [int]) { $last } else { 0 })
