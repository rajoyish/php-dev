# ─────────────────────────────────────────────────────────────────────────────
# Copy MySQL databases between DBngin (the Herd stack) and Flock's MySQL or
# MariaDB. Sourced by devenv.zsh; the counterpart of windows/mysql.ps1.
#
# Both servers use port 3306, so they never run together: a copy dumps every
# database from the server that is up, swaps the servers, then imports the
# dumps. A database the target already has is replaced, after its old copy is
# saved; when an import fails, the saved copy is put back. Dumps and saved
# copies stay in ~/.config/devenv/mysql-copies/<time>-<from>-to-<to>/.
# ─────────────────────────────────────────────────────────────────────────────

typeset -g _DE_ROOT=${${(%):-%x}:A:h:h}
typeset -ga _DE_SYSTEM_DBS=(information_schema mysql performance_schema sys)
typeset -gi _DE_KEEP_COPIES=10

# The MySQL side of a stack: herd → dbngin, flock → flock
_de_mysql_side_of() { [[ $1 == herd ]] && print dbngin || print flock; }
_de_other_side()    { [[ $1 == dbngin ]] && print flock || print dbngin; }

# DBngin's bin directory, from the mysqld its launchd plist runs
_de_dbngin_bin() {
  local plist=$(_de_dbngin_plist) mysqld
  [[ -n $plist ]] && mysqld=$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments:0' "$plist" 2>/dev/null)
  if [[ -n $mysqld && -x $mysqld ]]; then print -r -- ${mysqld:h}; return; fi
  local -a bins=(/Users/Shared/DBngin/mysql/*/bin(N/n))
  print -r -- ${bins[-1]}
}

# _de_mysql_server <dbngin|flock>: fills $_de_srv with side, label, kind
# (mysql|mariadb), owner (as _de_port_owner names it), dump and client.
_de_mysql_server() {
  typeset -gA _de_srv=(side $1)
  local bin name f
  if [[ $1 == dbngin ]]; then
    bin=$(_de_dbngin_bin)
    _de_srv[kind]=mysql _de_srv[label]='DBngin MySQL' _de_srv[owner]=DBngin
  else
    name=$(_de_flock_db)
    local -a bins=("$_DE_FLOCK_HOME"/services/$name/*/bin(N/n))
    bin=${bins[-1]}
    _de_srv[kind]=$name _de_srv[owner]=Flock
    [[ $name == mariadb ]] && _de_srv[label]='Flock MariaDB' || _de_srv[label]='Flock MySQL'
  fi
  for f in mariadb-dump mysqldump; do [[ -n $bin && -x $bin/$f ]] && { _de_srv[dump]=$bin/$f; break; }; done
  for f in mariadb mysql;          do [[ -n $bin && -x $bin/$f ]] && { _de_srv[client]=$bin/$f; break; }; done
}

# _de_mysql_up <dbngin|flock>: is that server the one on :3306?
_de_mysql_up() {
  local owner=DBngin
  [[ $1 == flock ]] && owner=Flock
  [[ $(_de_port_owner 3306) == $owner* ]]
}

# _de_mysql_start <dbngin|flock>: start the server if nothing holds :3306.
_de_mysql_start() {
  _de_mysql_up $1 && return 0
  [[ $(_de_port_owner 3306) == free ]] || return 1
  if [[ $1 == dbngin ]]; then
    local plist=$(_de_dbngin_plist)
    [[ -n $plist ]] || return 1
    launchctl load "$plist" 2>/dev/null
  else
    _de_flock_service $(_de_flock_db) start || return 1
  fi
  _de_wait_port 3306 up 30
}

# _de_sql <client> <sql>: prints the rows (tab-separated, no header).
# On an error, prints the client's message to stderr and fails.
_de_sql() {
  local out
  out=$("$1" --user=root --host=127.0.0.1 --port=3306 --batch --skip-column-names --execute "$2" 2>&1) \
    || { print -r -- "$out" >&2; return 1; }
  [[ -n $out ]] && print -r -- "$out"
  return 0
}

_de_sql_name() { print -r -- "\`${1//\`/\`\`}\`"; }

# The last useful line of a tool's error output
_de_last_error() {
  grep -v -e 'Using a password' -e 'Deprecated program name' "$1" 2>/dev/null | grep . | tail -n 1
}

