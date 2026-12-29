# Test of a terminal interface and a web page

2026-12-28 · For [decision 0013](../adr/0013-screens-for-people.md)

Can Tinctura get a screen for people without losing what keeps it small and safe? We built two throwaway programs and tried to break them.

- **`tinctura ui`, in the terminal: it works.** It stays far below every limit, and no control character from the server reached the terminal. It needs an exception from the owner, because its packages call the operating system directly.
- **`tinctura web`, in the browser: it works, but it does not fit the rules.** It prints a link with a key, and S7 forbids secrets in output without exception. With the safer kind of link, another user of the same computer could get in, but only under one condition: while the page is in use, the owner's browser also opens an address on `127.0.0.1` that this other user runs.

The programs are not part of Tinctura. Both only ask the running server through its socket, like the commands do, and never open the data folder.

## Results against the limits

| Check | Limit | `ui` | `web` |
|---|---|---|---|
| Peak memory with 500 images | 20 MB | 5.6 MB, the highest of 11 runs | 4.8 MB, the highest of 10 runs |
| Extra size of the program | 1 MB | 565,080 bytes | 198,384 bytes |
| Time to the first screen or page | 0.5 s | 9 to 77 ms in 11 runs. Over SSH 89 to 288 ms in 5 runs | 18 to 75 ms in 10 runs |

- **Memory** is `VmHWM` from `/proc/PID/status`. For `ui`, 10 runs scrolled through the list, explained an image and stayed open for about 10 seconds, and one stayed open for 5 minutes. For `web`, each run loaded 101 pages. Memory was not measured over SSH.
- **Size** is `ls -l` of one release build each: 3,084,080 bytes without a screen, 3,649,160 with `ui` and 3,282,464 with `web`.
- **Time** is from the start of the program until the list was there. For `web`, it includes one request with `curl`.
- **Processor:** in 290 seconds with the screen open and nobody typing, `ui` used 0.67 s and the server 7.84 s, measured once. The screen asks for `status` and 500 images every 2 seconds. A real one should ask less often.

### How each number was measured

`bin-ui` and `bin-web` are the two programs, and `SOCKET` is the socket of the running server. "The recorder" is a small Python program. It opens a terminal of 80x24, starts the program in it, types keys, saves every byte and notes when the first screen is there.

| Number | Main command |
|---|---|
| Size | `blood build tinctura.main -o bin-ui`, then `ls -l bin-ui` |
| Memory of `ui` | The recorder runs `bin-ui ui SOCKET`, then `grep VmHWM /proc/PID/status` just before it types `q` |
| Memory of `web` | `bin-web web SOCKET link 5710`, then 101 times `curl -s -o /dev/null LINK`, half of them for one image, then `grep VmHWM /proc/PID/status` |
| Time of `ui` | The recorder runs `bin-ui ui SOCKET`, until the status line and the line with the keys have arrived |
| Time of `ui` over SSH | The same with `ssh -t -F /dev/null -p 5722 alice@127.0.0.1 "bin-ui ui SOCKET"`, so it includes the login |
| Time of `web` | `date +%s%N` before `bin-web` starts and after the first `curl` of its link |
| Processor | `awk '{print $14+$15}' /proc/PID/stat`, 290 seconds apart, in steps of 10 ms |
| Waiting time with a socket that never answers | `curl -w '%{time_total}' http://127.0.0.1:5713/` while another `curl` loads the page |
| Lines of the packages | `find FOLDER -name '*.blood' ! -name '*_tests.blood' -exec cat {} + \| wc -l` |

## The terminal interface

It shows a status line, a list that scrolls, and `explain` for one image, in a window of 80x24.

### Use

- **500 images** worked in a container and over `ssh -t`. The test store had 502, and `images` gives at most 500. The two that were left out had not been used for the longest time, and one of them was the only pushed image.
- **The status line** did not fit in 80 columns, so the number of faults was cut off.
- **When the server stopped,** the screen showed `NO ANSWER: SERVER_NOT_RUNNING` and kept the old list. When the server was back, the screen recovered without help. We ran this twice. In the first run we looked too early to see it recover.
- **A user outside the socket's group** gets `NOT_ALLOWED` from the server. We checked that with the command `status`, not with the screen.

### Is the terminal usable afterwards?

Each way to end was tried once. The recorder pressed the keys or sent the signal, such as `kill -HUP PID`, and compared the settings of the terminal before and after. For the lost connections, we ended the `sshd` of the user, stopped the container with `docker pause`, or sent SIGHUP to `ssh`.

