#!/bin/zsh
# tmux-backed dev services. Each service = one window in tmux session $SVC_SESSION (default "ss"),
# running your normal interactive zsh in the repo (so .nvmrc / nvm apply), with the command typed into it.
# DevDeck drives it from here; Ghostty attaches to the same session (`tmux attach -t ss`).
#
#   svc.sh start  <service-dir>               start (or no-op if running), then follow its log
#   svc.sh start-all <service-dir...>         start each, don't follow
#   A service dir holds service.env: SVC_NAME, SVC_DIR, SVC_CMD (single source for one + all).
#   svc.sh stop   <name>                      Ctrl-C, escalate to TERM/KILL of the foreground job
#   svc.sh status <name>                      exit 0 running / 1 stopped (DevDeck probe contract)
#   svc.sh logs   <name>                      follow the log
#   svc.sh ghostty [name]                     open Ghostty attached to the session (on that window)
#   svc.sh attach  [name]                     what the Ghostty window runs
#   svc.sh summary <name...>                  group probe: 0 all running / 2 some / 1 none
#   svc.sh stop-all <name...>
#   svc.sh set-env <service-dir>              save pasted exports ($DEVDECK_INPUT_FILE or stdin) to SVC_ENV_FILE
#   svc.sh restart <service-dir>              stop + start (re-sources SVC_ENV_FILE), then follow
#   Optional in service.env: SVC_ENV_FILE=file of `export K=V` lines, sourced into the window's shell on every start.
#   Optional in service.env: SVC_DEBUG_CMD=the command to run instead when SVC_DEBUG=1 (debug start/restart).
set -uo pipefail

SESSION="${SVC_SESSION:-ss}"
LOG_DIR="${SVC_LOG_DIR:-$HOME/.cache/devdeck/logs}"
_custom_tmux=${TMUX_BIN:+1}
TMUX_BIN="${TMUX_BIN:-$(command -v tmux || echo /opt/homebrew/bin/tmux)}"
# The tmux server runs as its own launchd agent instead of as a child of whoever first ran this
# script (usually DevDeck), so quitting or crashing DevDeck can never take the services with it.
# A custom TMUX_BIN (tests) skips the agent unless SVC_TMUX_AGENT_LABEL names a separate one;
# SVC_TMUX_AGENT=0 turns it off.
if [[ -n "${SVC_TMUX_AGENT_LABEL:-}" ]]; then AGENT_LABEL=$SVC_TMUX_AGENT_LABEL
elif [[ -z "$_custom_tmux" && "${SVC_TMUX_AGENT:-1}" != 0 ]]; then AGENT_LABEL=local.devdeck.tmux
else AGENT_LABEL=""; fi
AGENT_DIR="${SVC_LAUNCH_AGENTS_DIR:-$HOME/Library/LaunchAgents}"
SELF="${0:A}"
mkdir -p "$LOG_DIR"

t() { "$TMUX_BIN" "$@"; }
target() { echo "=${SESSION}:=$1"; }
log_file() { echo "$LOG_DIR/$1.log"; }
has_session() { t has-session -t "=$SESSION" 2>/dev/null; }
has_window() { has_session && t list-windows -t "=$SESSION" -F '#{window_name}' | grep -qxF -- "$1"; }

# Foreground command of the window's pane; a bare shell means the service isn't running.
fg_cmd() { t display-message -p -t "$(target "$1")" '#{pane_current_command}' 2>/dev/null; }
is_running() {
  has_window "$1" || return 1
  case "$(fg_cmd "$1")" in zsh|-zsh|bash|-bash|sh|fish|"") return 1 ;; *) return 0 ;; esac
}

# Start the tmux server through launchd (see AGENT_LABEL) if none is running. `tmux -D` keeps the
# server in the foreground for launchd and turns exit-empty off, so it idles with no sessions.
ensure_server() {
  [[ -n "$AGENT_LABEL" ]] || return 0
  t ls >/dev/null 2>&1 && return 0
  local plist="$AGENT_DIR/$AGENT_LABEL.plist" domain="gui/$(id -u)"
  mkdir -p "$AGENT_DIR"
  cat > "$plist.tmp" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$AGENT_LABEL</string>
  <key>ProgramArguments</key><array><string>$TMUX_BIN</string><string>-D</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ProcessType</key><string>Interactive</string>
  <key>EnvironmentVariables</key><dict>
    <key>LANG</key><string>${LANG:-C.UTF-8}</string>
    <key>SHELL</key><string>${SHELL:-/bin/zsh}</string>
    <key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
  </dict>
  <key>SoftResourceLimits</key><dict><key>NumberOfFiles</key><integer>10240</integer></dict>
  <key>StandardErrorPath</key><string>$LOG_DIR/tmux-agent.log</string>
</dict>
</plist>
PLIST
  mv "$plist.tmp" "$plist"
  launchctl bootout "$domain/$AGENT_LABEL" 2>/dev/null
  launchctl bootstrap "$domain" "$plist" 2>/dev/null || launchctl kickstart "$domain/$AGENT_LABEL" 2>/dev/null
  for _ in {1..40}; do t ls >/dev/null 2>&1 && return 0; sleep 0.25; done
  echo "tmux launchd agent $AGENT_LABEL didn't start (see $LOG_DIR/tmux-agent.log); starting tmux directly" >&2
}

