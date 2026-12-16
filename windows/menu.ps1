# ─────────────────────────────────────────────────────────────────────────────
# The interactive menu for Windows, the counterpart of src/menu.php.
# Laravel Prompts doesn't run on native Windows, so this draws the same
# spaced select (a bold label with a gray description under it) with
# PowerShell's console key reading. Dot-sourced by windows/php-dev.ps1.
# ─────────────────────────────────────────────────────────────────────────────

if (-not ('PhpDev.CtrlC' -as [type])) {
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace PhpDev {
  // While a command runs from the menu, Ctrl+C should stop the command, not the menu.
  public static class CtrlC {
    delegate bool Handler(uint type);
    [DllImport("kernel32.dll")] static extern bool SetConsoleCtrlHandler(Handler handler, bool add);
    static readonly Handler handler = type => { if (type <= 1) { Interrupted = true; return true; } return false; };
    public static volatile bool Interrupted;
    public static void Ignore() { Interrupted = false; SetConsoleCtrlHandler(handler, true); }
    public static void Restore() { SetConsoleCtrlHandler(handler, false); }
  }
}
'@
}

$PD.Menu = @{ Lines = 0 }

# Approximate terminal columns of a string: emoji and wide symbols take two.
function Get-DeWidth([string]$Text) {
  $plain = $Text -replace "`e\[[0-9;?]*[A-Za-z]", ''
  $w = 0
  foreach ($r in $plain.EnumerateRunes()) {
    $v = $r.Value
    if ($v -eq 0xFE0F -or $v -eq 0x200D) { continue }
    $w += if (($v -ge 0x1F000 -and $v -lt 0xF0000) -or (Test-DeWideSymbol $v)) { 2 } else { 1 }
  }
  $w
}

# Symbols below U+1F000 that terminals draw as two-column emoji (Emoji_Presentation).
$PD.WideSymbols = @(
  0x231A, 0x231B, 0x23E9, 0x23EA, 0x23EB, 0x23EC, 0x23F0, 0x23F3, 0x25FD, 0x25FE, 0x2614, 0x2615, 0x267F, 0x2693, 0x26A1,
  0x26AA, 0x26AB, 0x26BD, 0x26BE, 0x26C4, 0x26C5, 0x26CE, 0x26D4, 0x26EA, 0x26F2, 0x26F3, 0x26F5, 0x26FA, 0x26FD, 0x2705,
  0x270A, 0x270B, 0x2728, 0x274C, 0x274E, 0x2753, 0x2754, 0x2755, 0x2757, 0x2795, 0x2796, 0x2797, 0x27B0, 0x27BF, 0x2B1B,
  0x2B1C, 0x2B50, 0x2B55
) + (0x2648..0x2653)
function Test-DeWideSymbol([int]$Value) { $Value -ge 0x231A -and $Value -le 0x2B55 -and $PD.WideSymbols -contains $Value }

# Cut plain text to $Max columns, ending in … when it is cut.
function Limit-DeText([string]$Text, [int]$Max) {
  if ((Get-DeWidth $Text) -le $Max) { return $Text }
  $out = ''
  foreach ($r in $Text.EnumerateRunes()) {
    if ((Get-DeWidth ($out + $r.ToString())) -gt $Max - 1) { break }
    $out += $r.ToString()
  }
  $out + '…'
}

# The window size, or 80 x 30 when there is no console to ask.
function Get-DeConsoleSize {
  try { @{ Width = [Console]::WindowWidth; Height = [Console]::WindowHeight } } catch { @{ Width = 80; Height = 30 } }
}

function Format-DeShade([string]$Text, [int]$Color) { "`e[38;5;${Color}m$Text`e[39m" }
function Format-DeDim([string]$Text) { "`e[2m$Text`e[22m" }

# Replace the lines drawn last time with $Lines.
function Write-DeFrame([string[]]$Lines) {
  $sb = [Text.StringBuilder]::new()
  if ($PD.Menu.Lines -gt 0) { [void]$sb.Append("`e[$($PD.Menu.Lines)F`e[0J") }
  foreach ($l in $Lines) { [void]$sb.Append($l).Append("`n") }
  [Console]::Out.Write($sb.ToString())
  $PD.Menu.Lines = $Lines.Count
}

function Reset-DeFrame { $PD.Menu.Lines = 0 }

# A key from the console, with Ctrl+C as a key rather than a signal.
function Read-DeKey {
  $previous = [Console]::TreatControlCAsInput
  [Console]::TreatControlCAsInput = $true
  try { [Console]::ReadKey($true) } finally { [Console]::TreatControlCAsInput = $previous }
}

