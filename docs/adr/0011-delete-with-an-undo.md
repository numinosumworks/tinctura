# 0011. Delete after a yes in the chat, with an undo

- **Status:** Accepted. The command `restore` is replaced by `undo` in [0015](0015-undo-and-restore.md)
- **Date:** 2026-12-28

## Context

[Decision 0009](0009-approve-with-an-owner-code.md) lets the owner approve each delete on a page with an owner code. The owner tried it with their own agent, and does not want manual steps outside the chat. But Tinctura cannot know whether a yes in the chat came from the owner or from the agent, and no agent may approve its own request (S4). A delete that nobody can take back would therefore need the page.

## Decision

A delete can be undone for 7 days, so it needs no approval and is an ordinary change:

- `delete` shows what goes and says that it is destructive. It happens only after `--confirm`. The tool's description tells the agent to show this to the user and to confirm only after their yes.
- The image is gone at once: nobody can pull it by this name. Its data stays, and `restore` brings it back.
- After 7 days, Tinctura removes the data for good. No tool, command or page can do that earlier.
- The emergency stop, the change limit and the log apply as for every change.

Lifting the emergency stop and setting the change limit still need the page and the owner code. For those, decision 0009 stays as it is.

## Options considered

| Option | Good | Bad |
|---|---|---|
| Yes in the chat, with an undo | Nothing to do outside the chat, and a mistake costs nothing for 7 days | The space becomes free only after 7 days |
| Yes in the chat, without an undo | Space becomes free at once | An agent that does not ask can destroy the only copy of an image. S4 allows no exception |
| The page with an owner code, as before | An agent can never delete | Manual steps for each delete |
| A dialog that Tinctura asks the agent's program to show | The user answers, not the agent | An agent with a terminal can go around it, not every program has it, and we found no support in Blood's package `mcp` |

## Consequences

- An agent that does not ask can hide images from machines that pull them, at most 10 changes an hour, until somebody restores them. `status` shows what was deleted, and the log says by whom.
- When nobody notices within 7 days, the data is lost.
- Deleted images count towards the disk limit until their data is removed.
- Requests, their page and `requests.json` are removed. No version with them was released.
