# 0016. A registry file of our own for k3s

- **Status:** Proposed
- **Date:** 2026-12-29

## Context

The [agreement between the works](https://github.com/numinosumworks/.github/blob/main/blood/compatibility.md) lets each work write only `/etc/rancher/k3s/config.yaml.d/NAME.yaml`. But k3s does not take registries from that file. It reads them from one other file, by default `/etc/rancher/k3s/registries.yaml`, which can belong to the owner. The option `private-registry` names another file. Seen in `k3s server --help` and `k3s agent --help` of v1.37.4+k3s1.

## Decision

`connect` writes two files, both with Tinctura's name, and `connect --undo` removes both:

- `/etc/rancher/k3s/tinctura-registries.yaml` has the registries.
- `/etc/rancher/k3s/config.yaml.d/tinctura.yaml` has one line, `private-registry`, with the path of the first.

When the owner has a `registries.yaml` or sets `private-registry`, k3s would ignore one of the two files. Then `connect` changes nothing and prints the lines to add.

## Options considered

| Option | Good | Bad |
|---|---|---|
| Two files with our name | Never touches a file of the owner | One more file than the agreement allows |
| Write `registries.yaml` when there is none, as plan 5 said | One file | It has the owner's name for it, and the agreement forbids it |
| Only print the lines | Changes nothing | A manual step on each machine |

## Consequences

- The agreement needs one more sentence: a work may have a second file with its own name when k3s cannot read something from the first.
- `config.yaml.d` with this option is not tested yet. Task 5 of build plan 5 tests it with a real k3s, before the owner relies on it.
