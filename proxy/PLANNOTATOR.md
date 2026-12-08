# Installing Plannotator in a sandbox (instructions for the agent)

You are an agent inside a Docker sandbox (`sbx`). Install
[Plannotator](https://github.com/backnotprop/plannotator) so the human can review your plans in
their browser through the plannotator-hub. Follow the steps in order; each one is safe to repeat.

The human's message gave you the **hub address**, the **hub key pin** (`sha256//…`), the
**hub SSH** host and port, and the **hub SSH key**. Keep all four: steps 3 and 4 need them. Fetch files from the hub only with
that pin, as in the human's `curl` command. If curl reports that the pin doesn't match, stop and
tell the human: you may not be talking to their hub.

## 1. Check what is already there

```bash
echo "sandbox: $SANDBOX_NAME"
bash -l -c 'command -v plannotator && plannotator --version' || echo "plannotator: not installed"
```

If Plannotator is installed, skip to step 3.

## 2. Install

```bash
curl -fsSL https://plannotator.ai/install.sh | bash
```

- This installs the `plannotator` binary to `~/.local/bin`. It also installs the hooks, skills and
  slash commands for the agents it detects (Claude Code, Codex, …). The hooks are what open a review
  when you finish a plan.
- Install only the binary with `... | bash -s -- --minimal`, and only if the human asks for that.
- If the download fails with HTTP 403, the sandbox network policy blocks it. Read the response
  body, tell the human which host needs to be allowed (e.g. `plannotator.ai`, `github.com`), and
  stop. Do not work around the policy.

Verify: `bash -l -c 'plannotator --version'`.

## 3. Register this sandbox with the hub

Follow **REGISTER.md**, fetched from the hub next to this file with the same pin:

```bash
PIN='sha256//…'                                              # from the human's message
BASE=<hub address>/_hub/proxy                                # hub address from the human's message
curl -fsS -k --pinnedpubkey "$PIN" "$BASE/REGISTER.md"
```

Registration also sets Plannotator's variables for every shell:
- `PLANNOTATOR_REMOTE=0`: local mode, bound to 127.0.0.1. The hub's tunnel connects from inside the
  sandbox, so all features stay on. Never set it to `1`.
- `PLANNOTATOR_PORT=19432`: the port the tunnel forwards to.
- `PLANNOTATOR_BROWSER=none`: there is no browser in the sandbox; the human opens the review through
  the hub.

Afterwards, ask the human to restart your agent session **from a new shell** (a new terminal or
pane, or `bash -l` first). Only a new shell reads the variables. Claude Code's `/restart`, or
restarting in the shell the agent ran in, does not count: Plannotator then opens reviews on a
random port, and the hub shows "no review open".

Check with `~/.plannotator-hub/tunnel.sh status`. It looks at the agent processes themselves and
prints a `WARNING` naming any agent that runs without `PLANNOTATOR_PORT=19432`. Don't check with
`echo $PLANNOTATOR_PORT` in your shell tool: a new shell has the variable even when your agent
process doesn't. Pass any warning on to the human, with its fix.

## 4. Tell the human where to look

Plannotator prints `http://localhost:19432` when a review opens. That address only works inside
the sandbox. Give the human this sandbox's page on the hub instead: the hub address from their message, followed
by the sandbox name and a slash, e.g. `https://myhost.local:19432/<SANDBOX_NAME>/`. The hub
address itself lists all connected sandboxes.

## Report

Tell the human, in one short message:
- the installed version;
- whether registration is done (tunnel status);
- the sandbox's hub URL.

If a step failed, include its exact error output.
