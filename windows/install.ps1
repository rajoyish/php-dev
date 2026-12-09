# php-dev install for Windows: add or update the managed block in the
# PowerShell profile. The counterpart of src/install-zsh.php.

# Where php-dev lives. Under Scoop, point at apps\php-dev\current so the
# block keeps working after scoop update.
function Get-DeInstallRoot {
  $root = $PD.Root
  if ($root -match '^(.*\\apps\\php-dev)\\[^\\]+$' -and (Test-Path -LiteralPath (Join-Path $Matches[1] 'current'))) {
    return (Join-Path $Matches[1] 'current')
  }
  $root
}

function ConvertTo-DeQuoted([string]$Path) {
  if ($Path -match "[`r`n]") { throw 'The installation path contains a line break.' }
  "'" + $Path.Replace("'", "''") + "'"
}

function Install-DeProfile {
  $profilePath = Get-DeProfilePath
  $start = '# >>> php-dev >>>'
  $end = '# <<< php-dev <<<'

  try {
    $item = Get-Item -LiteralPath $profilePath -ErrorAction SilentlyContinue
    if ($item -and $item.LinkType) { $profilePath = $item.ResolvedTarget }
    if ($item -and $item.PSIsContainer) { throw "$profilePath is not a regular file." }
    $exists = [bool]$item
    $original = if ($exists) { [IO.File]::ReadAllText($profilePath) } else { '' }

    $remaining = [System.Collections.Generic.List[string]]::new()
    $inBlock = $false
    foreach ($line in ($original -split "`r?`n")) {
      $marker = $line.Trim()
      if ($marker -eq $start -or $marker -eq $end) {
        if ($inBlock -eq ($marker -eq $start)) { throw "Unbalanced php-dev markers in $profilePath." }
        $inBlock = $marker -eq $start
      } elseif (-not $inBlock) { $remaining.Add($line) }
    }
    if ($inBlock) { throw "Unbalanced php-dev markers in $profilePath." }

    $root = Get-DeInstallRoot
    $script = ConvertTo-DeQuoted (Join-Path $root 'windows\profile.ps1')
    $bin = ConvertTo-DeQuoted (Join-Path $root 'bin')
    $nl = [Environment]::NewLine
    $contents = ($remaining -join $nl).TrimEnd("`r", "`n")
    $updated = $(if ($contents) { "$contents$nl$nl" } else { '' }) +
      "$start${nl}if (Test-Path -LiteralPath $script) {$nl  . $script $bin$nl}$nl$end$nl"

    if ($updated -eq $original) { Write-DeLine "PowerShell is already configured in $profilePath."; return 0 }

    $directory = Split-Path $profilePath -Parent
    New-Item -ItemType Directory -Force -Path $directory | Out-Null
    $temporary = Join-Path $directory ".php-dev-$([Guid]::NewGuid().ToString('n')).tmp"
    try {
      [IO.File]::WriteAllText($temporary, $updated, [Text.UTF8Encoding]::new($false))
      $now = if (Test-Path -LiteralPath $profilePath) { [IO.File]::ReadAllText($profilePath) } else { $null }
      if (($exists -and $now -ne $original) -or (-not $exists -and $null -ne $now)) {
        throw "$profilePath changed during installation. Run php-dev install again."
      }
      Move-Item -LiteralPath $temporary -Destination $profilePath -Force
    } finally {
      if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force }
    }
    Write-DeLine "Configured php-dev in $profilePath. Open a new PowerShell session to use it."
    0
  } catch {
    [Console]::Error.WriteLine("php-dev: $($_.Exception.Message)")
    1
  }
}
