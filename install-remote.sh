#!/usr/bin/env bash
# install-remote.sh: run install.sh on every home host in hosts/definitions.nix
# (work hosts, isWork = true, are skipped).
#
# For each host it opens a detached tmux session (install-remote) on that host,
# pulls the latest dotfiles (jj or git, whichever the checkout uses) and runs
# ./install.sh there, then polls every session and shows which are running,
# done, failed or waiting for input (a sudo password, a [Y/n] prompt...).
# The sessions keep running if this script stops or the Mac sleeps.
#
# Watching redraws one table in place; when the output isn't a terminal (or
# it's too short) it prints a line only when a host's state changes. NO_COLOR turns off color.
#
# Usage:
#   ./install-remote.sh [-t] [host...]       start (all home hosts if none named), then watch
#   ./install-remote.sh status [-w] [host...]  show each session's state (-w: keep watching)
#   ./install-remote.sh attach <host>         attach to a host's session (detach: Ctrl-b d)
#   ./install-remote.sh clean [host...]       close finished sessions
#
#   -t   run install.sh -t (update the personal tools) instead of a plain install.sh
#
# Hosts are reached at their sshHost from hosts/definitions.nix (default: the
# host's name). The machine running this script is handled locally, no SSH.
# Each host needs tmux and the dotfiles at ~/code/dotfiles.

set -euo pipefail

SESSION=install-remote
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INTERVAL=10
# Share one SSH connection per host (kept 2 minutes after the last use), so a
# status watch reuses it instead of opening a new one every poll. Many new
# outbound SSH connections in a short time look like a scan to the UniFi IPS
# (ET SCAN Potential SSH Scan OUTBOUND: 5 in 120 s).
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=8
  -o ControlMaster=auto -o "ControlPath=$HOME/.ssh/install-remote-%C" -o ControlPersist=120)
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
# A pane's last line matching this means it's waiting for someone to type.
PROMPT_RE='(\[[Yy]/[Nn]\]|\[[yY]/[nN]\]|password|passphrase|\(yes/no|press (enter|return)|\?[[:space:]]*$)'

RED='' GREEN='' YELLOW='' BLUE='' BOLD='' DIM='' RESET=''
if [[ -t 1 && -z ${NO_COLOR:-} && ${TERM:-dumb} != dumb ]]; then
  RED=$'\e[31m' GREEN=$'\e[32m' YELLOW=$'\e[33m' BLUE=$'\e[34m'
  BOLD=$'\e[1m' DIM=$'\e[2m' RESET=$'\e[0m'
fi

die() {
  echo "install-remote: $*" >&2
  exit 1
}

