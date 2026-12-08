# Registering a sandbox with the plannotator-hub (instructions for the agent)

You are an agent inside a Docker sandbox (`sbx`). Registration connects this sandbox to the hub on
the human's machine, so the human can open this sandbox's Plannotator at
`https://<hub-host>:19432/<SANDBOX_NAME>/`. Plannotator itself is installed separately
([PLANNOTATOR.md](PLANNOTATOR.md)).

## 1. Get the registration password

Ask the human for the **hub registration password**. It is `HUB_REGISTER_PASSWORD` in the hub's
`hub/.env` on their machine. Do not guess it or search for it.

## 2. Run the setup

From the root of your clone of the plannotator-hub repo (the one this file is in):

```bash
HUB_REGISTER_PASSWORD='<password>' proxy/install.sh
```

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

If the human gave you a different SSH port for the hub, add `HUB_SSH_PORT=<port>` to the command.

## 3. Check

```bash
~/.plannotator-hub/tunnel.sh status      # "running, connected or connecting" or "running, but failing to connect", + the last log lines
```

| Symptom | Meaning | What to do |
| --- | --- | --- |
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
- the URL `https://<hub-host>:19432/<SANDBOX_NAME>/`. `<hub-host>` is the human's machine; ask if
  you don't know it.

New shells pick up the Plannotator variables automatically. Restart your agent session if it was
started before registration.