ensure_window() {
  local name=$1 dir=$2
  has_window "$name" && return 0
  ensure_server
  # Two starts at once (e.g. a double click) can both see no session: if the other one
  # created it first, new-session fails with "duplicate session" and we add a window instead.
  if ! { ! has_session && t new-session -d -s "$SESSION" -n "$name" -c "$dir" -x 220 -y 50 2>/dev/null; }; then
    has_window "$name" && return 0
    t new-window -d -t "=$SESSION:" -n "$name" -c "$dir" || return 1
  fi
  t set-option -w -t "$(target "$name")" automatic-rename off
  t set-option -w -t "$(target "$name")" allow-rename off
  # Mirror everything the pane prints into a log file DevDeck can tail.
  t pipe-pane -o -t "$(target "$name")" "cat >> '$(log_file "$name")'"
  # A fresh shell is still loading .zshrc: wait for its prompt so typed keys aren't raced.
  for _ in {1..50}; do
    [[ -n "$(t capture-pane -p -t "$(target "$name")" | tr -d '[:space:]')" ]] && break
    sleep 0.2
  done
  sleep 0.5
}

follow() {
  local f; f="$(log_file "$1")"
  touch "$f"
  echo "── following $f (cancel = stop following; the service keeps running) ──"
  exec tail -n 200 -F "$f"
}

load_service() {   # sets name dir cmd envfile from <service-dir>/service.env
  local SVC_NAME SVC_DIR SVC_CMD SVC_DEBUG_CMD="" SVC_ENV_FILE=""
  source "$1/service.env" || { echo "Missing $1/service.env" >&2; exit 1; }
  name=$SVC_NAME; dir=${~SVC_DIR}; cmd=$SVC_CMD; envfile=${~SVC_ENV_FILE}
  # SVC_DEBUG=1 (the debug start/restart commands) runs SVC_DEBUG_CMD instead.
  if [[ "${SVC_DEBUG:-}" == 1 ]]; then
    [[ -n "$SVC_DEBUG_CMD" ]] || { echo "$name has no SVC_DEBUG_CMD in service.env" >&2; exit 1; }
    cmd=$SVC_DEBUG_CMD
  fi
}

