# 0005. Pass image data on while it is downloading

- **Status:** Accepted
- **Date:** 2026-12-27

## Context

A checksum is only known to be right when all data has arrived. Waiting for that before answering can take minutes for a large layer on a slow connection, and Docker or k3s may give up. Several machines often want the same new image at the same time.

## Decision

A download writes to the image store as its own task. Every machine that asked reads from the growing file. The last byte is sent only after the checksum was right and the data was saved.

## Options considered

| Option | Good | Bad |
|---|---|---|
| Pass on while downloading, hold back the last byte | Fast, one download for all machines, and no machine can complete a damaged layer | More complex, because readers follow a growing file |
| Save first, then answer | Simplest | Machines wait without receiving anything and may give up |
| Each machine gets its own download | Simple | Wastes bandwidth and Docker Hub pulls |

## Consequences

- When a download is damaged, machines see a broken connection instead of an error message. The reason is in Tinctura's log.
- A download continues when the machine that asked for it leaves.
