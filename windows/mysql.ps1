# ─────────────────────────────────────────────────────────────────────────────
# Copy MySQL databases between DBngin (the Herd stack) and Flock's MySQL or
# MariaDB. Dot-sourced by devenv.ps1; the counterpart of shell/mysql.zsh.
#
# Both servers use port 3306, so they never run together: a copy dumps every
# database from the server that is up, swaps the servers, then imports the
# dumps. A database the target already has is replaced, after its old copy is
# saved; when an import fails, the saved copy is put back. Dumps and saved
# copies stay in ~\.config\devenv\mysql-copies\<time>-<from>-to-<to>\.
# ─────────────────────────────────────────────────────────────────────────────

$PD.SystemDatabases = 'information_schema', 'mysql', 'performance_schema', 'sys'
$PD.KeepCopies = 10

# The side of a stack: herd → dbngin, flock → flock
function Get-DeMysqlSideOf([string]$Stack) { if ($Stack -eq 'herd') { 'dbngin' } else { 'flock' } }
function Get-DeOtherSide([string]$Side) { if ($Side -eq 'dbngin') { 'flock' } else { 'dbngin' } }

# A MySQL server php-dev can copy from or to:
#   Side, Label, Kind (mysql|mariadb), Port, Owner (as Get-DePortOwner names it), Dump, Client
function Get-DeMysqlServer([string]$Side) {
  if ($Side -eq 'dbngin') {
    $db = Get-DeDbngin
    if (-not $db) { return $null }
    $bin = Join-Path $db.BinPath 'bin'
    $kind = if ($db.Type -eq 'mariadb') { 'mariadb' } else { 'mysql' }
    $label = "DBngin $(if ($kind -eq 'mariadb') { 'MariaDB' } else { 'MySQL' })"
    $owner = 'DBngin'
  } else {
    $db = Get-DeFlockDb
    $bin = Get-DeNewest (Join-Path $PD.FlockHome "services\$($db.Name)\*\bin")
    $kind = $db.Name
    $label = "Flock $(if ($kind -eq 'mariadb') { 'MariaDB' } else { 'MySQL' })"
    $owner = 'Flock'
  }
  $pick = { param($names) foreach ($n in $names) { if ($bin -and (Test-Path -LiteralPath (Join-Path $bin $n))) { return (Join-Path $bin $n) } }; '' }
  [pscustomobject]@{
    Side   = $Side
    Label  = $label
    Kind   = $kind
    Port   = [int]$db.Port
    Owner  = $owner
    Dump   = & $pick @('mariadb-dump.exe', 'mysqldump.exe')
    Client = & $pick @('mariadb.exe', 'mysql.exe')
  }
}

function Test-DeMysqlUp($Server) { (Get-DePortOwner $Server.Port) -like "$($Server.Owner)*" }

function Get-DeMysqlArgs($Server) { @('--user=root', '--host=127.0.0.1', "--port=$($Server.Port)") }

# Run SQL on a server; returns its rows (tab-separated, no header; an empty
# array when there are none), or $null on error.
function Invoke-DeSql($Server, [string]$Sql) {
  $out = & $Server.Client @(Get-DeMysqlArgs $Server) '--batch' '--skip-column-names' '--execute' $Sql 2>&1
  if ($LASTEXITCODE -ne 0) { $PD.SqlError = ($out | Select-Object -Last 1) -as [string]; return $null }
  , @($out | ForEach-Object { [string]$_ })
}

function Format-DeName([string]$Name) { '`' + $Name.Replace('`', '``') + '`' }

# The databases worth copying: everything but the system schemas, and an empty `test`.
function Get-DeUserDatabases($Server) {
  $rows = Invoke-DeSql $Server @"
SELECT s.schema_name, COUNT(t.table_name) FROM information_schema.schemata s
LEFT JOIN information_schema.tables t ON t.table_schema = s.schema_name GROUP BY s.schema_name ORDER BY s.schema_name
"@
  if ($null -eq $rows) { return $null }
  , @(foreach ($r in $rows) {
      $name, $tables = $r -split "`t"
      if ($name -in $PD.SystemDatabases) { continue }
      if ($name -eq 'test' -and [int]$tables -eq 0) { continue }
      $name
    })
}

