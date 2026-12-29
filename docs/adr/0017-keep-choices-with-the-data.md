# 0017. Keep the owner's choices with the data

- **Status:** Accepted
- **Date:** 2026-12-29

## Context

The [agreement between the works](https://github.com/numinosumworks/.github/blob/main/blood/compatibility.md) puts the settings of the owner in `/etc/NAME`. Tinctura has no file that the owner edits. The owner's choices are made with commands:

- The disk limit and the images to keep are in `keep.json`, and the change limit is in `change-limit.json`. Both are in the data folder.
- The address and the data folder are in `/opt/tinctura/installed.json`, which `install` writes.

The service writes the first two itself, after an agent or the owner confirmed a change. It may only write to its data folder and `/run/tinctura`.

## Decision

They stay where they are. Tinctura makes no folder `/etc/tinctura` until there is a setting that the owner writes in a file. Such a file then goes there.

## Options considered

| Option | Good | Bad |
|---|---|---|
| Keep them with the data | A backup, an upgrade and an undone upgrade have them without extra work. The service writes to one place only | The place is different from the agreement |
| Move them to `/etc/tinctura` | The place is the same in every work | The service must be allowed to write in `/etc`, or a second program with more rights must do it |

## Consequences

- Somebody who looks in `/etc/tinctura` finds nothing. `tinctura keep` and `tinctura status` show the choices.