| End | Terminal afterwards |
|---|---|
| `q`, Ctrl+C, SIGTERM, SIGHUP, SIGINT, SIGQUIT | As before |
| Crash: a runtime fault in Blood, SIGSEGV, SIGABRT | As before. A part of the fault's message is lost, because it is written before the screen closes |
| SIGKILL, which no program can catch | Not usable: no visible cursor, and typing is not shown. The command `reset` turned typing back on. We did not check it in a real terminal window |
| Lost SSH connection: ended by the server, network gone, or window closed | The cursor stays hidden and the old screen stays. `ui` cannot repair that, because it no longer reaches the terminal. No `ui` kept running on the server |

After a normal end over SSH, the terminal was as before, apart from one flag that a plain `ssh` without `ui` also changes.

### Text that tries to control the terminal

A false server put control characters into every name, tag, cause and user: escape sequences, 8-bit forms, a title change, a link, a clipboard write, CR, backspace, direction marks and broken UTF-8. We recorded every byte that reached the terminal, at 80x24 and 400x60, with the recorder and `bin-ui ui FALSE_SOCKET`. Then a script listed every control sequence and looked for the ones of the false server.

| Program | Control characters from the server | Its text, as plain text |
|---|---|---|
| With the protection | None | Yes |
| Without our own filter | None. The package `terminal` filters again while drawing | Yes |
| Writing past the package as well | Many: title changes, links, clipboard writes, resets, 8-bit forms | Yes |

So there are two protections, and the test notices when both are gone. It cannot notice when only one is gone. A real test must also check our own filter separately.

### What it needs

| Part | Needs |
|---|---|
| New packages | `tui` and `terminal` directly, and through them `ansi`, `fuzzy`, `ui.doc` and `ui.tokens`. Together 38,376 lines without their test files |
| Access (`caps`) | `.Env` for `tui` and for `terminal`. Tinctura itself needs nothing new |
| Grants | None new |
| Direct calls to the system (FFI) | `allow_ffi: true` for `tui` and for `terminal`, and `ffi: Ffi {}` for Tinctura itself |

**Does this fit "no C code and no `unsafe`"?** The packages have no C files, and we found no use of `unsafe` in them outside of tests. But Tinctura has no FFI today. With `ui`, its `main` hands out `std.os.Libc`, `std.os.ExitCleanup` and three services of `terminal`, which call the system's C library. The setting is for the whole package, so it is not limited to the screen. We read that as an exception the owner must approve, next to the new packages (G4).

## The web page

The user starts it, gets a link and stops it again. It has no JavaScript, answers only GET and HEAD, and listens only on `127.0.0.1`. We tested two kinds of link:

- **Lasting link:** the key is in every address, such as `http://127.0.0.1:PORT/KEY/`.
- **Link that works once:** the first visit sets a cookie, and the link is used up.

It needs no new package, access, grant or FFI, because Tinctura already uses `http`.

### Attempts to get in

We ran them with `curl` in the container, such as `curl -H 'Host: evil.example' LINK`, or `su mallory -c 'curl LINK'` for another Linux user. The attempts from other web pages used a separate Chrome for tests on the Mac, through an SSH tunnel.

| Attempt | Result |
|---|---|
| No key, wrong key, short key, key in another place | 403 with an empty page |
| Wrong `Host`, such as `evil.example` or `localhost` | 403, or 400 when it is not valid |
| POST, PUT, DELETE, OPTIONS, TRACE | 405 |
| Another Linux user without the key | 403 |
| **Another Linux user with a lasting link that leaked** | **Gets in** |
| Using the once-only link again | 403 |
| **Another local server that the same browser visits** | **Receives the cookie of the once-only link. Another Linux user got in with it, while the page was still running** |
| Another web page: `fetch`, picture or frame | All blocked, also when it knows the link |
| HTML and scripts in names, tags and causes | Shown as text. No script ran |
| A script and a picture that we added to the page ourselves | Blocked by the Content Security Policy |

**Why the cookie leaks:** browsers do not separate cookies by port. Every server on `127.0.0.1` that the browser opens gets the cookies of all others there, also when another user runs it. So the owner's browser must open an address of that user while the page is in use. A user who only waits gets nothing. We tested this in two steps: a server of our own on the Mac received the cookie from the browser, and then another Linux user in the container used it with `curl`. `HttpOnly` and `SameSite=Strict` do not prevent it.

### Where the key can be found

