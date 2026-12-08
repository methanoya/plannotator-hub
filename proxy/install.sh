#!/bin/bash -p
# plannotator-hub sandbox setup. Run inside a sandbox, from a clone of this repo:
#   HUB_REGISTER_PASSWORD='...' proxy/install.sh [public-key-file]
# Does not install Plannotator (see PLANNOTATOR.md). Sets its variables, registers this sandbox's SSH
# key with the hub, and makes /etc/sandbox-persistent.sh keep the tunnel running. Safe to run again:
# a rerun restarts the tunnel with the new settings.
set -euo pipefail
unset BASH_ENV ENV   # scripts started from here must not re-source the persistent file

SRC=$(cd "$(dirname "$0")" && pwd)
HUB_SSH_HOST=${HUB_SSH_HOST:-}
HUB_SSH_KEY=${HUB_SSH_KEY:-}
HUB_SSH_PORT=${HUB_SSH_PORT:-2222}
HUB_NAME=${HUB_NAME:-${SANDBOX_NAME:-}}
HUB_DIR=${HUB_DIR:-$HOME/.plannotator-hub}
PERSIST=${HUB_PERSISTENT_FILE:-/etc/sandbox-persistent.sh}
PLANNOTATOR_PORT=${PLANNOTATOR_PORT:-19432}
OPEN='# >>> plannotator-hub >>>' CLOSE='# <<< plannotator-hub <<<'

die() { echo "install: $*" >&2; exit 1; }
[[ "$HUB_NAME" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ && "$HUB_NAME" != api && "$HUB_NAME" != assets ]] \
  || die "sandbox name '$HUB_NAME' is not a DNS label or is reserved (api, assets); set HUB_NAME"
[[ "$HUB_SSH_PORT" =~ ^[0-9]+$ && "$PLANNOTATOR_PORT" =~ ^[0-9]+$ ]] || die "ports must be numbers"
[ -n "$HUB_SSH_HOST" ] || die "set HUB_SSH_HOST (the host in 'Hub SSH:' of the human's message)"
[[ "$HUB_SSH_KEY" =~ ^[a-z0-9-]+\ [A-Za-z0-9+/]+=*$ ]] \
  || die "set HUB_SSH_KEY to the 'Hub SSH key:' line of the human's message (e.g. 'ssh-ed25519 AAAA...')"
for c in ssh ssh-keygen flock setsid; do command -v $c >/dev/null || die "$c is required"; done

# HTTP proxy the sandbox uses to reach the host (empty = connect directly)
proxy=""
case "$HUB_SSH_HOST" in localhost|127.*|::1) ;; *)
  p=${HTTPS_PROXY:-${https_proxy:-${HTTP_PROXY:-${http_proxy:-}}}}
  p=${p#*://}; p=${p%%/*}; p=${p##*@}
  if [ -n "$p" ]; then
    [[ "$p" == *:* ]] || die "proxy '$p' has no port"
    command -v socat >/dev/null || die "socat is required (to reach the hub through $p)"
    proxy=$p
  fi ;;
esac

touch "$PERSIST" 2>/dev/null || die "cannot write $PERSIST"

# Stop a running tunnel, install the scripts and settings, start again below
mkdir -p "$HUB_DIR"
[ -x "$HUB_DIR/tunnel.sh" ] && "$HUB_DIR/tunnel.sh" stop >/dev/null || true
install -m 755 "$SRC/register.sh" "$SRC/tunnel.sh" "$HUB_DIR/"
key=$( [ -f "$HUB_DIR/env" ] && . "$HUB_DIR/env" 2>/dev/null; printf '%s' "${HUB_KEY:-}" )   # keep a working key
{
  printf '%s=%s\n' HUB_NAME "$HUB_NAME" HUB_SSH_HOST "$HUB_SSH_HOST" HUB_SSH_PORT "$HUB_SSH_PORT" \
    HUB_PROXY "$proxy" HUB_PERSIST "$PERSIST"   # PLANNOTATOR_PORT lives only in $PERSIST
  [ -z "$key" ] || printf 'HUB_KEY=%s\n' "$key"
} > "$HUB_DIR/env"

# Plannotator settings + tunnel start, in one marked block (replaced on every run)
block="$OPEN
export PLANNOTATOR_REMOTE=0
export PLANNOTATOR_PORT=$PLANNOTATOR_PORT
export PLANNOTATOR_BROWSER=none
if [ -z \"\${HUB_HOOK:-}\" ] && [ -x \"$HUB_DIR/tunnel.sh\" ]; then
  HUB_HOOK=1 \"$HUB_DIR/tunnel.sh\" >/dev/null 2>&1 || true   # HUB_HOOK: bash scripts re-source this file (BASH_ENV)
fi
$CLOSE"
awk -v o="$OPEN" -v c="$CLOSE" '$0==o{skip=1} !skip{print} $0==c{skip=0}' "$PERSIST" > "$HUB_DIR/persist.tmp"
printf '%s\n' "$block" >> "$HUB_DIR/persist.tmp"
cat "$HUB_DIR/persist.tmp" > "$PERSIST" && rm -f "$HUB_DIR/persist.tmp"

# trust only the hub's SSH host key from the setup message
mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
if [ "$HUB_SSH_PORT" = 22 ]; then kh=$HUB_SSH_HOST; else kh="[$HUB_SSH_HOST]:$HUB_SSH_PORT"; fi
printf '%s %s\n' "$kh" "$HUB_SSH_KEY" > "$HOME/.ssh/hub_known_hosts"

rc=0
"$HUB_DIR/register.sh" "${1:-}" || rc=$?
"$HUB_DIR/tunnel.sh"
sleep 3
"$HUB_DIR/tunnel.sh" status || true
[ "$rc" = 0 ] || exit "$rc"
echo "Plannotator for this sandbox: <hub address from the human's message>/$HUB_NAME/"
echo "Next: restart every agent in this sandbox from a NEW shell (a new terminal or pane, or 'bash -l'),"
echo "so it gets PLANNOTATOR_PORT. Claude Code's /restart doesn't count. Check with: $HUB_DIR/tunnel.sh status"