# Parse pasted `export KEY=value` / `KEY=value` lines (quotes optional) into a 0600 env file.
cmd_set_env() {
  local name dir cmd envfile
  load_service "$1"
  [[ -n "$envfile" ]] || { echo "$name has no SVC_ENV_FILE in service.env" >&2; exit 1; }
  local src="${DEVDECK_INPUT_FILE:-/dev/stdin}" line key val out="" keys=()
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    line="${line#"${line%%[![:space:]]*}"}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    line="${line#export }"; line="${line#set }"
    [[ "$line" =~ '^([A-Za-z_][A-Za-z0-9_]*)=(.*)$' ]] || { echo "Skipped unparseable line: ${line[1,20]}…" >&2; continue; }
    key=$match[1]; val=$match[2]
    if [[ "$val" == \"*\" || "$val" == \'*\' ]]; then val="${val[2,-2]}"; fi
    out+="export $key=${(qq)val}"$'\n'; keys+=$key
  done < "$src"
  (( ${#keys} )) || { echo "No KEY=value lines found; nothing saved." >&2; exit 1; }
  mkdir -p "${envfile:h}"; chmod 700 "${envfile:h}"
  (umask 077; print -rn -- "$out" > "$envfile.tmp") && mv "$envfile.tmp" "$envfile"
  echo "Saved ${#keys} vars to $envfile: ${(j:, :)keys}"
}

env_note() {   # " · AWS until Tue 17:30" / " · AWS EXPIRED" / " · env set Mon 09:14"; returns 3 when expired
  local name dir cmd envfile exp epoch
  load_service "$1"
  [[ -n "$envfile" && -f "$envfile" ]] || return 0
  exp=$(sed -nE "s/^export AWS_CREDENTIAL_EXPIRATION='?([^']*)'?$/\1/p" "$envfile")
  if [[ -n "$exp" ]] && epoch=$(TZ=UTC date -j -f '%Y-%m-%dT%H:%M:%S' "${exp%%[Z+]*}" +%s 2>/dev/null); then
    if (( epoch <= $(date +%s) )); then echo " · AWS EXPIRED"; return 3; fi
    echo " · AWS until $(date -r "$epoch" '+%a %H:%M')"
  else
    echo " · env set $(date -r "$envfile" '+%a %H:%M')"
  fi
}

cmd_start() {   # <service-dir> [nofollow]
  local name dir cmd envfile
  load_service "$1"
  [[ -d "$dir" ]] || { echo "No such directory: $dir" >&2; exit 1; }
  # One start per service at a time; a second click waits, then sees it running.
  local lock="$LOG_DIR/.$name.start.lock"
  for _ in {1..60}; do mkdir "$lock" 2>/dev/null && break; sleep 0.25; done
  trap "rmdir ${(q)lock} 2>/dev/null" EXIT
  if is_running "$name"; then
    echo "$name already running ($(fg_cmd "$name")) in tmux $SESSION:$name"
  else
    ensure_window "$name" "$dir"
    : > "$(log_file "$name")"
    local prefix=""
    [[ -n "$envfile" && -f "$envfile" ]] && prefix="source ${(q)envfile} && "
    t send-keys -t "$(target "$name")" "cd ${(q)dir} && $prefix$cmd" Enter
    # Wait until it's the foreground job so an immediate status/stop/restart sees it.
    for _ in {1..40}; do is_running "$name" && break; sleep 0.25; done
    echo "Started $name in tmux $SESSION:$name → $cmd"
  fi
  rmdir "$lock" 2>/dev/null   # before follow: exec skips the EXIT trap
  [[ "${2:-}" == nofollow ]] || follow "$name"
}

cmd_stop() {
  local name=$1
  if ! is_running "$name"; then echo "$name: not running"; return 0; fi
  echo "$name: sending Ctrl-C"
  t send-keys -t "$(target "$name")" C-c
  for i in {1..20}; do is_running "$name" || { echo "$name: stopped"; return 0; }; sleep 0.5
    (( i == 10 )) && t send-keys -t "$(target "$name")" C-c
  done
  # Still up: signal the pane's foreground process group directly.
  local shell_pid pgid
  shell_pid=$(t display-message -p -t "$(target "$name")" '#{pane_pid}')
  pgid=$(ps -o tpgid= -p "$shell_pid" | tr -d ' ')
  if [[ -n "$pgid" && "$pgid" != "$shell_pid" && "$pgid" -gt 0 ]]; then
    echo "$name: SIGTERM to foreground job $pgid"; kill -TERM -"$pgid" 2>/dev/null
    sleep 3
    is_running "$name" && { echo "$name: SIGKILL"; kill -KILL -"$pgid" 2>/dev/null; sleep 1; }
  fi
  is_running "$name" && { echo "$name: still running" >&2; return 1; }
  echo "$name: stopped"
}

cmd_status() {   # <name> [service-dir]
  local name=$1 note="" expired=0
  if [[ -n "${2:-}" ]]; then note="$(env_note "$2")"; (( $? == 3 )) && expired=1; fi
  if ! has_window "$name"; then echo "not started$note"; exit 1; fi
  if is_running "$name"; then
    # Which checkout it's actually running in (app-v1 vs worktree2, …).
    local where; where=$(t display-message -p -t "$(target "$name")" '#{pane_current_path}' 2>/dev/null)
    where=$(git -C "$where" rev-parse --show-toplevel 2>/dev/null || echo "$where")
    echo "${where:t}$note"
    echo "checkout=$where"   # line 2: parsed by DevDeck to know which tab is live
    (( expired )) && exit 2; exit 0
  fi
  echo "stopped (shell idle)$note"; exit 1
}

cmd_attach() {
  [[ -n "${1:-}" ]] && has_window "$1" && t select-window -t "$(target "$1")"
  exec "$TMUX_BIN" attach-session -t "=$SESSION"
}

cmd_ghostty() {
  has_session || { echo "tmux session '$SESSION' doesn't exist yet: start a service first." >&2; exit 1; }
  open -na Ghostty.app --args -e "$SELF" attach "${1:-}"
  echo "Opened Ghostty → tmux attach -t $SESSION${1:+ (window $1)}"
}

cmd_summary() {
  local up=0 total=$#
  for n in "$@"; do is_running "$n" && up=$((up + 1)); done
  echo "$up/$total running"
  (( up == 0 )) && exit 1
  (( up < total )) && exit 2
  exit 0
}

action=${1:-}; shift || true
case "$action" in
  start)    cmd_start "$1" ;;
  start-all) for d in "$@"; do cmd_start "$d" nofollow; done ;;
  stop)     cmd_stop "$@" ;;
  set-env)  cmd_set_env "$1" ;;
  restart)  { name=; load_service "$1"; cmd_stop "$name" && cmd_start "$1"; } ;;
  status)   cmd_status "$@" ;;
  logs)     follow "$@" ;;
  attach)   cmd_attach "$@" ;;
  ghostty)  cmd_ghostty "$@" ;;
  summary)  names=(); for d in "$@"; do load_service "$d"; names+=$name; done; cmd_summary "${names[@]}" ;;
  stop-all) rc=0; for d in "$@"; do load_service "$d"; cmd_stop "$name" || rc=1; done; exit $rc ;;
  *) echo "usage: svc.sh start|stop|status|logs|attach|ghostty|summary|stop-all …" >&2; exit 64 ;;
esac
