# Known issues

Open findings, most from [issue #2](https://github.com/methanoya/plannotator-hub/issues/2).

## Claude Code needs a manual plugin step

`proxy/PLANNOTATOR.md` says Plannotator's installer sets up hooks for the agents it finds. For
Claude Code it doesn't: the plan-review hook (`ExitPlanMode`) comes only from Claude Code's
Plannotator plugin, which the installer only tells you to install:

```bash
claude plugin marketplace add backnotprop/plannotator
claude plugin install plannotator@plannotator --scope user
```

Some sandboxes also mount `~/.claude/skills` and `~/.agents/skills` read-only. The installer's skill
copies then fail, but it still prints "Installed". The plugin brings the `/plannotator-*` commands
for Claude Code anyway. Codex has no equivalent, so it gets no skills.

**Effect:** a Claude Code agent set up from the docs never opens a plan for review.
**To do:** add the plugin step and the read-only note to `PLANNOTATOR.md`.

## Several agents in one sandbox share port 19432

The setup gives every agent in a sandbox the same `PLANNOTATOR_PORT=19432`, and the tunnel forwards
only that port. When two agents open reviews at the same time, the second can't listen on 19432.
How Plannotator handles that (an error, or a random port) is untested.

**Effect:** in sandboxes with several agents (e.g. a team of Claude Code, Codex and others), the
second review at a time may be unreachable from the hub, or fail.
**To do:** test it; if it matters, document "one review at a time per sandbox", or give each agent
its own port and hub path.

## The registration password ends up in the agent's transcript

The agent asks the human for `HUB_REGISTER_PASSWORD` and passes it on the command line, so the
password is in the agent's conversation and its transcript files in the sandbox. Anyone who can
read those files can register more keys.

**Effect:** the password is no longer a secret held only on the host.
**Mitigation now:** turn registration off after adding sandboxes (`HUB_REGISTER_PASSWORD=` in
`hub/.env`, rerun `hub/install.sh`), or change the password.
**To do (maybe):** say so in the README's "Connect a sandbox" steps.

## The agent can't check the hub page end to end

The agent can check its tunnel and whether a review is open on its port (`tunnel.sh status`), but
not whether the hub actually serves its page: `/<sandbox>/` needs the browser login, which the agent
doesn't have.

**Effect:** the agent can report "connected" while the human still sees nothing, e.g. when the hub
can't reach the socket.
**To do (maybe):** an unauthenticated hub endpoint that only says whether `/<sandbox>/` answers,
without content.

## Port drift: what was done, and what wasn't

[Issue #2](https://github.com/methanoya/plannotator-hub/issues/2): agents started before the setup,
or restarted with Claude Code's `/restart`, lack `PLANNOTATOR_PORT` and open reviews on random ports.

**Done:** `tunnel.sh status` (also run at the end of the setup) checks each agent process's own
environment and warns, with the fix; the docs say to restart agents from a new shell and how to
check.

**Not done:**
- the setup writing the variables into each agent's own settings (e.g. the `env` block of
  `~/.claude/settings.json`). Considered on 2026-12-08 and not chosen; the warning names it as a
  manual fix;
- forwarding to whatever port Plannotator records for each open review, instead of a fixed port.
