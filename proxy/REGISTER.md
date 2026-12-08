# Registering a sandbox with the plannotator-hub (instructions for the agent)

You are an agent inside a Docker sandbox (`sbx`). Registration connects this sandbox to the hub on
the human's machine, so the human can open this sandbox's Plannotator at
`<hub address>/<SANDBOX_NAME>/`. From the human's message you need the **hub address**, the
**hub key pin**, the **hub SSH** host and port, and the **hub SSH key**. Plannotator itself is installed separately
(PLANNOTATOR.md, next to this file).

## 1. Get the registration password

Ask the human for the **hub registration password**. It is `HUB_REGISTER_PASSWORD` in the hub's
`hub/.env` on their machine. Do not guess it or search for it.

## 2. Run the setup

Download the setup scripts from the hub with the pin, then run them. Fill in the values from the
human's message; run it as one command, so that nothing runs after a failed download:

```bash
PIN='sha256//…'                       # "Hub key pin:"
BASE='<hub address>/_hub/proxy'       # "Hub address:" + _hub/proxy
D=~/plannotator-hub-setup
rm -rf "$D" && mkdir -p "$D" && cd "$D" &&
curl -fsS -k --pinnedpubkey "$PIN" --fail-early --remote-name-all \
  "$BASE/install.sh" "$BASE/register.sh" "$BASE/tunnel.sh" &&
chmod +x install.sh register.sh tunnel.sh &&
HUB_SSH_HOST='<host>' HUB_SSH_PORT='<port>' \
HUB_SSH_KEY='<the "Hub SSH key:" line, e.g. ssh-ed25519 AAAA...>' \
HUB_REGISTER_PASSWORD='<password>' ./install.sh
```

The setup trusts only that SSH key, so the registration password goes to no server but the hub.
If curl reports that the pin doesn't match, or ssh reports `Host key verification failed`, stop
and tell the human. (With a clone of the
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
| `403` or `Forbidden` from the proxy, or `Connection closed by UNKNOWN` | the sandbox network policy blocks the hub's address (HTTPS port or SSH port) | tell the human which host:port to allow; stop |
| `Connection refused` or a timeout | the hub is not running, or a firewall on the hub's machine blocks the port | tell the human to run `hub/install.sh` |
| `socat is required` | the sandbox has no `socat` | install it (`sudo apt-get install -y socat`) and run step 2 again |
| `registration failed`, `Permission denied` | wrong password | ask the human again |
| `Host key verification failed` or `REMOTE HOST IDENTIFICATION HAS CHANGED` | the hub's SSH key isn't the one in the message (the hub got a new key, or this isn't the hub) | stop; ask the human for the current message from the hub's dashboard, then run step 2 again with its values |
| status prints `WARNING: these run without PLANNOTATOR_PORT` | those agents started before the setup or were restarted from an old shell; their reviews open on a random port | tell the human the warning's fix: restart them from a new shell, or set the variables in the agent's own settings |
| status says "failing to connect"; the log shows `exit 255` | the hub refuses the tunnel | send the human the last lines of `~/.plannotator-hub/tunnel.log` |

## 4. Report

Tell the human:
- the sandbox name;
- the tunnel status;
- the URL: the hub address from the human's message + `<SANDBOX_NAME>/`. If you have no hub
  address, ask the human for it;
- any `WARNING` from the status, with its fix.

New shells pick up the Plannotator variables automatically; agents started before the setup don't.
Ask the human to restart every agent in this sandbox from a **new shell** (a new terminal or pane,
or `bash -l` first). Claude Code's `/restart` does not count. Then run
`~/.plannotator-hub/tunnel.sh status` again: it warns about every agent process that still lacks
`PLANNOTATOR_PORT=19432`. (`echo $PLANNOTATOR_PORT` in your shell tool can't tell: a new shell
always has it.)
