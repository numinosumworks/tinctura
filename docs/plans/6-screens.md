# Tinctura build plan 6: a screen in the terminal

2026-12-29 · Miguel Martens

**Start after the first release, when the owner says so.** The first release is Task 9 of [plan 5](5-install-and-release.md). This plan was checked against the code of 2026-12-29, before plan 5 was built.

**For agentic workers:** required sub-skill is superpowers:subagent-driven-development or superpowers:executing-plans. Work through the tasks in order and tick each step.

**Goal:** the owner sees the state of Tinctura in a terminal, and can keep, delete, restore and pause from there, without a new way into the store.

**Architecture:** `tinctura ui` is a thin program, like the commands. It asks the running server through the socket and shows the answers. The server decides everything: what is allowed, what a change does, the limit and the log. The screen has two parts. One holds what is shown and what a key does, and is tested without a terminal. The other starts the terminal and asks the server. Before that, `images` learns to say what is kept and pushed, and to list everything.

**Tech stack:** Blood 0.0.26 and what earlier plans use. New from Task 2 on, if the owner approves them: Blood's own packages `tui` and `terminal`.

**Spec:** [decision 0013](../adr/0013-screens-for-people.md), the [test of the screens](../experiments/screens.md), the [tools](../tools.md) and the [rules for Blood projects](https://github.com/numinosumworks/.github/blob/main/blood/rules.md).

## What the owner decided

Decided on 2026-12-29. [Decision 0013](../adr/0013-screens-for-people.md) says that both tested screens “would only read”. The owner has since asked for changes from the screen as well. Task 2 adds that to 0013.

| Question | Answer |
|---|---|
| Build `tinctura ui`? | Yes, later: after the first release |
| Build `tinctura web`? | No |
| In which order? | First what the tools do not offer yet, then a screen that reads, then changes |
| Which changes? | `keep`, `delete`, `restore` and `pause`. The preview is always shown, and its value is sent with `confirm` |
| What about `resume` and `limit`? | They need `sudo`. The screen shows the exact command and never asks for a password |

## What the owner must still approve

Nothing here is approved yet. Without point 3, no task can start on the owner's Mac. Without points 1, 2 and 4, only Task 1 can be built.

| | Rule | What exactly is allowed | Reason | Looked at again |
|---|---|---|---|---|
| 1 | G4, new packages | `tui` and `terminal`, from the Blood version that Tinctura then uses. Checked for 0.0.26: each may read environment variables (`.Env`) and call the system's C library (FFI). They bring `ansi`, `fuzzy`, `ui.doc` and `ui.tokens`, which have no access and no FFI | Drawing, keys and restoring the terminal are much work to write ourselves | At each upgrade of Blood |
| 2 | The limit “No C code and no `unsafe`” in [AGENTS.md](../../AGENTS.md) and plan 1, and BL2 | `ffi: Ffi {}` for Tinctura's own package. The names `std.os.Libc`, `std.os.ExitCleanup`, `terminal.HostSys`, `terminal.TermWakeCtlSys` and `terminal.TermWakeSys` may be used only where the screen starts and where an answer wakes it, and a check enforces it. Still no C files, no `unsafe` and no calls of our own | `tui.run` cannot start without them | At each upgrade of Blood, and when `terminal` works without FFI |
| 3 | G1, closed-off environment | Building plan 6 on the owner's Mac. The exception for the tests of the screens says that building is not included | Local development by the owner, as for plans 1 to 5 | When this plan is done |
| 4 | A2, JSON for every command | `tinctura ui` has no `--json` | A screen is for people. Everything that it shows and does is also a command with JSON, so A1 holds | When this plan is done |

**Open questions,** each with our advice:

| Question | Advice |
|---|---|
| `pause` has no preview, because it must work at once. Should one key be enough on the screen? | No. Ask for a second key and say that only `sudo tinctura resume` ends it. One wrong key would otherwise stop all pushes. The command stays as fast as it is |
| Should the screen also change the disk limit, and keep images that are not in the list? | Not now. Both need a field to type in. The screen shows the commands `tinctura keep --limit 30GB` and `tinctura keep --add NAME:TAG` |
| Should the screen repair faults? | Not now. It shows the command from the answer, `tinctura doctor --repair`. The owner did not ask for it |
| Should the owner try the reading screen before anything can be changed from it? | Yes. The plan stops after Task 4 |

## Global constraints

- Everything under “Global constraints” in plans 1 to 5 still applies.
- **Only the socket.** The screen never opens the data folder, listens on no port and writes no file.
- **No rules of its own.** The question before `pause` is the only step that the commands do not have. The screen does not decide what is allowed. It sends the call and shows the answer, also when that is a refusal. For example, `d` on a cached image shows why the server refuses.
- **Every change from the screen goes through `change`** in `src/manage.blood`, like a command. There is no new tool and no new field for the screen.
- **No change without a preview that was seen.** `y` counts only while the preview is on the screen, after its last line was visible, and after a quiet second.
- **A quiet second:** no key for 1 second (`QUIET_NS`) since the preview, the question before `pause` or the answer appeared. Every key starts it again, so a held key never counts. Until then, `y` does nothing, and no key closes an answer. Scrolling, `Esc` on a preview and `q` always work.
- **All text goes through one function,** `say`, which filters it with `shown_text`. Our filter does not depend on the package, which filters a second time.
- **Limits:** 20 MB of memory, 1 MB of extra program size, 0.5 seconds to the first screen. A task that goes over one is not merged.
- **It works without colour.** The chosen line also starts with `>`.
- The screen is for people. Agents use the commands or MCP, and `ui` is not a tool over MCP.

The code in this plan is only partly compiled, see “Facts this plan builds on”. If a test does not compile, correct the spelling but keep its name, values and meaning.

## Guardrails while building

- Each task is one branch and one pull request, reviewed by someone other than its author (G2, B8).
- After three failed attempts at the same step, stop and report (G7).
- No existing test needs to be removed or loosened for this plan. If one seems to, stop and ask the owner (B4).
- After Task 4, stop. The owner tries the screen before it can change anything.

## Facts this plan builds on

**Measured** in the [test of the screens](../experiments/screens.md) on 2026-12-28, on Linux arm64 only:

| Fact | What it means here |
|---|---|
| The test screen used 5.6 MB, added 565,080 bytes and showed its first screen in at most 77 ms, over SSH in 288 ms | There is room for the changes. x86-64 was not measured |
| With 502 images, the only pushed one was not on the screen | Task 1 comes first |
| Asking for `status` and 500 images every 2 seconds cost the server 7.84 s of processor time in 290 s | Ask for `status` every 5 seconds, and for images only when something changed |
| The status line did not fit in 80 columns | Two short lines, and a page with everything |
| After SIGKILL or a lost connection, the terminal is not restored | No program can prevent that. The documentation names `reset` |
| Without our own filter, the package still filtered, so the test did not notice | Our filter has a test of its own |

**Tried** on 2026-12-29 with Blood 0.0.26 on the owner's Mac, in a copy outside the repository:

| Fact | What it means here |
|---|---|
| Only `main` can hand out the services of `terminal`. A function in another file was refused | The names from approval 2 are in two lines of `src/main.blood`, in the function of `src/ui.blood` that starts the screen, and `terminal.TermWakeSys` also in the one that asks the server |
| [`tui.TestApp`](https://github.com/anomalyco/blood/blob/v0.0.26/pkg/tui/README.md) draws into memory and takes keys, and ran in Tinctura's own tests | Most tests need no terminal |
| A question to a silent server that is cancelled ends after 1.0 seconds, measured three times | Quitting and `pause` need not wait for the 60 seconds of `ask_server` |
| `terminal.sanitize_visible` lets U+200B and U+FEFF through, which nobody can see | `shown_text` shows every character outside printable ASCII as its number |
| Text from `quoted` in `src/tools.blood` has only printable ASCII | `shown_text` leaves it as it is, so nothing is escaped twice |

**Read** in the code on 2026-12-29:

| Fact | What it means here |
|---|---|
| Each call of `doctor` starts a new check of all stored data | The screen calls it only when the owner opens the page or asks again. The number of faults comes from `status` |
| `images` is sorted by last use only, so images with the same time have no fixed order | Task 1 adds name and checksum to the order |
| `kept_images` in `src/clean.blood` returns the kept versions, and fails when `keep.json` or a kept tag cannot be read | `kept` is left out then, because a wrong `false` could lead to a wrong decision |
| An answer has at most 1 MiB. 500 images with the longest names and ten of the longest tags are 899,048 bytes with the new fields, by calculation | 500 stays the most for one answer |
| `ask_server` gives the same error when nobody listens and when the answer does not arrive | After a confirmed change, the screen cannot know whether it happened, and says so |
| `PREVIEW_OUTDATED` also comes without `effects` and `confirm`, when a tag moved or the store changed at the last moment (`src/delete.blood`) | There is nothing to confirm then. Task 5 says what is shown |
| [Pull request #65](https://github.com/numinosumworks/tinctura/pull/65), read on its branch and not merged yet, adds `printable` to `src/main.blood`. It filters all text that `main` prints | `start_screen` returns its text to `main`, like the commands. The screen needs its own filter, because the package draws and `main` does not. `printable` also keeps line breaks and characters that nobody can see |
| The X server repeats a held key after 660 ms ([source](https://gitlab.freedesktop.org/xorg/xserver/-/blob/master/xkb/xkbAccessX.c)) | Half a second is too short for the quiet time, so it is 1 second. A keyboard that is set to wait longer before it repeats is not covered |
| `delete` needs the preview of the same day (UTC) | A preview left open over midnight becomes `PREVIEW_OUTDATED`, and the new one is shown |

**Not checked:** x86-64, real terminal windows, `tmux`, and whether GitHub's machines can test `ssh -t`.

## What this plan needs from plan 5

| Needed | From | Without it |
|---|---|---|
| The socket at `/run/tinctura/tinctura.sock`, and a group that the owner's user can join | Task 2 | `tinctura ui --socket PATH` works, but is less easy |
| The release build with a program for older processors and the size check | Task 1 | Task 7 cannot check a release |
| The operator skill and the README for users | Task 7 | Task 7 here has nothing to extend |
| The first release | Task 9 | Building does not start |

## What the tools get

The test proposed five additions. A screen needs only two of them.

| Proposal | Now? | Why |
|---|---|---|
| `kept` and `pushed` for each image | Yes | Otherwise the screen would ask `explain` for each image |
| More than 500 images | Yes, with `after` | Otherwise the oldest images cannot be seen, and these are the ones that cleanup removes first |
| `only`, for kept or pushed images | No | `images --find own/` finds the pushed ones and few others, `pushed` tells them apart, and `keep` lists the kept ones |
| `events`, for all images | No | The screen shows events for one image with `explain` |
| `revision` in `status` | No | The numbers in `status` are enough to notice a change |

## What the screen shows

The window is at least 80x24. In a smaller one, the screen asks for a larger window, and only `q` works.

```
Tinctura 1.1.0 | 41.2 GB of 50.0 GB | 10 of 10 changes left
612 cached, 14 pushed, 3 kept, 1 deleted | last check: 2 faults
```

A third line appears only when something is wrong, with the most important first: no answer from the server, the emergency stop, the log, cleanup, repair, the change limit. It has the code and says that key 5 shows more. When `status` leaves a number out, the lines say `store cannot be read`, `no changes possible` or `no check yet` in its place. The last line of the window has the keys of the page.

| Key | Page or action | Asks the server for |
|---|---|---|
| `1` | Images: name, tags, size, last use, and `kept` or `pushed` | `images`, 500 at a time |
| `Enter` on an image | What is known about it | `explain` |
| `2` | Faults of the last check, with the next step | `doctor`. The page says that this also starts a new check |
| `3` | Deleted images, and until when each can be restored | `restore` without a number |
| `4` | Kept images | `keep` without a change |
| `5` | The whole status, and the commands for the owner | `status` |
| `d` on an image | Delete | `delete` |
| `b` on a deleted image | Bring back | `restore` with its number |
| `k` on page 1, `u` on page 4 | Keep, and do not keep any more. Page 1 does not know which tag is kept, so `u` only says there to press `4` | `keep` |
| `p` | The emergency stop | `pause` |
| `y` | Yes, to the preview on the screen | The same call with `confirm` |
| `r` | Ask again for this page | |
| Arrows, Page Up and Down, Home, End | Move | The next 500 images near the end of the list |
| `Esc` | Back, or no | |
| `q`, Ctrl+C | Quit. After `y`, see Task 5 | |

**Before the first answer,** the top says `Tinctura | asking the server`, and the page says `Waiting for the first answer`. No list is shown as empty before its answer is there. After 5 seconds, the third line says how long the screen has waited.

**When it asks:** `status` every 5 seconds, and the open page as follows. The page shows when its list was asked for.

| Page | Asked again when these fields of `status` changed, at most every 30 seconds |
|---|---|
| 1, images | `images.cached`, `images.pushed`, `images.kept`, `used` |
| 3, deleted | `deleted.count`, `deleted.size`, `deleted.next_removal` |
| 4, kept | `images.kept`, `images.cached`, `limit` |
| `explain`, 2 | Never |

Each page is also asked for when it is opened, with `r`, and after a change from this screen, except that such a change never asks `doctor`. No other field counts, for example `running_seconds`, which changes each time. **Only `r` or opening the page again shows the rest:** a new last use, a tag that moved without new data, one kept image that was swapped for another, and everything new in `explain`.

When several answers of 500 were loaded, the screen asks for as many again, and shows the old list until all of them are there. An image that comes twice is shown once.

**The chosen image stays chosen.** The screen remembers it by name and checksum, not by its line. When it is gone, nothing is chosen until the owner moves.

## Review focus

These inputs are the most likely to cause trouble. Each has a test in the task named.

1. The list changes while somebody presses `d`, so another image is on that line (Tasks 3 and 5).
2. `y` is pressed twice, held down, or typed before the preview is there or while a new preview appears (Task 5).
3. An answer arrives late, after the owner went to another page (Tasks 2 and 5).
4. The server stops between `y` and the answer (Task 5).
5. A name or cause has control characters, or characters that nobody can see (Task 2).
6. An image is used or removed while somebody asks for the next 500 (Task 1).
7. The window becomes small or the connection ends while a preview is open (Tasks 2 and 5).
8. Lists are empty or get shorter. A runtime fault would end the program (Tasks 2 to 6).

## Files

| Path | Job |
|---|---|
| `src/tools.blood`, `src/catalog.blood`, `src/mcp.blood` | The new fields and `after` |
| `src/screen.blood` | What is shown and what a key does. It knows no socket and no terminal |
| `src/ui.blood` | `tinctura ui`: starts the terminal and asks the server, one question at a time |
| `tools/check-screen.sh` | FFI only where the screen starts, and text only through `say` |
| `tools/screen-test.py`, `.github/workflows/screen.yml` | The real program in a real terminal device, on both processors |

`src/screen.blood` and the changed files have tests beside them.

## How the limits are checked

`.github/workflows/screen.yml` runs on GitHub's machines `ubuntu-24.04` (x86-64) and `ubuntu-24.04-arm` (arm64), for pull requests that change `src/`, `package.blood` or these tools. On x86-64 it runs a second time with a program built with `BLOOD_CPU=generic`.

| Limit | How it is measured |
|---|---|
| 20 MB of memory | The highest `VmHWM` from `/proc/PID/status` in 5 runs, after scrolling through 2,000 images and opening every page that exists so far |
| 0.5 seconds to the first screen | The slowest of 10 runs, from starting the program until the first image is in the output, with 500 images. In Task 2, until the status is in the output |
| 1 MB of extra size, 1,000,000 bytes | The workflow builds the pull request and the commit it starts from, and prints the difference in bytes. Each task writes it into the table below. The sum counts, on each processor |
| Less work for the server | At most 1.5 s of processor time in 290 s with the screen open and 500 images. This is a goal that nobody has measured yet. If it cannot be reached, report the number |

| Task | x86-64 | arm64 |
|---|---|---|
| 2 | | |
| 3 | | |
| 4 | | |
| 5 | | |
| 6 | | |

## Task 1: Kept and pushed images, and all of them

**Changes:** `src/tools.blood`, `src/catalog.blood`, `src/mcp.blood`, `docs/tools.md`, `README.md` and their tests

This is useful without a screen: an agent can answer “what is safe offline?” with one call. It needs no approval of a package.

- `images[].pushed` is a boolean: whether the name starts with `own/`.
- `images[].kept` is an optional boolean: whether a kept tag points to this version. It is left out when the list of kept images cannot be read. Both fields also appear in `explain`, which uses the same entries.
- `after` in the answer is an optional text. It is there when `more` is not 0. The same text as argument `after` gives the images that follow. `more` counts what is left after this answer.
- As a command: `tinctura images [--find TEXT] [--limit N] [--after VALUE]`. In the text for people, the line that starts with `10 more.` has the exact option for the next images. It stays before the note about sizes, which is still the last line, so no existing test changes.
- The order is last use, newest first, then name, then checksum.

An image that is used between two answers moves to the front. It is then missing in the later answer. No image appears twice, with one exception: when the computer's clock was set back, `note_use` saves an earlier time, and an image that was already listed can come again. `docs/tools.md` says both.

**Later tasks use:**

```
/// The last image of an answer. As text: `2026-12-28T19:58:01.488961696Z own/app@sha256:…`
struct PageEnd { used: std.time.Timestamp, name: str, digest: Digest }
fn PageEnd.read(text: str) -> PageEnd fails { WrongPage }
struct ImagesArgs { find: str = "", limit: u64 = SHOWN_IMAGES, after: str = "" }
```

- [ ] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `images says what is kept and pushed` | One kept, one pushed and one other image have the right values. After the kept tag moved, only the new version is kept |
| `an unreadable keep list` | With a damaged `keep.json`, `kept` is left out for every image, and the rest of the answer is there |
| `all images in pages` | 1,203 images with `limit` 500 come in three answers, each image once, with `more` 703, 203 and 0. The last answer has no `after` |
| `images with the same time` | 30 images with one and the same last use, asked for 7 at a time, come once each |
| `a page while the store changes` | Between two answers, one image is used, one is removed, and the last image of the first answer is removed. No image comes twice, and all untouched ones come. With the clock set back and one image used again, all untouched ones still come once |
| `pages with a search` | `find` and `after` work together, and `more` counts only what was found |
| `a wrong after` | Empty parts, a wrong time, name or checksum, and 10,000 characters give `WRONG_USE` |
| `the longest answer fits` | 500 images with the longest names and ten of the longest tags stay under 1 MiB |
| `the next page as a command` | The option that the text shows works in a shell as it is written |

The existing tests `answers match their schema`, `a tool takes only what its schema says` and `commands and tools answer the same` must cover `after`.

- [ ] **Step 2: Write the code.** Over MCP, `after` is a text with at most 400 characters.
- [ ] **Step 3: Update** `docs/tools.md` for `images` and `explain`, and add this plan to the table in the README.
- [ ] **Step 4: Run the tests and commit** as `feat: show kept and pushed images and list all of them`.

**To show:** `tinctura images --limit 5`, then the next five with the option that it printed.

## Task 2: A screen that starts, shows the status and ends

**Needs approvals 1 to 4.** **Creates:** `src/screen.blood`, `src/ui.blood`, `tools/check-screen.sh`, `tools/screen-test.py`, `.github/workflows/screen.yml`. **Changes:** `package.blood`, `package.lock`, `src/main.blood`, `tools/check.sh`, `AGENTS.md`, `RULES.md`, `docs/design.md`, `docs/tools.md`, `docs/errors.md`, `docs/adr/0013-screens-for-people.md`

`tinctura ui [--socket PATH]` shows the two status lines, the third line when needed, and page 5. This task also writes the approved exceptions into `RULES.md`, with the date of the approval, and changes the limit in `AGENTS.md` to name the exception. `docs/design.md` gets a short part about the screen.

**Later tasks use:**

```
/// One question to the server. `number` grows, so that a late answer can be told apart. `is_urgent` drops
/// all questions that still wait, and cancels the running one unless it is a change that `y` sent.
struct Question { number: u64, call: ToolCall, is_change: bool, is_urgent: bool }
/// The answer, with the exit status from `ask_tool`.
struct Told { number: u64, code: u8, answer: str }
/// `Tick` comes every second, also while a question runs.
enum News { Answer { told: Told }, Tick }
struct Screen { … }
fn screen_draw(mut s: Screen, mut v: tui.View<News>)
/// What a key does. The questions go to the server. `now` is from the clock that nobody can set.
fn screen_key(mut s: Screen, ev: terminal.Event, now: u64) -> (tui.Action, Vec<Question>)
fn screen_news(mut s: Screen, move news: News, now: u64) -> (tui.Action, Vec<Question>)
/// What to print after the screen has closed, with the exit status. Mostly (0, "").
fn screen_end(s: Screen) -> (u8, str)
/// The two or three lines at the top, each at most `width` characters.
fn status_lines(r: StatusReport, lost: str, width: u64) -> Vec<str>
/// Text that cannot control the terminal: every character outside space to `~` is shown as its number.
fn shown_text(text: str) -> str
/// The only function that writes text on the screen.
fn say(mut v: tui.View<News>, text: str, options: tui.TextOptions)
/// In src/ui.blood. `main` prints the text through `printable`, and nothing when it is empty.
fn start_screen(args: [str]) -> (u8, str) needs { …, std.os.Libc, std.os.ExitCleanup, terminal.HostSys, terminal.TermWakeCtlSys, terminal.TermWakeSys }
```

One task of the program asks the server, one question after the other, so that drawing never waits. It sends each answer as `News` and wakes the screen. When the owner quits, that task is cancelled. `NO_TERMINAL` and `WRONG_USE` are returned before the terminal is touched.

`shown_text` gives exactly this. Text that is already quoted, such as in `deleted_line` and in the lines of a preview, has only printable ASCII and stays as it is.

| Character | Shown as |
|---|---|
| Line break, tab | `\u000a`, `\u0009` |
| `"` and `\` | Unchanged |
| U+1F600, and all others above U+FFFF | `\ud83d\ude00`, two numbers as in JSON |

So a text with the letters `\u000a` looks like a line break. That is accepted: neither can control the terminal.

- [ ] **Step 1: Write the failing tests** in `src/screen_tests.blood`.

| Test name | Must be true |
|---|---|
| `our own filter` | `shown_text` alone, without the package: escape sequences, 8-bit forms, a title, a link, a clipboard write, CR, LF, tab, backspace, 0, 127, direction marks, U+200B and U+FEFF. The result has only the characters from space to `~`. Each row of the table above, and `shown_text(quoted(x)) == quoted(x)` for all of them |
| `every text is filtered` | A status with such characters in every text field is drawn. The output of `TestApp` has none of them, and the text of `shown_text` is there |
| `the status fits in 80 columns` | With 99,999 images of each kind, 99,999 faults, 9999.9 GB and version 10.10.10, no line is longer than 80 or cut off |
| `the most important problem first` | With all problems at once, the third line has the first one of the list above |
| `before the first answer` | The texts from “What the screen shows”, and no page says that it is empty |
| `no answer` | The old numbers stay, the line has the code and the time of the last answer, and the next answer removes it |
| `an answer of another version` | An answer without the known fields shows that it cannot be read, and the program goes on |
| `the owner's commands` | While paused, page 5 shows `sudo tinctura resume`, and always `sudo tinctura limit NUMBER`. With another socket, both have `--socket PATH`, written for a shell. No page has a field for a password |
| `any size of window` | Every size from 1x1 to 200x60 draws without a fault. Below 80x24, there is only the request for a larger window |

- [ ] **Step 2: Write the failing checks** in `tools/check-screen.sh`, which `tools/check.sh` runs.

| Check | Fails when |
|---|---|
| FFI | One of the five names from approval 2 is anywhere in `src/` except in the two lines of `main`, in `start_screen`, and `terminal.TermWakeSys` in the function that asks the server. Comments do not count |
| No calls of our own | `extern`, `std.Unsafe`, `Ptr<` or `@ptr` is in the code in `src/`, or a C file is in the repository |
| One way for text | `src/screen.blood` or `src/ui.blood` writes text without `say` |
| The check itself | A copy with one planted mistake of each kind is accepted |

- [ ] **Step 3: Write the failing checks** in `tools/screen-test.py`. It starts the real server and the real program in a terminal device of 80x24, types keys and records every byte.

| Check | Passes when |
|---|---|
| Ends | After `q`, Ctrl+C, SIGTERM and SIGHUP, the settings of the terminal are the same as before, the cursor is visible and every mode is off |
| Lost connection | When the terminal device closes, the program ends within 5 seconds |
| Silent server | With a socket that never answers, keys still work, and `q` ends the program within 2 seconds |
| Server stops and starts | The screen says so and recovers within 10 seconds |
| No terminal | With standard input or output in a file: `NO_TERMINAL` as JSON, like every fault of a command, exit status 2, and no control character |
| Wrong use, no access | `--json` and unknown options give `WRONG_USE`. A user outside the group sees `NOT_ALLOWED` on the screen |
| Hostile server | A false server puts control characters into every text. None of them is in the recording |
| Limits | The table “How the limits are checked” |

- [ ] **Step 4: Write the code,** and add one sentence to decision 0013: “On 2026-12-29, the owner also asked for `keep`, `delete`, `restore` and `pause` from the screen, always with a preview or a question first.”
- [ ] **Step 5: Commit** as `feat: show the status on a screen`.

**To show:** the status on the screen, on both processors, and the four numbers.

## Task 3: Images, and what is known about one

**Changes:** `src/screen.blood`, `src/ui.blood`, `tools/screen-test.py` and their tests

Pages 1 and `Enter`. The program starts with page 1.

- [ ] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `kept and pushed are visible` | Each has its word in the line. When `kept` is left out, the line says `kept?` |
| `long names` | A name of 273 characters and ten long tags take one line of 80, and the end of the name stays visible. `Enter` shows everything |
| `the next images` | Near the end of 1,203 images, the next are asked for once, not once for each key. End goes to the last one that is loaded |
| `the chosen image stays chosen` | After a new list where it is on another line, the same image is chosen. When it is gone, none is, and `Enter` does nothing |
| `the list is asked for only when needed` | With `Tick` and times that the test chooses: 10 minutes in which only `running_seconds` and `changes_left` change give no question for images. Each field of the table gives one, and a field that changes every 5 seconds gives one in 30 seconds |
| `a late answer` | The answer about one image arrives after `Esc`, or after another image was asked for. It is not shown |
| `an empty store` | It says that there are no images, and no key ends the program |
| `explain on the screen` | Failed downloads with their code and next step can be read to the last line by scrolling |

- [ ] **Step 2: Write the code.** Split `fn explain_lines(e: Explanation) -> Vec<str>` out of `explain_text`, so the command and the screen say the same. Each line goes through `say` on its own, so a line break inside a field is shown as its number and never starts a new line.
- [ ] **Step 3: Add to `tools/screen-test.py`:** all 2,000 images can be reached, and everything in “How the limits are checked”.
- [ ] **Step 4: Commit** as `feat: show images on the screen`.

**To show:** finding the kept and pushed images among 2,000.

## Task 4: Faults, deleted and kept images

**Changes:** `src/screen.blood` and its tests

Pages 2, 3 and 4.

- [ ] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `faults are asked for once` | Opening page 2 calls `doctor` once, and `r` once more. 10 minutes on any page never call it |
| `faults with their next step` | Each line has the code, the cause and the step. A repair is shown as the command `tinctura doctor --repair` |
| `before the first check` | The page says that no check has ended yet, and not that there are no faults |
| `deleted images` | Each has its number, name, size, who deleted it, and until when it can be restored |
| `kept images` | Those that are not stored yet are marked. The page shows the commands for the disk limit and for other names |
| `pages that are asked for again` | Pages 3 and 4 follow the table under “When it asks”, and `explain` is asked for only by opening it and with `r` |
| `what was left out` | When `more` is not 0, each page says how many are missing |

- [ ] **Step 2: Write the code and commit** as `feat: show faults, deleted and kept images on the screen`.
- [ ] **Step 3: Stop.** The owner uses the screen on a real server, also over `ssh -t`, in the terminal windows they use. What they miss is written down before Task 5.

## Task 5: Delete and restore from the screen

**Changes:** `src/screen.blood`, `tools/screen-test.py`, `docs/errors.md` and their tests

**Later tasks use:**

```
/// A change that the owner looks at. `call` is what was asked, and `confirm` is from the answer.
struct Preview { call: ToolCall, answer: ChangeAnswer, is_read: bool, is_sent: bool }
/// Asks for the preview of a change.
fn ask_preview(mut s: Screen, call: ToolCall) -> Question
```

`d` on an image with one tag asks for `NAME:TAG`. With several tags, the owner first chooses one of them, or the whole version, `NAME@CHECKSUM`. Without a tag, it is the version. `b` asks for `restore` with the number.

The preview shows every line of `effects.lines` and every warning, filtered but never shortened. A long one scrolls. `y` sends the same call with `confirm`. The answer stays on the screen, with the way to undo it, until a key is pressed after the quiet second.

**`PREVIEW_OUTDATED`** with `effects` and `confirm` shows the new preview. Without them, the screen shows the cause and that nothing was changed. There is nothing to confirm, and `y` sends nothing. A key goes back to the list, which is asked for again. The owner chooses again, because the tag can point to another image now.

**Quitting after `y`:** `q` and Ctrl+C wait up to 5 seconds for the answer and say so. A second one quits at once. Then the terminal is restored, and the answer is printed. If there is none, `RESULT_NOT_KNOWN` is printed with exit status 2 and the next step `status`. A signal ends the program at once and prints nothing. In all cases, the server finishes a change that it has received.

- [ ] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `nothing changes without y` | Every other key, `Esc`, quitting, and an ended program leave the store and `changes.log` as they were |
| `the preview is what is sent` | The confirmed call has the same tool and arguments as the preview, and exactly its `confirm` |
| `y before the preview` | `y` that was typed before the preview was drawn does nothing |
| `y needs the last line` | In a preview of 100 lines, `y` works only after the last line was visible. When the window becomes too small, it does not work |
| `nothing to change` | An answer with `changed: false` and no `confirm` shows its text, and `y` sends nothing |
| `y twice` | A held or repeated `y` sends one call |
| `a held y and a new preview` | After `y`, `PREVIEW_OUTDATED` brings a preview of two lines. New presses of `y` every 40 ms, the first after 660 ms, send nothing in 10 seconds. After 1 second without a key, `y` sends one call |
| `a held y and the answer` | The same presses do not close the answer with the undo. A key after the quiet second does |
| `the list moved` | The list changes between `d` and `y`. The image of the preview is deleted, and no other |
| `an outdated preview` | `PREVIEW_OUTDATED` shows the new effects and says that they differ. They need a new `y` |
| `outdated without a new preview` | An answer with `PREVIEW_OUTDATED` but without `effects` and `confirm` shows its cause, `y` sends nothing, and the next key goes back and asks for the list |
| `quitting after y` | `q` waits, and quits when the answer comes, after 5 seconds, or at the second `q`. `screen_end` has the answer, or `RESULT_NOT_KNOWN` with 2. Before `y`, `q` quits at once |
| `an old preview arrives late` | After `Esc`, it is not shown, and `y` does nothing |
| `no answer after y` | The screen says that nobody knows whether the change was made, asks for the lists again, and does not send it a second time |
| `refusals are shown` | `CHANGES_PAUSED`, `CHANGE_LIMIT_REACHED` with its time, `CHANGES_NOT_SAFE` and the refusal to delete a cached image, each with the next step |
| `one tag or the whole version` | With three tags, each choice sends the right name. Tags that are not in the list are named by their number |

- [ ] **Step 2: Add to `tools/screen-test.py`:** delete a pushed image and bring it back, only with keys. Afterwards it can be pulled, and `changes.log` has both lines with the user who ran the screen. The eleventh change in an hour is refused. With a false server that is silent after `y`: `q` prints `RESULT_NOT_KNOWN` within 7 seconds, after the terminal is restored, and SIGTERM ends the program within 2 seconds with the terminal restored.
- [ ] **Step 3: Write the code and commit** as `feat: delete and restore images from the screen`.

**To show:** a delete, its undo, and the lines in the log.

## Task 6: Keep and pause from the screen

**Changes:** `src/screen.blood`, `src/ui.blood`, `tools/screen-test.py` and their tests

`k` and `u` work like `d`, with one tag at a time. `p` shows what the stop does and that only `sudo tinctura resume` ends it, and `y` sends `pause`. This text is from the screen, because the server has no preview for it. The call is sent with `is_urgent`. Cancelling a running question can take about 1 second. Behind a confirmed change, `pause` waits for that answer, at most 60 seconds, and the screen says so and names the command `tinctura pause`. If the owner answers the open question about `pause` differently, `p` sends it at once.

- [ ] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `keep needs a preview` | `k` and `u` pass every test of Task 5 that is about `y` |
| `keep shows the server's rules` | An image under `own/`, one without a tag, and the 1,001st kept image: the answer of the server is shown. `u` on page 1 asks nothing |
| `pause needs two keys` | `p` alone sends nothing. `p` and `y` send one call, also when no change is left this hour |
| `pause goes first` | In `src/ui_tests.blood`, with a false server that never answers `images`: one question runs and three wait. The urgent one arrives at the server within 2 seconds, and none of the three ever does |
| `pause waits for a change` | In the same file: a question with `is_change` is not cancelled. `pause` arrives after its answer |
| `pause while something is open` | `p` works on every page. An open preview is gone afterwards, and its `y` does nothing |
| `after a pause` | The third line shows the stop, and page 5 the exact command for the owner |
| `the screen never lifts the stop` | No key sends `resume` or `limit`, whoever runs the screen |
| `a pause that failed` | When the stop could not be saved, the screen says that it is not on |

- [ ] **Step 2: Write the code and commit** as `feat: keep images and pause from the screen`.

**To show:** keep an image, pause, see that a delete is refused, and lift the stop with `sudo`.

## Task 7: Documentation and release

**Changes:** `README.md`, `docs/tools.md`, `AGENTS.md`, `CHANGELOG.md`, `skills/tinctura-operator/`

- [ ] `docs/tools.md` has the keys, when the screen asks the server, and that `reset` helps after a lost connection.
- [ ] The operator skill says that agents use the commands and not the screen.
- [ ] The README has the measured size and memory, with their limits.
- [ ] The three programs of a release, also the one for older processors, start the screen. A release over a limit is not built (L2).
- [ ] Commit as `docs: explain the screen`.

## Is it done?

- [ ] `tools/check.sh` and `tools/screen-test.py` pass on x86-64 and arm64
- [ ] The three limits are met on both, the table of sizes is filled in, and the processor time of the server is recorded
- [ ] A second agent, which did not write the code, has written at least ten hidden tests, most of them about `y`, previews and text from outside, and they pass (B3)
- [ ] The owner has deleted an image from the screen and brought it back
- [ ] The exceptions from “What the owner must still approve” were looked at again

## Not in this plan, on purpose

- **A page in the browser:** dropped by [decision 0013](../adr/0013-screens-for-people.md).
- **Repairs, the disk limit and typing names:** commands do that. See the open questions.
- **Searching on the screen:** `tinctura images --find` does it. It can be added when somebody misses it.
- **`only`, `events` and `revision`:** the screen does not need them.
- **Lifting the stop or changing the change limit:** only with `sudo`, on purpose.
- **A mouse, colours to choose and other languages.**
- **A screen for a server that is stopped:** it would have to open the data folder.
