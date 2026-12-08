# Installing Plannotator in a sandbox (instructions for the agent)

You are an agent inside a Docker sandbox (`sbx`). Install
[Plannotator](https://github.com/backnotprop/plannotator) so the human can review your plans in
their browser through the plannotator-hub. Follow the steps in order; each one is safe to repeat.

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

Follow **[REGISTER.md](REGISTER.md)**. Registration also sets Plannotator's variables for every shell:
- `PLANNOTATOR_REMOTE=0`: local mode, bound to 127.0.0.1. The hub's tunnel connects from inside the
  sandbox, so all features stay on. Never set it to `1`.
- `PLANNOTATOR_PORT=19432`: the port the tunnel forwards to.
- `PLANNOTATOR_BROWSER=none`: there is no browser in the sandbox; the human opens the review through
  the hub.

Restart your agent session afterwards, so the hooks see the variables.

## 4. Tell the human where to look

Plannotator prints `http://localhost:19432` when a review opens. That address only works inside
the sandbox. Give the human the hub address instead:

    https://<hub-host>:19432/<SANDBOX_NAME>/

`<hub-host>` is the human's machine, for example `myhost.local`; ask if you don't know it. List
all connected sandboxes at `https://<hub-host>:19432/`.

## Report

Tell the human, in one short message:
- the installed version;
- whether registration is done (tunnel status);
- the sandbox's hub URL.

If a step failed, include its exact error output.
