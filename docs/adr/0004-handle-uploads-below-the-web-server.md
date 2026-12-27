# 0004. Handle uploads below Blood's web server

- **Status:** Accepted
- **Date:** 2026-12-27

## Context

Image layers can be larger than the memory of a small server. Blood's web server keeps a request in memory, and its option for large uploads is not finished.

## Decision

Tinctura reads uploads itself with `http.next_head`, `std.sys.Net.recv_upto` and `http.ChunkedDecoder`, in pieces of 256 KiB.

## Options considered

| Option | Good | Bad |
|---|---|---|
| Read uploads ourselves | A 1 GB upload used at most 2.5 MB of memory in [the test](../proof.md) | More of our own code for reading requests |
| Blood's web server | Less code | A 1 GB layer would need 1 GB of memory |

## Consequences

- Docker and Podman do not say how large a layer is, so the disk limit must be checked while saving.
- Look at this again when Blood's web server can write uploads to disk.
