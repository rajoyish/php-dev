# Tests for php-dev on Windows. Port owners, apps and paths are faked, so this
# runs anywhere with PowerShell 7 and doesn't touch the running stack.
# Usage: pwsh tests/run.ps1

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$root = Split-Path $PSScriptRoot -Parent
$tmp = Join-Path ([IO.Path]::GetTempPath()) "php-dev-tests-$([Guid]::NewGuid().ToString('n'))"
New-Item -ItemType Directory -Path $tmp | Out-Null
$script:passed = 0; $script:failed = 0

function Pass([string]$Name) { $script:passed++; Write-Host "✅ $Name" }
function Fail([string]$Name, [string]$Detail) {
  $script:failed++; Write-Host "❌ $Name"
  if ($Detail) { $Detail -split "`n" | ForEach-Object { Write-Host "     $_" } }
}
function Expect([string]$Name, [string]$Haystack, [string]$Needle) {
  if ($Haystack.Contains($Needle)) { Pass $Name } else { Fail $Name "expected to find: $Needle`nin: $Haystack" }
}
function Refute([string]$Name, [string]$Haystack, [string]$Needle) {
  if (-not $Haystack.Contains($Needle)) { Pass $Name } else { Fail $Name "did not expect: $Needle`nin: $Haystack" }
}

# Fake sites, bins, apps and data
foreach ($d in 'sites\blog', 'sites\Shop', 'sites\my.app', 'bin\herd', 'bin\flock', 'flock', 'herd', 'dbngin\Data', 'dbngin\Engines\mysql\one\mysql') {
  New-Item -ItemType Directory -Force -Path (Join-Path $tmp $d) | Out-Null
}
Set-Content (Join-Path $tmp 'sites\blog\artisan') ''
Set-Content (Join-Path $tmp 'sites\Shop\composer.json') '{}'
foreach ($stack in 'herd', 'flock') {
  foreach ($tool in 'php', 'composer') { Set-Content (Join-Path $tmp "bin\$stack\$tool.bat") "@echo 8.4.0" -Encoding ascii }
}
Set-Content (Join-Path $tmp 'flock\hosts.txt') "blog.test`nshop.test`nmy-app.test"
Set-Content (Join-Path $tmp 'flock\config.json') '{"services":{"extras":{"mariadb":{"version":"10.11","port":3306}}},"parked":["C:\\elsewhere"]}'
$engines = @(@{ Name = 'MySQL by DBngin'; Type = 'mysql'; Version = '9.7.1'; Port = '3307'; DBPath = (Join-Path $tmp 'dbngin\Engines\mysql\one'); LogPath = $tmp; BinPath = (Join-Path $tmp 'nowhere'); DisableBinLog = $true })
ConvertTo-Json -InputObject $engines | Set-Content (Join-Path $tmp 'dbngin\Data\DBEngines.json')

# A sandbox PowerShell with devenv loaded and ports faked.
# sandbox <stack> <web owner> <mysql owner> <hosts: herd|flock|none> <code> [-Env @{...}]
function Invoke-Sandbox([string]$Stack, [string]$Web, [string]$Mysql, [string]$HostsFor, [string]$Code, [hashtable]$Env = @{}, [string]$PathStack = $Stack) {
  $hostsFile = Join-Path $tmp 'hosts'
  $lines = @('# a comment', '127.0.0.1 localhost')
  switch ($HostsFor) {
    'herd' { $lines += '127.0.0.1 blog.test', '127.0.0.1 shop.test', '127.0.0.1 my.app.test  # Herd' }
    'flock' { $lines += '127.0.0.1 blog.test shop.test', '127.0.0.1 my-app.test' }
  }
  Set-Content $hostsFile $lines
  Set-Content (Join-Path $tmp 'active') $Stack
  $setup = @"
`$env:DEVENV_STATE = '$tmp\active'; `$env:DEVENV_SITES = '$tmp\sites'; `$env:NO_COLOR = '1'; `$env:PHP_DEV_NO_DETECT = '1'
`$env:Path = '$tmp\bin\$PathStack;' + `$env:SystemRoot + '\System32'
. '$root\windows\devenv.ps1'
`$PD.Hosts = '$hostsFile'; `$PD.FlockHome = '$tmp\flock'; `$PD.FlockBin = '$tmp\bin\flock'; `$PD.HerdBin = '$tmp\bin\herd'
`$PD.HerdApp = '$tmp\herd\Herd.exe'; `$PD.HerdCli = '$tmp\herd\herd.bat'; `$PD.FlockCli = '$tmp\flock\flock.exe'
`$PD.DbnginHome = '$tmp\dbngin'; `$PD.HerdValet = '$tmp\herd\valet.json'; `$PD.UserEnvKey = 'Software\php-dev-tests\Environment'
function Get-DePortOwner([int]`$Port) { switch (`$Port) { 80 { '$Web' } 2525 { '$Web' } 3306 { '$Mysql' } default { 'free' } } }
function Get-DePortPid([int]`$Port) { `$null }
"@
  $saved = @{}
  foreach ($k in $Env.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k); [Environment]::SetEnvironmentVariable($k, $Env[$k]) }
  try { (pwsh -NoProfile -NonInteractive -Command ($setup + "`n" + $Code) 2>&1) -join "`n" }
  finally { foreach ($k in $Env.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) } }
}

