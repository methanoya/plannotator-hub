#!/bin/bash -p
# Keeps this sandbox's tunnel to the plannotator-hub running. Called from /etc/sandbox-persistent.sh
# before every command: returns at once and silently; starts the tunnel only if none is running.
#   tunnel.sh           start if needed      tunnel.sh status | stop
unset BASH_ENV ENV HUB_REGISTER_PASSWORD   # never re-source the persistent file; drop the password
DIR=$(cd "$(dirname "$0")" && pwd)
LOCK=$DIR/tunnel.lock PIDF=$DIR/tunnel.pid LOG=$DIR/tunnel.log

# PLANNOTATOR_PORT has one home: the hub block of the persistent file, where the agents get it too.
# Read, never sourced (sourcing would run the hook).
plannotator_port() {
  local p
  p=$(sed -n '/^# >>> plannotator-hub >>>$/,/^# <<< plannotator-hub <<<$/s/^export PLANNOTATOR_PORT=//p' \
    "${HUB_PERSIST:-/etc/sandbox-persistent.sh}" 2>/dev/null | tail -n 1)
  echo "${p:-19432}"
}

# Is Plannotator where the tunnel looks? Agents started without the hub's variables open their
# reviews on a random port. Checks each agent's own environment: $PLANNOTATOR_PORT in a shell says
# nothing about the agent process that started it.
plannotator_check() {
  local port drift="" p
  port=$( . "$DIR/env" 2>/dev/null; plannotator_port )
  if (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
    echo "plannotator: a review is open on port $port"
  else
    echo "plannotator: no review open on port $port (normal between reviews)"
  fi
  for p in $(pgrep -u "$(id -u)" -x 'claude|codex|opencode|plannotator'); do
    tr '\0' '\n' < "/proc/$p/environ" 2>/dev/null | grep -qx "PLANNOTATOR_PORT=$port" && continue
    drift="$drift  $(cat "/proc/$p/comm" 2>/dev/null) (pid $p)\n"
  done
  [ -z "$drift" ] && return 0
  printf 'WARNING: these run without PLANNOTATOR_PORT=%s, so their reviews open on a random port\n' "$port"
  printf 'that the hub cannot reach (the dashboard shows "no review open"):\n%b' "$drift"
  cat <<EOF
To fix, ask the human to restart each agent from a NEW shell: a new terminal or pane, or run
'bash -l' first. Claude Code's /restart, or restarting in the same shell, does not count. Or set
PLANNOTATOR_PORT=$port, PLANNOTATOR_REMOTE=0 and PLANNOTATOR_BROWSER=none in the agent's own
settings (Claude Code: the "env" block of ~/.claude/settings.json).
EOF
}

case "${1:-}" in
  status)
    rc=1
    if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then
      # the loop's own lines: "<time> connect ..." before each attempt, "<time> exit N" after it
      case "$(grep -E '^[^ ]+ (connect|exit) ' "$LOG" | tail -n 1)" in
        *" connect "*) echo "tunnel: running, connected or connecting (pid $(cat "$PIDF"))" ;;
        *)             echo "tunnel: running, but failing to connect (pid $(cat "$PIDF")); see the log below" ;;
      esac
      tail -n 3 "$LOG"; rc=0
    else
      echo "tunnel: not running"
    fi
    plannotator_check
    exit $rc ;;
  stop)
    [ -f "$PIDF" ] && kill -- "-$(cat "$PIDF")" 2>/dev/null; rm -f "$PIDF"; echo "tunnel: stopped"; exit 0 ;;
  --loop)
    . "$DIR/env"
    PLANNOTATOR_PORT=$(plannotator_port)
    echo $$ > "$PIDF"
    opts=(-N -p "$HUB_SSH_PORT" -i "$HUB_KEY" -o IdentitiesOnly=yes -o BatchMode=yes
          -o StrictHostKeyChecking=yes -o "UserKnownHostsFile=$HOME/.ssh/hub_known_hosts" -o ConnectTimeout=10
          -o ServerAliveInterval=30 -o ExitOnForwardFailure=yes
          -R "/run/hub/$HUB_NAME.sock:127.0.0.1:$PLANNOTATOR_PORT")
    [ -n "${HUB_PROXY:-}" ] && opts+=(-o "ProxyCommand=socat - PROXY:${HUB_PROXY%:*}:%h:%p,proxyport=${HUB_PROXY##*:}")
    while :; do
      [ "$(stat -c %s "$LOG" 2>/dev/null || echo 0)" -gt 1000000 ] && : > "$LOG"
      echo "$(date -u +%FT%TZ) connect $HUB_SSH_HOST:$HUB_SSH_PORT as $HUB_NAME"
      ssh "${opts[@]}" "tunnel@$HUB_SSH_HOST"; rc=$?
      echo "$(date -u +%FT%TZ) exit $rc"
      sleep 5
    done ;;
esac

# start if needed: whoever gets the lock starts the loop, which keeps holding it
exec 9>>"$LOCK" 2>/dev/null || exit 0
flock -n 9 || exit 0
grep -q '^HUB_KEY=' "$DIR/env" 2>/dev/null || exit 0      # not registered yet
setsid "$0" --loop >>"$LOG" 2>&1 </dev/null &
exit 0
