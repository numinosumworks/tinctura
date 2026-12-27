# 0003. Keep management off the network

- **Status:** Accepted
- **Date:** 2026-12-27

## Context

Tinctura has no encryption that is safe to expose, because Blood's is not audited (BL4). An agent must not be able to approve its own request (S4).

## Decision

The home network can only reach the registry. The agent interface and the approval page are reachable on the server itself, or through a secure tunnel such as SSH.

## Options considered

| Option | Good | Bad |
|---|---|---|
| Only on the server | The owner code never crosses the network unprotected | Approving from a phone needs a tunnel |
| On the home network | Easy to approve from any device | The owner code could be read by others on the network |

## Consequences

- Pushing images is also only allowed from the server by default.
- Look at this again when Blood's encryption has been audited.
