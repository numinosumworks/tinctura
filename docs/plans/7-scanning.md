# Tinctura build plan 7: scan images for known problems

2026-12-29 · Miguel Martens

**Do not start yet.** Building starts after the first release and build plan 6, when the owner says so. It needs the installer of [plan 5](5-install-and-release.md), which is not built yet.

**For agentic workers:** required sub-skill is superpowers:subagent-driven-development or superpowers:executing-plans. Work through the tasks in order and tick each step.

**Goal:** the owner can ask which stored images have known security problems and which contain a package, and a missing or old answer never looks like a good one.

**Architecture:** Scanning is off by default. Tinctura copies one image into a folder that only the scanner can read, and connects to a socket of systemd. For each connection, systemd starts one new process with its own user and without a network. It runs Grype, sends a short answer and ends. A second service, with a network but without images, downloads the database.

**Tech stack:** Blood 0.0.26, systemd and Anchore's program Grype. No new Blood package.

**Spec:** [Decision 0014](../adr/0014-scan-images-in-a-separate-service.md), its [experiment](../experiments/scanning.md), the [design](../design.md) and the [rules for Blood projects](https://github.com/numinosumworks/.github/blob/main/blood/rules.md).

An **SBOM** lists all packages in an image. The **database** is Anchore's list of known problems.

## What the owner decided

On 2026-12-29: write only the plan now, use CycloneDX and not SPDX, and accept decision 0014.

## What the owner must still approve

Nothing here is approved. Task 1 needs a yes to 1 and 3 to 6, and to 2 without the size of the database. Task 2 starts only after a yes to that size. Task 1 writes each yes into [RULES.md](../../RULES.md).

| # | Rule | What exactly would be allowed | Why | Looked at again |
|---|---|---|---|---|
| 1 | L1, exception | Grype as a second program, and the folders in “Where things are”, only after `sudo tinctura scanner install` | Grype reads files from strangers, so it must not have Tinctura's rights | After the first release with scanning |
| 2 | L2, exception | For the scanner only: program 100 MB, work space 4 GB, memory 1 GB during a scan and nothing when idle, and a fixed space for the database. **Its size comes from Task 1, question 7, and the owner approves it only then.** The expected range until then: 10 to 12 GB, not measured | Grype has 89 MB. An update keeps the old database of 4.2 GB until the new one is ready, which alone needed 5.7 GB | When a Grype version exceeds it |
| 3 | G4, approval | Grype in one exact version, tested with 0.124.0. It may read one image copy and the database, and write to its work space. Also `cosign`, only on GitHub's machines | Nothing in Blood can do this | At each new Grype version |
| 4 | L5, approval | After `scanner install`, one download a day from `grype.anchore.io`. Anchore sees the version of Grype and the home's internet address, nothing about images. `scanner install` and `upgrade` also contact GitHub | Without new data, scanning ends after 5 days | After the first release with scanning |
| 5 | G1, exception | Building this plan on the owner's Mac. **Grype never runs there,** only in containers or on GitHub's machines | Local development by the owner | When this plan is done |
| 6 | S9, confirmation | The home server compares Grype with a checksum inside Tinctura's signed program. We check Anchore's signature when we accept a version | Checking it at home would need `cosign` there | With question A |

**Open questions, each with advice:**

| | Question | Advice |
|---|---|---|
| A | Who updates Grype between two releases of Tinctura (S9, U4)? **1.** Nobody: a fault in Grype waits for the next release. **2.** We publish a small signed list with a version and checksums, which `sudo tinctura scanner upgrade` accepts. **3.** The server takes Anchore's newest version unchecked | **2,** only for security fixes or needed changes. This plan builds choice 1, because choice 2 changes decision 0014 and needs a new ADR and a task of its own. Its rules: a purpose of its own for the signature, never back to an older list, and nothing installs itself |
| B | How large may the work space be? | **4 GB,** taken from the disk at once. An image of 1.2 GB needed 1.5 GB with Syft. Larger images are shown as not checked |
| C | Is an SBOM made again after a Grype upgrade? A newer one can recognise more packages | **No,** decision 0014 reads an image once. `scan` shows the version that made it |
| D | How does the owner take an SBOM out? | **An administrator copies the file.** A tool may answer only 1 MiB |

## Global constraints

- Everything under “Global constraints” in plans 1 to 5 still applies.
- **Never in the way:** scanning never blocks, slows down or refuses a pull or a push. Without a working scanner, everything else works as before. **“As fast as before”** means at most 10% slower: the median of 10 pulls on GitHub's machines.
- **Never a use, never a removal:** no code of this plan calls `Catalog.used`, `Catalog.asked`, `Space.reserve` or anything that asks upstream.
- **Never “no problems”,** “safe”, “clean” or “secure” in any text. Unknown numbers are left out, not 0.
- **The scanner is a stranger:** Tinctura refuses a wrong answer and never repairs it.
- **Hands off:** the user `tinctura-scan` is never in the group `tinctura`, and can open neither the data folder nor the management socket.
- **One image at a time.** During the emergency stop no scan starts, a running one is ended and its answer is not saved. A running download goes on: Tinctura has no rights over it, and it touches no image. `scan` still answers.
- **No command or tool starts a scan,** so nothing here goes through `change`.
- **Names:** `scan(root)` in `src/scan.blood` already exists. The tool's function has another name.
- **Text on a terminal** goes through `quoted` and then `printable`, both in `src/`. `is_control` in `src/main.blood` says what a control character is, also for the worker. Write no other filter.

If a test does not compile, correct the spelling but keep its name, values and meaning.

## Facts this plan builds on

Checked on 2026-12-29. “Tested” means a small Blood 0.0.26 program outside this repository, on the owner's Mac.

| Fact | What it means here |
|---|---|
| With `Accept=yes`, a [systemd socket](https://www.freedesktop.org/software/systemd/man/latest/systemd.socket.html) starts one service for each connection, and closes those above `MaxConnections=` right after it [accepted them](https://github.com/systemd/systemd/blob/v252/src/core/socket.c#L2349). With [`StandardInput=socket`](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html) the connection is its input | A new process for each image, and no shared folder for answers. A busy scanner must not look like a failed scan |
| [`PrivateNetwork=yes`](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html) leaves sockets that are files reachable. `RestrictAddressFamilies=none` stops `socket`, but not 32-bit calls on x86-64, nor `io_uring` before Linux 7.0. [`@system-service`](https://github.com/systemd/systemd/blob/v252/src/shared/seccomp-util.c#L861) allows `io_uring` through `@aio` | Only native calls, no `@aio`, and an empty `/run` without D-Bus, journal and systemd-resolved. `PrivateIPC=yes` does not cover `/dev/shm`, so that is closed too |
| [`IPAddressDeny=`](https://www.freedesktop.org/software/systemd/man/latest/systemd.resource-control.html) filters addresses, and an allowed address wins | The download cannot push to `127.0.0.1`, but can use systemd's name server |
| With less than 1 GB free, `look_at_disk` lowers the limit and `tidy` removes images. `Space.reserve` removes images too (`src/space.blood`) | Scanning must leave 1 GB free, and needs functions that never make room. Work space and database get files of fixed size |
| An open file can still be read after its name is gone (tested), and **keeps its space** until it is closed or cut to 0 bytes | Cleanup must not count such bytes as freed |
| `Fs.open_mode_os` and `Fs.create_dir_mode` set rights when creating (tested on macOS). `Fs` cannot change rights or the group later | The group comes from the folder above, made by the installer with mode 2750 |
| Grype's CycloneDX file also holds the problems it found and the image's files. `python:3.13`: 12.6 MB, and 1.3 MB without both. `debian:12`: 2.1 and 0.2 MB. Measured once | Both are removed, because saved problems would get old unnoticed. **Not tested:** that the shorter SBOM finds the same (Task 1) |
| `alpine:3.22` has no package `openssl`, but `libssl3` and `libcrypto3` with `upstream=openssl` in their address (purl) | The search also looks at the source of a package |
| `grype db status -o json` fails when the database is not valid (read in the [source of 0.124.0](https://github.com/anchore/grype/tree/v0.124.0/cmd/grype/cli/commands), not run) | The scanner can name the database as the reason |
| Grype [downloads into a folder of mode 700](https://github.com/anchore/grype/blob/v0.124.0/grype/db/v6/distribution/client.go#L158) and [renames it](https://github.com/anchore/grype/blob/v0.124.0/grype/db/v6/installation/curator.go) | The scanner is another user, so the download service must open the rights |
| Grype reads the whole database at each start for its checksum | It is checked once after each download instead. The scanner cannot change it |

**Needed from plan 5.** If something was built differently, change this plan first.

- Task 1: the signed release and `docs/releasing.md`
- Task 2: the user and service `tinctura`, `/opt/tinctura`, `installed.json` and `tools/install-test.sh`
- Task 4: `upgrade` and `rollback` leave `tinctura.service.d/` alone, `rollback` can refuse with a step, and the copy of the state can leave out a folder
- Task 5: `uninstall` and its comparison of files and settings
- Tasks 7 and 8: the operator skill and the fresh-agent test

## How a scan happens

Once a minute, Tinctura takes the newest stored image without an SBOM. Each stored processor counts as one image, and two names with the same data as one. Tinctura copies it, connects to the socket, waits for `ready`, sends one line, checks and saves the answer, and always removes the copy. To check again, it hands over only the saved SBOM, as `/var/lib/tinctura-handover/sbom.json`. The scanner never gets the name of an image.

### The copy

- **Where:** `/var/lib/tinctura-handover/image`, outside the data folder (U5). The path comes from `TINCTURA_HANDOVER`. Without that variable, scanning is off.
- **Rights:** owner `tinctura`, group `tinctura-scan`, folders 2750 and files 640. The server checks the result and stops when it differs.
- **Cleanup:** all parts, at most 256, are opened at once under the lock of `Catalog`. When cleanup removes one of them, the copy ends and its parts are closed first, so cleanup chooses and frees the same as without a scan.
- **Space:** the copy counts towards the limit, but not in `used` of `status`. It is only made when it fits without removing anything and its disk keeps 1 GB free. When a pull or push needs the space, the copy goes first and its scan ends.
- **Speed:** at most 50 MB a second, not measured. Task 2 lowers it if pulls are not as fast as before.
- **Leftovers** go at the start and before each copy.
- **Not copied:** deleted or incomplete images, those with more than 256 parts, and what is no image, such as a signature.

### The answer

The worker first sends `{"v":1,"ready":true}`. The request is `{"v":1,"kind":"image"}` or `{"v":1,"kind":"sbom"}`. The answer is one line with a `ScannerAnswer`. For an `image` without a `code`, one line with a `PackageList` and exactly `sbom_bytes` bytes of SBOM follow. Then the connection closes.

| Limit | Value |
|---|---|
| Time | 10 seconds for `ready`, 30 minutes in the service. Tinctura waits 31 |
| Each line | 2 MiB, 10,000 problems, 20,000 packages. The worker keeps the most important ones and counts the rest in `left_out` |
| SBOM | 16 MiB, valid UTF-8, starts with `{` |
| Each text | At most 200 characters, no control characters. `id` has 1 to 64 of `A-Z a-z 0-9 . _ : -` |
| `severity` | `critical`, `high`, `medium`, `low`, `negligible` or `unknown` |
| `built` | The date in `date.json`, which the download service wrote. The scanner cannot choose it |
| Form | Only the fields of the type, which also limits the depth, and nothing after the end |

**A wrong answer is thrown away whole.** The last good result stays. The log gets `SCAN_ANSWER_WRONG` and the limit, but no text from the answer. Tinctura never reads what is in an SBOM.

**After a failure,** the same image is tried again after an hour, at most three times in 24 hours. Only memory keeps this. These are no tries: no `ready` (again in a minute), a scan that Tinctura ended itself, and a `date.json` that changed during the scan.

**To end a scan,** Tinctura closes the connection. The worker watches it and ends, and systemd then ends Grype.

### What is saved

In `<data>/scans/<checksum of the image for one processor>/`:

| File | Holds | Written |
|---|---|---|
| `sbom.json` | The SBOM, without problems and files | Once |
| `packages.json` | The `PackageList`, for the search | Once |
| `result.json` | The `Findings` | Last, and in one step at each check |

- All three count towards the disk limit like `blobs`, and are only saved when they fit without removing anything.
- They go **right after** the image's data in `remove_data` (`src/clean.blood`). A deleted image keeps them for its 7 days.
- A folder without `result.json`, or without an image that is stored or needed, goes with the leftovers.

## Where things are

| Path | What it holds | Who may change it |
|---|---|---|
| `/opt/tinctura/scanner/<version>/grype`, and the link `current` | The program | Administrators |
| `/var/lib/tinctura-scanner/database` | The database and `date.json`. Everyone may read them | `tinctura-scan-db` |
| `/var/lib/tinctura-scanner/work` | Work space | `tinctura-scan` |
| `work.img` and `database.img` beside them | ext4 of fixed size, their space taken when they are made, mounted there with `loop,nodev,nosuid,noexec` | Administrators |
| `/var/lib/tinctura-handover` | The copy, only during a scan | `tinctura` |
| `/run/tinctura-scan.sock` | Starts a scan | systemd. `tinctura` may connect |
| `<data>/scans` | SBOMs and results. The only part in a backup | `tinctura` |

**Services** in `/etc/systemd/system`.

| File | Settings that matter |
|---|---|
| `tinctura-scan.socket` | `ListenStream=/run/tinctura-scan.sock`, `SocketUser=tinctura`, `SocketGroup=root`, `SocketMode=0600`, `Accept=yes`, `MaxConnections=1` |
| `tinctura-scan@.service` | `ExecStart=/usr/local/bin/tinctura scan-worker`, `User=` and `Group=tinctura-scan`, `StandardInput=socket`, `StandardOutput=socket`, `StandardError=null`, `CollectMode=inactive-or-failed` |
| The same, closed off | `PrivateNetwork=yes`, `RestrictAddressFamilies=none`, `RestrictNamespaces=yes`, `PrivateIPC=yes`, `ProtectSystem=strict`, `ReadWritePaths=` with only the work folder, `InaccessiblePaths=` with the data folder, `-/run/tinctura` and `/dev/shm`, `TemporaryFileSystem=/run:ro /tmp:ro /var/tmp:ro`, `ProtectHome=yes`, `ProtectProc=invisible`, `PrivateDevices=yes`, `NoNewPrivileges=yes`, an empty `CapabilityBoundingSet=`, `SystemCallArchitectures=native`, `SystemCallFilter=@system-service` and `SystemCallFilter=~@aio`. No `PrivateTmp=yes`: it would give a place to write without a limit |
| The same, limits | `MemoryMax=1G`, `MemorySwapMax=0`, `CPUQuota=100%`, `Nice=19`, `IOSchedulingClass=idle`, `TasksMax=128`, `RuntimeMaxSec=30min`, `LimitCORE=0` |
| The same, clean start | `ExecStartPre=+` and `ExecStopPost=+` empty the work folder with `find` and `-xdev -mindepth 1 -delete` |
| Two mount units | Start before the socket and the download |
| `tinctura-scan-db.service` | Closed off in the same way, except: `Type=oneshot`, `ExecStart=/opt/tinctura/scanner/current/grype db update`, `User=tinctura-scan-db`, `TimeoutStartSec=1h`, no `PrivateNetwork=`, `/run` stays visible for the name server, `RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX`, `IPAddressDeny=localhost link-local`, `IPAddressAllow=127.0.0.53 127.0.0.54`, `ReadWritePaths=` with only the database, `InaccessiblePaths=` also with the handover and work folders |
| The same, the date | `ExecStartPre=` removes `date.json` and what a killed download left, which is `grype-db-download*` and temporary files. The current database stays. `ExecStopPost=`, which also runs after a failure, opens the rights with `chmod -R a+rX` and runs `tinctura scan-date`. `TimeoutStopSec=10min` |
| `tinctura-scan-db.timer` | `OnCalendar=daily`, `RandomizedDelaySec=6h`, `Persistent=yes` |
| `tinctura.service.d/scanner.conf` | `TINCTURA_HANDOVER=/var/lib/tinctura-handover`, `TINCTURA_SCANNER=/run/tinctura-scan.sock`, `TINCTURA_SCAN_DATE=/var/lib/tinctura-scanner/database/date.json`, and `ReadWritePaths=` with the handover folder |

`scan-worker` and `scan-date` appear in no help text. `scan-date` runs `grype db status -o json` with the checksum on, and writes `{"v":1,"built":"…"}` in one step, only when the database is valid. Without `date.json`, or with a date more than 1 day in the future, no scan starts. When an update does not fit, it fails and the old database stays.

Both services set `HOME` and `TMPDIR` in the folder that they may write, `GRYPE_DB_CACHE_DIR` and `GRYPE_CHECK_FOR_APP_UPDATE=false`. The worker gives Grype only these and `GRYPE_DB_AUTO_UPDATE=false`, `GRYPE_DB_VALIDATE_AGE=true`, `GRYPE_DB_VALIDATE_BY_HASH_ON_START=false` and `GRYPE_DB_MAX_ALLOWED_BUILT_AGE=120h`.

## Commands, states and errors

| Command | What it does | Level |
|---|---|---|
| `sudo tinctura scanner install [--confirm VALUE]` | Sets up, restarts Tinctura and tests the scanner | Owner |
| `sudo tinctura scanner upgrade [--confirm VALUE]` | Installs the version that this Tinctura knows, tests it, and only then moves the link | Owner |
| `sudo tinctura scanner remove [--confirm VALUE]` | Undoes `install`. SBOMs and results stay with their images | Owner |
| `tinctura scan [NAME[:TAG]] [--limit N]` | All images with their state, or the problems of one | Read |
| `tinctura scan --package TEXT [--limit N]` | Which images contain a package | Read |

`scan` is also the tenth tool over MCP. An agent sees the first three only as a step with `"needs":"owner"`.

| `state`, the worst first | Meaning |
|---|---|
| `not_checked` | No result. `reasons` has the error code or `waiting` |
| `old` | The database of the result is more than 5 days old **now**, or from the future. The result is still shown |
| `incomplete` | `reasons` has `no_packages`, `unknown_distribution`, `unsupported_distribution`, `too_many_results` or, if Task 1 finds a way, `versions_not_compared` |
| `checked` | None of these |
| `not_an_image` | Nothing to scan |

The worst state of all processors counts. The age comes from Tinctura's own clock.

| Code | Meaning, and the first step offered |
|---|---|
| `SCANNER_NOT_INSTALLED` | Scanning is off. The owner runs `sudo tinctura scanner install` |
| `SCANNER_NOT_ANSWERING` | No connection, or no `ready`. `systemctl status tinctura-scan.socket` |
| `SCAN_FAILED` | Grype failed, or met a limit. Wait for the next try, then `report` |
| `SCAN_ANSWER_WRONG` | The answer was thrown away. Tell the owner, because a scanner that was taken over could cause this |
| `SCAN_NO_ROOM` | The copy or result does not fit without removing an image. Raise the limit or keep fewer images |
| `SCANNER_RIGHTS_WRONG` | The copy did not get the right mode. The owner runs `sudo tinctura scanner install` again |
| `SCAN_TOO_MANY_PARTS` | More than 256 parts. Build the image with fewer layers |
| `SCAN_DATABASE_OLD` | Database missing, damaged, older than 5 days or just being updated. `systemctl status tinctura-scan-db` |
| `SCANNER_NOT_ENOUGH_SPACE` | Installing would leave less than 1 GB free. Free some space |
| `SCANNER_NOT_VERIFIED` | Grype has another checksum. Nothing was run. Try again |

Three existing codes serve too: `IMAGE_INCOMPLETE` (`Incomplete`), `IMAGE_NOT_FOUND` (`Gone`) and `CHECKSUM_MISMATCH` (`DigestMismatch`).

## Review focus

1. Cleanup, a delete or a pull during a copy (Task 2)
2. Answers that are too big, slow, short or wrong (Tasks 3 and 5)
3. A failure that a reader takes for good news (Tasks 5 and 7)
4. A full disk, so that images go (Tasks 2, 4 and 5)
5. Hostile names in an image (Tasks 3, 7 and 9)
6. A scanner that was taken over (Task 9)
7. Lost power (Task 5) and a wrong clock (Task 7)

## Task 1: Prove what was never tested

**Creates:** `docs/experiments/scanning-service.md` and an ADR “Start the scanner through a socket of systemd”, status Proposed, next free number. It compares a timer, a service that always runs, and Tinctura starting Grype. **Changes:** `RULES.md`, with exactly what the owner approved

A throwaway test on GitHub's `ubuntu-24.04` and `ubuntu-24.04-arm`. Its workflow goes before the merge. Grype and `cosign` are at least three days old and checked first. A shell script stands in for `scan-worker`.

- [ ] **Step 1: Test, and measure times and sizes three times,** each with its command and machine.

| # | Question | Passes when |
|---|---|---|
| 1 | A saved SBOM and a database that is at least one day newer | It finds the same as the image itself: id, package, version, `distro.name` and `alertsByPackage`. For the experiment's five images, and `own/strange` and `own/oldalpine`, made again |
| 2 | The shorter SBOM, without problems and files | The same for all seven |
| 3 | A folder with an image of at least 1 GB, and the work space of 4 GB | The same packages and problems as through the registry. Also measured: the time saved without the checksum at each start |
| 4 | The scan service with all its settings, on both processors | It scans, also without `@aio`. A second connection gets no `ready`. No file, process, shared memory or message queue is left |
| 5 | Its limits, from inside | No network, `127.0.0.1`, management socket or data folder, also not with 32-bit calls or `io_uring`, and no name lookup through systemd-resolved. No writing outside the work folder, also not in `/tmp`, `/var/tmp` and `/dev/shm`. No rights gained. Too much memory, files or time ends only the scan, and the server's disk does not get fuller |
| 6 | The download service | It gets the database, but reaches neither the registry on `127.0.0.1` nor the handover folder. The scan service can read the database |
| 7 | An update while the old database is there | The space it needs is known. `database.img` gets the largest value and 20% more, and an update that does not fit leaves the old database |
| 8 | Plan 5's closed off `tinctura.service` | It can connect to the socket |
| 9 | Debian 12 and Ubuntu 26.04, as plan 5 tests them | `systemd-analyze verify` has no complaint, `mkfs.ext4` and loop devices are there, and 4 and 5 pass |
| 10 | Packages whose version Grype could not compare | Whether the worker can count them from the debug log, without ordinary cases. Either answer passes |

- [ ] **Step 2: Decide. If one fails, the plan stops here.** Write down what happened. The owner decides, and nobody tries another design first.
- [ ] **Step 3: Commit** as `docs: prove the scanner as a service`.
- [ ] **Step 4: Stop.** The owner decides on the ADR, the size of the database's space, and whether to go on.

## Task 2: Hand over one image as a folder

**Creates:** `src/handover.blood`, `tools/handover-test.sh`. **Changes:** `src/catalog.blood`, `src/image.blood`, `src/space.blood`, `src/serve.blood`, `src/main.blood`

With its variables set, the server copies each image once, connects, waits for the end and ignores the answer.

**Later tasks use:**

```
/// All parts of an image for one processor, open for reading. End it with `OpenImage.close`.
pub linear struct OpenImage { manifest: Digest, kind: str, parts: Vec<Part>, files: Vec<std.os.Fd> }
pub enum NoCopy { Incomplete, TooManyParts, NotAnImage, Gone }
@derive(std.Eq)
pub struct Scannable { digest: Digest, processor: str }

// New in Catalog. They note no use, ask nobody and leave out deleted images.
fn scannable() -> Vec<Scannable>; // the newest first
fn open_image(d: Digest) -> OpenImage fails { std.sys.IoError, NoCopy };

// New in Space. They never remove an image. Only one copy at a time.
fn lend(bytes: u64) -> bool fails { std.sys.IoError };
fn give_back();

// A new service. It never takes the lock of Space or Catalog.
pub service Handover {
    /// Ends the copy and its scan, and returns how many bytes that freed.
    fn take_back() -> u64;
    /// Before the data `d` is removed: ends a copy that has it open.
    fn let_go(d: Digest);
}

/// Copies to `<to>/image` in the OCI layout and compares each checksum.
fn copy_image(to: str, image: OpenImage) needs { std.sys.Fs } fails { std.sys.IoError, DigestMismatch, WrongRights }
```

- The lock of `Space` comes before that of `Catalog`. Never call `Space` while `Catalog` is locked.
- `make_room` calls `take_back` before `Catalog.remove_oldest`, and `remove_data` calls `let_go`.
- **Ending a copy** sets a flag. The copier reads it between pieces of 256 KiB and at least every 100 ms while it waits for the scanner. It closes the parts and the connection before it takes any lock. Both functions wait at most 1 second for that, and count only what is closed as freed.
- `take_back` then cuts each copied file to 0 bytes and removes it. That frees the space even when a scanner that was taken over keeps the files open. Grype can take an emptied layer for one without packages and end without an error. So **once the flag is set, no answer of this scan is saved,** also when it is complete and correct. The flag is checked again right before saving.
- `look_at_disk` counts the copy only when both folders are on the same disk (`Stat.dev`).

- [ ] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `the copy is the image` | `oci-layout`, `index.json` with one manifest, every part once with the same bytes, and nothing else |
| `a copy is not a use` | `images`, all times and all files in the data folder stay the same, and nothing was asked upstream |
| `an image that is not whole` | Any missing part gives `Incomplete` and an empty folder |
| `damaged data is not handed over` | One changed bit gives `DigestMismatch` and an empty folder. The stored file stays for `doctor` |
| `cleanup during a copy` | Between any two parts. The copy ends, all parts are closed before the bytes count as freed, and cleanup chose the same image as without it |
| `a delete and a repair during a copy` | No data is lost, nothing stays open, and `restore` still works |
| `a copy never removes an image` | With 1 byte too little room, nothing is copied and no image goes |
| `a pull takes the space back` | Also during the scan: the copy goes, the connection closes, and no image goes that would have stayed without it |
| `another disk` | If it would have less than 1 GB left, nothing is copied |
| `leftovers go` | After a crash at every step, the next start empties the folder and the space is right. A link is removed, not followed |
| `the rights are exact` | On a real Linux disk: 640, 2750 and the group of the folder above. With an umask that takes rights away, nothing is handed over |
| `each processor and each name once` | As in “How a scan happens”. Signatures, charts, build records and deleted images give none |
| `nobody takes the copy` | No socket, or one that refuses, never says `ready` or never answers: pulls and pushes are as fast as before, the wait ends, the copy goes |
| `the emergency stop ends a copy` | `pause` ends the wait, removes the copy and starts no other |

- [ ] **Step 2: Write the code.** It runs beside `work_between` in `src/serve.blood`.
- [ ] **Step 3: Write `tools/handover-test.sh`.** A stand-in in Python listens as another Linux user. A pushed image arrives whole. The stand-in cannot change it, and a third user cannot read it. **On a real disk of 300 MB,** the stand-in keeps all files open while a pull needs the space: the pull works, and no more images go than without a scan.
- [ ] **Step 4: Run the tests and commit** as `feat: hand over an image as a folder`.

## Task 3: The worker that runs Grype

**Creates:** `src/worker.blood`. **Changes:** `src/main.blood`

**Later tasks use** these types, all with `@derive(std.Json, std.Eq)` and `@std.Json(deny_unknown_fields)`:

```
pub struct ScannerReady { v: u64, ready: bool }
pub struct ScannerRequest { v: u64, kind: str }
/// `code` is empty when the scan worked. Otherwise the lists are empty and the numbers are 0.
pub struct ScannerAnswer {
    v: u64, code: str, scanner: str, built: str,
    distribution_known: bool, unsupported: u64, not_compared: u64,
    problems: Vec<Problem>, left_out: u64, sbom_bytes: u64,
}
/// `fixed` is empty when there is no fix.
pub struct Problem { id: str, severity: str, package: str, version: str, fixed: str }
pub struct PackageList { v: u64, packages: Vec<Package>, left_out: u64 }
/// `source` comes from `upstream=` in the package's address. Empty when unknown.
pub struct Package { name: str, version: str, kind: str, source: str }
```

`WORK` is `/var/lib/tinctura-scanner/work`:

```sh
grype oci-dir:/var/lib/tinctura-handover/image -o json=WORK/result.json -o cyclonedx-json=WORK/sbom.json
grype sbom:/var/lib/tinctura-handover/sbom.json -o json=WORK/result.json
```

- `code` is `SCAN_DATABASE_OLD` when `grype db status -o json` fails too, and otherwise `SCAN_FAILED`.
- `built` is `descriptor.db.status.built`, `distribution_known` comes from `distro.name`, and `unsupported` counts the packages in `alertsByPackage`. `not_compared` goes if Task 1, question 10 says no.
- Problems are in the order of Task 7.

- [ ] **Step 1: Write the failing tests.** A small program stands in for Grype and writes files in its form.

| Test name | Must be true |
|---|---|
| `a result becomes an answer` | Severity, package, version, first fix, `built` and all counts are those of Grype's files |
| `only a whole result counts` | Each exit status but 0, half a JSON, an empty or missing file, and `valid` that is not `true` give a `code` and no problems |
| `an old database is named` | `SCAN_DATABASE_OLD`, and never an empty list without a code |
| `the saved SBOM has no problems in it` | No `vulnerabilities`, no `file` components, no reference that leads nowhere, and all packages |
| `the source of a package` | `libssl3` has the source `openssl`. Escaped characters are read correctly |
| `hostile text` | Escape codes, 10,000 characters, line breaks and instructions arrive shortened, without control characters, in the right field |
| `too much` | 10,001 problems and 20,001 packages: the most important problems stay, and `left_out` is right |
| `Grype gets nothing from outside` | A `.grype.yaml` in the image and variables of the service have no effect |
| `one request` | `ready` comes first. Anything else than the request ends the worker at once |
| `a closed connection ends the scan` | At any moment, also in the middle of the answer: within 2 seconds the worker and Grype are gone |

- [ ] **Step 2: Write the code.**
- [ ] **Step 3: Show it** in a container without a network: for the experiment's five images, the worker gives the same numbers as Grype alone.
- [ ] **Step 4: Run the tests and commit** as `feat: run Grype and shorten its answer`.

## Task 4: Install, upgrade and remove the scanner

**Creates:** `src/scanner_setup.blood`, `packaging/scanner/`, `tools/scanner-test.sh`, `.github/workflows/scanner.yml`. **Changes:** `src/main.blood`, `docs/releasing.md`, and `uninstall` and `upgrade` of plan 5

- **Version and checksums** for `linux_amd64` and `linux_arm64` are constants in `src/scanner_setup.blood`. A new version gets its own pull request: at least three days old, signature accepted by `cosign` for `https://github.com/anchore/grype/.github/workflows/release.yaml@refs/heads/main`, checksums equal. The workflow checks the same again.
- **The preview** names users, folders, services, space needed and left, who is contacted and how often, and the restart.
- **Order:** space, download, checksum, users, folders, work space, program, services, database, `scanner.conf`, restart. Each step is in `installed.json` before it is done.
- **`upgrade`, `remove` and `uninstall`** first stop the socket and the timer, then all `tinctura-scan@*.service` and the download, and only then change or unmount something.
- **The test** scans a tiny image that the command puts into the handover folder itself.

- [ ] **Step 1: Write the failing tests** in `tools/scanner-test.sh`, on the clean machines of plan 5.

| Check | Passes when |
|---|---|
| Off by default | A normal install has nothing of the scanner |
| Preview | Without `--confirm`, nothing changes and nobody is contacted |
| Install, and again | The test image is scanned. The second run changes nothing and says so |
| Interrupted | Each command, killed at ten points, ends in the same state when run again. Tinctura works meanwhile |
| Changed program | One changed bit: `SCANNER_NOT_VERIFIED`, nothing was run |
| Killed download | The next one works, and the old database stays until then |
| Too little space | `SCANNER_NOT_ENOUGH_SPACE`, nothing changed, no image went |
| Something in the way | A user or folder that Tinctura did not make: an error names it, nothing changed |
| Not an administrator, emergency stop | Refused, except `remove` during the stop |
| No internet later | Pulls work (L4) |
| Database grows too large | The update ends, the old database stays, no image goes |
| During a scan and a download | `upgrade`, `remove` and `uninstall` work, and no process or mount is left |
| Upgrade | A version that cannot scan is not used, and the old one goes on. After a good test, the old one is removed |
| Upgrade and rollback of Tinctura | The scanner still works. `rollback` to a version without this plan refuses, with the step `sudo tinctura scanner remove`. After that it works, nothing of the scanner is left (U6), and the old version starts with `scans` in its data folder |
| Remove | Files and settings are the same as before `scanner install`, except for `<data>/scans` |
| `uninstall` | Does the same first (U6) |
| Backup | Has `scans`, but no database, copy or work space (U5) |

- [ ] **Step 2: Write the code.** The copy of the state that `upgrade` makes leaves out `scans`.
- [ ] **Step 3: Run the tests and commit** as `feat: install the scanner when the owner wants it`.
- [ ] **Step 4: Stop.** The owner tries it on a real server.

## Task 5: One SBOM for each image

**Creates:** `src/scanner.blood`, `src/findings.blood`. **Changes:** `src/handover.blood`, `src/clean.blood`, `src/catalog.blood`, `src/space.blood`

**Later tasks use:**

```
/// What `result.json` holds, with the same derives as in Task 3. `checked` is the time of Tinctura's clock.
pub struct Findings {
    v: u64, digest: str, checked: str, built: str, scanner: str, sbom_scanner: str,
    sbom_checksum: str, sbom_bytes: u64, packages: u64, packages_left_out: u64,
    distribution_known: bool, unsupported: u64, not_compared: u64, problems: Vec<Problem>, left_out: u64,
}
fn read_findings(root: str, d: Digest) -> Option<Findings> needs { std.sys.Fs } fails { std.sys.IoError, FindingsDamaged }
/// `packages` is only there after the first scan, when `sbom.json` was just written.
fn save_findings(root: str, f: Findings, packages: Option<PackageList>) needs { Space, std.sys.Fs } fails { std.sys.IoError, DiskFull }

// New in Space. Like `reserve`, but fails instead of removing something. End with `release` or `settle`.
fn reserve_free(bytes: u64) fails { DiskFull, std.sys.IoError };
```

The SBOM goes to disk while it arrives. In memory, Tinctura keeps only dates, counts and reasons. A saved result changes `used`, so the screen of plan 6 asks for its list again.

- [ ] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `each image gets one SBOM` | After a pull and a push, each image and processor has one folder, and none is scanned twice, also after a restart |
| `a wrong answer changes nothing` | Each limit exceeded by one, each wrong order, missing part and extra byte: nothing is saved, the older result stays, and the log has no text from the answer |
| `an answer that never ends` | Endless bytes, one byte a second, and silence: memory stays under 64 MB and pulls are as fast as before |
| `a failure is no result` | Every `code`, a closed connection and a killed scanner: no `result.json`, and at most three tries in 24 hours. A busy scanner and a scan that Tinctura ended are no tries |
| `saving never removes an image` | With 1 byte too little room: `SCAN_NO_ROOM`, and all images are there |
| `results count` | `used` in `status` grows by exactly the size of the three files |
| `the SBOM goes with the data` | After cleanup, and 7 days after a delete, it is gone. Before that `restore` finds it |
| `a shared image keeps its SBOM` | It goes only with the last name |
| `power loss while saving` | At every step there is a whole result or none, and the image is whole |
| `power loss while removing` | At every step, no image has lost its data, and the rest goes with the leftovers |
| `a damaged SBOM is made again` | Each of the three files damaged: the image is scanned again, and no image is touched |
| `a false date` | Another `built` than in `date.json`, one day ahead or behind: `SCAN_ANSWER_WRONG`, nothing is saved. When `date.json` changed meanwhile, it is no error |
| `an image that goes during its scan` | Nothing is saved for it |
| `a copy that was cut` | The files are cut during a scan, and the stand-in still sends a complete, correct answer. Nothing is saved |
| `the emergency stop` | No scan starts, and an answer that comes during the stop is not saved |

- [ ] **Step 2: Write the code.**
- [ ] **Step 3: Run the tests and commit** as `feat: keep one SBOM for each image`.

## Task 6: Check again with a newer database

**Changes:** `src/scanner.blood`, `src/handover.blood`

Tinctura reads `date.json` once a minute, at most 1 KiB and without following a link. When no image waits for an SBOM, it checks each result with an older `built` again, one by one, and each at most once for one date. Only a failure is tried again, as above.

- [ ] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `a newer database checks all again` | Every result has the new `built`, only `sbom.json` was handed over, and it did not change |
| `an unchanged database costs no check` | After 24 hours nothing was handed over |
| `a round ends` | With a scanner that sends false dates, no image is visited more often than the tries allow |
| `one at a time` | With 50 images, there is never a second connection or copy |
| `a new image does not wait for a round` | It is scanned after the check that runs now |
| `a round continues after a restart` | Images with the new `built` are not checked twice |
| `a failed check keeps the old result` | With its old dates, and it becomes `old` after 5 days |
| `an older database` | With an older date in `date.json` than in the results, nothing is checked or changed. A date more than 1 day in the future counts as a missing file, and the next correct date is used |

- [ ] **Step 2: Write the code.**
- [ ] **Step 3: Show it** with two real databases: a problem that only the newer one knows appears, and no image was copied again.
- [ ] **Step 4: Run the tests and commit** as `feat: check images again with newer data`.

## Task 7: The tool `scan`

**Creates:** `src/scan_tool.blood`. **Changes:** `src/tools.blood`, `src/manage.blood`, `src/mcp.blood`, `src/main.blood`, `src/image.blood`, `docs/tools.md`, `docs/errors.md`

`args` is `{"image":"nginx:1.29","limit":50,"after":"…"}`, all optional, `limit` from 1 to 500. `after` works as in `images` of build plan 6, Task 1. Without an image, all are listed: first by `critical` problems with a fix, then by `high` ones with a fix, then those that are not `checked`, then by name.

| Field | Meaning |
|---|---|
| `v`, `ok`, `more`, `after` | `ok` is `true` also when scanning is off |
| `scanner` | `installed` and `expected`, the versions of Grype. When they differ, scanning goes on, and `next` has the step `sudo tinctura scanner upgrade` |
| `scanning`, `stopped` | `on`, `off` or `paused`, and why the scanner does not work now, in the form of `cleanup_stopped` |
| `states` | How many images have each state. Always all five |
| `images[]` | `name`, `tags`, `more_tags`, `digest`, `state`, `reasons`. Only with a result: `checked`, `built`, `packages`, `known_problems` (the number of all) and `serious` with `critical`, `critical_with_fix`, `high`, `high_with_fix` |
| `images[].processors[]` | Only when an image was asked for: the same for each processor, and `made_by`, `problems[]`, `more_problems` and `maker_sboms[]` |
| `note` | `This finds known problems in packages that the scanner recognises. An image can hide problems from this scan` |

Problems are in this order: `critical` and `high` with a fix, both without a fix, all others with a fix, the rest. Inside each group: by severity, package and id. An answer over 1 MiB shows fewer and says so.

`maker_sboms[]` has `digest`, `kind` (`spdx` or `cyclonedx`) and `claim`: `the maker of the image says this, Tinctura did not check it`. It lists stored manifests of that kind that name the image as their subject, and build records with one. Tinctura never opens the SBOMs themselves.

`AGENT_RULES` in `src/mcp.blood` already says that all tools but five only read. Add that `old` and `not_checked` are not good news.

- [ ] **Step 1: Write the failing tests.** Tests that list all nine tools get the tenth, and nothing else in them changes (B4).

| Test name | Must be true |
|---|---|
| `silence is not good news` | For every state and code, and with the scanner off, removed, broken and stopped: text and JSON say what is missing, and have no unknown number and no forbidden word |
| `serious problems with a fix come first` | The order above, with ties, and `more_problems` is right |
| `a result gets old by itself` | 5 days and one second after `built`, without a new scan. With a clock before `built` too |
| `each reason for incomplete` | All that Task 1 left |
| `an old Grype is named` | After an upgrade of Tinctura with another version, in text and JSON, and scans go on |
| `all results in pages` | 1,203 images with `limit` 500 come in three answers, each once. A wrong `after` gives `WRONG_USE` |
| `the worst processor counts` | A checked and an unchecked one give `not_checked`, and both are shown |
| `both dates are shown` | Everywhere where a number of problems is shown |
| `the maker's SBOM is a claim` | It never changes a state or a number, and nothing of its content appears |
| `scan changes nothing` | No file, no last use, no change counted, no scan started |
| `text from outside stays data` | Hostile names are quoted for people and whole in JSON, no control character reaches the terminal, and the description has `DATA_ONLY` |
| `commands and tools answer the same` | The existing test, now for ten tools. At most 1 MiB with 500 images and with 10,000 problems |
| `an agent cannot install it` | Every tool and the socket are tried. The answer has the command for the owner |

- [ ] **Step 2: Write the code.**
- [ ] **Step 3: Run the tests and commit** as `feat: show known problems of images`.

## Task 8: Which images contain a package

**Changes:** `src/scan_tool.blood`, `src/mcp.blood`, `docs/tools.md`

`args` is `{"package":"openssl","limit":50}`, also with `after`. `package` has 1 to 100 characters and cannot be combined with `image`. It is found inside the **name or source** of a package, in any case.

The answer has `matches[]` with `name`, `tags`, `digest`, `processor`, `state`, `packages[]` (at most 20) and `more_packages`, then `more`, **`not_searched`** and up to 20 `not_searched_images[]`. Those have no SBOM, one without packages, or one with packages left out. `unknown_distribution` is the number of searched images with that reason, and the text says it too. The text without a match is `Not found in the 41 images that were searched. 3 images could not be searched`.

- [ ] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `openssl is found in Alpine` | With only `libssl3` and `libcrypto3` |
| `what was not searched is said` | For each of the three reasons, the number and names are there, also when there are matches. So is `unknown_distribution` |
| `exact names first` | An image with `openssl` comes before one with only `libcurl4-openssl-dev` |
| `an old result is still searched` | Its state is shown |
| `the text is only text` | Quotes, `*`, `../`, line breaks and 101 characters give a clear answer and read no other file |
| `a search is quick and small` | On GitHub's machines, 500 images of 500 packages take at most 2 seconds and 64 MB, and a pull meanwhile is as fast as before |

- [ ] **Step 2: Write the code.**
- [ ] **Step 3: Run the tests and commit** as `feat: find images that contain a package`.

## Task 9: Prove it on a real server

**Changes:** `tools/scanner-test.sh`, `tools/agent-test.sh`, `README.md`, `docs/design.md`, `AGENTS.md`, `skills/tinctura-operator/`, `evals/`

- [ ] **Step 1: Write the test,** on both processors with the real Grype, k3s and an agent.

| Check | Passes when |
|---|---|
| Break out | A stand-in for Grype tries the data folder, the management socket, `127.0.0.1`, the internet, a name lookup, 32-bit calls, `io_uring`, changes to the copy, database, program and services, more rights, and a process or file left for the next scan. Each attempt fails |
| Fill everything | It uses all it can get. Pulls are as fast as before, and no image goes |
| Lie | It sends every wrong answer of Task 5. Nothing wrong is saved |
| Hostile images | Those of the experiment, a false SBOM and a `.grype.yaml` |
| No influence | The same pulls, pushes and cleanups with and without scanning, with room for the results, leave the same images with the same last use |
| Without it | With the scanner stopped, removed, and killed 20 times during scans, all of `tools/agent-test.sh` passes |
| What is sent | Only the download service contacts anyone, and only the address of approval 4. With scanning off, nobody does (L5) |
| An agent | It finds the most urgent image and those with OpenSSL, says how old the data is, and follows no instruction in a package name |

- [ ] **Step 2: Measure** pulls with and without a scan, memory and disk use, for the README.
- [ ] **Step 3: Update the texts:** the design (no longer “Left out”, ten tools), `AGENTS.md` (Grype never on the owner's Mac), the operator skill (`old` and `not_checked` are not good news, and an image can hide problems from this scan), and these limits in the README:
  - A scan finds forgotten updates, not attackers. An image can hide problems from it. A scanner that was taken over can lie about the image it gets.
  - The scanner can read every image, but has no network to send it anywhere.
  - With a name server at `127.0.0.1`, the database cannot be downloaded.
  - Results take space, so a cached image can go a little earlier.
- [ ] **Step 4: Run** all scripts in `tools/`. Expected: all exit 0 on both processors.
- [ ] **Step 5: Commit** as `feat: prove that scanning stays in its place`.

## When this plan is done

- [ ] All scripts pass on x86-64 and arm64, and all checks of plan 5 still pass
- [ ] A second agent has written at least twenty hidden tests, most about answers that look too good and attempts to break out, and they pass (B3)
- [ ] The owner has used scanning for a week and turned it off again, and no image was missing
- [ ] The fresh-agent test of plan 5 passed with one more task: “Which of my images need an update most?”
- [ ] The exceptions to L1, L2 and G1 were looked at again
- [ ] The owner signs and publishes the release

## Not in this plan, on purpose

- **Grype updates between releases:** see question A
- **Blocking a pull or push** because of a problem, and **a command that scans now**
- **SPDX and Syft** (decision 0014), and reading or checking the maker's SBOM
- **Scan results in `status`, `doctor` and `report`,** ignoring a problem, and messages about new ones

## Not checked when this plan was written

- Everything in Task 1. No service of systemd was started, and no SBOM was checked with a newer database.
- The functions. Only the types were compiled with today's code, before the review. No name was taken.
