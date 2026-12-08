# plannotator-hub

One HTTPS address for the [Plannotator](https://github.com/backnotprop/plannotator) sessions
running in many Docker sandboxes (`sbx`). You don't need `sbx port publish` for each sandbox, and
you don't need to remember any ports.

    https://<host>:19432/                  the connected sandboxes
    https://<host>:19432/<sandbox-name>/   that sandbox's Plannotator

![Browsers reach the hub's nginx over HTTPS; each sandbox opens an SSH tunnel to the hub's sshd, which serves its Plannotator as a socket nginx reads](docs/overview.svg)

## Set up the hub (once, on the host)

Needs Docker with Compose, and openssl.

```bash
cd hub
./install.sh
```

The installer:
- creates `hub/.env` with a browser password and a registration password;
- makes a self-signed certificate for `<hostname>.local` and the host's IP addresses;
- starts two containers, `plannotator-hub-nginx` (HTTPS on port 19432) and
  `plannotator-hub-sshd` (SSH on port 2222).

It prints the browser address and the sandbox command. Open the address; the browser warns about
the self-signed certificate once. Log in with `HUB_USER` / `HUB_PASSWORD` from `hub/.env`.

Rerun `./install.sh` after changing `hub/.env` or after the host's names change. It never
overwrites values you set.

### Settings (`hub/.env`)

| Variable | Default | Meaning |
| --- | --- | --- |
| `HUB_USER`, `HUB_PASSWORD` | `hub`, generated | Browser login |
| `HUB_REGISTER_PASSWORD` | generated | Sandboxes use it once to register their SSH key. Empty turns registration off |
| `HUB_CERT_NAMES` | `<hostname>.local` + host IPs | Names and IPs in the certificate, comma-separated |
| `HUB_HTTPS_PORT`, `HUB_SSH_PORT` | `19432`, `2222` | Published ports |

To use your own certificate (e.g. from `mkcert`), put `cert.pem` and `key.pem` in `hub/certs/` and
delete `hub/certs/.generated`.

### Reaching the hub from other machines

If the hub works on the host but not from other machines, the host firewall is the likely cause.
Docker may not open the published port in ufw, so LAN connections hit ufw's default deny.
Allow your LAN subnet:

    sudo ufw allow from 192.168.1.0/24 to any port 19432 proto tcp
    sudo ufw allow from 192.168.1.0/24 to any port 2222 proto tcp    # sandboxes on other computers

To check, run `sudo tcpdump -ni <lan-interface> tcp port 19432` on the host while connecting from
another machine. If no packets arrive, the network doesn't deliver them; if packets arrive with
no answer, the firewall drops them. Tailnet devices can reach the hub if ufw allows the Tailscale
interface (`ufw allow in on tailscale0`).

`<host>.local` resolves via mDNS (Avahi on Linux, built into macOS). Windows and Android may not
resolve it; use the IP address, and list it in `HUB_CERT_NAMES`.

## Connect a sandbox

Open the dashboard, `https://<host>:19432/`, and copy the message under **Connect a sandbox**
(`hub/install.sh` prints it too). Paste it to the sandbox's agent. The message contains:
- the hub key pin;
- the hub SSH host and port;
- the `curl` command that fetches [`proxy/PLANNOTATOR.md`](proxy/PLANNOTATOR.md) from the hub.

The agent installs Plannotator, then follows [`proxy/REGISTER.md`](proxy/REGISTER.md): it downloads
the setup scripts from the hub with the same pin and runs them. It asks you for the registration
password (`HUB_REGISTER_PASSWORD`).

The hub serves this repo's `proxy/` folder publicly, read-only, at `/_hub/proxy/`. It holds no
secrets. The pin is the hash of the hub certificate's public key; with it, curl refuses any server
but your hub, even though the certificate is self-signed. To print the pin on the host:

```bash
openssl x509 -in hub/certs/cert.pem -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | base64
```

The pin changes when the certificate is regenerated (e.g. after changing `HUB_CERT_NAMES`).
Sandboxes that are already set up are not affected.

To do it by hand from a clone of this repo instead, in the sandbox:

```bash
HUB_REGISTER_PASSWORD='<password>' proxy/install.sh
```

The script:
- creates a key pair only for the hub, `~/.ssh/plannotator-hub` (+ `.pub`), and registers it;
- sets `PLANNOTATOR_REMOTE=0`, `PLANNOTATOR_PORT=19432` and `PLANNOTATOR_BROWSER=none` in
  `/etc/sandbox-persistent.sh`;
- keeps the tunnel running from there.

`~/.plannotator-hub/tunnel.sh status` shows the tunnel's state. Rerunning the setup is safe.

## Day to day

| Task | How |
| --- | --- |
| See connected sandboxes | `https://<host>:19432/` |
| List registered keys | `docker exec plannotator-hub-sshd cat /var/lib/hub/registered_keys` (the last field is the sandbox name) |
| Revoke a key | `docker exec plannotator-hub-sshd sh -c "grep -v ' <sandbox-name>\$' /var/lib/hub/registered_keys > /tmp/k; cat /tmp/k > /var/lib/hub/registered_keys"`. A tunnel that's already connected stays up until it reconnects or the container restarts |
| Turn registration off | Set `HUB_REGISTER_PASSWORD=` (empty) in `hub/.env` and rerun `./install.sh` |
| Sandbox tunnel log | `~/.plannotator-hub/tunnel.log` in the sandbox |

## Moving from the old layout

Older versions ran from the repo root. After pulling this version, move your settings and keys once,
before the first `hub/install.sh`:

```bash
mkdir -p hub/keys && mv .env hub/.env && mv keys/authorized_keys hub/keys/
cd hub && ./install.sh
```

The installer keeps your values, adds `HUB_REGISTER_PASSWORD`, and replaces the old containers. The
Compose project name stays the same, so the SSH host key is kept and connected sandboxes reconnect
by themselves. The certificate is new, so browsers warn once more.

## Security

Meant for your own sandboxes and your own browsers.
- **Browser.** One login protects everything. All sandboxes share one origin, so a page from
  one sandbox can talk to another's.
- **Registration.** Anyone with the registration password can register a key. Turn it off when
  you're done adding sandboxes.
- **Sandbox names aren't bound to keys.** OpenSSH can't tie a key to a socket name. Any registered
  key can serve any sandbox name, including taking over the name of a connected sandbox. If you
  don't trust a sandbox, don't register it.
- **Keys.** Registered keys may only forward a Unix socket: no shell, no TCP ports.
- **Ports.** HTTPS (19432) and SSH (2222) are published on all of the host's interfaces, so
  sandboxes on other computers can connect. The SSH port accepts only the key-only `tunnel` account
  and the password-only `register` account. Your firewall decides who reaches them.
- **Served scripts.** `/_hub/proxy/` serves the repo's `proxy/` folder live, and new sandboxes run
  what it serves. Anyone who can write that folder (including agents in a sandbox that has this
  repo mounted) changes what new sandboxes run.

## How it works

```
browser ── https://<host>:19432/<sandbox>/ ──► nginx ──► /run/hub/<sandbox>.sock
                                                            ▲ ssh -R (Unix socket)
sandbox: Plannotator 127.0.0.1:19432 ◄── ssh ── sbx gateway ──► sshd <host>:2222
```

Each sandbox dials out to the host's sshd and forwards its Plannotator port to a Unix socket named
after the sandbox. nginx serves `/<sandbox>/` from that socket. Plannotator expects to be at the
root of a site. To make it work under a path, nginx rewrites links in the page and injects a
small script (`hub/nginx/shim.js`) that adds the path prefix to the app's requests.

| Path | What |
| --- | --- |
| `hub/install.sh`, `hub/compose.yml` | Host installer and the two services |
| `hub/sshd/` | SSH server: `tunnel` account (forwarding only) and `register` account (password, adds keys) |
| `hub/nginx/` | HTTPS, login, routing, the dashboard and `shim.js` |
| `proxy/install.sh`, `register.sh`, `tunnel.sh` | Sandbox side |
| `proxy/PLANNOTATOR.md`, `proxy/REGISTER.md` | Instructions for the sandbox's agent |
| `test/smoke.sh` | End-to-end test in a local Docker |

## Licence

MIT (see `LICENSE`). `hub/nginx/shim.js` is derived from Plannotator's `door-base-shim.ts`
(MIT OR Apache-2.0); see `hub/nginx/LICENSE-plannotator-MIT`.