function Test-DeCtrlC($Key) { $Key.Key -eq [ConsoleKey]::C -and ($Key.Modifiers -band [ConsoleModifiers]::Control) }

# A spaced select with a short description under each option. Returns the
# chosen key, or $null on Ctrl+C or Escape.
function Read-DeSelect([string]$Label, [System.Collections.Specialized.OrderedDictionary]$Options, [hashtable]$Descriptions = @{}, $Default = $null) {
  $keys = @($Options.Keys)
  $index = [math]::Max(0, [array]::IndexOf($keys, $Default))
  $first = 0
  [Console]::Out.Write("`e[?25l")
  Reset-DeFrame
  try {
    while ($true) {
      $size = Get-DeConsoleSize
      $cols = [math]::Max(40, $size.Width)
      $width = $cols - 12
      # Each option takes three lines (label, description, blank); the title and frame take 4.
      $available = $size.Height - 5
      $fits = [math]::Max(1, [math]::Floor(($available + 1) / 3))
      $scroll = if ($fits -ge $keys.Count) { $keys.Count } else { [math]::Max(1, [math]::Floor(($available - 3) / 3)) }
      if ($index -lt $first) { $first = $index }
      if ($index -ge $first + $scroll) { $first = $index - $scroll + 1 }

      $lines = @("  $(Format-DeColor cyan '◆')  $(Limit-DeText $Label ($cols - 6))", "  $(Format-DeColor cyan '│')")
      $bar = Format-DeColor cyan '│'
      if ($first -gt 0) { $lines += "  $bar  $(Format-DeDim "↑ $first more")"; $lines += "  $bar" }
      for ($i = $first; $i -lt [math]::Min($keys.Count, $first + $scroll); $i++) {
        if ($i -gt $first) { $lines += "  $bar" }
        $text = Limit-DeText $Options[$keys[$i]] $width
        if ($i -eq $index) { $lines += "  $bar  $(Format-DeColor cyan '›') $(Format-DeColor cyan '●') $(Format-DeBold $text)" }
        else { $lines += "  $bar    $(Format-DeDim '○') $(Format-DeBold (Format-DeShade $text 250))" }
        $d = [string]$Descriptions[$keys[$i]]
        if ($d) { $lines += "  $bar         $(Format-DeShade (Limit-DeText $d ($width - 3)) $(if ($i -eq $index) { 246 } else { 241 }))" }
      }
      $below = $keys.Count - $first - $scroll
      if ($below -gt 0) { $lines += "  $bar"; $lines += "  $bar  $(Format-DeDim "↓ $below more")" }
      $lines += "  $(Format-DeColor cyan '└')"
      Write-DeFrame $lines

      $k = Read-DeKey
      if ((Test-DeCtrlC $k) -or $k.Key -eq [ConsoleKey]::Escape) {
        Write-DeFrame @("  $(Format-DeColor red '■')  $(Format-DeDim $Label)", "  $(Format-DeDim 'Cancelled.')")
        return $null
      }
      switch ($k.Key) {
        { $_ -in 'UpArrow', 'LeftArrow' } { $index = ($index - 1 + $keys.Count) % $keys.Count; continue }
        { $_ -in 'DownArrow', 'RightArrow', 'Tab' } { $index = ($index + 1) % $keys.Count; continue }
        'Home' { $index = 0; continue }
        'End' { $index = $keys.Count - 1; continue }
        'Enter' {
          $chosen = $keys[$index]
          Write-DeFrame @("  $(Format-DeColor green '◇')  $(Format-DeDim $Label)", "  $(Format-DeDim '│')  $(Format-DeShade (Limit-DeText $Options[$chosen] $width) 246)", '')
          return $chosen
        }
      }
      if ($k.KeyChar -eq 'k') { $index = ($index - 1 + $keys.Count) % $keys.Count }
      elseif ($k.KeyChar -eq 'j') { $index = ($index + 1) % $keys.Count }
    }
  } finally {
    [Console]::Out.Write("`e[?25h")
    Reset-DeFrame
  }
}