$emoji = @{ PHP_DEV_ICONS = 'emoji' }

# ── status ──
$out = Invoke-Sandbox flock 'Flock (pid 1)' 'Flock (pid 2)' flock 'Invoke-DeStatus | Out-Null' -Env $emoji
Expect 'status shows the active stack' $out 'Active stack: Flock'
Expect 'status shows the PHP icon and version' $out '🐘 php       🟢 8.4.0'
Refute 'healthy status lists no issues' $out '→'

$out = Invoke-Sandbox herd 'Flock (pid 1)' 'Flock (pid 2)' herd 'Invoke-DeStatus | Out-Null'
Expect 'web mismatch is flagged' $out "Port :80 isn't served by Herd"
Expect 'web mismatch suggests a switch' $out '→ php-dev herd'
Expect 'MySQL mismatch suggests DBngin' $out '→ php-dev mysql dbngin'

$out = Invoke-Sandbox flock 'Flock (pid 1)' free none 'Invoke-DeStatus | Out-Null'
Expect 'free MySQL is flagged' $out "MySQL on :3306 isn't Flock (free)"
Expect 'missing hosts entries are flagged' $out "The hosts file lacks Flock's .test names: 3 sites missing"

$out = Invoke-Sandbox flock 'Flock (pid 1)' 'Flock (pid 2)' herd 'Invoke-DeStatus | Out-Null'
Expect "Flock's dashed names are expected in hosts" $out '1 site missing (my-app.test)'

$out = Invoke-Sandbox herd 'Herd (pid 1)' 'DBngin (pid 2)' herd 'Invoke-DeStatus | Out-Null' -PathStack flock
Expect "PHP from the other stack's bin is flagged" $out "php or composer doesn't come from Herd's bin directory"

# ── json ──
$json = Invoke-Sandbox herd 'Flock (pid 1)' 'DBngin (pid 2)' herd 'Invoke-DeStatus --json | Out-Null'
try {
  $s = $json | ConvertFrom-Json
  if ($s.stack -eq 'herd' -and $s.healthy -eq $false -and $s.checks.mysql.state -eq 'ok' -and @($s.issues).Count -eq 1 -and $s.issues[0].fix -eq 'php-dev herd') {
    Pass 'status --json is valid and accurate'
  } else { Fail 'status --json is valid and accurate' $json }
} catch { Fail 'status --json is valid and accurate' $json }

# ── doctor ──
$out = Invoke-Sandbox herd 'Herd (pid 1)' 'DBngin (pid 2)' herd '$c = Invoke-DeDoctor; [Console]::Out.WriteLine("exit=$c")' -Env (@{ PHP_DEV_ICONS = 'emoji'; PHP_DEV_PROFILE = "$tmp\no-profile.ps1" })
Expect 'doctor reports app checks' $out '🧰 Apps'
Expect 'doctor fails without a PowerShell setup' $out 'PowerShell is not configured'
Expect "doctor sees DBngin's instance isn't set up" $out "DBngin 'MySQL by DBngin' isn't set up yet"
Expect 'doctor exits non-zero on problems' $out 'exit=1'
$out = Invoke-Sandbox herd 'Herd (pid 1)' 'DBngin (pid 2)' herd '$c = Invoke-DeDoctor --nope; [Console]::Out.WriteLine("exit=$c")'
Expect 'doctor rejects unknown options' $out 'exit=2'

