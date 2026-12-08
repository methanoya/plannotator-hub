# Registering a sandbox with the plannotator-hub (instructions for the agent)

You are an agent inside a Docker sandbox (`sbx`). Registration connects this sandbox to the hub on
the human's machine, so the human can open this sandbox's Plannotator at
`<hub address>/<SANDBOX_NAME>/`. From the human's message you need the hub address for their
browser, the **hub key pin** and the hub's SSH port. Plannotator itself is installed separately
(PLANNOTATOR.md, next to this file).

## 1. Get the registration password

Ask the human for the **hub registration password**. It is `HUB_REGISTER_PASSWORD` in the hub's
`hub/.env` on their machine. Do not guess it or search for it.

## 2. Run the setup

Download the setup scripts from the hub with the pin, then run them:

```bash
PIN='sha256//…'                                              # from the human's message
BASE=https://host.docker.internal:19432/_hub/proxy           # where you fetched this file from
mkdir -p ~/plannotator-hub-setup && cd ~/plannotator-hub-setup
for f in install.sh register.sh tunnel.sh; do curl -fsS -k --pinnedpubkey "$PIN" -O "$BASE/$f" || break; done
chmod +x install.sh register.sh tunnel.sh
HUB_SSH_PORT=2222 HUB_REGISTER_PASSWORD='<password>' ./install.sh    # the SSH port from the human's message
```

If curl reports that the pin doesn't match, stop and tell the human. (With a clone of the
plannotator-hub repo, you can run `proxy/install.sh` from the clone instead.)

Pass the password only through the environment of this one command. Don't write it into a file or
into `/etc/sandbox-persistent.sh`. The setup is safe to run again. It:
- creates a key pair only for the hub, `~/.ssh/plannotator-hub` (+ `.pub`), if it's missing, and
  registers it; your other SSH keys aren't used. To register a different key instead, add its path:
  `... proxy/install.sh /path/to/key.pub`;
- copies `register.sh` and `tunnel.sh` to `~/.plannotator-hub/`;
- adds a marked block to `/etc/sandbox-persistent.sh`. The block sets `PLANNOTATOR_REMOTE=0`,
  `PLANNOTATOR_PORT=19432` and `PLANNOTATOR_BROWSER=none`, and starts the tunnel whenever a
  shell starts;
- restarts the tunnel and prints its status.


## 3. Check

```bash
~/.plannotator-hub/tunnel.sh status      # "running, connected or connecting" or "running, but failing to connect", + the last log lines
```

| Symptom | Meaning | What to do |
| --- | --- | --- |
| `curl: (90)` … public key does not match pinned public key | the hub's certificate isn't the one the human's pin is for (the hub regenerated it, or this isn't the hub) | stop; ask the human for the current message from the hub's dashboard |
| `403` or `Forbidden` from the proxy, or `Connection closed by UNKNOWN` | the sandbox network policy blocks `host.docker.internal:2222` | tell the human which host:port to allow; stop |
| `Connection refused` | the hub is not running on the host | tell the human to run `hub/install.sh` |
| `socat is required` | the sandbox has no `socat` | install it (`sudo apt-get install -y socat`) and run step 2 again |
| `registration failed`, `Permission denied` | wrong password | ask the human again |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | the hub was reinstalled with a new host key | confirm with the human, then `ssh-keygen -R '[host.docker.internal]:2222' -f ~/.ssh/hub_known_hosts` and run step 2 again |
| status says "failing to connect"; the log shows `exit 255` | the hub refuses the tunnel | send the human the last lines of `~/.plannotator-hub/tunnel.log` |

## 4. Report

Tell the human:
- the sandbox name;
- the tunnel status;
- the URL: the hub address from the human's message + `<SANDBOX_NAME>/`. If you have no hub
  address, ask the human for it.

New shells pick up the Plannotator variables automatically. Restart your agent session if it was
started before registration.