# Yes or No. Returns $Default on Enter, $false on Ctrl+C.
function Read-DeConfirm([string]$Label, [bool]$Default = $false) {
  $yes = $Default
  [Console]::Out.Write("`e[?25l")
  Reset-DeFrame
  try {
    while ($true) {
      $y = if ($yes) { "$(Format-DeColor green '●') Yes" } else { "$(Format-DeDim '○ Yes')" }
      $n = if (-not $yes) { "$(Format-DeColor green '●') No" } else { "$(Format-DeDim '○ No')" }
      Write-DeFrame @("  $(Format-DeColor cyan '◆')  $Label", "  $(Format-DeColor cyan '│')  $y / $n", "  $(Format-DeColor cyan '└')")
      $k = Read-DeKey
      if ((Test-DeCtrlC $k) -or $k.Key -eq [ConsoleKey]::Escape) { $yes = $false; break }
      if ($k.Key -eq [ConsoleKey]::Enter) { break }
      if ($k.KeyChar -in 'y', 'Y') { $yes = $true; break }
      if ($k.KeyChar -in 'n', 'N') { $yes = $false; break }
      if (($k.Key -in @('LeftArrow', 'RightArrow', 'UpArrow', 'DownArrow', 'Tab')) -or ($k.KeyChar -in @('h', 'l', 'j', 'k'))) { $yes = -not $yes }
    }
    Write-DeFrame @("  $(Format-DeColor green '◇')  $(Format-DeDim $Label)", "  $(Format-DeDim '│')  $(Format-DeShade $(if ($yes) { 'Yes' } else { 'No' }) 246)", '')
    $yes
  } finally {
    [Console]::Out.Write("`e[?25h")
    Reset-DeFrame
  }
}

# One line of text. $Validate returns an error message or $null.
function Read-DeText([string]$Label, [string]$Placeholder = '', [string]$Hint = '', [scriptblock]$Validate = $null) {
  while ($true) {
    [Console]::Out.WriteLine("  $(Format-DeColor cyan '◆')  $Label$(if ($Hint) { '  ' + (Format-DeShade $Hint 241) })")
    [Console]::Out.Write("  $(Format-DeColor cyan '│')  $(if ($Placeholder) { Format-DeShade "($Placeholder) " 241 })")
    $value = [Console]::ReadLine()
    if ($null -eq $value) { return '' }
    $value = $value.Trim()
    $problem = if ($Validate) { & $Validate $value } else { $null }
    if (-not $problem) { [Console]::Out.WriteLine(''); return $value }
    [Console]::Out.WriteLine("  $(Format-DeColor yellow '│')  $(Format-DeColor yellow $problem)")
  }
}

