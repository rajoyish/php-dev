# ─────────────────────────────────────────────────────────────────────────────
# php-dev tools for Windows: doctor, sites, open, logs and db.
# Dot-sourced by devenv.ps1; the counterpart of shell/tools.zsh.
# ─────────────────────────────────────────────────────────────────────────────

# ── doctor ───────────────────────────────────────────────────────────────────

# Write-DeCheck <state> <label> [detail]
function Write-DeCheck([string]$State, [string]$Label, [string]$Detail) {
  Write-DeGap
  $d = if ($Detail) { '  ' + (Format-DeColor gray (Format-DePath $Detail)) } else { '' }
  Write-DeLine "  $(Get-DeDot $State)$Label$d"
}

# The PowerShell profile php-dev install writes to
function Get-DeProfilePath {
  if ($env:PHP_DEV_PROFILE) { return $env:PHP_DEV_PROFILE }
  $documents = [Environment]::GetFolderPath('MyDocuments')
  Join-Path $documents 'PowerShell\profile.ps1'
}

function Get-DeScoopPrefix {
  $scoop = if ($env:SCOOP) { $env:SCOOP } else { Join-Path $env:USERPROFILE 'scoop' }
  $app = Join-Path $scoop 'apps\php-dev\current'
  if (Test-Path -LiteralPath $app) { $app } else { '' }
}

# Report tools, setup and stack health. With --fix, repair what can be repaired.
function Invoke-DeDoctor([string]$Option) {
  $fix = $false
  switch ($Option) {
    '--fix' { $fix = $true }
    '' { }
    default { Write-DeErr 'usage: php-dev doctor [--fix]'; return 2 }
  }

  Write-DeLine "$($PD.I.doctor)$(Format-DeBold 'php-dev doctor')  $(Format-DeColor gray $PD.Version)"
  Write-DeLine ''
  Write-DeLine "$($PD.I.apps)$(Format-DeBold 'Apps')"
  Write-DeLine ''
  Start-DeGroup
  if ((Test-Path -LiteralPath $PD.HerdApp) -and (Test-Path -LiteralPath $PD.HerdCli)) { Write-DeCheck ok 'Laravel Herd' $PD.HerdApp }
  else { Write-DeCheck off 'Laravel Herd is not installed' 'needed only for the Herd stack' }
  if (Test-Path -LiteralPath $PD.FlockCli) { Write-DeCheck ok 'Flock' $PD.FlockCli }
  else { Write-DeCheck off 'Flock is not installed' 'needed only for the Flock stack' }
  $dbngin = Get-DeDbngin
  if (-not $dbngin) { Write-DeCheck off 'No DBngin MySQL instance' 'create one in DBngin for the Herd stack' }
  elseif (-not $dbngin.Ready) { Write-DeCheck warn "DBngin '$($dbngin.Name)' isn't set up yet" 'start it once in DBngin' }
  else { Write-DeCheck ok "DBngin MySQL $($dbngin.Version)" $dbngin.DataDir }
  $client = Get-DeMysqlClient
  if ($client) { Write-DeCheck ok 'MySQL client' $client }
  else { Write-DeCheck warn 'No MySQL client found' 'php-dev db needs one: scoop install mysql' }

  Write-DeLine ''
  Write-DeLine "$($PD.I.setup)$(Format-DeBold 'Setup')"
  Write-DeLine ''
  Start-DeGroup
  $setupIssues = 0
  $scoopApp = Get-DeScoopPrefix
  if ($scoopApp) { Write-DeCheck ok 'Installed with Scoop' $scoopApp }
  else { Write-DeCheck off 'Not installed with Scoop' "running from $($PD.Root)" }
  $profilePath = Get-DeProfilePath
  if ((Test-Path -LiteralPath $profilePath) -and (Select-String -LiteralPath $profilePath -SimpleMatch '# >>> php-dev >>>' -Quiet)) {
    Write-DeCheck ok 'PowerShell is configured' $profilePath
  } else { Write-DeCheck warn 'PowerShell is not configured' 'run: php-dev install'; $setupIssues++ }
  switch (Get-DeActive) {
    { $_ -in 'herd', 'flock' } { Write-DeCheck ok 'Saved stack' $PD.StateFile }
    default { Write-DeCheck bad 'No valid saved stack' 'run: php-dev herd or php-dev flock'; $setupIssues++ }
  }
  $owner = Get-DePortOwner 443
  if ($owner -eq 'free') { Write-DeCheck warn 'Nothing is serving HTTPS on :443' }
  else { Write-DeCheck (Get-DeOwned $owner (Get-DeTitle (Get-DeActive))) 'HTTPS :443' $owner }

  Write-DeLine ''
  Write-DeLine "$($PD.I.stack)$(Format-DeBold 'Stack')"
  Write-DeLine ''
  Start-DeGroup
  Get-DeCollect
  $s = $PD.Status
  foreach ($n in $s.Checks) {
    if ($s.State[$n] -eq 'ok') { Write-DeCheck ok "$($PD.I[$n])$n" $s.Value[$n] }
  }
  Write-DeIssues

  Write-DeLine ''
  if (-not $s.Issues.Count -and -not $setupIssues) { Write-DeOk 'Everything looks good'; return 0 }
  if (-not $fix) {
    if ($s.Issues.Count) { Write-DeLine "Run $(Format-DeBold 'php-dev doctor --fix') to repair the stack." }
    return 1
  }
  Invoke-DeRepair
}