# ── sites / open / db ──
$out = Invoke-Sandbox flock 'Flock (pid 1)' 'Flock (pid 2)' flock "Set-Location '$tmp\sites\blog'; Invoke-DeSites | Out-Null" -Env $emoji
Expect 'sites marks Laravel projects' $out '🐘 blog'
Expect 'sites lowercases site names' $out 'http://shop.test'
Expect 'sites marks the current site' $out '← here'
Expect 'sites use Flock''s dashed names on Flock' $out 'http://my-app.test'
$out = Invoke-Sandbox herd 'Herd (pid 1)' 'DBngin (pid 2)' herd 'Invoke-DeSites | Out-Null'
Expect 'sites keep dots on Herd' $out 'http://my.app.test'
$out = Invoke-Sandbox flock x x flock "Set-Location '$tmp\sites\blog\'; Get-DeSiteFor (Get-Location).ProviderPath"
Expect 'the current site comes from the directory' $out 'blog'
$out = Invoke-Sandbox flock x x flock "Set-Location '$tmp'; `$c = Invoke-DeOpen; [Console]::Out.WriteLine(`"exit=`$c`")"
Expect 'open needs a site outside the sites directory' $out 'exit=1'

Set-Content (Join-Path $tmp '.env') "DB_CONNECTION=mysql`nDB_DATABASE=`"shop`" # main`nDB_PASSWORD='s3cret'"
$out = Invoke-Sandbox flock x x flock "Set-Location '$tmp'; Get-DeEnvValue .env DB_DATABASE; Get-DeEnvValue .env DB_PASSWORD; Get-DeEnvValue .env MISSING"
Expect '.env values lose quotes and comments' $out "shop`ns3cret"

# ── apps ──
$out = Invoke-Sandbox flock x x flock '(Get-DeFlockDb).Name; $db = Get-DeDbngin; "$($db.Port) $($db.Ready)"'
Expect "Flock's MySQL service comes from its config" $out 'mariadb'
Expect "DBngin's instance comes from DBEngines.json" $out '3307 False'
$out = Invoke-Sandbox flock x x flock "`$PD.Sites = 'C:\elsewhere\'; Test-DeFlockParked"
Expect 'a parked directory is recognised' $out 'True'
$out = Invoke-Sandbox flock x x flock '$p = [pscustomobject]@{ Path = "$($PD.FlockHome)\bin\flockd.exe"; ProcessName = "flockd"; Id = 9 }; Get-DeProcessOwner $p; $p = [pscustomobject]@{ Path = "$($PD.DbnginHome)\Binaries\mysql\9\bin\mysqld.exe"; ProcessName = "mysqld"; Id = 9 }; Get-DeProcessOwner $p'
Expect 'port owners are named by app' $out "Flock`nDBngin"

# ── MySQL copies ──
$out = Invoke-Sandbox flock x x flock @'
$lines = @(
  'CREATE DATABASE /*!32312 IF NOT EXISTS*/ `a` /*!40100 DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci */ /*!80016 DEFAULT ENCRYPTION=''N'' */;'
  '  `slug` varchar(9) COLLATE utf8mb4_0900_bin, `t` varchar(9) COLLATE utf8mb4_de_pb_0900_as_cs,'
  'INSERT INTO `t` VALUES (''utf8mb4_0900_ai_ci /*!80016 x */'');'
  '/*!80000 SET @x = 1 */;'
)
foreach ($l in $lines) { "[$(Convert-DeDumpLine $l mariadb)]" }
'@
Expect 'MySQL 8+ collations become MariaDB ones' $out 'COLLATE utf8mb4_unicode_ci */ ;]'
Expect 'utf8mb4_0900_bin becomes utf8mb4_bin' $out '`slug` varchar(9) COLLATE utf8mb4_bin, `t` varchar(9) COLLATE utf8mb4_unicode_ci,'
Expect 'rows of data are left alone' $out "INSERT INTO ``t`` VALUES ('utf8mb4_0900_ai_ci /*!80016 x */');"
Expect 'a line left with only ; is dropped' $out '[]'
Refute 'MySQL-only version comments go for MariaDB' $out 'ENCRYPTION'

