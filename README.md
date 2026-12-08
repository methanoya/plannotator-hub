# plannotator-hub

Review the plans of all your sandboxed agents in one place. plannotator-hub gives the
[Plannotator](https://github.com/backnotprop/plannotator) sessions running in your Docker sandboxes
(`sbx`) one HTTPS address. You don't need `sbx port publish` for each sandbox, and you don't need to
remember any ports.

    https://<host>:19432/                  the connected sandboxes
    https://<host>:19432/<sandbox-name>/   that sandbox's Plannotator

![Many sandboxes, one address: every sandbox connects to the hub on your computer, and one browser address lists them all and opens their plan reviews. Without the hub, each sandbox needs its own published port](docs/many-sandboxes.svg)

How it works inside, and the security notes: [DESIGN.md](DESIGN.md).

## 1. Start the hub (once, on your computer)

Needs Docker with Compose, and openssl.

```bash
cd hub
./install.sh
```

It prints the dashboard address and creates the passwords in `hub/.env`. Open the address; the
browser warns about the self-signed certificate once. Log in with `HUB_USER` / `HUB_PASSWORD` from
`hub/.env`.

Rerun `./install.sh` after changing `hub/.env` or after the host's names change. It never
overwrites values you set.

## 2. Connect a sandbox

1. Open the dashboard and copy the message under **Connect a sandbox**.
2. Paste it to the agent in the sandbox.
3. When the agent asks, give it the registration password (`HUB_REGISTER_PASSWORD` in `hub/.env`).

The agent installs Plannotator and connects the sandbox to the hub. When it's done, **restart every
agent in that sandbox from a new shell** (a new terminal or pane, or `bash -l` first), so they get
the new settings. Claude Code's `/restart` doesn't count: it reuses the old shell, and the agent's
reviews then open on a random port the hub can't see. `~/.plannotator-hub/tunnel.sh status` in the
sandbox warns about every agent that still runs without the settings.

With a clone of this repo in the sandbox, you can also do it by hand, with values from the
dashboard's message:

```bash
HUB_SSH_HOST='<host>' HUB_SSH_KEY='<Hub SSH key>' HUB_REGISTER_PASSWORD='<password>' proxy/install.sh
```

## 3. Review plans

Open `https://<host>:19432/` and pick a sandbox. A sandbox shows "no review open" until its agent
opens a plan or a review. Your comments go back to the agent when you send them.

## Settings (`hub/.env`)

| Variable | Default | Meaning |
| --- | --- | --- |
| `HUB_USER`, `HUB_PASSWORD` | `hub`, generated | Browser login |
| `HUB_REGISTER_PASSWORD` | generated | Sandboxes use it once to register. Empty turns registration off |
| `HUB_CERT_NAMES` | `<hostname>.local` + host IPs | Names and IPs in the certificate, comma-separated |
| `HUB_HTTPS_PORT`, `HUB_SSH_PORT` | `19432`, `2222` | Published ports |

To use your own certificate (e.g. from `mkcert`), put `cert.pem` and `key.pem` in `hub/certs/` and
delete `hub/certs/.generated`.

## Other computers and phones

Browsers and sandboxes on other machines use the same address. If they can't reach it, the host
firewall is the likely cause: Docker may not open the ports in ufw. Allow your LAN:

    sudo ufw allow from 192.168.1.0/24 to any port 19432 proto tcp
    sudo ufw allow from 192.168.1.0/24 to any port 2222 proto tcp    # sandboxes on other computers

For a tailnet, allow the Tailscale interface (`ufw allow in on tailscale0`). To see whether packets
arrive, run `sudo tcpdump -ni <lan-interface> tcp port 19432` on the host while connecting.

`<host>.local` resolves via mDNS (Avahi on Linux, built into macOS). Windows and Android may not
resolve it; use the IP address, and list it in `HUB_CERT_NAMES`.

## Day to day

| Task | How |
| --- | --- |
| See connected sandboxes | `https://<host>:19432/` |
| List registered keys | `docker exec plannotator-hub-sshd cat /var/lib/hub/registered_keys` (the last field is the sandbox name) |
| Revoke a key | `docker exec plannotator-hub-sshd sh -c "grep -v ' <sandbox-name>\$' /var/lib/hub/registered_keys > /tmp/k; cat /tmp/k > /var/lib/hub/registered_keys"`. A tunnel that's already connected stays up until it reconnects or the container restarts |
| Turn registration off | Set `HUB_REGISTER_PASSWORD=` (empty) in `hub/.env` and rerun `./install.sh` |
| Check a sandbox | `~/.plannotator-hub/tunnel.sh status` in the sandbox: the tunnel, whether a review is open, and a warning for agents without the settings. The log is `~/.plannotator-hub/tunnel.log` |
| Change a sandbox's Plannotator port | Edit `export PLANNOTATOR_PORT=…` in the plannotator-hub block of the sandbox's `/etc/sandbox-persistent.sh` (the only place it's set), then run `~/.plannotator-hub/tunnel.sh stop; ~/.plannotator-hub/tunnel.sh` and restart the agents from a new shell |
| A sandbox stays "no review open" while a review is open | Its agent runs without `PLANNOTATOR_PORT`; `tunnel.sh status` names it. Restart it from a new shell |

## Moving from the old layout

Older versions ran from the repo root. After pulling this version, move your settings and keys once,
before the first `hub/install.sh`:

```bash
mkdir -p hub/keys && mv .env hub/.env && mv keys/authorized_keys hub/keys/
cd hub && ./install.sh
```

The installer keeps your values, adds `HUB_REGISTER_PASSWORD`, and replaces the old containers.
Connected sandboxes reconnect by themselves. The certificate is new, so browsers warn once more.

## Licence

MIT (see `LICENSE`). `hub/nginx/shim.js` is derived from Plannotator's `door-base-shim.ts`
(MIT OR Apache-2.0); see `hub/nginx/LICENSE-plannotator-MIT`.
