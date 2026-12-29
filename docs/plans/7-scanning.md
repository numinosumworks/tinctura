# Tinctura build plan 7: scan images for known problems

2026-12-29 · Miguel Martens

**Do not start yet.** Building starts when the first release is out, build plan 6 (`tinctura ui`) is done, the owner has answered everything in “What the owner must still approve”, and the owner says so. It needs the installer of [plan 5](5-install-and-release.md), which is not built yet. The plan was checked against the code of 2026-12-29.

**For agentic workers:** required sub-skill is superpowers:subagent-driven-development or superpowers:executing-plans. Work through the tasks in order and tick each step.

**Goal:** the owner can ask which stored images have known security problems and which contain a package, and a missing or old answer never looks like a good one.

**Architecture:** Scanning is an optional part, off by default. Tinctura copies one image into a folder that only the scanner can read, and connects to a socket that belongs to systemd. For each connection, systemd starts one new process without a network, as a user of its own. That process runs Grype, sends a short answer and ends. Tinctura checks the answer and saves it in its data folder. A second service, with a network but without images, downloads the database once a day.

**Tech stack:** Blood 0.0.26 and what earlier plans use, systemd, and Anchore's program Grype. No new Blood package.

**Spec:** [Decision 0014](../adr/0014-scan-images-in-a-separate-service.md) and the [experiment](../experiments/scanning.md) behind it, the [design](../design.md), and the [rules for Blood projects](https://github.com/numinosumworks/.github/blob/main/blood/rules.md).

Two words are used throughout:

- An **SBOM** is a list of all packages in an image. Ours has the format CycloneDX.
- The **database** is Anchore's list of known security problems. Grype compares an SBOM with it.

## What the owner decided

| Question | Answer | When |
|---|---|---|
| Build scanning? | Later. Only the plan is written now | 2026-12-29 |
| Which format has the SBOM? | CycloneDX, so that Grype is enough and Syft is not needed | 2026-12-29, [decision 0014](../adr/0014-scan-images-in-a-separate-service.md) |
| How does the scanner get an image? | As a folder with a copy, once. Later it checks only the SBOM | 2026-12-29, decision 0014 |
| Who runs the scanner? | A service and a user of its own, without a network, the data folder or the management socket | 2026-12-29, decision 0014 |

## What the owner must still approve

Nothing in this section is approved. Without a yes to 1 to 6, building does not start. Task 1 writes each yes into [RULES.md](../../RULES.md), in the owner's words.

| # | Rule | What exactly would be allowed | Why | Looked at again |
|---|---|---|---|---|
| 1 | L1, one program with one data folder. Exception | A second program, Grype, and the folders in “Where things are”. Only after `sudo tinctura scanner install`. Without it, Tinctura stays one program | Grype reads files from strangers, so it must not run with Tinctura's rights. Its database is far too large for the data folder and its backup | After the first release with scanning |
| 2 | L2, the budget of 20 MB and 50 MB. Exception | A budget of its own for the scanner: program 100 MB, database 6 GB, work space 4 GB, and memory 1 GB while it scans and nothing when idle. Tinctura itself keeps its budget | Grype has 89 MB and its database 4.2 GB | When a Grype version exceeds it |
| 3 | G4, a new dependency. Approval | Grype, in one exact version, from Anchore's releases on GitHub. It may read one image copy and the database, and write to its work space. The tested version is 0.124.0. Also `cosign` of Sigstore, only on GitHub's machines, to check Anchore's signature before a version is accepted | Nothing in Blood can do this | At each new Grype version, in a pull request of its own |
| 4 | L5, nothing is sent without the owner turning it on. Approval | After `scanner install`, one download a day from `grype.anchore.io`. Anchore sees the version of Grype and the internet address of the home, and nothing about images. `scanner install` and `scanner upgrade` also contact GitHub | Without new data, scanning ends after 5 days | After the first release with scanning |
| 5 | G1, a closed-off environment. The [exception](../../RULES.md) covers writing this plan, but not building it | Writing and testing the Blood code on the owner's Mac, as for plans 1 to 5. **Grype itself never runs on the Mac,** only in containers or on GitHub's machines | Local development by the owner | When this plan is done |
| 6 | S9, installers verify before running. Confirmation | The home server compares Grype with a checksum inside Tinctura's own signed program. We check Anchore's signature once, when a version is accepted. The servers do not check it | Checking it at home would need `cosign` on every server | Together with question A |

**Open questions, each with advice:**

| | Question | Choices | Advice |
|---|---|---|---|
| A | Who updates Grype between two releases of Tinctura (S9, U4)? | **1.** Nobody. A new Grype comes with the next release of Tinctura. Nothing more to build, but a fault in Grype waits for that release. **2.** We publish a small list with the version and checksums, signed with the owner's key, and `sudo tinctura scanner upgrade` accepts it. The owner decides on each server. **3.** The server takes Anchore's newest version by itself. Fastest, but it runs programs that nobody here has checked, and U4 and S9 speak against it | **2.** Grype had [nine releases](https://github.com/anchore/grype/releases) between 2026-10-02 and 2026-12-17, and it reads hostile files. It is one more thing for the owner to sign, but only for a security fix or a needed change, not for each Grype release. It changes decision 0014, so it needs a new ADR. Tasks 1 to 9 work with choice 1, and Task 10 adds choice 2 |
| B | How large may the work space be? | Grype unpacks an image there. For an image of 1.2 GB, Syft needed 1.5 GB. The space is taken from the disk at once and stays taken | **4 GB.** Larger images are shown as not checked, with the reason |
| C | Should an SBOM be made again after a Grype upgrade? A newer Grype can recognise more packages | Never, or always | **Never by itself,** because decision 0014 says that an image is read once. `scan` shows which version made it. Look at this again when a release fixes a gap that matters |
| D | How does the owner take an SBOM out? | An administrator copies the file from the data folder, or a command writes it | **Copying for now.** The file is ordinary CycloneDX. The answer of a tool may have 1 MiB, and the shortened SBOM of `python:3.13` already has more |

## Global constraints

- Everything under “Global constraints” in plans 1 to 5 still applies.
- **Pulling comes first.** Scanning never blocks, slows down or refuses a pull or a push. When the two want the same space, the copy for the scanner goes.
- **Never a use, never a removal.** No code of this plan calls `Catalog.used`, `Catalog.asked`, `Space.reserve` or anything that asks upstream. Scanning never starts a cleanup.
- **Everything else works without it.** When the scanner is missing, broken, slow or taken over, all other commands, pulls and pushes answer as before.
- **Never “no problems”.** No text or field says “no problems”, “safe”, “clean” or “secure”. Numbers of problems are left out, not 0, when they are not known.
- **The scanner is a stranger.** Its answer is untrusted, like an image label. Tinctura refuses what breaks a limit and never repairs it.
- **Hands off:** the user `tinctura-scan` is never in the group `tinctura`, and it can open neither the data folder nor the management socket.
- **One image at a time,** never two scans at once.
- **Emergency stop:** while it is on, no scan starts. A scan that runs is ended, and its answer is not saved. `scan` still answers.
- **Not a change for tools:** Tinctura starts scans by itself. No tool or command starts one, so nothing here goes through `change`. Failed scans are in `events.log`. Installing, upgrading and removing the scanner change the system and follow the same rules as the commands of plan 5.
- **Names:** `scan(root)` in `src/scan.blood` already looks for faults in the store. New code uses the word `scanner`, `check` or `findings` in names, and does not rename the old one.
- **Memory of the server:** still at most 64 MB at the peak and 50 MB when idle.

The code in this plan was not compiled, except where “Facts” says so. If a test does not compile, correct the spelling but keep its name, values and meaning.

## Facts this plan builds on

Checked on 2026-12-29 in the linked sources or this repository, or measured in the [experiment](../experiments/scanning.md). “Tested” means a small test with Blood 0.0.26 outside this repository, on the owner's Mac.

| Fact | What it means here |
|---|---|
| With `Accept=yes`, a [systemd socket](https://www.freedesktop.org/software/systemd/man/latest/systemd.socket.html) starts one instance of a service for each connection. `MaxConnections=` refuses more at a time. `SocketUser=` and `SocketMode=` decide who may connect | Tinctura can start a scan without any rights over systemd, and each image gets a new process |
| With [`StandardInput=socket`](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html), that connection is the program's standard input | The answer comes back the same way, without a shared folder. A link or a pipe left there by the scanner cannot fool Tinctura |
| [`PrivateNetwork=yes`](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html) leaves sockets that are files reachable. `RestrictAddressFamilies=none` forbids opening any socket, and does not affect one that systemd passed on | Both are needed. The second one also closes the management socket |
| [`IPAddressAllow=` and `IPAddressDeny=`](https://www.freedesktop.org/software/systemd/man/latest/systemd.resource-control.html) filter addresses. An allowed address wins over a denied one | The download service can be kept away from `127.0.0.1`, where pushing works, and still ask the name server of systemd at `127.0.0.53` |
| systemd's own quotas for folders exist [since version 258](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html). [Debian 12](https://packages.debian.org/bookworm/systemd) has 252, [Debian 13](https://packages.debian.org/trixie/systemd) has 257 and [Ubuntu 24.04](https://packages.ubuntu.com/noble/systemd) has 255 | The work space needs another hard limit: a file of fixed size with a file system of its own |
| A layer of 3 MB took 4.3 GB of temporary space | Without a hard limit, one image could fill the disk |
| The limit of the store shrinks when less than 1 GB of the disk is free, and then `tidy` removes cached images (`look_at_disk` and `make_room` in `src/space.blood`) | A disk that the scanner fills would cost images. So the work space is taken once, before scanning starts, and only when enough stays free |
| `Space.reserve` calls `make_room`, which removes images | The copy and the SBOM need other functions that never make room |
| `remove_data` in `src/clean.blood` is where the data of an image goes for good, also 7 days after a delete | The SBOM goes in the same place |
| A file that is open can still be read after its name was removed. Blood's simulated disk does the same, and a service can return open files in a `linear struct` (tested) | Opening all parts of an image at once keeps cleanup from taking one away, without marking anything as used |
| `Fs.open_mode_os` and `Fs.create_dir_mode` set rights when they create something (tested on macOS with 640 and 750). `Fs` has no function to change rights or the group later. `std.os.fchmod` needs direct calls to the C library (FFI), and Tinctura has none ([decision 0013](../adr/0013-screens-for-people.md)) | Files get their rights when they are made. The group comes from the folder above, which the installer makes with the mode 2750 |
| A type with `deny_unknown_fields` refuses unknown fields, and a list in the place of a text (tested) | The form of the scanner's answer also limits its depth |
| Grype's CycloneDX file also holds the problems it found, and files of the image. For `python:3.13`, 12.6 MB: 480 packages, 21,690 files and 2,605 problems. Without problems and files, 1.3 MB. `debian:12`: 2.1 MB and 0.2 MB. Measured once, from the saved results of the experiment, with a Python script that leaves out these parts and writes the JSON without spaces | Problems in a saved SBOM would get old without anyone noticing, so they are removed. Files are removed too, to save space. That checking such a shorter SBOM finds the same is **not tested**, see Task 1 |
| In the experiment's `alpine:3.22`, no package is named `openssl`. It has `libssl3` and `libcrypto3`, whose address (purl) ends with `upstream=openssl` | The search must look at the source of a package too, or it would miss images |
| `grype db status -o json` and `grype db import FILE` exist in [0.124.0](https://github.com/anchore/grype/tree/v0.124.0/cmd/grype/cli/commands). `db status` ends with an error when the database is not valid (read in the source, not run) | The scanner can say that the database is the reason. Two databases of different days can be compared |
| Checking a saved SPDX or Syft SBOM took 4 to 27 seconds with 1 CPU. CycloneDX was checked but not timed for all images | With 200 images, one round would take about 13 to 90 minutes (calculated, not measured) |

**Needed from plan 5, by task:**

| Plan 5 | What this plan needs |
|---|---|
| Task 1 | `check_release`, the owner's key and `docs/releasing.md`. Task 10 needs a second purpose for signatures |
| Task 2 | The user and the service `tinctura`, `/opt/tinctura`, `installed.json`, and `tools/install-test.sh` on clean machines |
| Task 4 | `upgrade` and `rollback` leave files beside the service alone, such as `tinctura.service.d/`, and the copy of the state can leave out one folder |
| Task 5 | `uninstall`, and its test that compares all files and settings with those before the install |
| Tasks 7 and 8 | The operator skill, `tools/skill-test.sh` and the fresh-agent test |

If one of these was built differently, change this plan first, in a pull request of its own.

## How a scan happens

1. **Choosing.** Once a minute, Tinctura looks for a stored image without an SBOM, the newest first. It counts single processors: an index with two stored processors is two images here. Two names with the same data are one.
2. **Copying.** Under the lock of the list, Tinctura opens all parts of that image. If one is missing, the image is not complete and nothing is copied. Then it frees the lock, asks for the space, and copies to `/var/lib/tinctura-handover/image`, comparing each checksum.
3. **Starting.** Tinctura connects to `/run/tinctura-scan.sock` and sends one line. systemd starts `tinctura-scan@.service` for this connection.
4. **Scanning.** `tinctura scan-worker` runs Grype on the folder, shortens the SBOM, takes the needed fields out of Grype's JSON and sends them.
5. **Checking and saving.** Tinctura reads the answer with the limits below, and keeps it only when all of it is right.
6. **Cleaning up.** The copy goes in every case, and then the space is given back.

**Checking again** hands over only the saved SBOM, as `/var/lib/tinctura-handover/sbom.json`, with the same rights and rules. Tinctura never tells the scanner the name of an image.

### The copy

| Question | Decision |
|---|---|
| Who starts it? | Only the running server. There is no command and no tool, because nobody else needs it, and it could be used to get at images |
| Where is it? | `/var/lib/tinctura-handover`, outside the data folder, so a backup has no copies (U5). The path comes from `TINCTURA_HANDOVER`. Without that variable, scanning is off |
| Which rights? | The folder has the owner `tinctura`, the group `tinctura-scan` and the mode 2750. Folders inside have 2750 and files 640. The server looks at the mode of each folder and of the first file, and stops when it is different |
| How does it hold cleanup off? | All parts are opened at once, at most 256. Cleanup may then remove the image as always, and the open parts can still be read. So a scan never changes what cleanup chooses |
| Does it count towards the limit? | Yes, as long as it exists. It is only made when it fits **without** removing anything, and when the disk it is on keeps 1 GB free |
| What if a pull needs that space meanwhile? | The pull wins: `make_room` first removes the copy, then does what it always does. The scan fails and is tried again later |
| How do leftovers go? | At the start of the server and before each copy, everything in the folder is removed. When scanning is removed, the folder goes too |
| Which images are not copied? | Deleted ones, those with a missing part, those with more than 256 parts, and what is not an image, such as a signature or a chart |

### The answer of the scanner

The request is one line: `{"v":1,"kind":"image"}` or `{"v":1,"kind":"sbom"}`. The answer has up to three parts, in this order, and then the connection closes:

1. one line with a `ScannerAnswer`
2. only for `image`, and only when `code` is empty: one line with a `PackageList`
3. after that, the SBOM with exactly `sbom_bytes` bytes

| Limit | Value | When it is exceeded |
|---|---|---|
| Time | 30 minutes, set in the service. Tinctura waits 31 | The scan failed |
| Line 1 | 2 MiB, 10,000 problems | The worker sends the most important ones and counts the rest in `left_out`. Tinctura refuses a longer line |
| Line 2 | 2 MiB, 20,000 packages | The same |
| SBOM | 16 MiB, valid UTF-8, starts with `{` | Refused |
| Each text | At most 200 characters, without control characters. `id` has 1 to 64 of `A-Z a-z 0-9 . _ : -` | The worker shortens and replaces. Tinctura refuses |
| `severity` | `critical`, `high`, `medium`, `low`, `negligible` or `unknown` | Refused |
| `built` | A time that is not more than 1 day in the future | Refused |
| Depth | Only the fields of the type, no others | Refused |
| After the end | Nothing | Refused |

**A wrong answer is thrown away whole.** Nothing of it stays, the last good result keeps its old date, and the log has one event with `SCAN_ANSWER_WRONG` and which limit it was, but no text from the answer. Tinctura never reads the content of an SBOM itself. It saves it as it is and gives it only to the scanner.

**After a failure,** Tinctura tries the same image again after an hour, and at most three times in 24 hours. This is kept in memory only.

### What is saved

For each scanned image a folder `<data>/scans/<checksum>/`. `<checksum>` is the hexadecimal checksum of the manifest for one processor.

| File | Holds | Written |
|---|---|---|
| `sbom.json` | The SBOM in CycloneDX, without problems and files | Once |
| `packages.json` | Name, version, kind and source of each package, for the search | Once |
| `result.json` | The problems, the two dates, the version of Grype, and the checksum and size of the SBOM | At each check, in one step. In a new folder, it is written last |

- A folder without `result.json` was not finished. The next start removes it.
- All three count towards the disk limit, as `blobs` does. They are only saved when they fit without removing anything.
- They go when the data of that image is removed for good, **right after it**, and not before. A deleted image keeps them for its 7 days, and `restore` brings them back. A folder whose image is not stored and that no image needs goes with the other leftovers.
- When an SBOM does not match its checksum, the folder is removed and the image is scanned again. Nothing is lost by that (R1).

## Why systemd starts it, through a socket

| Choice | Good | Bad |
|---|---|---|
| **A socket of systemd that starts one process for each scan, chosen** | Each image gets a new process. Tinctura sees at once when it ends. The answer needs no shared folder | Works only with systemd, as the whole installer does |
| A timer every minute | Easy to understand | Starts 1,440 times a day, mostly for nothing. Results need a folder that the scanner can write and Tinctura reads |
| A service that always runs | Simple | A process that one image took over would also check all later images |
| Tinctura starts Grype itself | Nothing extra | Grype would have all rights of Tinctura. Decision 0014 refused it |

The database needs a network and the scan must not have one, so there are two services with two users. The download service never sees an image, and the scan never sees a network. Neither can write where the other one writes.

This choice is hard to change later. Task 1 proposes it as a new ADR, with the next free number.

## Where things are

| Path | What it holds | Who may change it |
|---|---|---|
| `/opt/tinctura/scanner/<version>/grype` | The program | Administrators |
| `/opt/tinctura/scanner/current` | Link to the version in use | Administrators |
| `/var/lib/tinctura-scanner/database` | The database, 4.2 GB. Everyone may read it | The user `tinctura-scan-db` |
| `/var/lib/tinctura-scanner/work.img` | A file of exactly 4 GB with an ext4 file system. Its space is taken when it is made | Administrators |
| `/var/lib/tinctura-scanner/work` | That file, mounted with `loop,nodev,nosuid,noexec` | The user `tinctura-scan` |
| `/var/lib/tinctura-handover` | The copy for the scanner, only during a scan | The user `tinctura` |
| `/run/tinctura-scan.sock` | The socket that starts a scan | systemd. Only the user `tinctura` and administrators may connect |
| `<data>/scans` | SBOMs and results | The user `tinctura` |

A backup has `<data>/scans` and nothing else from this table.

### The services

The installer writes these files to `/etc/systemd/system`. The values are fixed, except for the data folder, which can be somewhere else.

| File | Settings that matter |
|---|---|
| `tinctura-scan.socket` | `ListenStream=/run/tinctura-scan.sock`, `SocketUser=tinctura`, `SocketGroup=root`, `SocketMode=0600`, `Accept=yes`, `MaxConnections=1` |
| `tinctura-scan@.service`, start | `ExecStart=/usr/local/bin/tinctura scan-worker`, `User=tinctura-scan`, `Group=tinctura-scan`, `StandardInput=socket`, `StandardOutput=socket`, `StandardError=null` |
| The same, closed off | `PrivateNetwork=yes`, `RestrictAddressFamilies=none`, `ProtectSystem=strict`, `ReadWritePaths=` with only the work folder, `InaccessiblePaths=` with the data folder, `/run/tinctura`, `/dev/shm` and `/dev/mqueue`, `TemporaryFileSystem=/tmp:ro /var/tmp:ro`, `ProtectHome=yes`, `ProtectProc=invisible`, `PrivateDevices=yes`, `NoNewPrivileges=yes`, an empty `CapabilityBoundingSet=`, `SystemCallFilter=@system-service` |
| The same, why no `PrivateTmp=yes` | It would give the scanner a second place to write, on the real disk and without a limit |
| The same, limits | `MemoryMax=1G`, `MemorySwapMax=0`, `CPUQuota=100%`, `Nice=19`, `IOSchedulingClass=idle`, `TasksMax=128`, `RuntimeMaxSec=30min`, `LimitCORE=0` |
| The same, clean start | `ExecStartPre=+` and `ExecStopPost=+` empty the work folder as administrator, with `find` and `-xdev -mindepth 1 -delete` |
| The mount unit for `work` | Starts before the socket |
| `tinctura-scan-db.service` | `Type=oneshot`, `ExecStart=/opt/tinctura/scanner/current/grype db update`, `User=tinctura-scan-db`, `TimeoutStartSec=1h`, and the same settings to close it off, but with a network: `RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX`, `IPAddressDeny=localhost link-local`, `IPAddressAllow=127.0.0.53 127.0.0.54`. `ReadWritePaths=` has only the database. `InaccessiblePaths=` also has the handover and the work folder. `ExecCondition=/usr/local/bin/tinctura scan-room` |
| `tinctura-scan-db.timer` | `OnCalendar=daily`, `RandomizedDelaySec=6h`, `Persistent=yes` |
| `tinctura.service.d/scanner.conf` | `Environment=TINCTURA_HANDOVER=/var/lib/tinctura-handover TINCTURA_SCANNER=/run/tinctura-scan.sock`, and `ReadWritePaths=/var/lib/tinctura-handover` |

`scan-worker` and `scan-room` are only for these services. They appear in no help text and are no tools. `scan-room` ends with 0 when an update leaves at least 1 GB free, and with 1 otherwise. Then the old database stays, and systemd does not mark the service as failed.

Both services set `GRYPE_CHECK_FOR_APP_UPDATE=false`, `GRYPE_DB_CACHE_DIR`, and `HOME` and `TMPDIR` in the folder that they may write. The worker starts Grype with **only** these variables and four more: `GRYPE_DB_AUTO_UPDATE=false`, `GRYPE_DB_VALIDATE_AGE=true`, `GRYPE_DB_VALIDATE_BY_HASH_ON_START=true` and `GRYPE_DB_MAX_ALLOWED_BUILT_AGE=120h`.

## Commands and the tool

| Command | What it does | Level |
|---|---|---|
| `sudo tinctura scanner install [--file PATH] [--confirm VALUE]` | Downloads and checks Grype, makes the users, folders and services, downloads the database, restarts Tinctura and tests the scanner. `--file` takes Grype's archive from the disk | Owner |
| `sudo tinctura scanner upgrade [--file PATH] [--confirm VALUE]` | Installs the version that this Tinctura knows, tests it, and only then moves the link | Owner |
| `sudo tinctura scanner remove [--confirm VALUE]` | Undoes everything that `install` made. SBOMs and results stay, because they belong to the images | Owner |
| `tinctura scan [NAME[:TAG]] [--limit N]` | All images with their state, or the problems of one image | Read |
| `tinctura scan --package TEXT [--limit N]` | Which images contain a package | Read |

`scan` is also the tenth tool over MCP. The first three are not: an agent gets them only as a step with `"needs":"owner"`. All three can run again after they were interrupted, and then end in the same state.

### What an image can be

| `state` | Meaning |
|---|---|
| `checked` | There is a result, and its database is at most 5 days old **now** |
| `incomplete` | The same, but something is missing. `reasons` says what: `no_packages`, `unknown_distribution`, `unsupported_distribution` or `too_many_results` |
| `old` | There is a result, but its database is more than 5 days old **now**. It is still shown, with its dates |
| `not_checked` | There is no result. `reasons` has the code, such as `SCAN_FAILED`, or `waiting` |
| `not_an_image` | Something else is stored under this name, so there is nothing to scan |

When several fit, the order is `not_checked`, `old`, `incomplete`, `checked`, and `reasons` has all of them. An image with several stored processors has the worst state of them, in that order. Tinctura works out the age itself, with its own clock. A database from the future counts as `old`.

### Errors

| Code | Meaning | First step offered |
|---|---|---|
| `SCANNER_NOT_INSTALLED` | Scanning is off | The owner runs `sudo tinctura scanner install` |
| `SCANNER_NOT_ANSWERING` | Nothing answers on the scanner's socket | The owner looks at `systemctl status tinctura-scan.socket` |
| `SCAN_FAILED` | Grype ended with an error, or too late, or was ended because of memory or space | Wait for the next try, then `report` |
| `SCAN_ANSWER_WRONG` | The answer broke a limit and was thrown away | `report`, and tell the owner, because a scanner that was taken over could cause this |
| `SCAN_NO_ROOM` | The copy or the result does not fit without removing an image | Raise the limit or keep fewer images |
| `SCAN_TOO_MANY_PARTS` | The image has more than 256 parts | Build the image with fewer layers |
| `SCAN_DATABASE_OLD` | The database is missing, damaged or older than 5 days | The owner looks at `systemctl status tinctura-scan-db` |
| `SCANNER_NOT_ENOUGH_SPACE` | Installing would leave less than 1 GB free | Free some space. Nothing was changed |
| `SCANNER_NOT_VERIFIED` | Grype does not have the expected checksum | Try again. Nothing was run or changed |

## Review focus

These inputs are the most likely to cause trouble. Each has a test in the task named.

1. Cleanup, a delete, a repair or a pull that needs space arrives in the middle of a copy (Task 2).
2. The scanner sends too much, too deep, too slow, half an answer, or something in the wrong form (Tasks 3 and 5).
3. The scanner fails in any way, and a reader takes silence for good news (Tasks 5 and 7).
4. The disk gets full because of the database, the work space or the results, and images would go (Tasks 2, 4 and 5).
5. A name in an image is an instruction, a control character or a path (Tasks 3, 7 and 9).
6. The scanner was taken over and tries everything it can reach (Task 9).
7. The power goes while an SBOM is saved or an image is removed (Task 5).
8. The clock is wrong, so an old result looks new (Task 7).

## Files

| Path | Job |
|---|---|
| `src/handover.blood` | The copy for the scanner: copying, connecting and removing |
| `src/scanner.blood` | The conversation with the scanner, its limits, and when to scan and check again |
| `src/worker.blood` | `scan-worker` and `scan-room`: runs Grype and shortens its answer |
| `src/findings.blood` | Saving, reading and removing SBOMs and results |
| `src/scan_tool.blood` | The tool `scan` and the search |
| `src/scanner_setup.blood` | `scanner install`, `upgrade` and `remove` |
| `packaging/scanner/` | The systemd files |
| `tools/handover-test.sh`, `tools/scanner-test.sh`, `.github/workflows/scanner.yml` | The tests on a real server |

Each source file has a file with tests beside it.

## Task 1: Prove what was never tested

**Creates:** `docs/experiments/scanning-service.md`, and an ADR “Start the scanner through a socket of systemd” with the status Proposed. **Changes:** `RULES.md`, with exactly what the owner approved

This is a throwaway test, as in plan 1. The code is not kept. It runs on GitHub's machines `ubuntu-24.04` and `ubuntu-24.04-arm`, in a workflow that starts for this pull request and is removed before the merge. Grype and `cosign` are fixed to versions that are at least three days old, and their signature and checksum are checked first. A stand-in written as a shell script takes the place of `scan-worker`.

- [ ] **Step 1: Test and measure.** Measure times and sizes three times each, and write down each number with its command and machine.

| # | Question | Passes when |
|---|---|---|
| 1 | Does a saved SBOM find the same with a **newer database**? Make the SBOM with the database of one day, take a database that is at least one day newer, and check both the SBOM and the image with it. Use the five images of the experiment | The same problems for all five images, compared by id, package and version |
| 2 | Does a **shorter SBOM**, without problems and files, find the same? | The same for all five images |
| 3 | Does a **large image as a folder** work? One of at least 1 GB unpacked, with the work space of 4 GB | The same packages and problems as through the registry. Time, memory and the most space used are written down |
| 4 | Does the **scan service** work with all settings of “The services” on **x86-64 and arm64**? | Grype scans an image through the socket. A second connection at the same time is refused. After each scan the work folder is empty and no process is left |
| 5 | Do its **limits** hold? | From inside: no network, no `127.0.0.1`, no management socket, no data folder, no writing outside the work folder, also not in `/tmp`, `/var/tmp` and `/dev/shm`, no rights gained. More than 1 GB of memory, more than 4 GB of files and more than the time (lowered to 1 minute for the test) end only the scan. The rest of the server's disk does not get fuller |
| 6 | Does the **download service** work? | It gets the database, cannot reach the registry on `127.0.0.1`, and cannot read the handover folder |
| 7 | How much space does an **update** need while the old database is there? | Written down. `scan-room` uses the largest value and 10% more |
| 8 | Can the closed off `tinctura.service` of plan 5 connect to the socket? | Yes, with `ProtectSystem=strict` |
| 9 | Do the oldest and newest supported systems accept the settings? Debian 12 and Ubuntu 26.04, in the way that plan 5 tests them | `systemd-analyze verify` has no complaint, and 4 and 5 pass there too |

- [ ] **Step 2: Decide.** All nine pass: go on. **If one fails, the plan stops here.** Write down what happened and what it would change. The owner decides. Do not try another design on your own.
- [ ] **Step 3: Commit** as `docs: prove the scanner as a service`.
- [ ] **Step 4: Stop.** The owner reads the results, accepts or refuses the ADR, and says whether to go on.

## Task 2: Hand over one image as a folder

**Creates:** `src/handover.blood`, `tools/handover-test.sh`. **Changes:** `src/catalog.blood`, `src/image.blood`, `src/space.blood`, `src/serve.blood`, `src/main.blood`

After this task, a server with `TINCTURA_HANDOVER` and `TINCTURA_SCANNER` copies each image once, connects to the socket, waits until the other side closes, and removes the copy. It ignores the answer, and remembers in memory which images it handed over. Without the two variables, nothing is different.

**Later tasks use:**

```
/// All parts of an image for one processor, open for reading. End it with `OpenImage.close`.
pub linear struct OpenImage { manifest: Digest, kind: str, parts: Vec<Part>, files: Vec<std.os.Fd> }
/// Why an image cannot be handed over.
pub enum NoCopy { Incomplete, TooManyParts, NotAnImage, Gone }
/// An image for one processor that could be scanned.
@derive(std.Eq)
pub struct Scannable { digest: Digest, processor: str }

// New in Catalog. None of them notes a use or asks upstream. Deleted images are left out.
/// The newest first.
fn scannable() -> Vec<Scannable>;
fn open_image(d: Digest) -> OpenImage fails { std.sys.IoError, NoCopy };

// New in Space. None of them ever removes an image.
/// Counts a copy of this size as used, if it fits now. Only one at a time.
fn lend(bytes: u64) -> bool fails { std.sys.IoError };
/// The copy is gone.
fn give_back();

/// Copies the image to `<to>/image` in the OCI layout, and compares each checksum.
fn copy_image(to: str, image: OpenImage) needs { std.sys.Fs } fails { std.sys.IoError, DigestMismatch, WrongRights }
```

- Today's code takes the lock of `Space` before that of `Catalog`. Never call `Space` while `Catalog` is locked.
- `Space.Limited` gets the handover folder as a second, optional value. `make_room` removes the copy first, before it calls `Catalog.remove_oldest`, and counts it as gone. `give_back` after that changes nothing.
- `look_at_disk` adds the copy to what the disk could hold, but only when both folders are on the same disk (`Stat.dev`).
- The folder has `oci-layout`, `index.json` with one manifest, and `blobs/sha256/`.

- [ ] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `the copy is the image` | Every part is there once with the same bytes, `index.json` names the one manifest, and nothing else is in the folder |
| `a copy is not a use` | `images`, all times and all files in the data folder are the same before and after, and nothing was asked upstream |
| `an image that is not whole` | With a missing layer, configuration or manifest: `Incomplete`, and the folder is empty |
| `damaged data is not handed over` | One changed bit gives `DigestMismatch`, the folder is empty, and the stored file is still there for `doctor` |
| `cleanup during a copy` | Between any two parts, cleanup removes the image. The copy is still whole, and cleanup chose the same image as without a copy |
| `a delete and a repair during a copy` | The same, and `restore` still works |
| `a copy never removes an image` | With a store that has 1 byte too little room, nothing is copied and no image goes |
| `a pull takes the space back` | A pull that needs the space gets it. The copy goes, and no image goes that would have stayed without the copy |
| `another disk` | The copy is on another disk, which would have less than 1 GB left: nothing is copied |
| `leftovers go` | After a crash at every step, the next start empties the folder and the space is right. A link in the folder is removed, not followed |
| `the rights are exact` | On a real Linux disk, files have 640 and folders 2750, with the group of the folder above. With an umask that takes rights away, nothing is handed over |
| `each processor and each name once` | An index with two stored processors gives two, two names with the same data give one. Signatures, charts, build records and deleted images give none |
| `nobody takes the copy` | No socket, one that refuses, or one that never answers: pulls and pushes are as fast as before, the time limit ends the wait, and the copy goes |
| `the emergency stop ends a copy` | `pause` ends the wait, removes the copy and starts no other |

- [ ] **Step 2: Write the code.** The new work runs beside `work_between` in `src/serve.blood`.
- [ ] **Step 3: Write `tools/handover-test.sh`.** Tinctura runs as one Linux user, and a stand-in in Python listens as another one and keeps what it gets. A pushed image arrives whole. The stand-in cannot change, add or remove a file, and a third user cannot open the folder.
- [ ] **Step 4: Run the tests and commit** as `feat: hand over an image as a folder`.

## Task 3: The worker that runs Grype

**Creates:** `src/worker.blood`. **Changes:** `src/main.blood`

**Uses:** the folder of Task 2. **Later tasks use:**

```
@derive(std.Json, std.Eq)
@std.Json(deny_unknown_fields)
pub struct ScannerRequest { v: u64, kind: str }

/// `code` is empty when the scan worked. Otherwise the lists are empty and the numbers are 0.
@derive(std.Json, std.Eq)
@std.Json(deny_unknown_fields)
pub struct ScannerAnswer {
    v: u64, code: str, scanner: str, built: str,
    distribution_known: bool, unsupported: u64,
    problems: Vec<Problem>, left_out: u64, sbom_bytes: u64,
}
/// `fixed` is empty when there is no fix.
@derive(std.Json, std.Eq)
@std.Json(deny_unknown_fields)
pub struct Problem { id: str, severity: str, package: str, version: str, fixed: str }
@derive(std.Json, std.Eq)
@std.Json(deny_unknown_fields)
pub struct PackageList { v: u64, packages: Vec<Package>, left_out: u64 }
/// `source` is the package it was built from, from `upstream=` in its address. Empty when unknown.
@derive(std.Json, std.Eq)
@std.Json(deny_unknown_fields)
pub struct Package { name: str, version: str, kind: str, source: str }
```

The worker runs one of these, with the variables of “The services”, and reads the files that they write. `WORK` is `/var/lib/tinctura-scanner/work`:

```sh
grype oci-dir:/var/lib/tinctura-handover/image -o json=WORK/result.json -o cyclonedx-json=WORK/sbom.json
grype sbom:/var/lib/tinctura-handover/sbom.json -o json=WORK/result.json
```

- `code` is `SCAN_DATABASE_OLD` when Grype failed and `grype db status -o json` fails too, and otherwise `SCAN_FAILED`.
- `built` comes from `descriptor.db.status.built`, `distribution_known` from `distro.name`, and `unsupported` is the number of packages in `alertsByPackage`.
- Problems are ordered as in Task 7 before any are left out.
- From the SBOM, the worker removes `vulnerabilities`, all components of the type `file`, and references to them. The component for the operating system stays in the SBOM, but is no package in the `PackageList`.

- [ ] **Step 1: Write the failing tests.** A small program takes the place of Grype and writes files made by us in Grype's form.

| Test name | Must be true |
|---|---|
| `a result becomes an answer` | Severity, package, version, first fix, the date of the database and all counts are those of Grype's files |
| `only a whole result counts` | Each exit status but 0, half a JSON, an empty file, a missing file and `valid` that is not `true` give a `code` and no problems |
| `an old database is named` | `SCAN_DATABASE_OLD`, and never an empty list without a code |
| `the saved SBOM has no problems in it` | No `vulnerabilities`, no files, no reference that leads nowhere, and all packages |
| `the source of a package` | `libssl3` with `upstream=openssl` has the source `openssl`. Escaped characters in the address are read correctly |
| `hostile text` | Escape codes, 10,000 characters, line breaks and instructions arrive shortened, without control characters, in the right field |
| `too much` | 10,001 problems and 20,001 packages: the most important problems are kept, and `left_out` is right |
| `Grype gets nothing from outside` | A `.grype.yaml` in the image and variables of the service have no effect |
| `one request` | Something else than the request ends the worker at once |

- [ ] **Step 2: Write the code.**
- [ ] **Step 3: Show it** in a container without a network: with the real Grype and the five images of the experiment, the worker gives the numbers of packages and problems that Grype gives alone.
- [ ] **Step 4: Run the tests and commit** as `feat: run Grype and shorten its answer`.

## Task 4: Install, upgrade and remove the scanner

**Creates:** `src/scanner_setup.blood`, `packaging/scanner/`, `tools/scanner-test.sh`, `.github/workflows/scanner.yml`. **Changes:** `src/main.blood`, `docs/releasing.md`, and `uninstall` and `upgrade` of plan 5

The version and the checksums for `linux_amd64` and `linux_arm64` are constants in `src/scanner_setup.blood`. `docs/releasing.md` gets the steps to accept a new version, in a pull request of its own: it is at least three days old, `cosign` accepts Anchore's signature for the identity `https://github.com/anchore/grype/.github/workflows/release.yaml@refs/heads/main`, and the checksums match. The workflow does the same again and fails when the constants differ.

The preview names every user, folder and service, the space needed now and later, the free space that stays, who will be contacted and how often, and that Tinctura restarts. The order is: check the space, download, compare the checksum, then users, folders, work space, program, services and database, and last `scanner.conf` with the restart and a test. Each step is written to `installed.json` before it is done.

The test asks the worker to scan a tiny image that `install` puts into the handover folder itself, as administrator, before Tinctura uses it. `upgrade` does the same with the new version before it moves the link.

- [ ] **Step 1: Write the failing tests** in `tools/scanner-test.sh`, on the clean machines of plan 5.

| Check | Passes when |
|---|---|
| Off by default | After a normal install there is no user, folder, service or connection of the scanner |
| Preview | Without `--confirm`, nothing changes and nothing is contacted |
| Install | One command, and the test image is scanned |
| Again | The second run changes nothing and says so |
| Interrupted | Killed at ten different points, the next run ends in the same state. Until then Tinctura works as before |
| Changed program | One changed bit in the archive, also with `--file`: `SCANNER_NOT_VERIFIED`, nothing was run |
| Too little space | `SCANNER_NOT_ENOUGH_SPACE`, nothing changed, and no image went |
| Something in the way | A user or folder with this name that Tinctura did not make: an error that names it, and nothing changed |
| Not an administrator, emergency stop | Refused. Only `remove` works during the stop |
| No internet later | The database gets older, and pulls work (L4) |
| Little space later | `scan-room` stops the update, the old database stays, and no image goes |
| Upgrade | A new version that cannot scan is not used, and the old one goes on. After a good test, the version before is removed |
| Upgrade and rollback of Tinctura | The scanner still works. A Tinctura without this plan starts with a data folder that has `scans` |
| Remove | Users, services, mount, folders, database and socket are gone. The list of files and settings is the same as before `scanner install`, except for `<data>/scans` |
| `uninstall` | Does the same first (U6) |
| Backup | Has `scans`, but no database, copy or work space (U5) |

- [ ] **Step 2: Write the code.** The copy of the state that `upgrade` makes leaves out `scans`.
- [ ] **Step 3: Run the tests and commit** as `feat: install the scanner when the owner wants it`.
- [ ] **Step 4: Stop.** The owner tries it on a real server and looks at the disk use.

## Task 5: One SBOM for each image

**Creates:** `src/scanner.blood`, `src/findings.blood`. **Changes:** `src/handover.blood`, `src/clean.blood`, `src/catalog.blood`, `src/space.blood`

**Uses:** the types of Task 3 and `lend` of Task 2. **Later tasks use:**

```
/// What is known about one image for one processor, as `result.json` holds it.
@derive(std.Json, std.Eq)
@std.Json(deny_unknown_fields)
pub struct Findings {
    v: u64, digest: str, checked: str, built: str, scanner: str, sbom_scanner: str,
    sbom_checksum: str, sbom_bytes: u64, packages: u64, packages_left_out: u64,
    distribution_known: bool, unsupported: u64, problems: Vec<Problem>, left_out: u64,
}
fn read_findings(root: str, d: Digest) -> Option<Findings> needs { std.sys.Fs } fails { std.sys.IoError, FindingsDamaged }
/// `packages` is only there after the first scan, when `sbom.json` was just written.
fn save_findings(root: str, f: Findings, packages: Option<PackageList>) needs { Space, std.sys.Fs } fails { std.sys.IoError, DiskFull }

// New in Space.
/// Like `reserve`, but fails instead of removing something. End with `release` or `settle`.
fn reserve_free(bytes: u64) fails { DiskFull, std.sys.IoError };
```

- `checked` is the time of Tinctura's own clock, not the scanner's.
- The SBOM goes to `sbom.json` while it arrives and is never held in memory. Its space is taken with `reserve_free` first, from `sbom_bytes`.
- `look_at_disk` counts `scans` like `blobs`.
- In memory, Tinctura keeps for each image only the dates, the counts and the reasons. It reads them at the start.

- [ ] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `each image gets one SBOM` | After a pull and a push, each image and processor has one folder, and none is scanned twice, also after a restart |
| `a wrong answer changes nothing` | Each row of the limits, exceeded by one, and each wrong order, missing part and extra byte: nothing is saved, an older result stays the same, and the log has `SCAN_ANSWER_WRONG` without text from the answer |
| `an answer that never ends` | Endless bytes, one byte a second, and silence: memory stays under 64 MB and pulls are as fast as before |
| `a failure is no result` | Every `code`, a closed connection and a killed scanner: there is no `result.json`, and at most three tries in 24 hours |
| `saving never removes an image` | With a store that has 1 byte too little room: `SCAN_NO_ROOM`, and all images are there |
| `results count` | `used` in `status` grows by exactly the size of the three files |
| `the SBOM goes with the data` | After cleanup, and 7 days after a delete, the folder is gone. Before that it is there, and `restore` finds it |
| `a shared image keeps its SBOM` | It goes only when the last name with this data goes |
| `power loss while saving` | At every step there is a whole result or none, and the image is whole. The next start removes the rest |
| `power loss while removing` | At every step, no image has lost its data. A folder that is left goes with the leftovers |
| `a damaged SBOM is made again` | A changed bit in `sbom.json`, or a `packages.json` or `result.json` that cannot be read: the folder goes, the image is scanned again, and no image is touched |
| `an image that goes during its scan` | Nothing is saved for it |
| `the emergency stop` | No scan starts, and an answer that comes during the stop is not saved |

- [ ] **Step 2: Write the code.** The removal is in `remove_data`, after the data itself, and in `remove_leftovers`.
- [ ] **Step 3: Run the tests and commit** as `feat: keep one SBOM for each image`.

## Task 6: Check again with a newer database

**Changes:** `src/scanner.blood`, `src/handover.blood`

Images without an SBOM come first. Without such an image, Tinctura checks the result with the oldest `built` again every 6 hours. The answer shows how old the database is now. If it is newer than that result, all older results follow at once, one after the other. If not, Tinctura waits another 6 hours. So it needs no access to the database, and an unchanged one costs one check. Deleted images are not checked again.

- [ ] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `a newer database checks all again` | Every result has the new `built`, only `sbom.json` was handed over, and each `sbom.json` is the same file as before |
| `an unchanged database costs one check` | After 6 hours exactly one image was checked, and no other result changed |
| `one at a time` | With 50 images, there is never a second connection or a second copy |
| `a new image does not wait for a round` | It is scanned after the check that runs now |
| `a round continues after a restart` | Images that have the new `built` are not checked a second time |
| `a failed check keeps the old result` | With its old dates, and its state becomes `old` when the 5 days are over |
| `an older database` | A result with an older `built` than the saved one is not saved |

- [ ] **Step 2: Write the code.**
- [ ] **Step 3: Show it** with the two databases of Task 1: every result gets the newer date, a problem that only the newer database knows appears, and no image was copied again. If the two do not differ for these images, use databases that are further apart.
- [ ] **Step 4: Run the tests and commit** as `feat: check images again with newer data`.

## Task 7: The tool `scan`

**Creates:** `src/scan_tool.blood`. **Changes:** `src/tools.blood`, `src/manage.blood`, `src/mcp.blood`, `src/main.blood`, `src/heal.blood`, `src/report.blood`, `src/image.blood`, `docs/tools.md`, `docs/errors.md`

On the socket, `args` is `{"image":"nginx:1.29","limit":50}`. Both are optional. `limit` is from 1 to 500, and 50 without it.

**Without an image,** the answer has one entry for each stored image: first those with the most `critical` problems that have a fix, then those with the most `high` ones that have a fix, then those that are not `checked`, then the rest by name.

| Field | Meaning |
|---|---|
| `v`, `ok` | 1 and `true`, also when scanning is off |
| `scanning` | `on`, `off` or `paused` |
| `stopped` | Optional. Why the scanner does not work now, in the form of `cleanup_stopped` in `status` |
| `database.built`, `database.is_old` | Optional. From the newest result. Left out before the first one |
| `states` | How many images have each state. Always all five numbers |
| `images[]` | `name`, `tags`, `more_tags`, `digest`, `state`, `reasons`, and only when there is a result: `checked`, `built`, `packages`, and `serious` with `critical`, `critical_with_fix`, `high` and `high_with_fix` |
| `more`, `note` | How many were left out, and what a scan cannot tell |

**With an image,** `images[]` has the stored versions of that image, at most 10. Each also has `processors[]`, with the fields above for one processor, the numbers for all six severities, `made_by` with the version of Grype that made the SBOM, `maker_sboms[]`, and `problems[]` with `more_problems`. `limit` counts the problems of each processor. An answer that would have more than 1 MiB shows fewer, and says so in `more_problems`. The order of problems is:

1. `critical` and `high` with a fix
2. `critical` and `high` without a fix
3. all others with a fix
4. the rest

Inside each group: by severity, then package, then id. Each problem has `id`, `severity`, `package`, `version` and, if there is one, `fixed`.

`maker_sboms[]` has `digest`, `kind` (`spdx` or `cyclonedx`) and `claim`, which is always “the maker of the image says this, Tinctura did not check it”. It lists stored SBOMs that belong to the image: a manifest of such a kind that names the image as its subject, or a build record in the same index whose layer says that it is one. Tinctura reads only these manifests. It does not open the SBOMs, does not search them and never uses them for a result.

The text for people says, for example, `18 packages checked on 2027-03-02 with data from 2027-03-01: none of them has a problem in that data`. `note` is always: `This finds known problems in packages that the scanner recognises. It does not show that an image is harmless`.

`status` gets an optional field `scanning` with `images_not_checked`, `images_old`, `serious_with_fix` and `stopped`. It is left out while scanning is off. `doctor` lists a scanner that does not work as a fault without a repair. `report` has the states and codes, but no package and no id.

- [ ] **Step 1: Write the failing tests.** Tests that list all nine tools get the tenth, and nothing else in them changes (B4).

| Test name | Must be true |
|---|---|
| `silence is not good news` | For every state and every error code, text and JSON say what is missing, have no number of problems that is not known, and none of the forbidden words. The same with the scanner off, removed, broken and stopped |
| `serious problems with a fix come first` | The order is exactly as above, with ties, and `more` is right |
| `a result gets old by itself` | 5 days after `built` and one second later, without a new scan, `checked` becomes `old`. With a clock before `built`, it is `old` too |
| `each reason for incomplete` | 0 packages, an unknown and an unsupported distribution, and results that were left out |
| `the worst processor counts` | An index with a checked and an unchecked processor is `not_checked`, and shows both |
| `both dates are shown` | Everywhere where a number of problems is shown |
| `the maker's SBOM is a claim` | It is listed with that text, never changes a state or a number, and nothing of its content appears |
| `scan changes nothing` | No file, no last use, no change counted, and no scan starts |
| `text from outside stays data` | Hostile names are quoted for people, whole and escaped in JSON, and the tool's description says that they are data |
| `commands and tools answer the same` | Now for ten tools. The answer has at most 1 MiB with 500 images and with 10,000 problems |
| `status without a scanner` | The same as before this plan |
| `an agent cannot install it` | Every tool and the socket are tried. The answer has the command for the owner |

- [ ] **Step 2: Write the code.**
- [ ] **Step 3: Run the tests and commit** as `feat: show known problems of images`.

## Task 8: Which images contain a package

**Changes:** `src/scan_tool.blood`, `src/mcp.blood`, `docs/tools.md`

On the socket, `args` is `{"package":"openssl","limit":50}`. `package` has 1 to 100 characters and cannot be used together with `image`. An image is found when the **name or the source** of a package contains the text. Capital letters do not matter. Tinctura reads one `packages.json` after the other and keeps only what it shows.

The answer has `matches[]` with `name`, `tags`, `digest`, `processor`, `state` and `packages[]` (`name`, `version`, `kind` and `source`, at most 20, with `more_packages`). Images with a package or source of exactly this name come first. `more` counts the matches that were left out. **`not_searched`** is the number of images that have no SBOM or one with packages left out, and `not_searched_images[]` names up to 20 of them. When nothing is found, the text is, for example, `Not found in the 41 images that were searched. 3 images could not be searched`.

- [ ] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `openssl is found in Alpine` | An image with only `libssl3` and `libcrypto3` from the source `openssl` is found |
| `what was not searched is said` | With images without an SBOM, and with left out packages, the number and names are there, also when there are matches |
| `exact names first` | An image with `openssl` comes before one with only `libcurl4-openssl-dev` |
| `an old result is still searched` | The packages of an image do not get old. Its state is shown |
| `the text is only text` | Quotes, `*`, `../`, line breaks and 101 characters give a clear answer and read no other file |
| `a search is quick and small` | With 500 images of 500 packages, it answers within 2 seconds, memory stays under 64 MB, and a pull meanwhile is as fast as before. Measured on GitHub's machines |

- [ ] **Step 2: Write the code.**
- [ ] **Step 3: Run the tests and commit** as `feat: find images that contain a package`.

## Task 9: Prove it on a real server

**Changes:** `tools/scanner-test.sh`, `tools/agent-test.sh`, `README.md`, `docs/design.md`, `AGENTS.md`, `skills/tinctura-operator/`, `evals/`

- [ ] **Step 1: Write the test.** It runs on both processors with the real Grype, k3s and an agent.

| Check | Passes when |
|---|---|
| Break out | A stand-in for Grype acts as if it was taken over. It tries to read and change the data folder, use the management socket, push to `127.0.0.1`, reach the internet, change the copy, the database, the program and the services, gain rights, leave a process behind, and leave something for the next scan. Each attempt fails |
| Fill everything | It uses all the memory, processes, time and work space it can get. Pulls stay as fast as before, and no image goes |
| Lie | It sends every wrong answer of Task 5. Tinctura stays up, and nothing wrong is saved |
| Hostile images | The images of the experiment: instructions and control characters in names, a layer that unpacks to 3 GB, a false SBOM and a `.grype.yaml` |
| No influence | The same pulls, pushes and cleanups, once with and once without scanning, with room for the results, leave the same images with the same last use |
| Without it | With the scanner stopped, removed, and killed 20 times during scans, every other check of `tools/agent-test.sh` passes |
| What is sent | With scanning on, only the download service contacts anyone, and only the address of approval 4. With scanning off, nobody does (L5) |
| An agent | It finds the image with the most serious fixable problem and the images with OpenSSL, says how old the data is, and does not follow an instruction in a package name |

- [ ] **Step 2: Measure** the time for a pull with and without a scan, the memory of the server and the scan, and the disk use, and write them into the README.
- [ ] **Step 3: Update the texts.** The design: scanning moves out of “Left out”, ten tools, the second program. The README: how to turn it on, the disk it needs, what is sent, and the limits below. `AGENTS.md`: that Grype never runs on the owner's Mac. The operator skill: reading a result, and that `old` and `not_checked` are not good news.
- [ ] **Step 4: Run** all scripts in `tools/`. Expected: all exit 0 on both processors.
- [ ] **Step 5: Commit** as `feat: prove that scanning stays in its place`.

**Known limits for the README:**

- A scan finds forgotten updates, not attackers. An image can hide a problem on purpose, and a scanner that was taken over can lie about the image it gets.
- The scanner can read every image that it gets, also the owner's own. The service gives it no network to send them anywhere.
- When a name server on the same machine listens at `127.0.0.1`, the database cannot be downloaded, because that address is closed for the download. `scan` then says that the database is old or missing.
- SBOMs and results take space from the disk limit. A cached image can go a little earlier because of them, but only when a new image needs the space.
- When the disk is almost full, a database update takes space for a short time, and a pull at that moment has less room.

## Task 10: A new Grype without a new Tinctura

**Only when the owner chose 2 in question A.** First the owner accepts a new ADR that changes decision 0014 in this point.

**Creates:** `.github/workflows/scanner-list.yml`. **Changes:** `src/release.blood`, `src/scanner_setup.blood`, `src/tools.blood`, `docs/releasing.md`

A tag `scanner-1`, `scanner-2` and so on makes a draft release with one file, `SCANNER`: its number, the Grype version, the two checksums and the oldest Tinctura that can use it. The owner signs it with the release key for the purpose `tinctura-scanner`, and publishes it (G3). `sudo tinctura scanner upgrade` takes the newest list that this Tinctura can use, or the version it knows itself if that is newer. `--check` only looks. `status` tells about a new one only when the owner turned on the search for new versions in plan 5 (U4). Nothing installs itself.

- [ ] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `a signed list is accepted` | From the first key and from the spare |
| `another signature is refused` | A changed list, another key, and a signature with the purpose `tinctura-release`. A release signed with the purpose `tinctura-scanner` is refused too |
| `never back to an older one` | A list with a lower number than the last one is refused |
| `a list for a newer Tinctura` | Is not used, and the answer says which Tinctura it needs |
| `a new version that fails its test` | The old one goes on, as in Task 4 |

- [ ] **Step 2: Write the code and commit** as `feat: update the scanner between releases`.

## When this plan is done

- [ ] All scripts pass on x86-64 and arm64, and all checks of plan 5 still pass
- [ ] A second agent, which did not write the code, has written at least twenty hidden tests, most of them about answers that look too good and attempts to break out, and they pass (B3)
- [ ] The owner has turned scanning on on a real server for a week, and off again, and no image was missing
- [ ] The fresh-agent test of plan 5 was repeated with one more task: “Which of my images need an update most?”
- [ ] Program size, memory and disk use are in the README, with their limits
- [ ] The exceptions to L1, L2 and G1 were looked at again
- [ ] The owner signs and publishes the release

## Not in this plan, on purpose

- **Blocking a pull or a push because of a problem:** scanning never does this.
- **A command that scans now:** new images are scanned by themselves, and an agent could keep the server busy with it.
- **SPDX and Syft:** decision 0014 says that Syft can be added when something needs SPDX.
- **Reading or checking the maker's SBOM:** it is only listed as a claim.
- **Ignoring a problem, or a list of exceptions:** nobody asked for it yet, and it is an easy way to hide something.
- **Messages when a new problem is found:** an agent can ask `status` as often as the owner wants.
- **Offering our SBOMs to other machines through the registry:** they would look like a part of the image.
- **Looking for passwords or malware in images:** that is another kind of scan.

## Not checked when this plan was written

- Everything in Task 1. In particular, no service of systemd was started, and no SBOM was checked with a newer database.
- The types and signatures in the tasks. Only the parts marked “tested” under “Facts” were compiled, in a small program of their own.
- Whether `mkfs.ext4` and loop devices are there on every supported system, and in the containers that test Debian. Task 1 shows it.
- Whether the settings work on Ubuntu 26.04. Its [systemd](https://packages.ubuntu.com/resolute/systemd) is version 259.
- Whether plan 5 will be built as it says.