$out = Invoke-Sandbox flock x x flock @'
$lines = @(
  '/*M!999999\- enable the sandbox mode */ '
  '/*!40101 SET NAMES utf8mb4 */;'
  '/*!100616 SET @OLD_NOTE_VERBOSITY=@@NOTE_VERBOSITY, NOTE_VERBOSITY=0 */;'
)
foreach ($l in $lines) { $c = Convert-DeDumpLine $l mysql; if ($null -eq $c) { '<dropped>' } else { "[$c]" } }
'@
Expect "mariadb-dump's sandbox line is dropped for MySQL" $out "<dropped>`n[/*!40101 SET NAMES utf8mb4 */;]`n<dropped>"

$out = Invoke-Sandbox flock x x flock '"$(Get-DeMysqlSideOf herd) $(Get-DeMysqlSideOf flock) $(Get-DeOtherSide dbngin) $(Get-DeOtherSide flock)"; (Get-DeMysqlServer flock).Label; (Get-DeMysqlServer dbngin).Label'
Expect 'each stack has its MySQL side' $out 'dbngin flock flock dbngin'
Expect "copies name Flock's MySQL by its service" $out "Flock MariaDB`nDBngin MySQL"

# ── PATH ──
$out = Invoke-Sandbox flock x x flock '$PD.HerdBin = "C:\h"; $PD.FlockBin = "C:\f"; Get-DeOrderedPath "C:\a;C:\f\;C:\h;C:\b" herd; Get-DeOrderedPath "C:\a;C:\b" flock; Get-DeOrderedPath (Get-DeOrderedPath "C:\a;C:\h" flock) flock'
Expect "the active stack's bin goes first, the other stays" $out 'C:\h;C:\f;C:\a;C:\b'
Expect "a missing bin directory is added" $out 'C:\f;C:\a;C:\b'
Expect 'reordering is stable' $out 'C:\f;C:\h;C:\a'

$out = Invoke-Sandbox flock x x flock @'
$PD.HerdBin = 'C:\h'; $PD.FlockBin = 'C:\f'
$key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($PD.UserEnvKey)
$key.SetValue('Path', '%USERPROFILE%\tools;C:\f', [Microsoft.Win32.RegistryValueKind]::ExpandString); $key.Close()
Update-DeUserPath herd | Out-Null
$key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($PD.UserEnvKey)
$key.GetValue('Path', '', 'DoNotExpandEnvironmentNames'); $key.GetValueKind('Path'); $key.Close()
"changed=$(Update-DeUserPath herd)"
[Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree('Software\php-dev-tests')
'@
Expect 'the User PATH puts the stack first and keeps %variables%' $out 'C:\h;C:\f;%USERPROFILE%\tools'
Expect 'the User PATH keeps its value type' $out 'ExpandString'
Expect 'the User PATH is left alone when it is right' $out 'changed=False'

# ── icons ──
$out = Invoke-Sandbox flock 'Flock (pid 1)' 'Flock (pid 2)' flock 'Invoke-DeStatus | Out-Null' -Env @{ PHP_DEV_ICONS = 'nerd' }
Expect 'PHP_DEV_ICONS=nerd uses the elephant PHP glyph' $out "`u{f07c6}  php"
Refute 'nerd style prints no emoji' $out '🐘'
Remove-Item (Join-Path $tmp 'icons') -ErrorAction SilentlyContinue
$out = Invoke-Sandbox flock 'Flock (pid 1)' 'Flock (pid 2)' flock 'Invoke-DeStatus | Out-Null'
Expect 'nerd is the default icon style' $out "`u{f07c6}  php"
$out = Invoke-Sandbox flock x x flock 'Invoke-DeIcons emoji | Out-Null; Invoke-DeStatus | Out-Null'
Expect 'php-dev icons emoji saves the style' (Get-Content (Join-Path $tmp 'icons') -Raw) 'emoji'
Expect 'the saved style applies right away' $out '🐘 php'
$out = Invoke-Sandbox flock x x flock 'Invoke-DeStatus | Out-Null' -Env @{ PHP_DEV_ICONS = 'nerd' }
Expect 'PHP_DEV_ICONS overrides the saved style' $out "`u{f07c6}  php"
Remove-Item (Join-Path $tmp 'icons')
$out = Invoke-Sandbox flock x x flock '$c = Invoke-DeIcons wide; [Console]::Out.WriteLine("exit=$c")'
Expect 'icons rejects unknown styles' $out 'exit=2'
$out = Invoke-Sandbox flock x x flock @"
. '$root\windows\menu.ps1'
`$bad = foreach (`$s in 'emoji', 'nerd') { foreach (`$n in `$PD.IconsEmoji.Keys) { if ((Get-DeWidth (Get-DeIcon `$n `$s)) -ne 3) { "`$s/`$n" } } }
"bad=[`$(`$bad -join ',')]"
"@
Expect 'icons are three columns in both styles' $out 'bad=[]'

