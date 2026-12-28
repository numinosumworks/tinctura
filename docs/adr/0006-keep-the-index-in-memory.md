# 0006. Keep the index in memory

- **Status:** Proposed
- **Date:** 2026-12-28

## Context

[Decision 0001](0001-store-images-as-files-with-a-small-index.md) chose files plus a small SQLite index, because finding the least-used images would otherwise mean reading everything. The index was left for build plan 3. Since then it could be measured:

- Reading and checking 5,000 manifests took 0.6 seconds, and 9 seconds the first time, on the owner's Mac. A homelab has a few hundred.
- A test program with Blood's package `bsqlite` was 4.2 MB, against 0.3 MB for a similar one without it. Tinctura is about 2 MB now.
- The package has about 113,000 lines of code, without its tests, and is young.

## Decision

Each image has a small file whose modification time is its last use. Tinctura reads these files and the manifests once at the start and keeps the index in memory. There is no SQLite. The rest of decision 0001 stays.

## Options considered

| Option | Good | Bad |
|---|---|---|
| Index in memory, built at the start | Nothing to keep in step, nothing to repair and no new package | The start takes longer with more images |
| SQLite index, as decided in 0001 | Starts at once, also with very many images | A new package, a program about three times as large, and an index that can be lost or differ from the files |

## Consequences

- The design's fault "the index is lost or damaged" can no longer happen, so `doctor` needs no repair for it.
- A backup that does not keep modification times makes all images look equally old. No image is lost by that.
- Look at this again when the start takes more than 5 seconds on a real server.