# _de_user_dbs <client>: the databases worth copying, one per line: all but the
# system schemas and an empty `test`.
_de_user_dbs() {
  local rows row name tables
  rows=$(_de_sql "$1" "SELECT s.schema_name, COUNT(t.table_name) FROM information_schema.schemata s LEFT JOIN information_schema.tables t ON t.table_schema = s.schema_name GROUP BY s.schema_name ORDER BY s.schema_name") || return 1
  for row in ${(f)rows}; do
    name=${row%%$'\t'*} tables=${row##*$'\t'}
    (( ${_DE_SYSTEM_DBS[(Ie)$name]} )) && continue
    [[ $name == test && $tables == 0 ]] && continue
    print -r -- "$name"
  done
}

# _de_dump <dump tool> <kind> <database> <file>; errors go to <file>.err
_de_dump() {
  local -a args=(--user=root --host=127.0.0.1 --port=3306 --single-transaction --routines --triggers --events
    --hex-blob --default-character-set=utf8mb4 --no-tablespaces "--result-file=$4" --databases "$3")
  [[ $2 == mysql ]] && args+=(--set-gtid-purged=OFF)
  "$1" $args 2>"$4.err"
}

# _de_import <client> <file>; errors go to <file>.err
_de_import() {
  "$1" --user=root --host=127.0.0.1 --port=3306 --default-character-set=utf8mb4 --max-allowed-packet=1G \
    <"$2" 2>"$2.err"
}

_de_size() {
  local -i bytes=$(( $(wc -c <"$1") ))
  if (( bytes >= 1048576 )); then printf '%.1f MB' $(( bytes / 1048576.0 ))
  else printf '%d KB' $(( bytes < 1024 ? 1 : bytes / 1024 )); fi
}

# Yes unless the person answers no; no when there's no terminal to ask in.
_de_confirm() {
  [[ -t 0 && -t 1 ]] || return 1
  local reply
  print -rn -- "  $1 [Y/n] "
  read -r reply
  [[ -z $reply || $reply == [Yy]* ]]
}

# Keep the newest $_DE_KEEP_COPIES copy folders.
_de_prune_copies() {
  local -a dirs=("${DEVENV_STATE:h}"/mysql-copies/*(N/On))
  (( $#dirs > _DE_KEEP_COPIES )) && rm -rf -- ${dirs[_DE_KEEP_COPIES + 1,-1]}
}

# Step 1 of a copy, while the source server is up: decide what to copy and dump it.
# _de_copy_start <from: dbngin|flock> <yes|ask> [database ...]
# Fills $_de_copy (from, to, dir, failed) and $_de_copy_names; fails when there is nothing to import.
_de_copy_start() {
  local from=$1 mode=$2; shift 2
  local -a only=("$@") names saved missing
  local to=$(_de_other_side $from) out n file list dir
  _de_mysql_server $from; local -A src=("${(@kv)_de_srv}")
  _de_mysql_server $to;   local -A dst=("${(@kv)_de_srv}")
  if [[ -z $src[dump] || -z $src[client] ]]; then _de_warn "Can't copy databases: $src[label]'s tools weren't found"; return 1; fi
  if [[ -z $dst[client] ]]; then _de_warn "Can't copy databases: $dst[label]'s tools weren't found"; return 1; fi
  if ! _de_mysql_start $from; then
    _de_warn "Can't copy databases: $src[label] isn't running (:3306 is $(_de_port_owner 3306))"
    return 1
  fi
  if ! out=$(_de_user_dbs "$src[client]" 2>&1); then
    _de_warn "Can't list $src[label]'s databases: ${${(f)out}[-1]}"
    return 1
  fi
  names=(${(f)out})
  if (( $#only )); then
    missing=(${only:|names})
    (( $#missing )) && _de_warn "$src[label] has no database ${(j:, :)missing}"
    names=(${names:*only})
  fi
  if (( ! $#names )); then _de_say "No databases to copy from $src[label]"; return 1; fi

  list="$#names database$( (( $#names != 1 )) && print s) (${(j:, :)names})"
  if [[ $mode == ask ]]; then
    _de_confirm "Copy $list from $src[label] to $dst[label]? Ones it has are replaced; old copies are saved." || return 1
  fi

  dir="${DEVENV_STATE:h}/mysql-copies/$(date +%Y%m%d-%H%M%S)-$from-to-$to"
  mkdir -p "$dir"
  _de_say "Saving $list from $src[label]…"
  for n in $names; do
    file="$dir/$n.sql"
    if _de_dump "$src[dump]" "$src[kind]" "$n" "$file"; then saved+=("$n")
    else _de_err "Couldn't dump $n: $(_de_last_error "$file.err")"; rm -f "$file"; fi
    rm -f "$file.err"
  done
  (( $#saved )) || return 1
  typeset -ga _de_copy_names=("${saved[@]}")
  typeset -gA _de_copy=(from $from to $to dir "$dir" failed $(( $#names - $#saved )))
}

# Step 2, once the target server is up: import what _de_copy_start saved.
_de_copy_finish() {
  local dir=$_de_copy[dir] out n dump ready backup
  local -i failed=$_de_copy[failed]
  _de_mysql_server $_de_copy[to]; local -A dst=("${(@kv)_de_srv}")
  if ! _de_mysql_up $_de_copy[to]; then
    _de_err "Databases not copied: $dst[label] isn't running. The dumps are in $dir"
    return 1
  fi
  if ! out=$(_de_user_dbs "$dst[client]" 2>&1); then
    _de_err "Can't list $dst[label]'s databases: ${${(f)out}[-1]}"
    return 1
  fi
  local -a existing=(${(f)out})

  _de_say "Copying into $dst[label]…"
  for n in $_de_copy_names; do
    dump="$dir/$n.sql" ready="$dir/$n.$dst[kind].sql" backup=
    if ! "${PHP_DEV_RUNTIME_PHP:-php}" "$_DE_ROOT/src/convert-dump.php" "$dump" "$ready" "$dst[kind]"; then
      _de_err "Couldn't prepare $n for $dst[label]"; (( failed++ )); rm -f "$ready"; continue
    fi
    if (( ${existing[(Ie)$n]} )); then
      mkdir -p "$dir/replaced"
      backup="$dir/replaced/$n.sql"
      if ! _de_dump "$dst[dump]" "$dst[kind]" "$n" "$backup"; then
        _de_err "Skipped $n: couldn't save $dst[label]'s copy first ($(_de_last_error "$backup.err"))"
        rm -f "$backup.err" "$ready"; (( failed++ )); continue
      fi
      rm -f "$backup.err"
      if ! out=$(_de_sql "$dst[client]" "DROP DATABASE $(_de_sql_name $n)" 2>&1); then
        _de_err "Skipped $n: couldn't replace it (${${(f)out}[-1]})"
        rm -f "$ready"; (( failed++ )); continue
      fi
    fi

    if _de_import "$dst[client]" "$ready"; then
      _de_ok "$n ${${backup:+replaced}:-copied} ($(_de_size "$dump"))"
      rm -f "$ready" "$ready.err"
      continue
    fi
    (( failed++ ))
    _de_err "Couldn't import $n: $(_de_last_error "$ready.err")"
    rm -f "$ready" "$ready.err"
    _de_sql "$dst[client]" "DROP DATABASE IF EXISTS $(_de_sql_name $n)" >/dev/null 2>&1
    if [[ -n $backup ]]; then
      if _de_import "$dst[client]" "$backup"; then _de_warn "Put $dst[label]'s previous $n back"
      else _de_err "Couldn't put the previous $n back; it is saved in $backup"; fi
      rm -f "$backup.err"
    fi
  done

  if (( failed )); then _de_warn "$failed database$( (( failed != 1 )) && print s) not copied. The dumps are in $dir"
  else _de_ok "Databases copied to $dst[label] (dumps and replaced copies: $dir)"; fi
  _de_prune_copies
  (( failed == 0 ))
}

# php-dev mysql migrate <dbngin|flock> [database ...]: copy into one server from
# the other, then give port 3306 back to whichever server had it.
devenv-mysql-migrate() {
  local to=$1; shift
  if [[ $to != (dbngin|flock) ]]; then _de_err 'usage: php-dev mysql migrate <dbngin|flock> [database ...]'; return 2; fi
  local from=$(_de_other_side $to) before=$(_de_port_owner 3306) now from_label to_label
  local -i code=1
  _de_mysql_server $from; from_label=$_de_srv[label]
  _de_mysql_server $to;   to_label=$_de_srv[label]
  _de_p "$_DE_I[mysql]%BCopying databases from $from_label to $to_label%b"

  if ! _de_mysql_up $from && ! _de_set_mysql $from; then _de_err "$from_label didn't start"; return 1; fi
  if _de_copy_start $from yes "$@"; then
    if _de_mysql_up $to || _de_set_mysql $to; then _de_copy_finish && code=0
    else _de_err "$to_label didn't start. The dumps are in $_de_copy[dir]"; fi
  elif (( $# == 0 )); then
    code=0
  fi

  # Leave port 3306 to the server that had it.
  now=$(_de_port_owner 3306)
  if [[ $before == DBngin* && $now != DBngin* ]]; then _de_set_mysql dbngin >/dev/null
  elif [[ $before == Flock* && $now != Flock* ]]; then _de_set_mysql flock >/dev/null; fi
  return $code
}