# Make a dump from one kind of server load into the other. Rows of data are
# left alone; only DDL and version comments change.
function Convert-DeDumpLine([string]$Line, [string]$To) {
  if ($Line.StartsWith('INSERT INTO ')) { return $Line }
  if ($To -eq 'mariadb') {
    # MySQL 8+ collations MariaDB 10.x doesn't have
    if ($Line.Contains('0900')) {
      $Line = $Line -replace 'utf8mb4_0900_bin', 'utf8mb4_bin' -replace 'utf8mb4_(?:[a-z]+_)*0900_[a-z_]+', 'utf8mb4_unicode_ci'
    }
    # /*!80016 ... */ is MySQL-only syntax, but MariaDB (10xxxx) runs it because 80016 < its version.
    if ($Line.Contains('/*!')) { $Line = $Line -replace '/\*![89]\d{4}\s[^*]*(?:\*(?!/)[^*]*)*\*/ ?', '' }
  } else {
    # mariadb-dump's sandbox line stops the mysql client.
    if ($Line.StartsWith('/*M!999999')) { return $null }
    # /*!100616 ... */ means MariaDB 10.6.16+; MySQL reads five digits and runs the rest.
    if ($Line.Contains('/*!')) { $Line = $Line -replace '/\*!\d{6}\s[^*]*(?:\*(?!/)[^*]*)*\*/ ?', '' }
  }
  if ($Line.Trim() -eq ';') { return $null }
  $Line
}

function Convert-DeDump([string]$In, [string]$Out, [string]$To) {
  $utf8 = [Text.UTF8Encoding]::new($false)
  $reader = [IO.StreamReader]::new($In, $utf8)
  $writer = [IO.StreamWriter]::new($Out, $false, $utf8)
  $writer.NewLine = "`n"
  try {
    while ($null -ne ($line = $reader.ReadLine())) {
      $line = Convert-DeDumpLine $line $To
      if ($null -ne $line) { $writer.WriteLine($line) }
    }
  } finally { $reader.Dispose(); $writer.Dispose() }
}

# Run a MySQL tool with stdin from a file (or none); returns @{ Code; Error }.
function Invoke-DeMysqlTool([string]$File, [string[]]$Arguments, [string]$InputFile) {
  $psi = [Diagnostics.ProcessStartInfo]::new($File)
  foreach ($a in $Arguments) { $psi.ArgumentList.Add($a) }
  $psi.UseShellExecute = $false
  $psi.RedirectStandardError = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardInput = [bool]$InputFile
  try { $p = [Diagnostics.Process]::Start($psi) } catch { return @{ Code = 1; Error = "Could not start $File" } }
  $err = $p.StandardError.ReadToEndAsync()
  $null = $p.StandardOutput.ReadToEndAsync()
  if ($InputFile) {
    $in = [IO.File]::OpenRead($InputFile)
    try { $in.CopyTo($p.StandardInput.BaseStream) } catch { } finally { $in.Dispose(); $p.StandardInput.Close() }
  }
  $p.WaitForExit()
  $message = ($err.Result -split "`r?`n" | Where-Object { $_ -match '\S' -and $_ -notmatch 'Using a password|Deprecated program name' } | Select-Object -Last 1)
  @{ Code = $p.ExitCode; Error = [string]$message }
}

function Export-DeDatabase($Server, [string]$Name, [string]$File) {
  $arguments = @(Get-DeMysqlArgs $Server) + @('--single-transaction', '--routines', '--triggers', '--events', '--hex-blob',
    '--default-character-set=utf8mb4', '--no-tablespaces', "--result-file=$File", '--databases', $Name)
  if ($Server.Kind -eq 'mysql') { $arguments += '--set-gtid-purged=OFF' }
  Invoke-DeMysqlTool $Server.Dump $arguments
}

function Import-DeDatabase($Server, [string]$File) {
  Invoke-DeMysqlTool $Server.Client (@(Get-DeMysqlArgs $Server) + @('--default-character-set=utf8mb4', '--max-allowed-packet=1G')) $File
}

function Format-DeSize([long]$Bytes) {
  if ($Bytes -ge 1MB) { '{0:0.#} MB' -f ($Bytes / 1MB) } else { '{0:0} KB' -f [math]::Max(1, $Bytes / 1KB) }
}

function Get-DeCopiesDir { Join-Path (Split-Path $PD.StateFile -Parent) 'mysql-copies' }

