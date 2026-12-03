# plannotator-hub

A central hub for all your plannotators: one HTTPS address for the [Plannotator](https://github.com/backnotprop/plannotator) sessions running
inside many Docker sandboxes (`sbx`), with no `sbx port publish` per sandbox:

    https://<host>:19432/                  list of connected sandboxes
    https://<host>:19432/<sandbox-name>/   that sandbox's Plannotator

Each sandbox dials out to the host over SSH and exposes its Plannotator as a Unix socket
`/run/hub/<sandbox-name>.sock`. nginx serves `/<sandbox-name>/` from that socket. Plannotator only
works at the root of a site, so nginx rewrites the page and injects a small shim
(`proxy/shim.js`, based on Plannotator's own Cloudflare "door") so it works under a path
prefix.

```
browser ── https://<host>:19432/<sandbox>/ ──► nginx (proxy) ──► /run/hub/<sandbox>.sock
                                                                    ▲ ssh -R (Unix socket)
sandbox: Plannotator 127.0.0.1:19432 ◄── ssh client ── via sbx gateway ──► sshd 127.0.0.1:2222
```

## Host setup

    cp .env.example .env               # set HUB_USER, HUB_PASSWORD; optionally HUB_CERT_NAMES
    touch keys/authorized_keys         # one line per sandbox public key
    docker compose up -d --build

- 19432 (HTTPS + basic auth) listens on all interfaces; 2222 (SSH tunnels) on loopback only.
- TLS: a self-signed certificate is generated for the names and IPs in `HUB_CERT_NAMES` (optional,
  e.g. `myhost.local,192.168.1.10`; `localhost` and `127.0.0.1` are always added). It is regenerated
  only when that list changes. Browsers warn until you accept it. The list matters only if you make
  your devices trust the certificate; then every name or IP you type must be in it. To use [mkcert](https://github.com/FiloSottile/mkcert) instead:
  `mkcert -cert-file certs/cert.pem -key-file certs/key.pem <host>.local <host-ip> localhost`, then restart
  (`HUB_CERT_NAMES` is then ignored).
- Plain `http://` on 19432 redirects to `https://`.

### Firewall (ufw)

If the hub works on the host but not from other machines, the host firewall is the likely cause. On
one Ubuntu host, Docker had installed no forwarding rule for the published port, so LAN connections
hit ufw's `deny (incoming)` default and were dropped. Connections made on the host itself still
worked. Allow your LAN subnet:

    sudo ufw allow from 192.168.1.0/24 to any port 19432 proto tcp

To diagnose, run `sudo tcpdump -ni <lan-interface> tcp port 19432` on the host while connecting from
another machine:
- no packets: the network doesn't deliver them (another subnet, Wi-Fi client isolation);
- packets but no answer: the firewall drops them.

If ufw allows the Tailscale interface (`ufw allow in on tailscale0`), tailnet devices can reach
`https://<host-tailscale-ip>:19432/` without a port rule.

### Name resolution

`<host>.local` resolves via mDNS (Avahi on Linux, built into macOS). Some clients (Windows, Android)
may not resolve it; use the host's IP address or a hosts-file entry. Add that IP to `HUB_CERT_NAMES`
if your devices trust the certificate.

## Each sandbox

1. Create a key and add its public key to the host's `keys/authorized_keys`:

       ssh-keygen -t ed25519 -N '' -f ~/.ssh/hub && cat ~/.ssh/hub.pub

2. Start the tunnel. It reconnects after every host restart:

       while :; do ssh -N -p 2222 -i ~/.ssh/hub -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=~/.ssh/hub_known_hosts -o ServerAliveInterval=30 -o ExitOnForwardFailure=yes -o ProxyCommand='socat - PROXY:gateway.docker.internal:%h:%p,proxyport=3128' -R /run/hub/$SANDBOX_NAME.sock:127.0.0.1:19432 tunnel@host.docker.internal; sleep 5; done &

   `host.docker.internal` reaches the host's loopback through the sandbox gateway. This needs
   `socat` in the sandbox.

3. Run Plannotator with:

       export PLANNOTATOR_REMOTE=0 PLANNOTATOR_PORT=19432

   It prints `http://localhost:19432`; open `https://<host>:19432/<sandbox-name>/` instead.

## Optional: auto-redeploy while developing the hub

Run this on the host in the checkout. It rebuilds the stack whenever `.restart` changes and writes the
output to `.watch.log`:

    while :; do m=$(stat -c %Y .restart 2>/dev/null); [ -n "$m" ] && [ "$m" != "$p" ] && { p=$m; { date; docker compose up -d --build --force-recreate; sleep 3; docker compose ps; docker compose logs --tail=50; } > .watch.log.tmp 2>&1; mv -f .watch.log.tmp .watch.log; }; sleep 2; done

**Warning:** while this loop runs, anything that can write to the checkout (any agent in a sandbox that
shares the folder) controls the host's Docker.

## Security notes

- Plannotator has no login. The hub's basic auth is the only gate, so keep `HUB_PASSWORD` strong.
- Every authorized key can register any sandbox name. Use it with sandboxes you trust, and keep names
  unique.
- All sandboxes share one browser origin (cookies, storage, page privileges). The shim gives each
  sandbox its own Web Lock and BroadcastChannel names, so live updates don't mix between tabs.
- sshd allows only remote Unix-socket forwards: no shell, no TTY, no TCP listens. OpenSSH 10
  requires `AllowTcpForwarding remote` + `PermitListen none` for this.
- Sandbox names must be DNS labels (`[a-z0-9-]`). `api` and `assets` are reserved.

## Tested

End-to-end from a sandbox to a real Ubuntu host:
- page, assets, API, writes and SSE;
- a foreign Origin refused;
- tunnel reconnect;
- host key persistence;
- LAN access once the firewall rule was added.

In the sandbox's Docker, headless Chromium rendered a plan with no failed requests.

Not tested: the Plannotator agent-terminal WebSocket.

## Licence notes

`proxy/shim.js` is derived from Plannotator's `door-base-shim.ts` (MIT OR Apache-2.0);
see `proxy/LICENSE-plannotator-MIT`.
