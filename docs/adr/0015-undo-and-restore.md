# 0015. `undo` brings a deleted image back, `restore` is only for backups

- **Status:** Accepted
- **Date:** 2026-12-29

## Context

[Decision 0011](0011-delete-with-an-undo.md) named the command that brings a deleted image back `restore`. Build plan 5 adds backups, and putting one back is also called `restore`. The [agreement between the works](https://github.com/numinosumworks/.github/blob/main/blood/compatibility.md) gives both words one meaning everywhere, so that an agent that knows one work can use the others.

## Decision

- `undo` takes back one change. In Tinctura, that is a delete. It is a command, a tool and a step in `next`, and an agent may use it.
- `restore` puts back a backup. It is only a command, and only for the owner.

This replaces the name in decision 0011. The rest of it stays: 7 days, a preview, and the change limit.

## Options considered

| Option | Good | Bad |
|---|---|---|
| `undo` and `restore` | The same words in every work. An agent never comes near a backup by mistake | A new name to learn |
| `restore` for both, with an option | Nothing changes for deletes | One word for something harmless and for replacing all data |

## Consequences

- The tool `restore` is gone, without a second name for a while. No version with it was released.
- The log lines are `undo done` and `undo not finished`.
