# php-dev launcher for PowerShell (and the file Scoop shims). Runs php-dev in
# its own PowerShell 7 process, so it works from Windows PowerShell 5.1 too.
$pwsh = Get-Command pwsh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $pwsh) {
  [Console]::Error.WriteLine('php-dev needs PowerShell 7. Install it with: scoop install pwsh')
  exit 1
}
& $pwsh.Source -NoLogo -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot '..\windows\php-dev.ps1') @args
exit $LASTEXITCODE
