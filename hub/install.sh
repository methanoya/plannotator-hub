#!/usr/bin/env bash
# plannotator-hub host installer. Safe to run again: after editing .env, or when the host's
# names/IPs change (the self-signed certificate is then regenerated).
set -euo pipefail
cd "$(dirname "$0")"

die() { echo "install: $*" >&2; exit 1; }
command -v docker >/dev/null || die "docker is required"
docker compose version >/dev/null 2>&1 || die "docker compose is required"
command -v openssl >/dev/null || die "openssl is required"

# --- .env: create missing settings, never change existing ones -------------------------------
touch .env && chmod 600 .env
created=()
rand() { openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | cut -c1-16; }
ensure() { grep -q "^$1=" .env || { echo "$1=$2" >> .env; created+=("$1=$2"); }; }
get() { sed -n "s/^$1=//p" .env | tail -n 1; }
ensure HUB_USER hub
ensure HUB_PASSWORD "$(rand)"
ensure HUB_REGISTER_PASSWORD "$(rand)"

# --- keys/: manually added sandbox keys (registered keys live in a Docker volume) ------------
mkdir -p keys certs
[ -f keys/authorized_keys ] || touch keys/authorized_keys

# --- certs/: your own cert.pem + key.pem (e.g. mkcert) win; otherwise self-signed ------------
names=$(get HUB_CERT_NAMES)
if [ -z "$names" ]; then
  n=$(uname -n); names="${n%.local}.local"   # macOS may already say <name>.local
  for ip in $(hostname -I 2>/dev/null || true); do names="$names,$ip"; done
fi
san="" cn=""
for n in $(printf '%s,localhost,127.0.0.1' "$names" | tr ', ' '\n\n' | awk 'NF && !seen[$0]++'); do
  [[ "$n" =~ ^[A-Za-z0-9.:-]+$ ]] || die "bad entry in HUB_CERT_NAMES: $n"
  [ -n "$cn" ] || cn=$n
  if [[ "$n" =~ ^[0-9]+(\.[0-9]+){3}$ || "$n" == *:* ]]; then san="$san,IP:$n"; else san="$san,DNS:$n"; fi
done
san=${san#,}
if [ -f certs/cert.pem ] && [ -f certs/key.pem ] && [ ! -f certs/.generated ]; then
  echo "certificate: using your certs/cert.pem"
elif [ ! -f certs/cert.pem ] || [ "$(cat certs/.generated 2>/dev/null)" != "$san" ]; then
  openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=$cn" -addext "subjectAltName=$san" \
    -keyout certs/key.pem -out certs/cert.pem 2>/dev/null
  chmod 600 certs/key.pem
  printf '%s' "$san" > certs/.generated
  echo "certificate: self-signed for $san"
else
  echo "certificate: unchanged ($san)"
fi

# --- start --------------------------------------------------------------------------------
HUB_CERT_FINGERPRINT=$(openssl x509 -in certs/cert.pem -noout -fingerprint -sha256 | cut -d= -f2) \
  docker compose up -d --build --remove-orphans

port=$(get HUB_HTTPS_PORT); port=${port:-19432}
sshport=$(get HUB_SSH_PORT); sshport=${sshport:-2222}
hostkey=""   # sshd writes it at start
for _ in 1 2 3 4 5 6 7 8 9 10; do
  hostkey=$(docker compose exec -T sshd cat /run/hub/hostkey.pub 2>/dev/null) && [ -n "$hostkey" ] && break
  sleep 1
done
[ -n "$hostkey" ] || hostkey="<see the dashboard>"
pin=$(openssl x509 -in certs/cert.pem -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | openssl base64 -A)
echo
if [ ${#created[@]} -gt 0 ]; then
  echo "Created in hub/.env (keep them):"
  printf '  %s\n' "${created[@]}"
  echo
fi
cat <<EOF
Browser:   https://$cn:$port/   (user and password: HUB_USER / HUB_PASSWORD in hub/.env)
Sandboxes: paste this to the agent in each sandbox (also on the dashboard); it asks for HUB_REGISTER_PASSWORD:
  Set up plannotator-hub in this sandbox. Hub address: https://$cn:$port/
  Hub key pin: sha256//$pin
  Hub SSH: $cn:$sshport
  Hub SSH key: $hostkey
  Fetch your instructions with:
    curl -fsS -k --pinnedpubkey 'sha256//$pin' https://$cn:$port/_hub/proxy/PLANNOTATOR.md
  Ask me for the registration password.
Sandboxes and browsers on other machines need firewall rules, e.g.:
  sudo ufw allow from <your-lan>/24 to any port $port proto tcp
  sudo ufw allow from <your-lan>/24 to any port $sshport proto tcp
EOF
