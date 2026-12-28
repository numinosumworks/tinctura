# 0008. Reach management through a Unix socket

- **Status:** Accepted
- **Date:** 2026-12-28

## Context

Management must stay off the network ([decision 0003](0003-keep-management-off-the-network.md)), and every change must pass one permission check inside the product (S1). Until now, `tinctura keep` changes the data folder itself, so whoever may run it goes around such a check. The agent should not need access to the data folder at all.

## Decision

The running server answers commands on a Unix socket, a file that only programs on the same machine can open. Every command and the MCP server are thin programs that send one request through it. The server checks, carries out and logs each change. Only `serve`, `doctor --data` and `owner-link` still open the data folder, for whoever owns that folder.

## Options considered

| Option | Good | Bad |
|---|---|---|
| Unix socket | File permissions decide who may connect, web pages cannot reach it, and the system tells the server which user connected | Commands need a running server |
| A port on `127.0.0.1` | Works with every HTTP program | Every user, web page and some containers on the server can reach it, so it needs a password that the agent must store |
| Commands change the files | Works without a server | The agent needs access to all files, and no check can hold |

## Consequences

- `tinctura keep` no longer takes `--data`, and does not work while Tinctura is stopped.
- Everyone who may open the socket has the levels Read and Operate, never Owner.
- An agent that runs as the same user as Tinctura, or as administrator, can still go around this by changing files.
