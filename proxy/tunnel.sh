#!/bin/bash -p
# Keeps this sandbox's tunnel to the plannotator-hub running. Called from /etc/sandbox-persistent.sh
# before every command: returns at once and silently; starts the tunnel only if none is running.
#   tunnel.sh           start if needed      tunnel.sh status | stop
unset BASH_ENV ENV HUB_REGISTER_PASSWORD   # never re-source the persistent file; drop the password
DIR=$(cd "$(dirname "$0")" && pwd)
LOCK=$DIR/tunnel.lock PIDF=$DIR/tunnel.pid LOG=$DIR/tunnel.log

case "${1:-}" in
  status)
    if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then
      # the loop's own lines: "<time> connect ..." before each attempt, "<time> exit N" after it
      case "$(grep -E '^[^ ]+ (connect|exit) ' "$LOG" | tail -n 1)" in
        *" connect "*) echo "tunnel: running, connected or connecting (pid $(cat "$PIDF"))" ;;
        *)             echo "tunnel: running, but failing to connect (pid $(cat "$PIDF")); see the log below" ;;
      esac
      tail -n 3 "$LOG"; exit 0
    fi
    echo "tunnel: not running"; exit 1 ;;
  stop)
    [ -f "$PIDF" ] && kill -- "-$(cat "$PIDF")" 2>/dev/null; rm -f "$PIDF"; echo "tunnel: stopped"; exit 0 ;;
  --loop)
    . "$DIR/env"
    echo $$ > "$PIDF"
    opts=(-N -p "$HUB_SSH_PORT" -i "$HUB_KEY" -o IdentitiesOnly=yes -o BatchMode=yes
          -o StrictHostKeyChecking=yes -o "UserKnownHostsFile=$HOME/.ssh/hub_known_hosts" -o ConnectTimeout=10
          -o ServerAliveInterval=30 -o ExitOnForwardFailure=yes
          -R "/run/hub/$HUB_NAME.sock:127.0.0.1:${PLANNOTATOR_PORT:-19432}")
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
