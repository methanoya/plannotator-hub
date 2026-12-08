#!/bin/sh
# Builds the basic-auth file from HUB_USER / HUB_PASSWORD; checks the certificate is there.
set -e
[ -f /etc/nginx/certs/cert.pem ] && [ -f /etc/nginx/certs/key.pem ] \
  || { echo "hub-init: hub/certs/cert.pem and key.pem are missing - run hub/install.sh" >&2; exit 1; }
user=${HUB_USER:-hub}
case "$user" in *:*|"") echo "hub-init: HUB_USER must be non-empty and contain no ':'" >&2; exit 1;; esac
[ -n "$HUB_PASSWORD" ] || { echo "hub-init: HUB_PASSWORD is not set (hub/.env)" >&2; exit 1; }
hash=$(printf '%s\n' "$HUB_PASSWORD" | openssl passwd -apr1 -stdin) || { echo "hub-init: hashing the password failed" >&2; exit 1; }
printf '%s:%s\n' "$user" "$hash" > /etc/nginx/htpasswd
# for the dashboard's "Connect a sandbox" box: the certificate key's pin and the SSH port
pin=$(openssl x509 -in /etc/nginx/certs/cert.pem -pubkey -noout | openssl pkey -pubin -outform der \
  | openssl dgst -sha256 -binary | openssl base64 -A)
printf '{"pin":"sha256//%s","sshPort":"%s"}\n' "$pin" "${HUB_SSH_PORT:-2222}" > /usr/share/nginx/hub/setup.json