| Place | Lasting link | Once-only link |
|---|---|---|
| Output of the program | Yes, always | Yes, but used up after the first visit |
| A recorded terminal session | Yes | Not checked. It is printed in the same way |
| Browser history | Yes, and it still works | Yes, but used up |
| List of processes, server log, temporary files | No | Not checked |
| `Referer` header to another page | No | Not checked |
| Browser cache | "Back" loaded the page again instead of using a copy. We did not search the files of the cache | Not checked |

### Does the link break S7?

S7 says: "Secrets must never appear in output, logs or command arguments." No exception is possible.

- **The lasting link breaks it**, because its key stays valid. Whoever sees the output can read the page until the program stops.
- **For the once-only link, it is an open question for the owner:** does a key that works once count as a secret? For yes: until somebody opens the link, the output holds a key that lets anyone in, and the rule names no exception. For no: after the first visit, the key in the output is worth nothing.

The leak of the cookie is a separate problem. It stays, whatever the answer is. On 2026-12-29 the owner dropped the web page, so the question was not answered.

### Other problems

- **A server at home often has no screen.** Then the page needs an SSH tunnel with the same port number on both sides, because the page checks `Host`. Whoever can make a tunnel can also use `ssh -t` with the terminal interface.
- **A click from another site fails first.** The once-only link was used up, but the page behind it answered 403, because the browser did not send the new cookie. Typing the address worked.
- **One slow answer blocks everyone.** With a socket that never answers, a second visitor waited 60 seconds for a 403.
- **It brings back what was removed.** [Decision 0012](../adr/0012-the-owner-uses-sudo.md) removed the last page and the second port. This page only reads and runs only while somebody wants it, but it is again a page, a port and a secret. [Decision 0008](../adr/0008-reach-management-through-a-unix-socket.md) chose the socket because every user and web page on the computer can reach a port on `127.0.0.1`.

## What the tools do not offer yet

We did not read files to get around these gaps. All proposals only read, so they need the level Read.

| Missing | Proposal | Who else would use it |
|---|---|---|
| Whether an image in the list is kept or pushed. Only `explain` says it, for one image at a time | Fields `images[].kept` and `images[].pushed` | An agent that is asked what can be deleted or what works offline |
| Images after the first 500 | An argument `after` for `images`, to continue the list | Agents and scripts with a large store |
| Only the kept or only the pushed images | An argument `only` for `images`, `kept` or `pushed` | An agent that is asked which images of your own are stored |
| What happened lately, for all images. `explain` needs a name, and `report` collects much more | A tool `events`, with the newest failures and changes in the shape that `explain` uses | An agent that is asked what went wrong last night |
| Whether anything changed since the last question | A field `revision` in `status`, a number that grows with each change | Every program that asks again and again. It could skip the list |

The first two matter most. Without them, a screen cannot show what an owner looks for first: their own images and what is safe offline.

## What failed on the way

- Building on the Mac for Linux did not link, because Apple's linker refuses the options. We built in a Linux container.
- The first recordings over SSH stopped with an error in our recorder on macOS. We repaired the recorder and ran them again.
- The recorder cannot time the first screen of the false server, because the hostile text pushes away the words it waits for. Those times are not used here.
- The page did not start again on the same port right after it was stopped, once. It did some seconds later. We did not look for the cause.

## Where it ran

- Blood 0.0.26, with its packages from the same release
- Linux 7.2.7 arm64, Debian trixie, in a container with 1 CPU and 1 GB of memory, in a Podman virtual machine on an Apple M3 Pro
- SSH from macOS 26.7.4 to that container, with a key made for this test
- The scripts and programs are in a test folder outside the repository. They are deleted after the review

## Which runs have no recording

Every result here was read when the run ended, but we did not keep all the raw data:

| Run | What was kept until the review |
|---|---|
| Control characters, with the protection and without our own filter | **No recording.** Later runs wrote over the files. Only the result of the check was read |
| Control characters, writing past the package | Both recordings |
| Ends of the program without SSH, server stopped and started, `reset` | No recording |
| Over SSH | The last of the 5 normal runs, and the 3 lost connections |
| Memory and time of `ui`, 10 runs | The printed numbers, no recording |
| Screen open for 5 minutes | The printed numbers, no recording |
| Memory and time of `web`, attempts with `curl`, the socket that never answers | No recording |
| Attempts in the browser | What the other local server received, and the messages of the browser |

## Not checked

- Linux x86-64, and Tinctura on the owner's real server
- Real terminal windows such as iTerm, `tmux` or a Linux console. We recorded bytes instead
- Screen readers, colours and windows smaller than 80x24
- Other browsers than Chrome
- A screen that stays open longer than 5 minutes
- The source of the six packages, apart from a search for C files, FFI and `unsafe`
