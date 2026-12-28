# 0013. A screen in the terminal, not in the browser

- **Status:** Proposed
- **Date:** 2026-12-28

## Context

People can use Tinctura through commands or by asking an agent. Two optional screens could make looking around easier: `tinctura ui` in the terminal and `tinctura web` in the browser. Both would only read, through the socket. We [tested both](../experiments/screens.md) on 2026-12-28.

Both stay far below the limits for memory, size and speed. They differ in what they need and what they put at risk:

- `ui` needs two packages of Blood that bring four more, and direct calls to the operating system (FFI). Tinctura has had none until now.
- `web` prints a link with a secret. S7 forbids secrets in output and allows no exception. A link that works once is safer, but its cookie reaches every other server on the same computer that the browser visits.

## Decision

- **Terminal interface: build it, but later.** First the tools get the missing fields, `kept` and `pushed` for each image and a way to list more than 500. Agents need these too. Then `ui` gets a build plan of its own.
- **Web page: drop it.** Management stays without a port and without a page, as decisions [0008](0008-reach-management-through-a-unix-socket.md) and [0012](0012-the-owner-uses-sudo.md) say.

Accepting this includes two approvals by the owner, for `ui` only:

- the packages `tui` and `terminal`, with `ansi`, `fuzzy`, `ui.doc` and `ui.tokens` (G4)
- an exception to "no C code and no `unsafe`", so that these packages may call the system's C library. Tinctura's own code still has no C and no `unsafe`

## Options considered

| Option | Good | Bad |
|---|---|---|
| Terminal interface | No port, no secret, and the socket still decides who may look. Works over `ssh -t` | FFI and 38,376 lines of new packages. After a lost connection, the user may have to type `reset` |
| Web page with a lasting link | No new package. Easy to read | Breaks S7. Whoever sees the link gets in |
| Web page with a link that works once | The link in the output and the browser history is soon useless | Still a secret in the output. Another user of the computer got in with the cookie. Needs a tunnel on a server without a screen |
| Neither, only commands and agents | Nothing new to keep safe | Looking through many images stays slow |

## Consequences

- The new fields and the longer list come first, and are useful even if `ui` is never built.
- The FFI setting is for the whole package, not only for the screen. A check in `tools/check.sh` should allow direct system calls only where the screen starts.
- All text from the server passes our own filter before it is drawn. A test must check that filter itself, because the package filters again and hides a mistake in ours.
- `ui` asks less often than the test program did, because the server had to work for each question.
- Whoever wants a page in the browser does not get one. If the owner decides that a link that works once is not a secret, a new ADR is still needed for the cookie, the port and decision 0012.
