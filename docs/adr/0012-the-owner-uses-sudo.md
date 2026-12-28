# 0012. The owner uses sudo instead of a page

- **Status:** Accepted
- **Date:** 2026-12-28

## Context

Since [decision 0011](0011-delete-with-an-undo.md), the owner page only lifts the emergency stop and sets the change limit. For these two rare actions, Tinctura has a web page, a setup link, an owner code and its hash. The owner said on 2026-12-28 that the page is no longer needed. Still, only the owner may lift the stop (G5), and no agent may raise its own level (S4).

## Decision

The page, the setup link and the owner code are removed. Two commands need an administrator:

- `sudo tinctura resume` lifts the emergency stop.
- `sudo tinctura limit NUMBER` sets how many changes an hour are possible.

They use the same socket as all commands. The operating system tells the server which user connected, and the server accepts these two only from the administrator, user 0. They are no tools over MCP. An agent gets `APPROVAL_NEEDED` with the exact command, so that it can pass it on to the owner.

## Options considered

| Option | Good | Bad |
|---|---|---|
| Commands with `sudo` | No page, no second port, no code to remember or reset, and much less code to keep safe | The owner needs a terminal on the server. An agent with administrator rights can do it too |
| The owner page, as before | Works from a browser. It holds even when the agent runs as the same user as the owner | A lot of code and a setup step for two rare actions |
| Let agents lift the stop | No manual step | A confused agent could end the emergency stop that was meant for it. G5 and S4 forbid it |

## Consequences

- The agent must run as a user who cannot use `sudo` without a password. The design asked for that already. Tinctura cannot check it, so the README and the installation say it.
- [Decision 0009](0009-approve-with-an-owner-code.md) is replaced completely. `owner.json` and the port 5001 are not used any more.
- Tinctura no longer needs a password hash from Blood's cryptography, which is not audited.
