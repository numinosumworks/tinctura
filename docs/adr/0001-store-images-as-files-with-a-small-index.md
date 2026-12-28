# 0001. Store images as files with a small index

- **Status:** Accepted. [Decision 0006](0006-keep-the-index-in-memory.md) replaces the SQLite index
- **Date:** 2026-12-27

## Context

Images are large and must survive a crash. Blood's SQLite is young, and backup must be a copy of one folder (U5).

## Decision

Image data is stored as plain files named by checksum. A small SQLite index holds only what makes Tinctura fast, and `doctor` can rebuild it from the files.

## Options considered

| Option | Good | Bad |
|---|---|---|
| Files plus a small index | A damaged index loses no images, and backup is a folder copy | Two things to keep in step |
| Files only | Simplest to understand | Finding the least-used images means reading everything |
| Everything in SQLite | One file | Relies heavily on Blood's young SQLite, and images are large |
| An agent layer on an existing registry | Quickest to build | Two programs to install and upgrade, and not a Blood project |

## Consequences

- Anything needed to rebuild the index must also be saved as a file, such as the list of images to keep.
- The index is added in build plan 3, because nothing needs it earlier.
