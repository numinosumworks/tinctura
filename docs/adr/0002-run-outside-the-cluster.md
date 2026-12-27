# 0002. Run outside the cluster it serves

- **Status:** Accepted
- **Date:** 2026-12-27

## Context

A cluster needs images to start. If the registry ran inside that cluster, neither could start first (U7).

## Decision

Tinctura runs directly on the server as its own system service.

## Options considered

| Option | Good | Bad |
|---|---|---|
| System service | Starts before the cluster, and restarts by itself | Needs its own installer |
| Inside the cluster | The usual way to install things there | Cannot start when the cluster is down |

## Consequences

- Installing, upgrading and undoing must be built into Tinctura.
- A container install may follow after the first release, for people who only use Docker.