# ── install ──
$profilePath = Join-Path $tmp 'profile.ps1'
Set-Content $profilePath '# mine'
$env:PHP_DEV_PROFILE = $profilePath
try {
  & "$root\bin\php-dev.ps1" install | Out-Null
  & "$root\bin\php-dev.ps1" install | Out-Null
  $text = Get-Content $profilePath -Raw
  Expect 'install keeps the existing profile' $text '# mine'
  Expect 'install sources the profile script' $text "windows\profile.ps1' '$root\bin'"
  if (([regex]::Matches($text, '# >>> php-dev >>>')).Count -eq 1) { Pass 'install is idempotent' } else { Fail 'install is idempotent' $text }
  Add-Content $profilePath '# >>> php-dev >>>'
  & "$root\bin\php-dev.ps1" install 2>$null | Out-Null
  if ($LASTEXITCODE -eq 1) { Pass 'install refuses unbalanced markers' } else { Fail 'install refuses unbalanced markers' }
} finally { Remove-Item Env:PHP_DEV_PROFILE }

$out = (pwsh -NoProfile -NonInteractive -Command ". '$root\windows\profile.ps1'; `$l = 'phpd mysql d'; (TabExpansion2 `$l `$l.Length).CompletionMatches.CompletionText; `$l = 'php-dev sta'; (TabExpansion2 `$l `$l.Length).CompletionMatches.CompletionText" 2>&1) -join "`n"
Expect 'completion offers MySQL actions' $out 'dbngin'
Expect 'completion offers commands' $out 'status'
$out = (pwsh -NoProfile -NonInteractive -Command ". '$root\windows\profile.ps1'; `$l = 'phpd flock --'; (TabExpansion2 `$l `$l.Length).CompletionMatches.CompletionText; `$l = 'phpd mysql migrate '; (TabExpansion2 `$l `$l.Length).CompletionMatches.CompletionText" 2>&1) -join "`n"
Expect 'completion offers --migrate after a switch' $out '--migrate'
Expect 'completion offers migrate targets' $out "flock`ndbngin"

