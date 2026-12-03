#!/bin/sh
# TLS: a supplied pair in certs/ (e.g. mkcert) is used as is; otherwise a self-signed one,
# generated once into the tls volume. Plus the basic-auth file.
set -e
c=/etc/nginx/certs u=/etc/nginx/user-certs a=/etc/nginx/active
# HUB_CERT_NAMES: comma-separated host names and IPs for the self-signed cert (first = CN);
# localhost and 127.0.0.1 are always included. The cert is regenerated when the list changes.
names=$(printf '%s' "${HUB_CERT_NAMES:-localhost}" | tr -d ' ')
san="" cn=""
for n in $(printf '%s' "$names" | tr ',' ' '); do
  printf '%s' "$n" | grep -Eq '^[A-Za-z0-9.:-]+$' || { echo "hub-init: bad entry in HUB_CERT_NAMES: $n" >&2; exit 1; }
  [ -n "$cn" ] || cn=$n
  if printf '%s' "$n" | grep -Eq '^[0-9]+(\.[0-9]+){3}$|:'; then san="$san,IP:$n"; else san="$san,DNS:$n"; fi
done
case ",$san," in *,DNS:localhost,*) ;; *) san="$san,DNS:localhost";; esac
case ",$san," in *,IP:127.0.0.1,*) ;; *) san="$san,IP:127.0.0.1";; esac
san=${san#,}
mkdir -p $a
if [ -f $u/cert.pem ] && [ -f $u/key.pem ]; then src=$u
else
  { [ -f $u/cert.pem ] || [ -f $u/key.pem ]; } && echo "hub-init: certs/ needs both cert.pem and key.pem; using the self-signed cert" >&2
  if [ ! -f $c/cert.pem ] || [ "$(cat $c/names 2>/dev/null)" != "$san" ]; then
    openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=$cn" \
      -addext "subjectAltName=$san" -keyout $c/key.pem -out $c/cert.pem 2>/dev/null
    printf '%s' "$san" > $c/names
    echo "hub-init: self-signed cert for $san" >&2
  fi
  src=$c
fi
ln -sf $src/cert.pem $a/cert.pem && ln -sf $src/key.pem $a/key.pem
user=${HUB_USER:-hub}
case "$user" in *:*|"") echo "hub-init: HUB_USER must be non-empty and contain no ':'" >&2; exit 1;; esac
[ -n "$HUB_PASSWORD" ] || { echo "hub-init: HUB_PASSWORD is not set (.env)" >&2; exit 1; }
hash=$(printf '%s\n' "$HUB_PASSWORD" | openssl passwd -apr1 -stdin) || { echo "hub-init: hashing the password failed" >&2; exit 1; }
printf '%s:%s\n' "$user" "$hash" > /etc/nginx/htpasswd