# Run php-dev in a new process on this console and return its exit code.
# Sets $PD.Menu.Interrupted when Ctrl+C stopped it.
function Invoke-DeMenuCommand([string[]]$Arguments) {
  $pwsh = (Get-Process -Id $PID).Path
  $script = Join-Path $PSScriptRoot 'php-dev.ps1'
  [PhpDev.CtrlC]::Ignore()
  try { $code = Invoke-DeNative $pwsh (@('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script) + $Arguments) }
  finally {
    [PhpDev.CtrlC]::Restore()
    $PD.Menu.Interrupted = [PhpDev.CtrlC]::Interrupted
  }
  $code
}

function New-DeOptions { [ordered]@{} }

# The header: name, version and what php-dev does, shown once when the menu opens.
function Write-DeHeader {
  Write-DeLine ''
  Write-DeLine "  $(Format-DeBold (Format-DeShade 'PHP DEV' 104)) 🐘"
  Write-DeLine "  $(Format-DeShade "v$($PD.Version)" 246)"
  Write-DeLine "  $(Format-DeShade $PD.Tagline 246)"
  Write-DeLine ''
}

function Invoke-DeMenu {
  $i = $PD.I
  $backLabel = "$($i.back)Back to the main menu"
  Write-DeHeader

  while ($true) {
    $active = Get-DeActive
    Set-DeProcessPath $active
    Get-DeCollect
    $stack = $PD.Status.Active
    $issues = $PD.Status.Issues.Count
    $dot = if (-not $stack) { $i.dot_off } elseif ($issues) { $i.dot_warn } else { $i.dot_ok }

    $cwd = (Get-Location).ProviderPath
    $isLaravel = Test-Path -LiteralPath (Join-Path $cwd 'artisan') -PathType Leaf
    $composer = $null
    if (Test-Path -LiteralPath (Join-Path $cwd 'composer.json')) { $composer = Read-DeJson (Join-Path $cwd 'composer.json') }
    $hasDev = [bool]($composer -and $composer.scripts -and $composer.scripts.dev)
    $site = Get-DeSiteFor $cwd
    $siteHost = if ($site) { Get-DeSiteHost $site $stack } else { '' }
    $project = if ($isLaravel -or $composer) { Split-Path $cwd -Leaf } else { '' }

    $title = "$($i.php)php-dev · $dot$(if ($stack) { Get-DeTitle $stack } else { 'no stack' })" +
      $(if ($issues) { " · $issues $(if ($issues -eq 1) { 'issue' } else { 'issues' })" } else { '' }) +
      $(if ($project) { " · $(if ($isLaravel) { $i.laravel } else { $i.folder })$project" } else { '' })

    $projectActions = New-DeOptions
    if ($site) { $projectActions.open = "$($i.open)Open $siteHost in the browser" }
    if ($isLaravel) { $projectActions.test = "$($i.test)Run the tests"; $projectActions.tinker = "$($i.tinker)Open Tinker" }
    if ($hasDev) { $projectActions.dev = "$($i.dev)Run composer dev" }
    if ($isLaravel) {
      $projectActions.db = "$($i.db)Open a MySQL shell for this project"
      # Parked sites are already served at .test; artisan serve is for a separate port.
      $projectActions.serve = "$($i.serve)Serve on a separate port with Artisan"
    }

    $stackActions = New-DeOptions
    $stackActions.status = "$($i.status)Show stack status"
    $stackActions.doctor = "$($i.doctor)Run the doctor$(if ($issues) { " ($issues to fix)" })"
    $stackActions.stack = "$($i.switch)Switch the PHP stack"
    $stackActions.mysql = "$($i.mysql)Manage MySQL"
    $stackActions.sites = "$($i.sites)List sites"
    $stackActions.logs = "$($i.logs)View service logs"
    if (-not $isLaravel) { $stackActions.db = "$($i.db)Open a MySQL shell" }

    $options = New-DeOptions
    foreach ($group in $(if ($projectActions.Count) { $projectActions, $stackActions } else { $stackActions, $projectActions })) {
      foreach ($k in $group.Keys) { $options[$k] = $group[$k] }
    }
    # php-dev's own settings, kept apart from the PHP stack and project actions.
    $options.icons = "$($i.settings)CLI settings: change the icon style"
    $options.exit = "$($i.exit)Exit"

    $sitesDir = Format-DePath $PD.Sites
    $descriptions = @{
      open = "Open this project's .test site in your default browser"
      test = 'Run php artisan test, with an optional filter'
      tinker = 'Start an interactive Laravel REPL for this project'
      dev = "Run this project's composer dev script (Ctrl+C stops it)"
      db = $(if ($isLaravel) { 'Connect with the database credentials from .env' } else { 'Connect to the MySQL server on port 3306' })
      serve = 'Run php artisan serve on a port you choose'
      status = 'Check which stack owns the ports, hosts file, PHP and Composer'
      doctor = 'Find problems with the apps, PowerShell setup and stack, and offer fixes'
      stack = 'Swap between Laravel Herd and Flock (restarts local services)'
      mysql = 'Check, switch or copy databases between DBngin MySQL and Flock MySQL'
      sites = "List the projects in $sitesDir with their .test URLs"
      logs = "Read or follow the active stack's service logs"
      icons = "Choose Nerd Font or emoji icons for php-dev's own output"
      exit = 'Close the menu and return to the shell'
    }

    $action = Read-DeSelect $title $options $descriptions $(if ($issues) { 'doctor' } else { $null })
    if ($null -eq $action -or $action -eq 'exit') { return 0 }
    $arguments = @($action)
    $skip = $false

    switch ($action) {
      'stack' {
        $o = New-DeOptions
        $o.herd = "$($i.herd)Laravel Herd + DBngin MySQL$(if ($stack -eq 'herd') { ' (active)' })"
        $o.flock = "$($i.flock)Flock + Flock MySQL$(if ($stack -eq 'flock') { ' (active)' })"
        $o.back = $backLabel
        $target = Read-DeSelect 'Switch to which PHP stack?' $o @{
          herd = 'Herd serves the sites with nginx and PHP; DBngin runs MySQL'
          flock = 'Flock serves the sites and runs MySQL, mail and dumps'
          back = 'Return without switching'
        } $(if ($stack -eq 'herd') { 'flock' } else { 'herd' })
        if (($target -in @($null, 'back')) -or -not (Read-DeConfirm 'Switch stacks? This restarts local services.' $false)) { $skip = $true; break }
        $arguments = @($target)
      }
      'mysql' {
        $o = New-DeOptions
        $o.status = "$($i.status)Show MySQL status"
        $o.dbngin = "$($i.switch)Switch to DBngin MySQL"
        $o.flock = "$($i.switch)Switch to Flock MySQL"
        $o.to_flock = "$($i.db)Copy databases from DBngin to Flock MySQL"
        $o.to_dbngin = "$($i.db)Copy databases from Flock MySQL to DBngin"
        $o.back = $backLabel
        $mysql = Read-DeSelect 'MySQL action' $o @{
          status = 'See which service owns port 3306'
          dbngin = 'Stop Flock MySQL and start the DBngin instance'
          flock = 'Stop DBngin and start Flock MySQL'
          to_flock = 'Replaces databases Flock already has; their old copies are saved'
          to_dbngin = 'Replaces databases DBngin already has; their old copies are saved'
          back = 'Return without changing MySQL'
        }
        if ($mysql -in @($null, 'back')) { $skip = $true; break }
        if ($mysql -like 'to_*') {
          $to = $mysql.Substring(3)
          if (-not (Read-DeConfirm "Copy every database to $(if ($to -eq 'flock') { 'Flock MySQL' } else { 'DBngin' })? This restarts MySQL." $false)) { $skip = $true; break }
          $arguments += 'migrate', $to
          break
        }
        if ($mysql -ne 'status' -and -not (Read-DeConfirm 'Switch the local MySQL service?' $false)) { $skip = $true; break }
        $arguments += $mysql
      }
      'doctor' {
        $code = Invoke-DeMenuCommand @('doctor')
        [Console]::Out.WriteLine('')
        if ($code -ne 0 -and $issues -gt 0 -and (Read-DeConfirm 'Fix the stack now? This can restart local services.' $true)) {
          $arguments = @('doctor', '--fix')
        } else { $arguments = $null }
      }
      'icons' {
        $preview = { param($style) (('php', 'laravel', 'mysql', 'db', 'test', 'serve', 'dot_ok', 'dot_warn') | ForEach-Object { Get-DeIcon $_ $style }) -join '' }
        $current = $PD.IconStyle
        $o = New-DeOptions
        $o.nerd = "Nerd Font $(& $preview 'nerd')$(if ($current -eq 'nerd') { ' (current)' } else { ' (default)' })"
        $o.emoji = "Emoji     $(& $preview 'emoji')$(if ($current -eq 'emoji') { ' (current)' })"
        $o.back = $backLabel
        $style = Read-DeSelect 'CLI settings: icon style' $o @{
          nerd = 'Logos and symbols; they show as boxes without a Nerd Font'
          emoji = 'Works in any terminal'
          back = 'Keep the current style'
        } $current
        if ($style -in @($null, 'back')) { $skip = $true; break }
        $arguments += $style
      }
      'logs' {
        $names = Get-DeLogNames
        if (-not $names.Count) { [Console]::Error.WriteLine("php-dev: No logs found for the active stack.`n"); $skip = $true; break }
        $o = New-DeOptions
        foreach ($n in $names) { $o[$n] = $n }
        $o["`0back"] = $backLabel
        $log = Read-DeSelect 'Which log?' $o
        if ($log -in @($null, "`0back")) { $skip = $true; break }
        $arguments += $log
        if (Read-DeConfirm 'Follow new lines? Press Ctrl+C to stop and return here.' $true) { $arguments += '-f' }
      }
      'serve' {
        $port = Read-DeText 'Server port' '8000' 'Press Ctrl+C to stop the server and return here.' {
          param($v)
          $n = 0
          if ($v -eq '' -or ([int]::TryParse($v, [ref]$n) -and $n -ge 1 -and $n -le 65535)) { $null } else { 'Enter a port from 1 to 65535.' }
        }
        if ($port) { $arguments += "--port=$port" }
      }
      'test' {
        $filter = Read-DeText 'Test filter' '' 'Leave blank to run all tests.'
        if ($filter) { $arguments += "--filter=$filter" }
      }
    }
    if ($skip) { continue }

    $code = if ($null -eq $arguments) { 0 } else { Invoke-DeMenuCommand $arguments }
    $interrupted = ($null -ne $arguments) -and $PD.Menu.Interrupted
    # Commands like a stack switch or the icon style change what the menu shows.
    Import-DeIcons
    $i = $PD.I
    $backLabel = "$($i.back)Back to the main menu"
    [Console]::Out.WriteLine('')

    $o = New-DeOptions
    $o.menu = $backLabel
    $o.exit = "$($i.exit)Exit"
    $label = if ($interrupted) { 'Stopped. What next?' } elseif ($code -eq 0) { 'Done. What next?' } else { "The command exited with code $code. What next?" }
    $next = Read-DeSelect $label $o @{ menu = 'Pick another command'; exit = 'Close the menu and return to the shell' }
    if ($null -eq $next -or $next -eq 'exit') { return $code }
    [Console]::Out.WriteLine('')
  }
}
