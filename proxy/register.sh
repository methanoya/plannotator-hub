#!/bin/bash -p
# Register this sandbox's SSH public key with the plannotator-hub (needs the registration password).
#   register.sh [public-key-file]      default: ~/.ssh/plannotator-hub.pub (a key pair only for the hub, created if missing)
# Password: HUB_REGISTER_PASSWORD from the environment, otherwise asked on the terminal.
set -euo pipefail
DIR=$(cd "$(dirname "$0")" && pwd)
[ -f "$DIR/env" ] && . "$DIR/env"
die() { echo "register: $*" >&2; exit 1; }
: "${HUB_NAME:?run install.sh first}" "${HUB_SSH_HOST:?}" "${HUB_SSH_PORT:?}"

def=$HOME/.ssh/plannotator-hub.pub
pub=${1:-$def}
if [ ! -f "$pub" ]; then
  [ "$pub" = "$def" ] || die "no such file: $pub"
  mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
  ssh-keygen -q -t ed25519 -N '' -C "plannotator-hub $HUB_NAME" -f "$HOME/.ssh/plannotator-hub"
  echo "register: created ~/.ssh/plannotator-hub"
fi
pub=$(cd "$(dirname "$pub")" && pwd)/$(basename "$pub")   # the tunnel later runs from another directory
key=${pub%.pub}
[ -f "$key" ] || die "the private key $key (for $pub) is missing"

opts=(-p "$HUB_SSH_PORT" -o StrictHostKeyChecking=accept-new -o "UserKnownHostsFile=$HOME/.ssh/hub_known_hosts"
      -o PubkeyAuthentication=no -o PreferredAuthentications=password -o NumberOfPasswordPrompts=1)
if [ -n "${HUB_PROXY:-}" ]; then
  opts+=(-o "ProxyCommand=socat - PROXY:${HUB_PROXY%:*}:%h:%p,proxyport=${HUB_PROXY##*:}")
fi
askpass=""
if [ -n "${HUB_REGISTER_PASSWORD:-}" ]; then
  askpass=$(mktemp) && trap 'rm -f "$askpass"' EXIT
  printf '#!/bin/sh\nprintf "%%s\\n" "$HUB_REGISTER_PASSWORD"\n' > "$askpass" && chmod 700 "$askpass"
  export HUB_REGISTER_PASSWORD SSH_ASKPASS=$askpass SSH_ASKPASS_REQUIRE=force
elif ! [ -t 0 ] && ! { : >/dev/tty; } 2>/dev/null; then
  die "no terminal: set HUB_REGISTER_PASSWORD"
fi
ssh "${opts[@]}" "register@$HUB_SSH_HOST" "$HUB_NAME" < "$pub" || die "registration failed (see the message above; wrong password or hub unreachable)"
{ grep -v '^HUB_KEY=' "$DIR/env" || true; printf 'HUB_KEY=%s\n' "$key"; } > "$DIR/env.tmp" && mv -f "$DIR/env.tmp" "$DIR/env"
