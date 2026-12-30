---
name: tinctura-developer
description: Change, test and release the code of Tinctura, a small registry for container images, written in Blood. Use it when you fix a bug or build a feature in the repository numinosumworks/tinctura. To run an installed Tinctura, use tinctura-operator instead.
---

# Change Tinctura

[AGENTS.md](../../AGENTS.md) has the limits, the traps and the steps for an issue. Read it first, because this skill does not repeat it.

## Get ready

You need the Blood version that `toolchain` in `package.blood` names, with the Blood skill from the same release, on Linux or on a Mac with Apple's processor. Work in the root folder of the repository:

```sh
blood pkg fetch
blood build tinctura.main -o target/tinctura
```

## Find the place

| To change | Start at |
|---|---|
| Commands and their options | `src/main.blood`, and `src/serve.blood` for `serve` |
| What the tools answer | `src/tools.blood`. For agents also `src/mcp.blood` |
| Pulling and downloads | `src/pull.blood`, `src/fetch.blood`, `src/upstream.blood` |
| Pushing | `src/push.blood`, `src/upload.blood` |
| Files in the store | `src/blob.blood`, `src/tags.blood`, `src/catalog.blood` |
| Cleanup and the disk limit | `src/clean.blood`, `src/space.blood`, `src/keep.blood` |
| Preview, confirm and the change log | `src/manage.blood`, `src/changes.blood` |
| Finding and repairing faults | `src/scan.blood`, `src/heal.blood` |
| Installing, upgrading and connecting | `install.sh`, `src/install.blood`, `src/upgrade.blood`, `src/connect.blood` |

The tests of `src/keep.blood` are in `src/keep_tests.blood`, and so on.

## Try a change

```sh
blood test src/keep_tests.blood
```

Start your own server beside an installed one, with its own folder and port:

```sh
target/tinctura serve --data target/data --listen 127.0.0.1:5001 &
target/tinctura status --socket target/data/tinctura.sock
target/tinctura images --socket target/data/tinctura.sock
```

Every other command takes `--socket` in the same way. A preview ends with a command that starts with `tinctura`. Run it with `target/tinctura`. Stop this server when you are done.

## What belongs to a change

- **A test that fails without it.** Its name says what must be true.
- **A new error code** needs a line in `docs/errors.md`, a cause, and a next step with the level that it needs.
- **A new field in an answer** needs a line in `docs/tools.md`. A field that changes or goes away needs a new `v`.
- **A new command or another way to use one** needs `README.md` or `skills/tinctura-operator/SKILL.md`. `tools/skill-test.sh` runs every command that is written there.
- **What users notice** needs a line in `CHANGELOG.md`.
- **A tool that changes something** goes through `change` in `src/manage.blood`. It has the preview, the log, the limit and the emergency stop.

## Before the pull request

```sh
tools/check.sh
```

The other tests in `tools/` change the whole system, so they run on GitHub's machines and start with the pull request. Only the owner publishes a release, as [Releasing](../../docs/releasing.md) says.