# Keep the newest $PD.KeepCopies copy folders.
function Remove-DeOldCopies {
  $dir = Get-DeCopiesDir
  if (-not (Test-Path -LiteralPath $dir)) { return }
  Get-ChildItem -LiteralPath $dir -Directory | Sort-Object Name -Descending | Select-Object -Skip $PD.KeepCopies |
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}

# Bring a server up on its port if nothing holds it. True when it is up.
function Start-DeMysqlServer($Server) {
  if (Test-DeMysqlUp $Server) { return $true }
  if ((Get-DePortOwner $Server.Port) -ne 'free') { return $false }
  if ($Server.Side -eq 'dbngin') { return (Start-DeDbngin) }
  $db = Get-DeFlockDb
  (Invoke-DeFlockService $db.Name start) -and (Wait-DePort $Server.Port up 30)
}

# Step 1 of a copy, while the source server is up: decide what to copy and dump it.
#   $Mode: yes (copy), ask (confirm first; no answer means no copy)
#   $Only: database names to copy (default: all)
# Returns the plan (From, To, Names, Dir) for Complete-DeMysqlCopy, or $null.
function Start-DeMysqlCopy([string]$From, [string]$Mode = 'yes', [string[]]$Only = @()) {
  $source = Get-DeMysqlServer $From
  $target = Get-DeMysqlServer (Get-DeOtherSide $From)
  if (-not $source -or -not $source.Dump -or -not $source.Client) { Write-DeWarn "Can't copy databases: $(if ($source) { "$($source.Label)'s tools weren't found" } else { 'no DBngin MySQL instance' })"; return $null }
  if (-not $target -or -not $target.Client) { Write-DeWarn "Can't copy databases: $(if ($target) { "$($target.Label)'s tools weren't found" } else { 'no DBngin MySQL instance' })"; return $null }
  if (-not (Start-DeMysqlServer $source)) {
    Write-DeWarn "Can't copy databases: $($source.Label) isn't running (:$($source.Port) is $(Get-DePortOwner $source.Port))"
    return $null
  }
  $names = Get-DeUserDatabases $source
  if ($null -eq $names) { Write-DeWarn "Can't list $($source.Label)'s databases: $($PD.SqlError)"; return $null }
  if ($Only.Count) {
    $missing = @($Only | Where-Object { $_ -notin $names })
    if ($missing.Count) { Write-DeWarn "$($source.Label) has no database $($missing -join ', ')" }
    $names = @($names | Where-Object { $_ -in $Only })
  }
  if (-not $names.Count) { Write-DeSay "No databases to copy from $($source.Label)"; return $null }

  $list = "$($names.Count) database$(if ($names.Count -ne 1) { 's' }) ($($names -join ', '))"
  if ($Mode -eq 'ask') {
    if (-not (Get-Command Read-DeConfirm -ErrorAction SilentlyContinue)) { return $null }
    if (-not (Read-DeConfirm "Copy $list from $($source.Label) to $($target.Label)? Ones it has are replaced; old copies are saved." $true)) { return $null }
  }

  $dir = Join-Path (Get-DeCopiesDir) "$(Get-Date -Format 'yyyyMMdd-HHmmss')-$From-to-$($target.Side)"
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  Write-DeSay "Saving $list from $($source.Label)…"
  $saved = @()
  foreach ($n in $names) {
    $file = Join-Path $dir "$n.sql"
    $r = Export-DeDatabase $source $n $file
    if ($r.Code -eq 0) { $saved += $n }
    else { Write-DeErr "Couldn't dump $n`: $($r.Error)"; Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue }
  }
  if (-not $saved.Count) { return $null }
  [pscustomobject]@{ From = $From; To = $target.Side; Names = $saved; Dir = $dir; Failed = $names.Count - $saved.Count }
}

