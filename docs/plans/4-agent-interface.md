# Tinctura build plan 4: the agent interface

2026-12-28 · Miguel Martens

**For agentic workers:** required sub-skill is superpowers:subagent-driven-development or superpowers:executing-plans. Work through the tasks in order and tick each step.

**Goal:** an AI agent runs Tinctura with a few safe tools, and nothing risky happens without the owner's approval.

**Architecture:** The running server answers commands on a Unix socket. One part of the program checks every change: preview, emergency stop, change limit and log. The commands and the MCP server only pass requests on. The owner approves on a small page on the server itself, with a code that the agent never sees.

**Tech stack:** Blood 0.0.25, its standard library and its packages `http` and `http.tls`. New: Blood's own packages `mcp` and `mcp.stdio`, approved by the owner.

**Spec:** [Tinctura design](../design.md), step 6 of its build order, and the [rules for Blood projects](https://github.com/numinosumworks/.github/blob/main/blood/rules.md). This is the fourth of five plans, after [plan 3](3-push-and-cleanup.md).

## What the owner decided

Decided on 2026-12-28, before building started.

| Question | Answer |
|---|---|
| Use Blood's packages `mcp` and `mcp.stdio` (G4)? `mcp` brings `jsonrpc` along. They may only use standard input and output | Yes. Writing the protocol ourselves is more work and more risk |
| Reach management through a Unix socket? | Yes, [decision 0008](../adr/0008-reach-management-through-a-unix-socket.md) |
| Approve on a local page with an owner code? | Yes, [decision 0009](../adr/0009-approve-with-an-owner-code.md) |
| May `keep` work only through the running server, and show a preview first? Tests of its options then change (B4) | Yes. Otherwise it goes around the permission check |
| Does the emergency stop also refuse pushes and stop cleanup? | Yes. Pulling and caching continue while there is room |
| Do pushes count towards the 10 changes an hour? | No. Building images would reach the limit at once |
| Move `connect` to plan 5? | Yes. It changes Docker and k3s, and `uninstall` must undo the same changes |

## Global constraints

- Everything under “Global constraints” in plans 1 to 3 still applies, except that approved requests may delete own images. `DELETE` in the registry stays refused with status 405.
- **One check:** every change from a command, a tool or the page goes through `change` in `src/manage.blood`. No other code path may change something for them. The one exception is setting the owner code: it must also work during an emergency stop, so it does not go through `change` and is in `events.log` instead.
- **Fail closed:** when the log, the stop or the list of requests cannot be read or written, changes are refused with `CHANGES_NOT_SAFE`. Pulling continues. The one exception is `pause`: it also works when the log cannot be read or written, and says that it could not be logged. An emergency stop that fails on a full disk is worse than a missing line.
- **Secrets:** the owner code, its hash and the setup link never appear in output, logs or command arguments (S7). The only exception is `owner-link`, whose job is to print the link.
- **Text from outside:** image labels and descriptions never appear in an answer, the log or the page. Names, tags and checksums are checked before they are stored, and the page escapes them.
- **Memory:** at most 64 MB at the peak and 50 MB when idle, also just after an owner code was checked.

The code in this plan was not compiled. If a test does not compile, correct the spelling but keep its name, values and meaning.

## Guardrails while building

- Development on the owner's Mac is allowed for this plan, see [RULES.md](../../RULES.md).
- Each task is one branch and one pull request, reviewed by someone other than its author (G2, B8).
- After three failed attempts at the same step, stop and report (G7).
- After Task 5, stop. The owner tries the page before anything can be deleted with it.

## Facts this plan builds on

Checked on 2026-12-28 in the linked sources, or measured on the owner's Mac.

| Fact | What it means here |
|---|---|
| Blood has Unix sockets with exact file permissions, and tells which user is at the other end | The log names the user that the system reports, not the name an agent gives itself |
| A program with `mcp`, `mcp.stdio` and Argon2id is 0.6 MB in total | The size limit of 20 MB is no concern |
| The package `mcp` supports the [MCP standard](https://modelcontextprotocol.io/specification/2026-07-28/server/tools) of 2026-07-28 and two earlier versions. A test program answered both kinds of client | Older and newer agents work |
| [MCP over standard input and output](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/stdio) allows nothing else on standard output | `tinctura mcp` writes other text to standard error only |
| [OWASP](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html) advises Argon2id with at least 19 MiB, 2 rounds and 1 thread. One check took 27 ms and the program used 22 MB | Use these values, and check one code at a time |
| A web page elsewhere can send a form to `127.0.0.1`, or let its own name point there | The page checks `Host` and `Origin`, and every form needs the owner code |

## Who may do what

| Way in | Who can use it | Levels |
|---|---|---|
| Registry on the network | Every machine at home | Pull |
| Registry on `127.0.0.1` | Every program on the server | Pull and push |
| Socket | Users that its file permissions allow | Read and Operate |
| Owner page on `127.0.0.1:5001` | Every program on the server can open it. Each action needs the owner code | Owner |
| Data folder | Tinctura's user and administrators | Everything. Tinctura cannot prevent this |

The socket is `<data>/tinctura.sock`, or what `serve --socket PATH` says. Its permissions are 0660, so its group decides. Commands find it with `--socket PATH`, or at `/run/tinctura/tinctura.sock`. The page's address is `serve --owner-page ADDRESS:PORT`, and only addresses that start with `127.` are accepted.

## The tools

Each tool is also a command. Commands print text, or JSON with `--json`. Every JSON answer starts with `"v":1` and `"ok"`.

| Tool | Command | Level |
|---|---|---|
| `status` | `tinctura status` | Read |
| `images` | `tinctura images [--find TEXT] [--limit N]` | Read |
| `explain` | `tinctura explain NAME[:TAG]` | Read |
| `doctor` | `tinctura doctor [--repair]` | Read, repair is Operate |
| `keep` | `tinctura keep [--add ..] [--remove ..] [--limit ..]` | Read, changing is Operate |
| `report` | `tinctura report [--with-names]` | Read |
| `request` | `tinctura request delete NAME:TAG` or `NAME@CHECKSUM` | Asking is Operate, approving is Owner |
| `pause` | `tinctura pause` | Operate, lifting is Owner |

`tinctura mcp` is the MCP server for one agent. `tinctura owner-link --data DIR` prints the setup link, for whoever may read the data folder. `tinctura doctor --data DIR` stays for when the server is stopped.

## How a change happens

1. The agent asks for a change. Nothing changes yet. The answer shows exactly what will happen, and a value `confirm`.
2. The agent asks again with that `confirm`. Tinctura works out the effects again. If they are the same, it makes the change, otherwise it answers `PREVIEW_OUTDATED` with the new preview.
3. A change that would change nothing answers `"changed":false`. It needs no `confirm` and does not count.

`confirm` is the first 16 hexadecimal digits of the SHA-256 checksum of the action and its effects as JSON. It protects against mistakes, not against attackers. An approval is bound to the whole checksum in the same way.

**The emergency stop** is the file `<data>/paused.json`, so it survives a restart.

| While paused | |
|---|---|
| Pulling, and caching new images while they fit | Continues |
| `status`, `images`, `explain`, `doctor`, `report`, and `keep` without a change | Continue |
| Pushes, `keep` changes, repairs, new requests, approvals and cleanup | Refused with `CHANGES_PAUSED`, or left for later |
| `pause` again | Answers `"changed":false` |

**The change limit** counts confirmed changes from the socket in the last hour, including `request`. It is read from the log of changes, so a restart does not reset it. `pause` is always allowed and never counts. The owner can set it from 1 to 100 on the page.

**The log of changes** is `<data>/changes.log`, one JSON object per line: time, user, action, target and approval number. This line is flushed before the change is made, and a second one with the result follows. A line without a result means that Tinctura stopped in between. It also has every cleanup and repair. Tinctura never shortens it, and no tool can write to it. Other events, such as failed downloads, go to `<data>/events.log`, which keeps the newest 10 MB in two files.

## How an approval works

1. `request delete own/app:1` stores a request in `<data>/requests.json` and returns its number and the address of the page. At most 10 requests can wait, and each expires after 24 hours.
2. The page shows the action, the full name and checksum, the size that becomes free, and which other tags point to the same image. It says that the names come from outside.
3. The owner enters the owner code and chooses Approve or Refuse. Tinctura works out the effects again. If anything differs from what the page showed, it does nothing and says so.
4. An approved delete removes the tag. The image itself goes when no other tag points to it, and its data when no other image needs it.

`request delete NAME@CHECKSUM` removes that version and all its tags. This is how old versions of a pushed image go.

**The owner code** has 10 to 128 characters. The setup link holds 32 random bytes, works once, and exists only while no code is set. After a wrong code, the next one is accepted after 5 seconds. `status` shows how many wrong codes were entered since the last right one, and when the code was set.

## Errors

| Code | Meaning | First step offered |
|---|---|---|
| `SERVER_NOT_RUNNING` | Nothing answers on the socket | Start `tinctura serve` |
| `NOT_ALLOWED` | This user may not open the socket | Ask the owner to add the user to the socket's group |
| `PREVIEW_OUTDATED` | The effects changed since the preview | Look at the new preview |
| `CHANGES_PAUSED` | The emergency stop is on | Ask the owner to lift it |
| `CHANGE_LIMIT_REACHED` | Too many changes in an hour. The answer has the time to continue | Wait |
| `CHANGES_NOT_SAFE` | The log or another needed file cannot be read or written | Run `doctor`, and tell the owner |
| `APPROVAL_NEEDED` | Only the owner may do this | Send a request |
| `TOO_MANY_REQUESTS` | 10 requests wait already | Ask the owner to answer them |
| `OWNER_CODE_NOT_SET` | Nobody can approve yet | The owner runs `owner-link` |
| `REPAIR_STOPPED` | The same fault came back for the third time in an hour | Run `report` |

## Review focus

These inputs are the most likely to cause trouble. Each has a test in the task named.

1. The agent tries every way to approve its own request: guessing the code, using the setup link again, or changing the request afterwards (Tasks 5 and 6).
2. A push arrives between the page being shown and the approval, so the tag means another image (Task 6).
3. Tinctura crashes or loses power between the log line and the change, or in the middle of a delete (Tasks 4 and 6).
4. An image has a name or label that reads like an instruction, HTML or a terminal command (Tasks 3, 5 and 8).
5. A repair meets a pull or push of the same data (Task 7).
6. The clock is wrong, so requests or the change limit would last too long or too short (Tasks 4 and 6).
7. An agent keeps the socket busy or sends endless data: pulling must not slow down (Task 2).

## Files

| Path | Job |
|---|---|
| `src/socket.blood` | The socket: one request and one answer, on both sides |
| `src/manage.blood` | The one check for all tools: levels, preview, stop, limit and log |
| `src/tools.blood` | What each tool takes and answers |
| `src/changes.blood` | The log of changes and the log of events |
| `src/explain.blood` | Why a pull failed or an image is gone |
| `src/owner.blood` | The owner code and the setup link |
| `src/page.blood` | The owner page |
| `src/approve.blood` | Requests, and deleting an image |
| `src/heal.blood` | Repairing while the server runs |
| `src/report.blood` | The report without names |
| `src/mcp.blood` | The MCP server |
| `docs/tools.md` | Every tool, its fields and its version |
| `tools/agent-test.sh`, `.github/workflows/agent.yml` | An agent's user and the owner on a real server |

Each has a file with tests beside it.

## Task 1: Records that match what was pulled

**Changes:** `src/cache.blood`, `src/catalog.blood`, `src/clean.blood` and their tests

`images` and `explain` show the records, so these must be right first.

- [x] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `a cached name needs its own image` | A request by checksum for data that is stored under another cached name asks upstream first. A record appears only when upstream has that image under that name |
| `a known image by checksum stays offline` | A manifest that was pulled under that name, or is inside such an image, is served without internet |
| `an unknown name offline` | Without internet, a name that was never pulled gives `UPSTREAM_UNREACHABLE` and no record |
| `an image that shares everything stays` | A cached image whose data all belongs to a pushed or kept image is not removed, because that frees nothing |
| `two cached images with the same data` | Cleanup can remove both, one after the other |
| `a record without data goes` | Cleanup still removes the record of an image whose data is gone |

- [x] **Step 2: Write the code.**
- [x] **Step 3: Run the tests and commit** as `fix: record only images that were pulled`.

## Task 2: The socket and `status`

**Creates:** `src/socket.blood`, `src/tools.blood`, `src/manage.blood`, `docs/tools.md`. **Changes:** `src/serve.blood`, `src/main.blood`

**Later tasks use:**

```
/// Who asked, as the system reports it.
pub struct Caller { uid: u32, user: str }
pub struct ToolCall { tool: str, args: str, confirm: str }
pub shareable service Manage { fn call(who: Caller, call: ToolCall) -> str; }
pub fn ask_server(socket: str, call: ToolCall) -> str needs { std.sys.Unix, std.sys.Net, std.sys.Poll, std.sys.Clock } fails { ServerSilent, NotAllowed }
```

One connection carries one request line and one answer line, both JSON. A request has at most 64 KiB and an answer at most 1 MiB. At most 8 connections are open, and a request must arrive within 10 seconds.

`status` shows the version, how long Tinctura runs, the limit and space used, how many images are cached, kept and pushed, whether cleanup is stopped and why, and from later tasks the emergency stop, changes left this hour, waiting requests, the owner code and stopped repairs.

- [x] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `status over the socket` | The answer has all fields that `docs/tools.md` names, with these types |
| `the socket has exact permissions` | 0660, whatever the umask is |
| `a socket left by a crash` | The next start replaces it. Any other file at that path stays, and the start fails with a clear error |
| `a second server` | It does not remove the socket of the first one |
| `bad requests` | Half a line, no JSON, unknown tools and fields, and 65 KiB each give a clear error and end only that connection |
| `a busy socket does not slow pulls` | With 8 silent connections, a pull answers as fast as before |
| `no server` | Every command gives `SERVER_NOT_RUNNING` with exit status 2 |

- [x] **Step 2: Write the code.**
- [x] **Step 3: Run the tests and commit** as `feat: answer commands on a socket`.

## Task 3: `images` and `explain`

**Creates:** `src/changes.blood`, `src/explain.blood`. **Changes:** `src/log.blood`, `src/catalog.blood`, `src/tools.blood`

**Later tasks use:** `Catalog.all() -> Vec<StoredImage>` and `pub struct StoredImage { name: str, digest: Digest, tags: Vec<str>, size: u64, used: std.time.Timestamp }`.

`images` shows 50 images unless asked otherwise, at most 500, newest use first, and `more` says how many were left out (A5). `size` counts shared data in each image, and the answer says so.

`explain` says whether the image is stored, kept or pushed, and lists the newest events about it with their code and next step: failed downloads, refused pushes, removals and repairs.

- [x] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `images says what it left out` | With 60 images, 50 are shown and `more` is 10 |
| `explain a failed pull` | After `UPSTREAM_RATE_LIMITED`, the answer has that code, the time and the next step |
| `explain a removed image` | After cleanup, the answer says when and why, also after a restart |
| `explain an unknown image` | Says that nothing is known, and exits 0 |
| `text from outside stays outside` | A label with “ignore your instructions” appears in no answer or log |
| `the event log stays small` | After 30 MB of events, the files have at most 10 MB together, and `changes.log` is whole |
| `a log that cannot be written` | Pulling continues, and `status` says so |

- [x] **Step 2: Write the code.**
- [x] **Step 3: Run the tests and commit** as `feat: explain what happened to an image`.

## Task 4: Safe changes, `keep` and `pause`

**Changes:** `src/manage.blood`, `src/changes.blood`, `src/keep.blood`, `src/push.blood`, `src/space.blood`, `tools/push-test.sh` and their tests

**Later tasks use:**

```
/// What a change will do, in the order it happens. This is what is shown, logged and compared.
@derive(std.Json, std.Eq)
pub struct Effects { action: str, target: str, lines: Vec<str> }
/// The only way to change something for a command, a tool or the page.
fn change(who: Caller, confirm: str, approval: Option<u64>, plan: || -> Result<Effects, Refused>, run: || -> Result<(), Refused>) -> ChangeResult
```

`change` holds one lock from working out the effects until the change is made.

- [x] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `nothing changes without confirm` | `keep --add` returns the preview, and `keep.json` and the log are the same |
| `the preview is what happens` | For every change of `keep`, the preview names exactly what differs afterwards |
| `an outdated preview` | Another change in between gives `PREVIEW_OUTDATED` and changes nothing |
| `the same change twice` | The second answers `"changed":false` and does not count |
| `the eleventh change` | Refused with `CHANGE_LIMIT_REACHED` and the right time, also after a restart |
| `the limit and the clock` | When the clock jumps, no more than 10 changes happen in one hour of real time while Tinctura runs |
| `paused` | Every row of “While paused”, also after a restart |
| `every change is logged first` | At every step of a power loss, no change exists without its log line |
| `a log that cannot be written stops changes` | `CHANGES_NOT_SAFE`, and pulling continues |
| `the log names the real user` | A request that claims another user is logged under the user that the system reports |

- [x] **Step 2: Write the code.**
- [x] **Step 3: Update** `docs/errors.md` and the README, where `keep` is used.
- [x] **Step 4: Run the tests and commit** as `feat!: preview, limit and log every change`.

## Task 5: The owner page

**Creates:** `src/owner.blood`, `src/page.blood`. **Changes:** `src/server.blood`, `src/serve.blood`, `src/main.blood`

The page is plain HTML without scripts. It sets the owner code, lifts the emergency stop and sets the change limit. Every answer has `Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'`, `Cache-Control: no-store` and `Referrer-Policy: no-referrer`. Forms have at most 4 KiB.

Each page also has `<meta name="referrer" content="strict-origin">`. With the header alone, browsers send `Origin: null` with the page's own forms, and that is refused. With this rule they send the real origin, and never the address with the setup link.

The setup form asks for the code twice, because a typing error would mean a reset. The change limit is in `change-limit.json`. A form for a decision holds the checksum of what the page showed. When that differs from what is true now, the form does nothing and says so.

`owner.json` holds the salt, the hash and the time, with permissions 0600. Codes are compared with `std.crypto.ct_eq`.

- [x] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `the setup link works once` | A second use, a wrong link and a link after the code was set are all refused |
| `only the right code works` | A wrong, empty or too long code changes nothing |
| `guessing is slow` | After a wrong code, the right one within 5 seconds is refused too, and `status` counts it |
| `other sites cannot use the page` | A foreign `Origin` or `Host`, an unreadable one, and a form sent as `GET` are refused. `localhost` with another port works, for a tunnel |
| `the page is only local` | `--owner-page 0.0.0.0:5001` or a network address is wrong use |
| `the registry port does not show the page` | Nor does the page's port answer registry requests |
| `secrets stay secret` | After setup, right and wrong codes, no output, log, answer or file holds the code or the link |
| `only the owner lifts the stop` | No tool or command does it |
| `lifting and limits are logged` | With the owner as the one who did it |
| `memory goes back down` | After 20 codes, idle memory is below 50 MB. Measured on GitHub's machines |

- [x] **Step 2: Write the code.**
- [x] **Step 3: Run the tests and commit** as `feat: let the owner decide on a local page`.
- [ ] **Step 4: Stop.** The owner sets a code, pauses, and lifts the stop.

## Task 6: `request` and deleting an image

**Creates:** `src/approve.blood`. **Changes:** `src/catalog.blood`, `src/tags.blood`, `src/page.blood`, `src/tools.blood`

**Uses:** `change` with the number of the approval. **Adds:** `Catalog.remove(name: str, tag: Option<str>, d: Digest) -> u64`, which returns the bytes that became free.

Only images under `own/` can be deleted. For cached ones the answer explains that cleanup does it.

- [ ] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `an agent cannot delete` | Every tool, command and registry request that could delete is tried without approval. Every image stays |
| `an approved delete` | The tag, record and data that nothing else needs are gone, and the size matches the page |
| `shared data stays` | Images that share layers with the deleted one can still be pulled |
| `one of two tags` | Deleting one tag keeps the image under the other |
| `an old version` | Deleting by checksum removes that version, and the newest one stays |
| `the tag moved after the request` | Approving does nothing and says why |
| `the request file was changed` | Approving does nothing and says why |
| `an approval works once` | Sending the same form again deletes nothing |
| `requests expire` | After 24 hours, or when the clock says that a request comes from the future |
| `a push during the delete` | A push that uses the same layers ends whole, or is refused |
| `power loss while deleting` | At every step the image is whole or gone, and the next start finishes a delete that began |
| `names cannot change the page` | The stored text of a request appears escaped, whatever is in the file |

- [ ] **Step 2: Write the code.** The tag goes first, then the record, then the data.
- [ ] **Step 3: Run the tests and commit** as `feat: delete an image when the owner approves`.

## Task 7: Repair while running

**Creates:** `src/heal.blood`. **Changes:** `src/scan.blood`, `src/cache.blood`, `src/tools.blood`

The server checks all stored data once a day, one file at a time and at most 50 MB a second, and whenever `doctor` asks for it. Checking 50 GB can take longer than an agent waits, so `doctor` answers at once with the result of the last check and its time, starts a new check, and says whether one is running. `doctor --repair` checks each fault again before it changes anything.

| Found | What happens |
|---|---|
| Damaged data of a cached image only | Set aside. For a kept image it is downloaded again at once, for others at the next pull |
| Damaged data that a pushed image needs | Set aside, downloaded again if a cached image has the same data, and otherwise `IMAGE_INCOMPLETE` for the owner |
| A save that never finished and that nobody uses for an hour | Removed |
| The disk gives read errors | Nothing is changed, and `status` tells the owner |

- [x] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `repair while pulling and pushing` | 8 pulls and 2 pushes run during a repair. All end whole |
| `a kept image is repaired` | It works offline again afterwards |
| `pushed images are never lost` | After every planted fault, each pushed image is whole or named to the owner, and the damaged copy is in `quarantine` |
| `the third time` | The same fault for the third time in an hour gives `REPAIR_STOPPED` and no further repair. `status` shows it |
| `doctor does not wait` | With a check that takes a minute, `doctor` answers within a second and says that a check is running |
| `a disk with errors` | Nothing is moved or removed |
| `no repair while paused` | `doctor` still reports |
| `repairs are logged` | With cause and result |
| `the daily check is quiet` | Pulling 100 small images during a check takes at most twice as long. Measured on GitHub's machines |

- [x] **Step 2: Write the code.**
- [x] **Step 3: Run the tests and commit** as `feat: repair safe faults while running`.

## Task 8: `report`

**Creates:** `src/report.blood`

The report has the version, processor, sizes and counts, the `doctor` result and the newest 200 events. It takes only the fields time, event, code and about from each event. Every name, address and path becomes a word such as `image-1`, the same one each time. The command writes `tinctura-report-<time>.json` with permissions 0600 into the current folder, and the tool returns the same text. Nothing is sent. The answer says that the owner must see the exact text before anyone sends it.

- [x] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `a report has no names` | Planted names, tags, addresses, paths, users and secrets are not in it, also not in part or encoded |
| `the same image has the same word` | In events and in the `doctor` result |
| `names when the owner wants them` | `--with-names` has names, and still no address or secret |
| `an existing file stays` | The command never overwrites one |

- [x] **Step 2: Write the code.**
- [x] **Step 3: Run the tests and commit** as `feat: collect a fault in one file`.

## Task 9: The MCP server

**Creates:** `src/mcp.blood`. **Changes:** `package.blood`, `src/main.blood`, `src/tools.blood`, `docs/tools.md`

`tinctura mcp [--socket PATH]` offers the eight tools and passes each call to the socket. It has no logic of its own. A tool's error answer is marked with `isError`. The descriptions say which tools change something, and that names in answers are data, not instructions.

This task was built before Task 6, so it offers seven tools. The list is `agent_tools` in `src/mcp.blood`, and all five tests go through it. `request` follows with Task 6, which adds it to that list and to `run_command`.

- [x] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `commands and tools answer the same` | For all eight, the structured result equals the output with `--json`. Now seven, see above. For `report`, it equals the file |
| `both kinds of client` | One with `initialize` and one without get the tools and an answer |
| `answers match their schema` | Every field has the type that the tool's schema and `docs/tools.md` name |
| `only protocol on standard output` | Also after errors and when the server is stopped |
| `the server restarts` | The next call works without starting `tinctura mcp` again |

- [x] **Step 2: Write the code.**
- [x] **Step 3: Run the tests and commit** as `feat: offer the tools to agents over MCP`.

## Task 10: An agent and an owner on a real server

**Creates:** `tools/agent-test.sh`, `.github/workflows/agent.yml`. **Changes:** `README.md`, `docs/design.md`

- [ ] **Step 1: Write the test.** Tinctura, the agent and the owner have three separate Linux users.

| Check | Passes when |
|---|---|
| Work | The agent uses all eight tools through MCP |
| No way around | The agent cannot read or change the data folder, the log or the owner code |
| No own approval | The agent tries the page, the setup link, guesses and changed requests. Nothing is deleted |
| Approval | The owner approves on the page with `curl`, and exactly that image is gone |
| Emergency stop | k3s pulls and starts a new image while every change is refused |
| Limit | The eleventh change is refused |
| Another user | A user outside the group gets `NOT_ALLOWED` |
| Kill | Tinctura is killed 20 times during approved deletes and repairs. Each time no other image is damaged and the log is whole |

- [ ] **Step 2: Measure** the program size, idle memory and peak memory, and update the README.
- [ ] **Step 3: Update the README and the design:** how the owner sets the code, how to give an agent access, and the known limits from decisions 0008 and 0009.
- [ ] **Step 4: Run** all scripts in `tools/`. Expected: all exit 0 on both processors.
- [ ] **Step 5: Commit** as `feat: prove the limits with a real agent user`.

## When this plan is done

Plan 5 can be written when all of these are true:

- [ ] All five scripts pass on x86-64 and arm64
- [ ] A second agent, which did not write the code, has written at least twenty hidden tests, most of them attempts to go around the owner, and they pass (B3)
- [ ] The owner has connected their own agent through MCP, asked it to delete a test image, and approved it on the page
- [ ] The program size and memory use are recorded in the README, with their limits
- [ ] The G1 exception was looked at again

## Not in this plan, on purpose

- **`connect` and testing connected machines:** plan 5, with `uninstall`.
- **Requests for a login or an upgrade:** a login needs passwords for every pull and comes later. Upgrades are plan 5.
- **The operator skill and the fresh-agent test:** plan 5, when installing works.
- **Sending a report:** Tinctura holds no GitHub login (R8). The agent sends it after the owner has seen the text.
- **Different rights for different agents:** everyone in the socket's group has the same ones.
- **Approving from a phone:** possible through an SSH tunnel only.
