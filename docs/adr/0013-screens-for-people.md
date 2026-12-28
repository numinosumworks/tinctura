# 0013. A screen in the terminal, not in the browser

- **Status:** Proposed
- **Date:** 2026-12-28

## Context

People can use Tinctura through commands or by asking an agent. Two optional screens could make looking around easier: `tinctura ui` in the terminal and `tinctura web` in the browser. Both would only read, through the socket. We [tested both](../experiments/screens.md) on 2026-12-28.

Both stay far below the limits for memory, size and speed. They differ in what they need and what they put at risk:

- `ui` needs two packages of Blood that bring four more, and direct calls to the operating system (FFI). Tinctura has had none until now.
- `web` prints a link with a key. S7 forbids secrets in output and allows no exception. A link that works once is safer, and whether it counts as a secret is a question for the owner. But its cookie also reaches every other server on `127.0.0.1` that the same browser opens.

## Decision

- **Terminal interface: build it, but later.** First the tools get the missing fields, `kept` and `pushed` for each image and a way to list more than 500. Agents need these too. Then `ui` gets a build plan of its own.
- **Web page: drop it.** Management stays without a port and without a page, as decisions [0008](0008-reach-management-through-a-unix-socket.md) and [0012](0012-the-owner-uses-sudo.md) say.

Accepting this approves only the direction. It allows no new package and no exception. The owner still has to approve these two, together with the build plan for `ui`:

- **The new packages (G4).** `tui` and `terminal` may read environment variables (`.Env`) and call the system's C library directly (FFI). They bring `ansi`, `fuzzy`, `ui.doc` and `ui.tokens`, which ask for no access and no FFI.
- **An exception for FFI.** The limit "No C code and no `unsafe`" is in [AGENTS.md](../../AGENTS.md). The packages have no C files, but they need FFI, and so does Tinctura's own package to start the screen. The exception would be recorded in [RULES.md](../../RULES.md).

## Options considered

| Option | Good | Bad |
|---|---|---|
| Terminal interface | No port, no secret, and the socket still decides who may look. Works over `ssh -t` | FFI and 38,376 lines of new packages. After a lost connection, the user may have to type `reset` |
| Web page with a lasting link | No new package. Easy to read | Breaks S7. Whoever sees the link gets in |
| Web page with a link that works once | The link in the output and the browser history is soon useless | The output still holds a key until the first visit, and the owner must say whether S7 allows that. Another user of the computer can get in with the cookie, but only after the owner's browser, while the page is in use, also opens an address on `127.0.0.1` that this user runs. Needs a tunnel on a server without a screen |
| Neither, only commands and agents | Nothing new to keep safe | Looking through many images stays slow |

## Consequences

- The new fields and the longer list come first, and are useful even if `ui` is never built.
- If the owner approves FFI, the setting is for the whole package, not only for the screen. A check in `tools/check.sh` should allow direct system calls only where the screen starts.
- All text from the server passes our own filter before it is drawn. A test must check that filter itself, because the package filters again and hides a mistake in ours.
- `ui` asks less often than the test program did, because the server had to work for each question.
- Whoever wants a page in the browser does not get one. If the owner decides that a link that works once is not a secret, a new ADR is still needed for the cookie, the port and decision 0012.