usage() {
  sed -n '2,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

# "name target" lines for every host, from the flake.
all_hosts() {
  # shellcheck disable=SC2016 # ${n} is Nix, not shell
  nix eval --raw "$SCRIPT_DIR#lib.hosts" --apply \
    'hs: builtins.concatStringsSep "\n" (map (n: let h = hs.${n}; in n + " " + (if h.sshHost == null then n else h.sshHost) + (if h.isWork then " work" else " home")) (builtins.attrNames hs))'
}

# Resolve the hosts to act on: the named ones, or all. Work hosts (isWork =
# true) are always left out: their machines and policies are the employer's.
select_hosts() {
  local list name target kind want found
  list="$(all_hosts)" || die "couldn't read hosts from $SCRIPT_DIR (nix eval failed)"
  if [[ $# -eq 0 ]]; then
    while read -r name target kind; do
      [[ $kind == work ]] || echo "$name $target"
    done <<<"$list"
    return
  fi
  for want in "$@"; do
    found=false
    while read -r name target kind; do
      if [[ "$(tr '[:upper:]' '[:lower:]' <<<"$name")" == "$(tr '[:upper:]' '[:lower:]' <<<"$want")" ]]; then
        [[ $kind == work ]] && die "'$name' is a work host (isWork = true); install-remote skips work hosts. Run ./install.sh on it directly."
        echo "$name $target"
        found=true
      fi
    done <<<"$list"
    $found || die "unknown host '$want' (not in hosts/definitions.nix)"
  done
}

is_local() {
  local me
  me="$(hostname -s | tr '[:upper:]' '[:lower:]')"
  [[ "$(tr '[:upper:]' '[:lower:]' <<<"$1")" == "$me" ]]
}

# run_on <name> <target> [args...]: run the bash script on stdin on that host
# as a login shell (so nix, jj and tmux are on PATH), with args.
run_on() {
  local name=$1 target=$2
  shift 2
  if is_local "$name"; then
    bash -l -s -- "$@"
  else
    # The remote login shell may be fish: hand everything to bash on stdin.
    ssh "${SSH_OPTS[@]}" "$target" bash -l -s -- "$@"
  fi
}

# --- scripts that run on each host -------------------------------------------

# Starts the session. $1: session name; rest: install.sh args.
read -r -d '' START_SCRIPT <<'REMOTE' || true
set -eu
S=$1; shift
dir="$HOME/.cache/install-remote"
mkdir -p "$dir"
command -v tmux >/dev/null || { echo "ERR no tmux on this host"; exit 0; }
[ -f "$HOME/code/dotfiles/install.sh" ] || { echo "ERR no ~/code/dotfiles/install.sh"; exit 0; }
if tmux has-session -t "=$S" 2>/dev/null; then
  if [ "$(tmux display-message -p -t "=$S:" '#{pane_dead}')" = 0 ]; then
    echo "BUSY a previous run is still going (attach to see it)"; exit 0
  fi
  tmux kill-session -t "=$S"
fi
cat > "$dir/run.sh" <<'RUN'
#!/usr/bin/env bash
status="$HOME/.cache/install-remote/status"
rm -f "$status"
trap 'rc=$?; echo "$rc" > "$status"; echo; echo "== install-remote: finished, exit $rc"' EXIT
# Some hosts only set up Nix for fish: load it here if the login bash didn't.
if ! command -v nix >/dev/null; then
  unset __ETC_PROFILE_NIX_SOURCED
  for f in /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh "$HOME/.nix-profile/etc/profile.d/nix.sh"; do
    if [ -r "$f" ]; then . "$f"; break; fi
  done
fi
case ":$PATH:" in *":$HOME/.nix-profile/bin:"*) ;; *) PATH="$HOME/.nix-profile/bin:$PATH" ;; esac
export PATH
cd "$HOME/code/dotfiles"
echo "== $(hostname -s): pulling the latest dotfiles"
if [ -d .jj ]; then
  jj git fetch
  jj rebase -d main@origin
  if [ -n "$(jj log -r @ --no-graph -T 'if(conflict, "x")')" ]; then
    echo "jj: the working copy has conflicts after the rebase; resolve them, then rerun"
    exit 4
  fi
  jj log -r @- --no-graph -T 'commit_id.short() ++ " " ++ description.first_line() ++ "\n"'
elif [ -d .git ]; then
  git pull --ff-only
  git log -1 --oneline
else
  echo "~/code/dotfiles is neither a jj nor a git checkout"
  exit 2
fi
echo "== running ./install.sh $*"
./install.sh "$@"
RUN
chmod +x "$dir/run.sh"
# Start idle, keep the pane after it exits (to read its exit code), then run.
tmux new-session -d -s "$S" -x 200 -y 50 "sleep 3600"
tmux set-option -w -t "=$S:" remain-on-exit on >/dev/null
tmux respawn-pane -k -t "=$S:" "bash -l $dir/run.sh $*"
echo "OK started"
REMOTE

# Reports the session state. Line 1: "none" or "<pane_dead> <exit code>";
# then the last few non-blank lines of the pane.
read -r -d '' STATUS_SCRIPT <<'REMOTE' || true
S=$1
if ! command -v tmux >/dev/null || ! tmux has-session -t "=$S" 2>/dev/null; then
  echo none; exit 0
fi
tmux display-message -p -t "=$S:" '#{pane_dead} #{pane_dead_status}'
tmux capture-pane -p -t "=$S:" -S -60 | sed -e '/^[[:space:]]*$/d' -e '/^Pane is dead/d' | tail -n 3
REMOTE

read -r -d '' CLEAN_SCRIPT <<'REMOTE' || true
S=$1
if command -v tmux >/dev/null && tmux has-session -t "=$S" 2>/dev/null; then
  if [ "$(tmux display-message -p -t "=$S:" '#{pane_dead}')" = 1 ]; then
    tmux kill-session -t "=$S"; echo closed
  else
    echo "still running, left alone"
  fi
else
  echo "no session"
fi
REMOTE

# --- commands ------------------------------------------------------------------

cmd_start() {
  local args=() hosts=() name target list f line color tmp="$TMP/start"
  while [[ $# -gt 0 ]]; do
    case $1 in
      -t | --tools) args+=(-t) ;;
      -h | --help) usage ;;
      -*) die "unknown option $1 (see --help)" ;;
      *) hosts+=("$1") ;;
    esac
    shift
  done
  list="$(select_hosts ${hosts[@]+"${hosts[@]}"})" || exit 1
  mkdir -p "$tmp"
  echo "Starting ./install.sh ${args[*]:-} in tmux session '$SESSION' on each host..."
  while read -r name target; do
    (run_on "$name" "$target" "$SESSION" ${args[@]+"${args[@]}"} <<<"$START_SCRIPT" >"$tmp/$name" 2>&1 ||
      echo "ERR unreachable ($(tail -n 1 "$tmp/$name" 2>/dev/null))" >"$tmp/$name") &
  done <<<"$list"
  wait
  for f in "$tmp"/*; do
    line="$(grep -E '^(OK|ERR|BUSY)' "$f" | tail -n 1 || tail -n 1 "$f")"
    case $line in
      OK*) continue ;; # the status table shows it running
      BUSY*) color=$YELLOW ;;
      *) color=$RED ;;
    esac
    printf "  %-14s %s\n" "$(basename "$f")" "$color$line$RESET"
  done
  cmd_status -w ${hosts[@]+"${hosts[@]}"}
}

# poll <tmpdir> <host list>: ask every host for its state, one file per host.
poll() {
  local tmp=$1 list=$2 name target
  rm -f "$tmp"/*
  while read -r name target; do
    (run_on "$name" "$target" "$SESSION" <<<"$STATUS_SCRIPT" >"$tmp/$name" 2>/dev/null ||
      echo unreachable >"$tmp/$name") &
  done <<<"$list"
  wait
}

# read_state <file>: set icon, label, color and detail from one host's report.
read_state() {
  local first rest
  first="$(head -n 1 "$1")"
  rest="$(tail -n +2 "$1")"
  detail="$(tail -n 1 <<<"$rest")"
  case $first in
    none) icon="-" label="not started" color=$DIM detail="" ;;
    unreachable) icon="?" label="unreachable" color=$YELLOW detail="" ;;
    "1 0") icon="✓" label="done" color=$GREEN detail="" ;;
    1\ *)
      icon="✗" label="FAILED (exit ${first#1 })" color=$RED
      # The last line only repeats the exit code: show what came before it.
      detail="$(sed '/^== install-remote: finished/d' <<<"$rest" | tail -n 1)"
      ;;
    *)
      if grep -qiE "$PROMPT_RE" <<<"$detail"; then
        icon="!" label="WAITING FOR INPUT" color=$BOLD$YELLOW
      else
        icon="…" label="running" color=$BLUE
      fi
      ;;
  esac
}

cmd_status() {
  local watch=false hosts=() list tmp="$TMP/status" seen="$TMP/seen"
  local f name icon label color detail row table summary waiting
  local total finished failed running idle lost rows cols room height drawn=0
  while [[ $# -gt 0 ]]; do
    case $1 in
      -w | --watch) watch=true ;;
      -h | --help) usage ;;
      -*) die "unknown option $1 (see --help)" ;;
      *) hosts+=("$1") ;;
    esac
    shift
  done
  list="$(select_hosts ${hosts[@]+"${hosts[@]}"})" || exit 1
  mkdir -p "$tmp" "$seen"
  if $watch; then
    echo "${DIM}Ctrl-C stops watching; the installs keep going${RESET}"
  fi

  while true; do
    poll "$tmp" "$list"

    # Rows must not wrap, or redrawing would lose count of the lines.
    rows=0 cols=120
    if [[ -t 1 ]]; then
      read -r rows cols < <(stty size 2>/dev/null </dev/tty) || true
      [[ ${rows:-0} -gt 0 && ${cols:-0} -gt 0 ]] || rows=0 cols=120
      # Too short to hold the table: report changes instead of redrawing.
      [[ $rows -gt $(($(wc -l <<<"$list") + 3)) ]] || rows=0
    fi
    room=$((cols - 40))
    [[ $room -gt 0 ]] || room=0

    table="" waiting="" total=0 finished=0 failed=0 running=0 idle=0 lost=0
    for f in "$tmp"/*; do
      name="$(basename "$f")"
      read_state "$f"
      total=$((total + 1))
      case $icon in
        ✓) finished=$((finished + 1)) ;;
        ✗) failed=$((failed + 1)) ;;
        …) running=$((running + 1)) ;;
        !) running=$((running + 1)) waiting="$waiting $name" ;;
        \?) lost=$((lost + 1)) ;;
        *) idle=$((idle + 1)) ;;
      esac
      # The icon stays out of the padding: printf may count bytes, not characters.
      printf -v row "  %-14s %s %-18s%s %s" "$name" "$color$icon" "$label" "$RESET" \
        "$DIM${detail:0:room}$RESET"
      table+="$row"$'\n'
      # Not redrawing in place: report only the hosts whose state changed.
      if $watch && [[ $rows -eq 0 && "$(cat "$seen/$name" 2>/dev/null)" != "$label" ]]; then
        echo "$(date +%H:%M:%S)$row"
      fi
      echo "$label" >"$seen/$name"
    done

    summary="$GREEN$finished done$RESET"
    [[ $running -eq 0 ]] || summary+=", $BLUE$running running$RESET"
    [[ $failed -eq 0 ]] || summary+=", $RED$failed failed$RESET"
    [[ $lost -eq 0 ]] || summary+=", $YELLOW$lost unreachable$RESET"
    [[ $idle -eq 0 ]] || summary+=", $DIM$idle not started$RESET"
    table+="  $DIM$(date +%H:%M:%S)$RESET  $summary"$'\n'
    height=$((total + 1))
    for name in $waiting; do
      table+="  $YELLOW$name needs input:$RESET ./install-remote.sh attach $name"$'\n'
      height=$((height + 1))
    done

    if ! $watch; then
      printf '%s' "$table"
    elif [[ $rows -gt 0 ]]; then
      # Back to the top of the previous table, clear it, draw the new one.
      [[ $drawn -eq 0 ]] || printf '\e[%dA\e[J' "$drawn"
      printf '%s' "$table"
      drawn=$height
    fi

    if [[ $running -eq 0 ]]; then
      if $watch; then echo "Nothing left running: $summary"; fi
      break
    fi
    $watch || break
    sleep "$INTERVAL"
  done
}

cmd_attach() {
  [[ $# -eq 1 ]] || die "attach takes one host"
  local name target list
  list="$(select_hosts "$1")" || exit 1
  read -r name target <<<"$list"
  if is_local "$name"; then
    exec tmux attach -t "=$SESSION"
  fi
  exec ssh -t "$target" tmux attach -t "=$SESSION"
}

cmd_clean() {
  local name target list
  list="$(select_hosts "$@")" || exit 1
  while read -r name target; do
    printf "  %-14s %s\n" "$name" "$(run_on "$name" "$target" "$SESSION" <<<"$CLEAN_SCRIPT" 2>/dev/null || echo unreachable)"
  done <<<"$list"
}

case ${1:-} in
  status) shift; cmd_status "$@" ;;
  attach) shift; cmd_attach "$@" ;;
  clean) shift; cmd_clean "$@" ;;
  -h | --help | help) usage ;;
  *) cmd_start "$@" ;;
esac
