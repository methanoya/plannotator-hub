# Tunnel endpoint: sandboxes connect with `ssh -N -R /run/hub/<name>.sock:...`
FROM alpine:3.22
RUN apk add --no-cache openssh-server \
 && adduser -D -s /bin/sh tunnel && sed -i 's/^tunnel:!/tunnel:*/' /etc/shadow \
 && printf '%s\n' \
    'HostKey /etc/ssh/keys/ssh_host_ed25519_key' 'AllowUsers tunnel' 'PasswordAuthentication no' 'KbdInteractiveAuthentication no' \
    'AuthorizedKeysFile /etc/hub/keys/authorized_keys' 'StrictModes no' \
    'AllowTcpForwarding remote' 'PermitListen none' 'AllowStreamLocalForwarding remote' \
    'StreamLocalBindUnlink yes' 'StreamLocalBindMask 0111' \
    'PermitTTY no' 'X11Forwarding no' 'AllowAgentForwarding no' 'ForceCommand /bin/false' \
    'ClientAliveInterval 20' > /etc/ssh/sshd_config
CMD ["sh", "-c", "mkdir -p /etc/ssh/keys && { [ -f /etc/ssh/keys/ssh_host_ed25519_key ] || ssh-keygen -q -t ed25519 -N '' -f /etc/ssh/keys/ssh_host_ed25519_key; } && mkdir -p /run/hub && rm -f /run/hub/*.sock && chown tunnel /run/hub && exec /usr/sbin/sshd -D -e"]
