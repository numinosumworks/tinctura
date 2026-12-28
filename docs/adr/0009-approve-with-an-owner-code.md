# 0009. Approve on a local page with an owner code

- **Status:** Replaced by [0012](0012-the-owner-uses-sudo.md), and for deleting images by [0011](0011-delete-with-an-undo.md)
- **Date:** 2026-12-28

## Context

An agent must not be able to approve its own request (S4), and it runs on the same server as Tinctura. An approval must show the real action and cover only that one (S3).

## Decision

Tinctura serves one small page at `127.0.0.1:5001`. It shows each waiting request as the server understands it. Every approval needs the owner code, a password that the owner sets on that page through a link that works once. The code is stored only as an Argon2id hash. There is no login that stays open.

## Options considered

| Option | Good | Bad |
|---|---|---|
| Page with an owner code | The agent never sees the code, and it works from another device through SSH | The code must be typed for each approval |
| A command that asks for the code | No page needed | The agent uses the same terminal and could record it |
| A separate user on the server for the owner | No code needed | Many homelabs have one user, which the agent then shares |
| Approve in a chat or phone app | Convenient | Needs a service on the internet |

## Consequences

- A forgotten code can only be reset by whoever may change the data folder: stop Tinctura, remove `owner.json` and start it again.
- An agent could show the owner a false page and ask for the code. The owner should open the page from their own bookmark. The README says so.
- The hash uses Blood's cryptography, which is not audited. The file with the hash is therefore readable only by Tinctura's user.
