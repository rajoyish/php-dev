# php-dev

A CLI and interactive menu for local PHP and Laravel development on macOS and Windows. It switches between two stacks (Laravel Herd with DBngin MySQL, and Flock with Flock MySQL), checks their health, and runs everyday project commands. `phpd` is a short alias for `php-dev`.

On macOS, php-dev installs with Homebrew and runs in Zsh. On Windows, it installs with Scoop and runs in PowerShell 7. See [Windows](#windows) for what differs there.

## Contents

- [Install with Homebrew](#install-with-homebrew)
- [Install from a checkout](#install-from-a-checkout)
- [Windows](#windows)
- [Set your projects directory](#set-your-projects-directory)
- [The interactive menu](#the-interactive-menu)
- [Commands](#commands)
- [Status and doctor](#status-and-doctor)
- [Icon styles](#icon-styles)
- [Shell integration](#shell-integration)
- [Configuration](#configuration)
- [Development](#development)
- [Release through Homebrew](#release-through-homebrew)
- [Release through Scoop](#release-through-scoop)

## Install with Homebrew

This is the recommended way to install php-dev. The repository is its own Homebrew tap.

**1. Tap the repository and install php-dev:**

```sh
brew tap rajoyish/php-dev https://github.com/rajoyish/php-dev.git
brew install rajoyish/php-dev/php-dev
```

Homebrew installs `php-dev` and `phpd`, Zsh completion, and the PHP and Composer that php-dev itself runs on.

**2. Configure Zsh:**

```sh
"$(brew --prefix php-dev)/bin/php-dev" install
```

This adds one managed block to your Zsh startup file, after the Herd and Flock PATH settings. The block points at `$(brew --prefix)/opt/php-dev`, so it keeps working after upgrades.

**3. Open a new terminal and check the install:**

```sh
which -a php-dev phpd   # both should be under $(brew --prefix)/opt/php-dev/bin
php-dev doctor          # checks the apps, Zsh setup and stack
php-dev                 # opens the menu
```

Install and open [Herd](https://herd.laravel.com/) or Flock separately to manage its local services. For the Herd stack’s MySQL, install [DBngin](https://dbngin.com/) and create a MySQL instance first.

### Upgrade

```sh
brew update
brew upgrade php-dev
```

Open terminals pick up the new version in a new tab, or after `exec zsh`.

### Switch from a checkout

If you already run php-dev from a clone, steps 1 and 2 above switch you over. The installer replaces the block that pointed at your checkout. Your saved stack and icon style stay in `~/.config/devenv/`. After that, edits in the clone no longer affect the installed command. To go back, run `bin/php-dev install` from the clone.

### Uninstall

```sh
brew uninstall php-dev
brew untap rajoyish/php-dev
```

Then remove the lines between `# >>> php-dev >>>` and `# <<< php-dev <<<` in your Zsh startup file. To also remove your saved settings, delete `~/.config/devenv/`.

## Install from a checkout

Keep the checkout at a stable path. You need PHP 8.3 or later with mbstring, and Composer 2.2 or later.

```sh
./bin/php-dev composer install --no-interaction
./bin/php-dev install
```

Open a new Zsh session. `bin/` is added to your PATH, so both `php-dev` and `phpd` work. If you move the checkout, rerun the installer. If `ZDOTDIR` is exported, the installer uses its `.zshrc`.

## Windows

On Windows, php-dev runs in [PowerShell 7](https://learn.microsoft.com/powershell/) and installs with [Scoop](https://scoop.sh/). The repository is also its own Scoop bucket. php-dev doesn't need PHP or Composer to run on Windows.

### Install with Scoop

**1. Add the bucket and install php-dev:**

```powershell
scoop install pwsh   # if you don't have PowerShell 7 yet
scoop bucket add php-dev https://github.com/rajoyish/php-dev
scoop install php-dev/php-dev
```

Scoop puts `php-dev` and `phpd` on your PATH. They work from PowerShell 7, Windows PowerShell and cmd.

**2. Configure PowerShell:**

```powershell
php-dev install
```

This adds one managed block to your PowerShell 7 profile (`Documents\PowerShell\profile.ps1`). The block points at `scoop\apps\php-dev\current`, so it keeps working after upgrades. It adds Tab completion, the shortcuts, and keeps open terminals in step with a stack switch.

**3. Open a new terminal and check the install:**

```powershell
php-dev doctor   # checks the apps, PowerShell setup and stack
php-dev          # opens the menu
```

Install [Herd for Windows](https://herd.laravel.com/windows) or Flock separately. For the Herd stack's MySQL, install [DBngin](https://dbngin.com/), create a MySQL instance, and start it once in DBngin so it downloads MySQL and sets up its data folder. After that, php-dev starts and stops it.

**Upgrade:** `scoop update php-dev`. **Uninstall:** `scoop uninstall php-dev` and `scoop bucket rm php-dev`, then remove the lines between `# >>> php-dev >>>` and `# <<< php-dev <<<` in your profile. Your saved settings are in `~\.config\devenv\`.

**From a checkout:** clone the repository to a stable path and run `.\bin\php-dev.ps1 install`. The profile block then puts the checkout's `bin\` first on your PATH.

### What differs on Windows

Every command and the menu work as on macOS, with these differences:

| Topic | macOS | Windows |
| --- | --- | --- |
| Shell | Zsh | PowerShell 7 (`php-dev` also runs from cmd) |
| Menu | Laravel Prompts | A native PowerShell menu with the same layout and keys, because Laravel Prompts doesn't run on native Windows |
| Projects directory | `/Volumes/Sites` | `~\Herd`, Herd's default parked folder |
| `.test` names | `/etc/resolver/test` | The hosts file. Herd and Flock both write their sites to it, so a switch needs no administrator rights. The `dns` check confirms that the active stack's names are there. Flock writes a site with a dot in its folder name with a dash (`shop.com` → `shop-com.test`), and `sites` and `open` follow that. |
| PHP on PATH | The prompt hook reorders PATH | A switch also reorders your **User PATH** so the active stack's `bin` comes first, for every app and new terminal. The other stack's `bin` stays later on PATH, so `flock` and `herd` keep working. |
| Flock | `launchctl` | `flock stop` and `flock start` |
| DBngin MySQL | DBngin's launchd job | The instance from DBngin's settings, started with its own `mysqld` |
| Flock MySQL | MySQL | MySQL or MariaDB, whichever Flock runs on port 3306 |

## Set your projects directory

The default directory parked in Herd or Flock is `/Volumes/Sites`. To use another existing directory, export it before the managed block in your Zsh startup file:

```zsh
export DEVENV_SITES="$HOME/Sites"
```

A stack switch can prompt for `sudo` to update the `.test` DNS resolver.

On Windows, the default is `~\Herd`. To use another directory, set it as a user environment variable, or in your PowerShell profile before the managed block:

```powershell
[Environment]::SetEnvironmentVariable('DEVENV_SITES', "$HOME\Sites", 'User')
```

## The interactive menu

Run `php-dev` (or `phpd`) with no arguments in a terminal to open the menu. Use the arrow keys, or `j` and `k`, and press Enter.

```
┌ php-dev · Flock · my-app ─────────────────────────────────────┐
│ › ●  Open my-app.test in the browser                          │
│        Open this project's .test site in your default browser │
│                                                               │
│   ○  Show stack status                                        │
│        Check which stack owns the ports, DNS, PHP and Composer│
│                                                               │
│   ○  Run the doctor                                           │
│        Find problems with the apps, Zsh setup and stack, …    │
│   …                                                           │
└───────────────────────────────────────────────────────────────┘
```

- **Title:** the active stack and its health (healthy, issues found, or unknown), plus the project in the current directory. When there are issues, **Run the doctor** is preselected and shows how many there are.
- **Descriptions:** every command has a bold label and a short gray description, with a blank line between commands. Submenus use the same layout. In a short terminal, the list scrolls and shows `↑ more` and `↓ more`.
- **Project commands first:** inside a project you get open the site, run the tests, Tinker, `composer dev`, a MySQL shell, and `artisan serve` above the stack commands. Laravel-only commands appear only in Laravel projects.
- **Back to the main menu:** after a command finishes, choose **Back to the main menu** or **Exit**. Every submenu also has a Back option. Ctrl+C stops a running command, such as `logs -f`, `composer dev` or `artisan serve`, and returns you to the menu. In the menu itself, Ctrl+C exits.
- **Confirmation:** stack and MySQL switches ask before restarting services. A stack switch also asks whether to copy your databases to the new stack. **Manage MySQL** can copy them without switching. After the doctor finds stack issues, the menu offers to fix them.
- **CLI settings:** **CLI settings: change the icon style** sits apart from the stack commands, just above Exit, because it configures php-dev itself.

The menu uses [Laravel Prompts](https://laravel.com/docs/prompts), extended in `src/MenuPrompt.php` for descriptions and spacing.

## Commands

Every command works as `php-dev <command>` or `phpd <command>`. Run `php-dev --help` for a summary.

### Stack

| Command | Action |
| --- | --- |
| `status [--json]` | Show the saved stack, service ports, DNS, PHP and Composer, and how to fix any mismatch. `--json` is for scripts and prompt segments. |
| `doctor [--fix]` | Check the apps, Zsh setup and stack. `--fix` repairs the stack by reapplying it. |
| `herd`, `flock`, `toggle` `[--migrate\|--no-migrate]` | Switch the full stack: web, DNS and MySQL. Herd and DBngin start in parallel, and a spinner shows while ports open. `--migrate` also copies your databases to the new stack’s MySQL. In a terminal, php-dev asks; in scripts, it copies only with `--migrate`. See [Copy databases between stacks](#copy-databases-between-stacks). |
| `mysql [status\|dbngin\|flock\|toggle]` | Show which MySQL service owns port 3306, or switch MySQL on its own. |
| `mysql migrate <dbngin\|flock> [database ...]` | Copy every database, or the ones you name, into DBngin or Flock MySQL without switching the stack. Port 3306 goes back to the server that had it. |
| `logs [name] [-f] [-n lines]` | List the active stack’s service logs, or show one. `-f` follows new lines. |

### Copy databases between stacks

DBngin MySQL and Flock MySQL both use port 3306, so only one runs at a time, and each keeps its own databases. When you switch stacks, php-dev can bring your databases along:

```sh
php-dev flock --migrate     # switch to Flock and copy DBngin's databases into Flock MySQL
php-dev herd --migrate      # and back, copying Flock's databases into DBngin
php-dev mysql migrate flock kharidai   # copy one database without switching
```

- **What is copied:** every database except the system ones (`mysql`, `information_schema`, `performance_schema`, `sys`, and an empty `test`). Tables, data, views, triggers, stored routines and events are included. Users and grants are not; both servers use `root` with no password.
- **Databases the target already has:** they are replaced, because the stack you are leaving has the latest data. php-dev first saves the target’s copy. If an import fails, php-dev puts that saved copy back.
- **MySQL and MariaDB:** Flock may run MariaDB. php-dev rewrites MySQL 8+ collations (`utf8mb4_0900_*`) and MySQL-only version comments for MariaDB, and MariaDB-only lines for MySQL. Rows of data are not changed. A MySQL `JSON` column becomes `LONGTEXT` with a JSON check in MariaDB, and stays that way when copied back.
- **Where the files go:** each copy keeps its dumps, and the replaced copies, in `~/.config/devenv/mysql-copies/<time>-<from>-to-<to>/` (`~\.config\devenv\mysql-copies\` on Windows). php-dev keeps the 10 newest copies.
- **Tools:** php-dev uses the dump and client programs that come with DBngin and Flock, so you don’t need to install a MySQL client.

### Sites

| Command | Action |
| --- | --- |
| `sites` | List the sites in your projects directory with their `.test` URLs and type: Laravel, PHP, Node or other. |
| `open [site]` | Open a site in the browser, over HTTPS when it responds. Defaults to the site you’re in. |
| `db [database]` | Open a MySQL shell on port 3306. In a Laravel project, it uses the `.env` credentials. |

### Project

| Command | Action |
| --- | --- |
| `php [args]`, `composer [args]` | Run PHP or Composer from the selected stack. |
| `artisan [args]` | Run Artisan in the current Laravel project. |
| `serve`, `tinker`, `test [args]` | Run the corresponding Artisan command. |
| `dev [args]` | Run `composer run dev` in the current project. |

### Setup and CLI settings

| Command | Action |
| --- | --- |
| `menu` | Open the interactive menu. |
| `install` | Add or update the managed block in your Zsh startup file. |
| `icons [nerd\|emoji]` | Show or save php-dev’s icon style. Nerd Font is the default. |
| `version`, `--version`, `-V` | Show php-dev’s version. The menu title, `--help` and the doctor show it too. |

## Status and doctor

`php-dev status` prints one row per check, with a blank line between rows: web (:80), mail (:2525), MySQL (:3306), `.test` DNS, PHP, Composer and the sites directory. Each row has a state:

| State | Meaning |
| --- | --- |
| ok | Owned by the active stack |
| warning | Held by something else |
| off | Free or not installed |
| problem | Missing |

Any mismatch is listed below the rows with the command that fixes it, for example `→ php-dev herd`. `php-dev doctor` runs the same checks in three spaced sections (Apps, Setup and Stack), and `--fix` applies the fixes. Set `NO_COLOR` to turn off colour. The icons still differ in shape, so states stay readable without colour.

## Icon styles

php-dev uses [Nerd Font](https://www.nerdfonts.com/) icons by default: an elephant for PHP (`md-elephant`), the Laravel and MySQL logos, and Font Awesome symbols. Without a Nerd Font in your terminal, the icons show as empty boxes, so switch to emoji, which work anywhere:

```sh
php-dev icons emoji   # save the emoji style
php-dev icons         # preview both styles
php-dev icons nerd    # switch back to the default
```

You can also pick the style from the menu under **CLI settings**, or set `PHP_DEV_ICONS=nerd` or `emoji` to override the saved choice. Open terminals pick up a change at their next prompt.

**Font:** install JetBrains Mono Nerd Font and select **JetBrainsMono Nerd Font** in your terminal’s font settings:

```sh
brew install --cask font-jetbrains-mono-nerd-font
```

Avoid the *Nerd Font Mono* variant. It squeezes each icon into one narrow cell, so icons look small. A terminal program can’t set its own font size or weight, so the font you choose decides how large the icons look. Ghostty’s built-in font already includes the Nerd Font icons.

## Shell integration

The managed block in your Zsh startup file:

- Puts php-dev’s `bin/` first on your PATH, so `php-dev` and `phpd` are available.
- Puts the selected stack’s PHP and Composer on your PATH, and updates it at each prompt after a switch.
- Registers Tab completion for both commands: commands, MySQL actions, `--migrate`, icon styles, site names, log names and Artisan commands.
- Keeps the older shortcuts: `use-herd`, `use-flock`, `devswitch`, `devstatus`, `use-dbngin` and `use-flock-mysql`.

## Configuration

| Variable | Default | Purpose |
| --- | --- | --- |
| `DEVENV_SITES` | `/Volumes/Sites`, or `~\Herd` on Windows | Projects directory parked in Herd and Flock. |
| `DEVENV_STATE` | `~/.config/devenv/active` | File holding the saved stack. The saved icon style is kept next to it, in `icons`. |
| `PHP_DEV_ICONS` | saved choice, else `nerd` | Icon style: `nerd` or `emoji`. |
| `NO_COLOR` | unset | Turns off colour. |
| `PHP_DEV_PROFILE` | `Documents\PowerShell\profile.ps1` | Windows only: the PowerShell profile `php-dev install` writes to. |

## Development

```
bin/php-dev            Entry point; bin/phpd is a symlink to it
shell/devenv.zsh       Stack switching, status and row helpers
shell/tools.zsh        doctor, sites, open, logs and db
shell/icons.zsh        Nerd Font and emoji icon sets for shell output
shell/completions/     Zsh completion for php-dev and phpd
src/menu.php           Interactive menu
src/MenuPrompt.php     Laravel Prompts select with descriptions and spacing
src/icons.php          Icon sets for the menu
src/install-zsh.php    Zsh installer
tests/run.zsh          Test suite
Formula/php-dev.rb     Homebrew formula

bin/php-dev.ps1        Windows entry point for PowerShell and Scoop; starts PowerShell 7
bin/php-dev.cmd        Windows entry point for cmd; bin/phpd.ps1 and phpd.cmd are copies
windows/php-dev.ps1    Windows command dispatch
windows/devenv.ps1     Stack switching, status, PATH and row helpers
windows/tools.ps1      doctor, sites, open, logs and db
windows/icons.ps1      Nerd Font and emoji icon sets
windows/menu.ps1       Interactive menu
windows/install.ps1    PowerShell profile installer
windows/profile.ps1    Shell integration: PATH, Tab completion and shortcuts
tests/run.ps1          Windows test suite
bucket/php-dev.json    Scoop manifest
```

Run the tests with `zsh tests/run.zsh` on macOS and `pwsh tests/run.ps1` on Windows. They fake ports and apps, so they don’t touch your running stack. CI runs them on macOS and Windows with GitHub Actions, along with `brew style` for the formula.

## Release through Homebrew

This repository is also the tap. The formula installs a Git tag, uses `composer.lock` to install Laravel Prompts, and links `phpd` next to `php-dev`. The current release is `v0.4.1`. `VERSION` holds the version that php-dev shows.

To publish a new release, for example `0.1.1`:

1. Commit and push your changes, and check that CI passes.
2. Set the version in `VERSION` to `0.1.1`. In `Formula/php-dev.rb`, set the `url` tag to `v0.1.1` and `version` to `0.1.1`. The tests check that the two match. Commit and push.
3. Tag that commit and push the tag:

   ```sh
   git tag -a v0.1.1 -m "php-dev 0.1.1"
   git push origin v0.1.1
   ```

4. Upgrade and test the installed package:

   ```sh
   brew update && brew upgrade php-dev
   brew test rajoyish/php-dev/php-dev
   ```

Users get the release from `brew upgrade php-dev`. Check the formula with `brew style Formula/php-dev.rb` before pushing; CI runs the same check.

[Homebrew tap documentation](https://docs.brew.sh/How-to-Create-and-Maintain-a-Tap)

## Release through Scoop

The same tag serves Scoop. `bucket/php-dev.json` installs the tag's source archive from GitHub. Its `autoupdate` section lets Scoop's `checkver` script fill in the version, URL and hash.

After you push the tag (step 3 above), for example `v0.2.0`:

1. Update the manifest from the new tag:

   ```powershell
   & "$(scoop prefix scoop)\bin\checkver.ps1" -App php-dev -Dir bucket -Update
   ```

   This sets `version`, `url`, `extract_dir` and `hash` for the newest tag on GitHub.

2. Commit and push `bucket/php-dev.json`.
3. Upgrade and test the installed package:

   ```powershell
   scoop update; scoop update php-dev
   php-dev --help; php-dev doctor
   ```

Users get the release from `scoop update php-dev`.

[Scoop bucket documentation](https://github.com/ScoopInstaller/Scoop/wiki/Buckets)