# Run the fixes Get-DeCollect found. A full stack switch covers everything else.
function Invoke-DeRepair {
  $s = $PD.Status
  $fixes = @($s.Fixes | Where-Object { $_ } | Select-Object -Unique)
  if (-not $fixes.Count) { Write-DeWarn 'Nothing here can be fixed automatically.'; return 1 }
  if ($fixes -contains 'herd' -or $fixes -contains 'flock') { return (Invoke-DeSwitch $s.Active) }
  $code = 0
  $mysql = $fixes | Where-Object { $_ -like 'mysql *' } | Select-Object -First 1
  if ($mysql) { $code = Invoke-DeSwitchMysql ($mysql -replace '^mysql ', '') }
  if ($fixes -contains 'path') {
    Update-DeUserPath $s.Active | Out-Null
    Set-DeProcessPath $s.Active
    Write-DeOk "User PATH now puts $(Get-DeTitle $s.Active)'s PHP first. Open a new terminal to use it."
  }
  $code
}

# ── sites ────────────────────────────────────────────────────────────────────

# Site directory name for a path under the sites directory (empty when it isn't in one)
function Get-DeSiteFor([string]$Dir) {
  $root = [IO.Path]::GetFullPath($PD.Sites).TrimEnd('\')
  $full = [IO.Path]::GetFullPath($Dir).TrimEnd('\')
  if (-not $full.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) { return '' }
  ($full.Substring($root.Length + 1) -split '\\')[0]
}

function Get-DeSiteIcon([string]$Dir) {
  if (Test-Path -LiteralPath (Join-Path $Dir 'artisan')) { return $PD.I.laravel }
  if (Test-Path -LiteralPath (Join-Path $Dir 'composer.json')) { return $PD.I.package }
  if (Test-Path -LiteralPath (Join-Path $Dir 'package.json')) { return $PD.I.node }
  $PD.I.dir
}

function Invoke-DeSites {
  if (-not (Test-Path -LiteralPath $PD.Sites -PathType Container)) { Write-DeErr "$(Format-DePath $PD.Sites) isn't available."; return 1 }
  $active = Get-DeActive
  $here = Get-DeSiteFor (Get-Location).ProviderPath
  $dirs = @(Get-ChildItem -LiteralPath $PD.Sites -Directory -ErrorAction SilentlyContinue | Sort-Object Name)
  Write-DeLine "$($PD.I.folder)$(Format-DeBold "Sites in $(Format-DePath $PD.Sites)")  $(Format-DeColor gray "($($dirs.Count))")"
  Write-DeLine ''
  Start-DeGroup
  foreach ($d in $dirs) {
    Write-DeGap
    $mark = if ($here -and $d.Name -eq $here) { '  ' + (Format-DeColor green '← here') } else { '' }
    Write-DeLine "  $(Get-DeSiteIcon $d.FullName)$($d.Name.ToLowerInvariant().PadRight(28)) $(Format-DeColor cyan "http://$(Get-DeSiteHost $d.Name $active)")$mark"
  }
  Write-DeLine ''
  Write-DeLine "  $($PD.I.laravel)$(Format-DeColor gray 'Laravel')  $($PD.I.package)$(Format-DeColor gray 'PHP')  $($PD.I.node)$(Format-DeColor gray 'Node')  $($PD.I.dir)$(Format-DeColor gray 'other')"
  0
}

# ── open ─────────────────────────────────────────────────────────────────────

function Get-DeSiteUrl([string]$HostName) {
  try {
    Invoke-WebRequest -Uri "https://$HostName" -Method Head -SkipCertificateCheck -TimeoutSec 2 -ErrorAction Stop | Out-Null
    return "https://$HostName"
  } catch {
    if ($_.Exception.Response) { return "https://$HostName" }
  }
  "http://$HostName"
}

function Invoke-DeOpen([string]$Name) {
  if (-not $Name) { $Name = Get-DeSiteFor (Get-Location).ProviderPath }
  if (-not $Name) { Write-DeErr "Run this inside $(Format-DePath $PD.Sites) or name a site: php-dev open <site>"; return 1 }
  $hostName = if ($Name -like '*.test') { $Name } else { Get-DeSiteHost $Name (Get-DeActive) }
  $url = Get-DeSiteUrl $hostName
  Write-DeLine "$($PD.I.open)Opening $url"
  Start-Process $url
  0
}

# ── logs ─────────────────────────────────────────────────────────────────────

function Get-DeLogDir {
  switch (Get-DeActive) { 'flock' { Join-Path $PD.FlockHome 'log' } 'herd' { $PD.HerdLogs } default { '' } }
}

# Names of the logs the active stack has
function Get-DeLogNames {
  $dir = Get-DeLogDir
  if (-not $dir -or -not (Test-Path -LiteralPath $dir)) { return @() }
  @(Get-ChildItem -LiteralPath $dir -Filter *.log -File | ForEach-Object { $_.BaseName })
}

# Invoke-DeLogs [name] [-f] [-n lines]
function Invoke-DeLogs([string[]]$Arguments) {
  $name = ''; $follow = $false; $lines = 50
  for ($i = 0; $i -lt $Arguments.Count; $i++) {
    switch -Regex ($Arguments[$i]) {
      '^(-f|--follow)$' { $follow = $true; break }
      '^(-n|--lines)$' {
        $i++
        if ($Arguments[$i] -notmatch '^\d+$') { Write-DeErr 'usage: php-dev logs [name] [-f] [-n lines]'; return 2 }
        $lines = [int]$Arguments[$i]; break
      }
      '^-' { Write-DeErr 'usage: php-dev logs [name] [-f] [-n lines]'; return 2 }
      default { $name = $Arguments[$i] }
    }
  }

  $names = Get-DeLogNames
  $active = Get-DeActive
  if (-not $name) {
    Write-DeLine "$($PD.I.logs)$(Format-DeBold "Logs for $(Get-DeTitle $active)")"
    Write-DeLine ''
    Write-DeLine ('  ' + ($names -join "`n`n  "))
    Write-DeLine ''
    Write-DeLine (Format-DeColor gray 'Show one with: php-dev logs <name> [-f]')
    return 0
  }
  if ($names -notcontains $name) { Write-DeErr "No log named '$name'. Available: $($names -join ', ')"; return 1 }

  if ($active -eq 'flock') {
    $arguments = @('logs', $name, '-n', "$lines")
    if ($follow) { $arguments += '-f' }
    return (Invoke-DeNative $PD.FlockCli $arguments)
  }
  $file = Join-Path (Get-DeLogDir) "$name.log"
  if ($follow) { Get-Content -LiteralPath $file -Tail $lines -Wait | Out-Host }
  else { Get-Content -LiteralPath $file -Tail $lines | Out-Host }
  0
}

# ── db ───────────────────────────────────────────────────────────────────────

function Get-DeNewest([string]$Pattern) {
  Get-ChildItem -Path $Pattern -ErrorAction SilentlyContinue |
    Sort-Object { [version]((($_.FullName -split '\\') | Where-Object { $_ -match '^\d+(\.\d+)+$' } | Select-Object -Last 1) ?? '0.0') } -Descending |
    Select-Object -First 1 -ExpandProperty FullName
}

function Get-DeMysqlClient {
  $c = Get-DeCommandPath mysql
  if (-not $c) { $c = Get-DeNewest (Join-Path $PD.FlockHome 'services\mysql\*\bin\mysql.exe') }
  if (-not $c) { $c = Get-DeNewest (Join-Path $PD.FlockHome 'services\mariadb\*\bin\mysql.exe') }
  if (-not $c) { $c = Get-DeNewest (Join-Path $PD.DbnginHome 'Binaries\mysql\*\bin\mysql.exe') }
  if (-not $c) { $c = Get-DeNewest (Join-Path $PD.DbnginHome 'Binaries\mariadb\*\bin\mysql.exe') }
  [string]$c
}

# Value of KEY in a .env file, without surrounding quotes or a trailing comment
function Get-DeEnvValue([string]$File, [string]$Key) {
  if (-not (Test-Path -LiteralPath $File)) { return '' }
  foreach ($line in Get-Content -LiteralPath $File) {
    if (-not $line.StartsWith("$Key=")) { continue }
    $v = $line.Substring($Key.Length + 1) -replace '\s+#.*$', ''
    return ($v -replace '^["'']', '' -replace '["'']$', '')
  }
  ''
}

# Open a MySQL shell on :3306, using the Laravel project's .env when it has MySQL settings.
function Invoke-DeDb([string]$Database) {
  $client = Get-DeMysqlClient
  if (-not $client) { Write-DeErr 'No MySQL client found. Install one with: scoop install mysql'; return 1 }

  $dbHost = '127.0.0.1'; $port = '3306'; $user = 'root'; $pass = ''; $db = $Database
  if ((Test-Path .env) -and (Get-DeEnvValue .env DB_CONNECTION) -in 'mysql', 'mariadb') {
    $v = Get-DeEnvValue .env DB_HOST; if ($v) { $dbHost = $v }
    $v = Get-DeEnvValue .env DB_PORT; if ($v) { $port = $v }
    $v = Get-DeEnvValue .env DB_USERNAME; if ($v) { $user = $v }
    $pass = Get-DeEnvValue .env DB_PASSWORD
    if (-not $db) { $db = Get-DeEnvValue .env DB_DATABASE }
  }
  if ($dbHost -eq 'localhost') { $dbHost = '127.0.0.1' }

  $target = "$user@${dbHost}:$port$(if ($db) { "/$db" })"
  Write-DeLine "$($PD.I.db)$target  $(Format-DeColor gray (Get-DePortOwner ([int]$port)))"
  $arguments = @('-h', $dbHost, '-P', $port, '-u', $user)
  if ($db) { $arguments += $db }
  $env:MYSQL_PWD = $pass
  try { Invoke-DeNative $client $arguments } finally { Remove-Item Env:MYSQL_PWD -ErrorAction SilentlyContinue }
}
