# plannotator-hub design

How the hub works. For setup and use, see [README.md](README.md).

![Browsers reach the hub's nginx over HTTPS; each sandbox opens an SSH tunnel to the hub's sshd, which serves its Plannotator as a socket nginx reads](docs/overview.svg)

## How it works

```
browser ── https://<host>:19432/<sandbox>/ ──► nginx ──► /run/hub/<sandbox>.sock
                                                            ▲ ssh -R (Unix socket)
sandbox: Plannotator 127.0.0.1:19432 ◄── ssh ── sbx gateway ──► sshd <host>:2222
```

Each sandbox dials out to the hub's sshd and forwards its Plannotator port to a Unix socket named
after the sandbox. nginx serves `/<sandbox>/` from that socket. No port is published per sandbox.

Plannotator expects to be at the root of a site. To make it work under a path, nginx rewrites links
in the page and injects a small script (`hub/nginx/shim.js`) that adds the path prefix to the app's
requests. Requests the app still makes from the root (`/api/…`, `/assets/…`) are routed by their
`Referer`.

Plannotator only listens while a review is open. With no review open, the hub gets no answer from
the socket, and the dashboard shows the sandbox as "no review open".

## The hub (host side)

Two containers, started by `hub/install.sh` with Docker Compose:

- **nginx** (port 19432): HTTPS with a self-signed certificate, one Basic Auth login, routing, the
  dashboard, and the public setup files.
- **sshd** (port 2222), with two accounts:
  - `register`: password only (`HUB_REGISTER_PASSWORD`). Its forced command `register-key` checks
    the sandbox name and the public key, and adds the key restricted to port forwarding.
  - `tunnel`: key only. It may only forward a Unix socket: no shell, no TCP ports.

The sockets live in a volume both containers share. The SSH host key lives in its own volume, so
connected sandboxes keep trusting the hub across reinstalls.

The installer regenerates the certificate when the list of names in `HUB_CERT_NAMES` changes. A
fingerprint of the certificate is a Compose label on nginx, so a new certificate recreates nginx.

## Bootstrap and the key pin

The hub serves this repo's `proxy/` folder publicly, read-only and live, at `/_hub/proxy/`. It holds
no secrets. A new sandbox needs nothing but the message from the dashboard:

- the **hub address**: taken from the address the dashboard was opened with (or the first name in
  `HUB_CERT_NAMES`, when `hub/install.sh` prints it). Nothing is hard-coded.
- the **hub key pin**: the SHA-256 hash of the hub certificate's public key. The agent passes it to
  every download with `curl -k --pinnedpubkey`, so curl refuses any server but your hub, even
  though the certificate is self-signed.
- the **hub SSH host and port**.
- the **hub SSH key**: sshd's public host key. The sandbox setup writes it to
  `~/.ssh/hub_known_hosts` and connects with `StrictHostKeyChecking=yes`, so the registration
  password is sent to no SSH server but the hub.

nginx computes the pin when it starts and puts it, with the SSH port, in `/_hub/setup.json` (behind
the login). sshd copies its public host key to the shared volume at start; nginx serves it behind
the login at `/_hub/ssh-host-key`. To print the pin on the host:

```bash
openssl x509 -in hub/certs/cert.pem -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | base64
```

The pin changes when the certificate is regenerated, and the SSH key when the `hostkeys` volume is
deleted. Sandboxes that are already set up are not affected by a new pin; a new SSH key needs the
setup rerun with the current message.

## The sandbox side

`proxy/install.sh` (fetched from the hub, or run from a clone of this repo):
- creates a key pair only for the hub, `~/.ssh/plannotator-hub` (+ `.pub`), and registers it with
  the `register` account;
- copies `register.sh` and `tunnel.sh` to `~/.plannotator-hub/`;
- adds a marked block to `/etc/sandbox-persistent.sh`, which every shell in the sandbox reads. It
  sets `PLANNOTATOR_REMOTE=0`, `PLANNOTATOR_PORT=19432` and `PLANNOTATOR_BROWSER=none`, and starts
  the tunnel if it isn't running;
- restarts the tunnel and prints its status.

`PLANNOTATOR_PORT` is set in one place only: the marked block of the persistent file, where the
agents get it. `tunnel.sh` reads it from there (it never sources the file), so the tunnel forwards
to the port the agents listen on.

`tunnel.sh` keeps one `ssh -R /run/hub/<sandbox>.sock:127.0.0.1:<port>` running, reconnecting every
5 seconds after a failure. A lock keeps it to one loop per sandbox, however many shells start it.
Bash scripts read the persistent file again (`BASH_ENV`); a guard variable and `bash -p` keep the
tunnel from starting itself recursively.

Agents started before the setup don't have the variables. They must be restarted from a new shell,
or Plannotator picks a random port and the hub can't reach it.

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

## Files

| Path | What |
| --- | --- |
| `hub/install.sh`, `hub/compose.yml` | Host installer and the two services |
| `hub/sshd/` | SSH server: `tunnel` account (forwarding only) and `register` account (password, adds keys) |
| `hub/nginx/` | HTTPS, login, routing, the dashboard and `shim.js` |
| `proxy/install.sh`, `register.sh`, `tunnel.sh` | Sandbox side |
| `proxy/PLANNOTATOR.md`, `proxy/REGISTER.md` | Instructions for the sandbox's agent |
| `test/smoke.sh` | End-to-end test in a local Docker |
| `docs/` | Pictures for the README and this file |