# ── CLI ──
$out = (& "$root\bin\php-dev.ps1" --help) -join "`n"
Expect 'help lists doctor' $out 'doctor [--fix]'
if (((& "$root\bin\phpd.ps1" --help) -join "`n") -eq $out) { Pass 'phpd is an alias for php-dev' } else { Fail 'phpd is an alias for php-dev' }
& "$root\bin\php-dev.ps1" nope 2>$null | Out-Null; if ($LASTEXITCODE -eq 2) { Pass 'unknown commands exit 2' } else { Fail 'unknown commands exit 2' }
& "$root\bin\php-dev.ps1" status --nope 2>$null | Out-Null; if ($LASTEXITCODE -eq 2) { Pass 'status rejects unknown options' } else { Fail 'status rejects unknown options' }
& "$root\bin\php-dev.ps1" mysql nope 2>$null | Out-Null; if ($LASTEXITCODE -eq 2) { Pass 'mysql rejects unknown actions' } else { Fail 'mysql rejects unknown actions' }
& "$root\bin\php-dev.ps1" mysql migrate 2>$null | Out-Null; if ($LASTEXITCODE -eq 2) { Pass 'mysql migrate needs a target' } else { Fail 'mysql migrate needs a target' }
& "$root\bin\php-dev.ps1" flock --yes 2>$null | Out-Null; if ($LASTEXITCODE -eq 2) { Pass 'a switch takes only --migrate or --no-migrate' } else { Fail 'a switch takes only --migrate or --no-migrate' }
cmd /c "`"$root\bin\php-dev.cmd`" nope" 2>$null | Out-Null; if ($LASTEXITCODE -eq 2) { Pass 'php-dev.cmd passes the exit code on' } else { Fail 'php-dev.cmd passes the exit code on' }

# ── version ──
$version = (Get-Content "$root\VERSION" -Raw).Trim()
if ($version -match '^\d+\.\d+\.\d+$') { Pass 'VERSION holds a version number' } else { Fail 'VERSION holds a version number' $version }
$outs = foreach ($a in 'version', '--version', '-V') { ((& "$root\bin\php-dev.ps1" $a) -join "`n").Trim() }
if (@($outs | Where-Object { $_ -ne "php-dev $version" }).Count -eq 0) { Pass 'version, --version and -V print the version' } else { Fail 'version, --version and -V print the version' ($outs -join "`n") }
$help = (& "$root\bin\php-dev.ps1" --help) -join "`n"
if ($help.StartsWith("PHP DEV 🐘`nv$version`nSwitch local PHP stacks and run Laravel project commands`n")) { Pass 'help starts with the header' } else { Fail 'help starts with the header' $help }
$out = Invoke-Sandbox flock x x flock ". '$root\windows\menu.ps1'; Write-DeHeader"
Expect 'the menu header has the name' $out '  PHP DEV 🐘'
Expect 'the menu header has the version' $out "  v$version`n  Switch local PHP stacks and run Laravel project commands"
& "$root\bin\php-dev.ps1" version extra 2>$null | Out-Null; if ($LASTEXITCODE -eq 2) { Pass 'version takes no arguments' } else { Fail 'version takes no arguments' }
Expect 'the Homebrew formula has the same version' (Get-Content "$root\Formula\php-dev.rb" -Raw) "version `"$version`""
$out = Invoke-Sandbox herd 'Herd (pid 1)' 'DBngin (pid 2)' herd 'Invoke-DeDoctor | Out-Null' -Env (@{ PHP_DEV_PROFILE = "$tmp\no-profile.ps1" })
Expect 'doctor shows the version' $out "php-dev doctor  $version"
$out = Invoke-Sandbox flock x x flock "`$PD.Version"
Expect 'the menu gets the version from devenv' $out $version

# ── syntax and packaging ──
foreach ($f in Get-ChildItem "$root\windows\*.ps1", "$root\bin\*.ps1", "$root\tests\*.ps1") {
  $errors = $null
  [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$errors) | Out-Null
  if (-not $errors) { Pass "PowerShell syntax: $($f.Name)" } else { Fail "PowerShell syntax: $($f.Name)" ($errors -join "`n") }
}
try {
  $m = Get-Content "$root\bucket\php-dev.json" -Raw | ConvertFrom-Json
  $bins = @($m.bin | ForEach-Object { $_[1] })
  if ($m.version -and $m.url -like "*v$($m.version).zip" -and $m.extract_dir -eq "php-dev-$($m.version)" -and $bins -contains 'php-dev' -and $bins -contains 'phpd') {
    Pass 'Scoop manifest is valid'
  } else { Fail 'Scoop manifest is valid' ($m | ConvertTo-Json -Depth 5) }
} catch { Fail 'Scoop manifest is valid' $_.Exception.Message }

if (Get-Command git -ErrorAction SilentlyContinue) {
  # Scoop installs GitHub's source archive, and can't move symlinks out of it.
  $links = @(git -C $root ls-files -s | Where-Object { $_ -like '120000*' } | ForEach-Object { ($_ -split "`t")[1] })
  $kept = @($links | Where-Object { (git -C $root check-attr export-ignore -- $_) -notlike '*: set' })
  if (-not $kept.Count) { Pass 'the source archive has no symlinks' } else { Fail 'the source archive has no symlinks' ($kept -join "`n") }
}

Remove-Item -Recurse -Force $tmp
Write-Host ''
Write-Host "$script:passed passed, $script:failed failed"
exit ([int]($script:failed -gt 0))
