#!/bin/sh
# TLS: a supplied pair in certs/ (e.g. mkcert) is used as is; otherwise a self-signed one,
# generated once into the tls volume. Plus the basic-auth file.
set -e
c=/etc/nginx/certs u=/etc/nginx/user-certs a=/etc/nginx/active h=${HUB_HOST:-localhost}
mkdir -p $a
if [ -f $u/cert.pem ] && [ -f $u/key.pem ]; then src=$u
else
  { [ -f $u/cert.pem ] || [ -f $u/key.pem ]; } && echo "hub-init: certs/ needs both cert.pem and key.pem; using the self-signed cert" >&2
  if [ ! -f $c/cert.pem ]; then
    openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=$h" \
      -addext "subjectAltName=DNS:$h,DNS:localhost,IP:127.0.0.1" -keyout $c/key.pem -out $c/cert.pem 2>/dev/null
  fi
  src=$c
fi
ln -sf $src/cert.pem $a/cert.pem && ln -sf $src/key.pem $a/key.pem
user=${HUB_USER:-hub}
case "$user" in *:*|"") echo "hub-init: HUB_USER must be non-empty and contain no ':'" >&2; exit 1;; esac
[ -n "$HUB_PASSWORD" ] || { echo "hub-init: HUB_PASSWORD is not set (.env)" >&2; exit 1; }
hash=$(printf '%s\n' "$HUB_PASSWORD" | openssl passwd -apr1 -stdin) || { echo "hub-init: hashing the password failed" >&2; exit 1; }
printf '%s:%s\n' "$user" "$hash" > /etc/nginx/htpasswd
