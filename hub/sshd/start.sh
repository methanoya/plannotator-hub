#!/bin/sh
set -e
k=/etc/ssh/keys/ssh_host_ed25519_key
mkdir -p /etc/ssh/keys
[ -f $k ] || ssh-keygen -q -t ed25519 -N '' -f $k          # persisted in the hostkeys volume
mkdir -p /run/hub /var/lib/hub
rm -f /run/hub/*.sock                                      # tunnels died with the old container
chown tunnel /run/hub && chmod 755 /run/hub
cut -d' ' -f1,2 $k.pub > /run/hub/hostkey.pub              # for the dashboard's setup message
touch /var/lib/hub/registered_keys
chown register /var/lib/hub /var/lib/hub/registered_keys
chmod 755 /var/lib/hub && chmod 644 /var/lib/hub/registered_keys
if [ -n "$HUB_REGISTER_PASSWORD" ]; then
  printf 'register:%s\n' "$HUB_REGISTER_PASSWORD" | chpasswd -c sha512
else
  passwd -l register >/dev/null
  echo "start: HUB_REGISTER_PASSWORD is empty - registration is off" >&2
fi
exec /usr/sbin/sshd -D -e
