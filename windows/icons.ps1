# ─────────────────────────────────────────────────────────────────────────────
# Icon sets for Windows, matching shell/icons.zsh and src/icons.php.
# emoji works in any terminal; nerd needs a Nerd Font and is the default.
# Pick one with PHP_DEV_ICONS=emoji|nerd, or save it with: php-dev icons emoji
#
# Emoji are two columns wide and Nerd Font glyphs one, so every icon is padded
# to three columns (emoji + 1 space, glyph + 2 spaces), ready to put before text.
# ─────────────────────────────────────────────────────────────────────────────

$PD.IconsEmoji = [ordered]@{
  web = '🌐'; mail = '📬'; mysql = '🐬'; dns = '🧭'; php = '🐘'; composer = '🎼'; sites = '📁'
  laravel = '🐘'; package = '📦'; node = '🟩'; dir = '📁'; folder = '📂'
  ok = '✅'; warn = '🟡'; err = '❌'; wait = '⏳'
  dot_ok = '🟢'; dot_warn = '🟡'; dot_bad = '🔴'; dot_off = '⚪'
  switch = '🔀'; doctor = '🩺'; apps = '🧰'; setup = '🔧'; stack = '🔌'; open = '🌍'; logs = '📜'; db = '💾'; palette = '🎨'
  # Menu-only icons, as in src/icons.php
  test = '🧪'; tinker = '🐚'; dev = '⚡'; serve = '🚀'; status = '📊'; settings = '🔧'; back = '🔙'; exit = '👋'
  herd = '🦬'; flock = '🐦'
}

# Font Awesome, Devicons and Material Design glyphs from Nerd Fonts v3.
# Each entry is a glyph and an optional colour.
$PD.IconsNerd = [ordered]@{
  web      = @("`u{f0ac}")            # fa-globe
  mail     = @("`u{f0e0}")            # fa-envelope
  mysql    = @("`u{e704}", 'cyan')    # dev-mysql
  dns      = @("`u{f14e}")            # fa-compass
  php      = @("`u{f07c6}", 'blue')   # md-elephant
  composer = @("`u{f1b3}")            # fa-cubes
  sites    = @("`u{f07b}")            # fa-folder
  laravel  = @("`u{e73f}", 'red')     # dev-laravel
  package  = @("`u{f07c6}", 'blue')   # md-elephant
  node     = @("`u{e718}", 'green')   # dev-nodejs_small
  dir      = @("`u{f07b}")            # fa-folder
  folder   = @("`u{f07c}")            # fa-folder_open
  ok       = @("`u{f00c}", 'green')   # fa-check
  warn     = @("`u{f071}", 'yellow')  # fa-exclamation_triangle
  err      = @("`u{f00d}", 'red')     # fa-times
  wait     = @("`u{f252}", 'cyan')    # fa-hourglass_half
  dot_ok   = @("`u{f058}", 'green')   # fa-check_circle
  dot_warn = @("`u{f06a}", 'yellow')  # fa-exclamation_circle
  dot_bad  = @("`u{f057}", 'red')     # fa-times_circle
  dot_off  = @("`u{f10c}", 'gray')    # fa-circle_o
  switch   = @("`u{f0ec}")            # fa-exchange
  doctor   = @("`u{f0f1}", 'red')     # fa-stethoscope
  apps     = @("`u{f0b1}")            # fa-briefcase
  setup    = @("`u{f0ad}")            # fa-wrench
  stack    = @("`u{f1e6}")            # fa-plug
  open     = @("`u{f08e}")            # fa-external_link
  logs     = @("`u{f15c}")            # fa-file_text
  db       = @("`u{f1c0}")            # fa-database
  palette  = @("`u{f1fc}")            # fa-paint_brush
  test     = @("`u{f0c3}")            # fa-flask
  tinker   = @("`u{f120}")            # fa-terminal
  dev      = @("`u{f0e7}")            # fa-bolt
  serve    = @("`u{f135}")            # fa-rocket
  status   = @("`u{f0e4}")            # fa-tachometer
  settings = @("`u{f013}")            # fa-cog
  back     = @("`u{f060}")            # fa-arrow_left
  exit     = @("`u{f08b}")            # fa-sign_out
  herd     = @("`u{e73f}")            # dev-laravel
  flock    = @("`u{f233}")            # fa-server
}

function Get-DeIconFile { Join-Path (Split-Path $PD.StateFile -Parent) 'icons' }

# The icon style: $env:PHP_DEV_ICONS, else the saved choice, else nerd.
function Get-DeIconStyle {
  $style = $env:PHP_DEV_ICONS
  $file = Get-DeIconFile
  if (-not $style -and (Test-Path -LiteralPath $file -PathType Leaf)) {
    $style = (Get-Content -LiteralPath $file -Raw -ErrorAction SilentlyContinue)
    if ($style) { $style = $style.Trim() }
  }
  if ($style -eq 'emoji') { 'emoji' } else { 'nerd' }
}

# The padded icon for $Name in $Style (default: the current style).
function Get-DeIcon([string]$Name, [string]$Style) {
  if (-not $Style) { $Style = $PD.IconStyle }
  if ($Style -eq 'emoji') { return $PD.IconsEmoji[$Name] + ' ' }
  $entry = $PD.IconsNerd[$Name]
  $glyph = $entry[0]
  if ($entry.Count -gt 1) { $glyph = (Format-DeColor $entry[1] $glyph) }
  $glyph + '  '
}

function Import-DeIcons {
  $PD.IconStyle = Get-DeIconStyle
  $PD.I = @{}
  foreach ($k in $PD.IconsEmoji.Keys) { $PD.I[$k] = Get-DeIcon $k $PD.IconStyle }
}

# php-dev icons [emoji|nerd]: show or save the icon style
function Invoke-DeIcons([string]$Style) {
  $file = Get-DeIconFile
  switch ($Style) {
    '' {
      $from = if ($env:PHP_DEV_ICONS) { '  ' + (Format-DeColor gray '(from PHP_DEV_ICONS)') } else { '' }
      Write-DeLine "$($PD.I.palette)Icon style: $(Format-DeBold $PD.IconStyle)$from"
      Write-DeLine ''
      foreach ($s in 'emoji', 'nerd') {
        $line = ''
        foreach ($n in 'php', 'laravel', 'mysql', 'web', 'mail', 'dns', 'composer', 'dot_ok', 'dot_warn', 'dot_bad') {
          $line += (Get-DeIcon $n $s).TrimEnd() + '  '
        }
        Write-DeLine "  $($s.PadRight(6)) $line"
      }
      Write-DeLine ''
      Write-DeLine (Format-DeColor gray 'Change it with: php-dev icons nerd|emoji  (nerd needs a Nerd Font)')
      return 0
    }
    { $_ -in 'emoji', 'nerd' } {
      New-Item -ItemType Directory -Force -Path (Split-Path $file -Parent) | Out-Null
      Set-Content -LiteralPath $file -Value $Style -Encoding utf8NoBOM
      Import-DeIcons
      if ($env:PHP_DEV_ICONS -and $env:PHP_DEV_ICONS -ne $Style) {
        Write-DeWarn "PHP_DEV_ICONS=$($env:PHP_DEV_ICONS) is set and overrides this choice"
      }
      Write-DeOk "Saved the $Style icon style"
      return 0
    }
    default { Write-DeErr 'usage: php-dev icons [emoji|nerd]'; return 2 }
  }
}