# Step 2, once the target server is up: import the dumps. Returns the number of failures.
function Complete-DeMysqlCopy($Plan) {
  $target = Get-DeMysqlServer $Plan.To
  $where = Format-DePath $Plan.Dir
  if (-not (Test-DeMysqlUp $target)) {
    Write-DeErr "Databases not copied: $($target.Label) isn't running. The dumps are in $where"
    return $Plan.Names.Count + $Plan.Failed
  }
  $existing = Get-DeUserDatabases $target
  if ($null -eq $existing) { Write-DeErr "Can't list $($target.Label)'s databases: $($PD.SqlError)"; return $Plan.Names.Count + $Plan.Failed }

  Write-DeSay "Copying into $($target.Label)…"
  $failed = $Plan.Failed
  $backupDir = Join-Path $Plan.Dir 'replaced'
  foreach ($n in $Plan.Names) {
    $dump = Join-Path $Plan.Dir "$n.sql"
    $ready = Join-Path $Plan.Dir "$n.$($target.Kind).sql"
    Convert-DeDump $dump $ready $target.Kind

    $backup = ''
    if ($n -in $existing) {
      New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
      $backup = Join-Path $backupDir "$n.sql"
      $r = Export-DeDatabase $target $n $backup
      if ($r.Code -ne 0) {
        Write-DeErr "Skipped $n`: couldn't save $($target.Label)'s copy first ($($r.Error))"
        $failed++; Remove-Item -LiteralPath $ready -ErrorAction SilentlyContinue; continue
      }
    }
    if ($backup -and $null -eq (Invoke-DeSql $target "DROP DATABASE $(Format-DeName $n)")) {
      Write-DeErr "Skipped $n`: couldn't replace it ($($PD.SqlError))"
      $failed++; Remove-Item -LiteralPath $ready -ErrorAction SilentlyContinue; continue
    }

    $r = Import-DeDatabase $target $ready
    Remove-Item -LiteralPath $ready -ErrorAction SilentlyContinue
    if ($r.Code -eq 0) {
      Write-DeOk "$n$(if ($backup) { ' replaced' } else { ' copied' }) ($(Format-DeSize (Get-Item -LiteralPath $dump).Length))"
      continue
    }
    $failed++
    Write-DeErr "Couldn't import $n`: $($r.Error)"
    Invoke-DeSql $target "DROP DATABASE IF EXISTS $(Format-DeName $n)" | Out-Null
    if ($backup) {
      if ((Import-DeDatabase $target $backup).Code -eq 0) { Write-DeWarn "Put $($target.Label)'s previous $n back" }
      else { Write-DeErr "Couldn't put the previous $n back; it is saved in $(Format-DePath $backup)" }
    }
  }
  if ($failed) { Write-DeWarn "$failed database$(if ($failed -ne 1) { 's' }) not copied. The dumps are in $where" }
  else { Write-DeOk "Databases copied to $($target.Label) (dumps and replaced copies: $where)" }
  Remove-DeOldCopies
  $failed
}

# php-dev mysql migrate <dbngin|flock> [database ...]: copy into one server from the
# other, then give port 3306 back to whichever server had it.
function Invoke-DeMysqlMigrate([string]$To, [string[]]$Only = @()) {
  if ($To -notin 'dbngin', 'flock') { Write-DeErr 'usage: php-dev mysql migrate <dbngin|flock> [database ...]'; return 2 }
  $from = Get-DeOtherSide $To
  $source = Get-DeMysqlServer $from
  $target = Get-DeMysqlServer $To
  if (-not $source -or -not $target) { Write-DeErr 'Create a MySQL instance in DBngin first.'; return 1 }
  $before = Get-DePortOwner 3306
  Write-DeLine "$($PD.I.mysql)$(Format-DeBold "Copying databases from $($source.Label) to $($target.Label)")"

  if (-not (Test-DeMysqlUp $source) -and -not (Set-DeMysql $from)) { Write-DeErr "$($source.Label) didn't start"; return 1 }
  $plan = Start-DeMysqlCopy $from 'yes' $Only
  $code = 1
  if ($plan) {
    if ((Test-DeMysqlUp $target) -or (Set-DeMysql $To)) { $code = [int]((Complete-DeMysqlCopy $plan) -gt 0) }
    else { Write-DeErr "$($target.Label) didn't start. The dumps are in $(Format-DePath $plan.Dir)" }
  } elseif ($Only.Count -eq 0) { $code = 0 }

  # Leave port 3306 to the server that had it.
  $now = Get-DePortOwner 3306
  if ($before -like 'DBngin*' -and $now -notlike 'DBngin*') { Set-DeMysql dbngin | Out-Null }
  elseif ($before -like 'Flock*' -and $now -notlike 'Flock*') { Set-DeMysql flock | Out-Null }
  $code
}
