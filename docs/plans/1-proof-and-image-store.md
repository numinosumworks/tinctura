# Tinctura build plan 1: proof and image store

2026-12-27 · Miguel Martens

**For agentic workers:** required sub-skill is superpowers:subagent-driven-development or superpowers:executing-plans. Work through the tasks in order and tick each step.

**Goal:** prove that Blood can handle large image uploads and Docker Hub downloads, then build an image store that survives crashes.

**Architecture:** image data lives in plain files named by checksum. Every file is written elsewhere first, flushed and then moved into place, so a half-written image is never visible. All file access goes through Blood’s `std.sys.Fs`, so tests can run on a simulated disk that loses power.

**Tech stack:** Blood 0.0.25 and its standard library. The throwaway test also uses Blood’s `http` package.

**Spec:** [Tinctura design](../design.md), and the [rules for Blood projects](https://github.com/numinosumworks/.github/blob/main/blood/rules.md).

This is the first of five plans. Each later plan is written when the one before it is finished, because its details depend on the result.

| Plan | Builds | Design steps |
|---|---|---|
| 1. Proof and image store | This document | 1, 2 |
| 2. Pull and cache | Docker and k3s pull through Tinctura, also offline | 3 |
| 3. Push and cleanup | Official tests, disk limit, `keep` | 4, 5 |
| 4. Agent interface | Tools, errors, permissions, approvals, log | 6 |
| 5. Install and release | Install, upgrade, undo, skills, fresh-agent test | 7, 8 |

## Global constraints

- Blood is pinned to 0.0.25, with the skill from that same release (BL1).
- The `tinctura` package may use files, standard output and its command arguments only. Blood calls the last one `.Env`, which also covers environment variables. Network access arrives in plan 2 (BL2).
- No C code and no `unsafe`.
- Linux on x86-64 and arm64.
- Only `sha256` checksums, written as `sha256:` plus 64 lowercase hex characters.
- No image may ever be half visible, and no function in this plan deletes a finished image.
- Every command has JSON output with `ok`, and errors have a fixed code (A2, A3).
- `AGENTS.md` stays under 150 lines (B7).

The code in this plan was written from Blood’s source and documents, not compiled. If a test does not compile, correct the spelling but keep its name, values and meaning.

## Guardrails while building

The owner arranges these before the first agent starts:

- [ ] A container or virtual machine for the agents, without personal logins or client access (G1). It may reach GitHub, Docker Hub and their download servers
- [ ] A GitHub login for the agents that can open pull requests but cannot publish releases or change settings (G3)
- [ ] Branch protection on `main`: all checks pass and someone other than the author approves (G2)
- [ ] A limit on time and cost per task (G9)

Each task is done on its own branch and ends in a pull request. A commit step in a task means a commit on that branch, never on `main`. Nothing outside the files named in a task is changed without asking (G8), and no dependency is added without the owner’s approval (G4). After three failed attempts at the same step, stop and report (G7).

## Review focus

These inputs are the most likely to cause trouble. Each has a test in the task named.

1. The same image data is saved twice: the second save succeeds and changes nothing (Task 4).
2. A name such as `../../etc/passwd` is used as an image name or tag: it is refused before any file is touched (Task 3).
3. The disk fills up halfway through a save: a clear error, nothing visible, and the old data is intact (Task 5).
4. Power is lost while a tag moves to a new image: the tag points to the old or the new image, never to nothing (Task 6).
5. An empty layer of 0 bytes is saved: it works like any other data (Task 4).

## Files

Each source file has one job, with its tests beside it in a file ending in `_tests.blood`.

| Path | Job |
|---|---|
| `package.blood` | Name, pinned Blood version and allowed access |
| `tools/check.sh` | The one command that runs every check (B1) |
| `.github/workflows/check.yml` | Runs the same command on every change |
| `README.md`, `AGENTS.md`, `RULES.md` | Purpose and limits, agent instructions, link to the rules |
| `docs/design.md` | Copy of the approved design |
| `docs/proof.md` | Results of the throwaway test |
| `src/digest.blood` | Checksums: read, write, calculate |
| `src/names.blood` | Which image names and tags are allowed |
| `src/blob.blood` | Save and read image data |
| `src/tags.blood` | Which tag points to which image |
| `src/scan.blood` | Find and repair faults in the store |
| `src/main.blood` | The `tinctura doctor` command |

The data folder looks like this:

```
<data>/blobs/sha256/<first 2 hex>/<64 hex>    finished image data
<data>/uploads/<id>                           unfinished saves
<data>/tags/<image name>/_tags/<tag>          one line: the checksum
<data>/quarantine/<64 hex>                    damaged data, kept for inspection
<data>/quarantine/<64 hex>-2                  a later damaged copy of the same data, then -3 and so on
```

`_tags` can never clash with an image name, because every part of a name must start with a letter or digit.

## Task 1: Project setup

**Already done:** the repository, `README.md`, `AGENTS.md`, `RULES.md`, `LICENSE` and `docs/`. Do not create them again. In step 1 only `package.blood` is left, and in step 8 only check that the text files are still correct.

**Creates:** `package.blood`, `tools/check.sh`, `.github/workflows/check.yml`, `README.md`, `AGENTS.md`, `RULES.md`, `docs/design.md`, `src/main.blood`, `src/main_tests.blood`

**Later tasks use:** `tools/check.sh`, which exits 0 only when everything passes.

- [x] **Step 1: Create the repository** `numinosumworks/tinctura` with this `package.blood`:

```
Package {
    name: "tinctura"
    src: "src"
    entry: "tinctura.main"
    toolchain: "0.0.25"
    caps: [.Env, .Fs, .Stdio]
}
```

- [x] **Step 2: Write the failing test** in `src/main_tests.blood`:

```
namespace tinctura

test "version is valid json" {
    assert version_json() == "{\"ok\":true,\"name\":\"tinctura\",\"version\":\"0.1.0\"}"
}
```

- [x] **Step 3: Run** `blood test src/main_tests.blood`. Expected: it fails because `version_json` does not exist.
- [x] **Step 4: Add** `pub fn version_json() -> str` and a `main` that prints it for `tinctura version`.
- [x] **Step 5: Run the test again.** Expected: 1 test passes.
- [x] **Step 6: Write `tools/check.sh`.** It stops at the first failure and runs, in this order: `blood check`, `blood lint`, `blood test`, `blood build tinctura.main -o target/tinctura`.
- [x] **Step 7: Write the workflow.** It installs Blood 0.0.25, compares the download with a checksum stored in the workflow and runs `tools/check.sh` on x86-64 and arm64.
- [x] **Step 8: Write the text files.** The README states: homelab use only, not for production, encryption not audited. `AGENTS.md` holds the check command, the inner loop (`blood test`), the rule that no test may be removed or loosened without the owner’s approval, and guardrails G1 to G4 and G7 to G9.
- [x] **Step 9: Commit** with `git commit -m "Set up project and check command"`.

## Task 2: Throwaway test

This task answers one question: can Blood move large images without holding them in memory? Its code is deleted afterwards, and only the results are kept.

**Creates:** `docs/proof.md`. Works in a separate folder outside the package, `proof/`, on a branch that is never merged.

**What is known from Blood’s source:**

- The web server’s `Spool` option is meant for large uploads, but a note in `pkg/http/server/exchange.blood` says it is not finished. Uploads are still kept in memory.
- The parts needed to do it ourselves exist: `http.next_head` reads the start of a request, `std.sys.Net.recv_upto` reads a limited piece, and `std.sys.Fs.write_all` saves it.
- `http.HttpStream.next_chunk` reads a download piece by piece.

- [ ] **Step 1: Upload program.** Listen on `127.0.0.1:5000`, read the request with `http.next_head`, then copy the body to a file in pieces of 256 KiB while calculating the checksum with `std.crypto.Sha256.update`. Support a known length and chunked transfer.
- [ ] **Step 2: Measure an upload with a known length.**

```
head -c 1073741824 /dev/urandom > /tmp/big
curl -T /tmp/big http://127.0.0.1:5000/upload
grep VmHWM /proc/$(pidof proof)/status
```

- [ ] **Step 3: Measure a chunked upload** with the same file and `curl -T - -H "Transfer-Encoding: chunked"`.
- [ ] **Step 4: Real push.** Answer just enough of the registry standard for `docker push 127.0.0.1:5000/big:1` with one 1 GB layer to finish.
- [ ] **Step 5: Download program.** Get a token, then fetch the manifest and largest layer of `docker.io/library/nginx:latest` with `HttpStream`, following the redirect to the download server. Repeat for one public image on `ghcr.io`.
- [ ] **Step 6: Write `docs/proof.md`** with the numbers, the Blood version, the machine and this table filled in.

| Check | Needed to continue |
|---|---|
| Peak memory during each 1 GB upload | Under 64 MB |
| Checksum after each upload and download | Correct |
| `docker push` of a 1 GB layer | Finishes without errors |
| Download from Docker Hub, including its redirect | Works |
| Download from `ghcr.io`, including its redirect | Works |

- [ ] **Step 7: Stop and show the owner the results.** All five pass: continue with Task 3. Any fails: do not continue. Change the design first, for example by using another connection library or reporting the problem to Blood.
- [ ] **Step 8: Commit only `docs/proof.md`** and open a pull request for it, with `git commit -m "Record proof results"`.

## Task 3: Checksums and names

**Creates:** `src/digest.blood`, `src/names.blood` and their tests

**Later tasks use:**

```
pub struct Digest { priv hex: str }
pub struct InvalidDigest { text: str }
pub struct InvalidName { text: str }

pub fn Digest.parse(text: str) -> Digest fails { InvalidDigest }
pub fn Digest.of(data: [u8]) -> Digest
pub fn Digest.from_raw(raw: [u8; 32]) -> Digest
pub fn Digest.hex(d: Digest) -> str
pub fn Digest.to_text(d: Digest) -> str
pub fn check_image_name(name: str) fails { InvalidName }
pub fn check_tag(tag: str) fails { InvalidName }
```

- [x] **Step 1: Write the failing tests.**

```
test "digest of empty data is the known value" {
    assert Digest.of([]).to_text() == "sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
}

test "digest parse refuses wrong forms" {
    let good = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    assert accepts_digest("sha256:$good")
    for bad in ["", good, "sha512:$good", "sha256:abc", "sha256:${good}0", "sha256:E3B0C44298FC1C149AFBF4C8996FB92427AE41E4649B934CA495991B7852B855"] {
        assert !accepts_digest(bad)
    }
}

test "image names follow the registry standard" {
    for good in ["nginx", "library/nginx", "docker.io/library/nginx", "a/b-c/d__e"] { assert accepts_name(good) }
    for bad in ["", "/nginx", "nginx/", "a//b", "Nginx", "../../etc/passwd", "a/../b", "_tags", "a/_tags"] { assert !accepts_name(bad) }
}

test "tags follow the registry standard" {
    for good in ["latest", "1.29", "_x", "V1-a.b"] { assert accepts_tag(good) }
    for bad in ["", ".hidden", "-x", "a/b", ".."] { assert !accepts_tag(bad) }
}
```

`accepts_digest`, `accepts_name` and `accepts_tag` are small test helpers that return `false` when the function fails. Add a test that a tag of 128 characters is accepted and one of 129 refused, and the same for a name of 255 and 256.

- [x] **Step 2: Run** `blood test src/digest.blood src/names.blood`. Expected: fails, functions missing.
- [x] **Step 3: Write the functions.** Name parts match `[a-z0-9]+((\.|_|__|-+)[a-z0-9]+)*`, joined by `/`. Tags match `[a-zA-Z0-9_][a-zA-Z0-9._-]{0,127}`.
- [x] **Step 4: Run the tests again.** Expected: all pass.
- [x] **Step 5: Commit** with `git commit -m "Add checksums and name rules"`.

## Task 4: Save and read image data

**Creates:** `src/blob.blood`, `src/blob_tests.blood`

**Uses:** `Digest` from Task 3

**Later tasks use:**

```
pub linear struct Save { .. }
pub struct NotStored { digest: Digest }
pub struct DigestMismatch { want: Digest, got: Digest }

pub fn blob_path(root: str, d: Digest) -> str
pub fn begin_save(root: str, id: str) -> Save needs { std.sys.Fs } fails { std.sys.IoError }
pub fn Save.append(mut s: Save, piece: [u8]) needs { std.sys.Fs } fails { std.sys.IoError }
pub fn Save.commit(move s: Save, want: Digest) -> u64 needs { std.sys.Fs } fails { std.sys.IoError, DigestMismatch }
pub fn Save.abort(move s: Save) needs { std.sys.Fs } fails { std.sys.IoError }
pub fn has_blob(root: str, d: Digest) -> bool needs { std.sys.Fs } fails { std.sys.IoError }
pub fn open_blob(root: str, d: Digest) -> std.os.Fd needs { std.sys.Fs } fails { std.sys.IoError, NotStored }
```

`commit` returns the size in bytes. The caller creates `id` from random data. It is never taken from a request.

- [x] **Step 1: Write the failing tests,** each inside `provide { std.sys.MemFs }`. `save_bytes(root, id, data)` is a test helper that begins, appends in pieces of 3 bytes and commits.

| Test name | Must be true |
|---|---|
| `saved data reads back` | After saving `hello`, `has_blob` is true and the file at `blob_path` holds `hello` |
| `empty data can be saved` | `commit` returns 0 and `has_blob` is true |
| `saving twice is safe` | The second `commit` succeeds, the data is the same and `uploads` is empty |
| `wrong checksum saves nothing` | `commit` fails with `DigestMismatch`, `has_blob` is false for both checksums and `uploads` is empty |
| `abort leaves nothing` | `blobs` and `uploads` hold no files |
| `missing data is reported` | `open_blob` fails with `NotStored` |

- [x] **Step 2: Run** `blood test src/blob.blood`. Expected: fails, functions missing.
- [x] **Step 3: Write the functions.** The order in `commit` matters and must be exactly:
   1. Finish the checksum. If it differs from `want`, remove the upload and fail.
   2. Flush the upload with `std.sys.Fs.sync(fd, .Stable)` and close it.
   3. Create the target folder and flush its parent folder.
   4. Move the upload to `blob_path` with `std.sys.Fs.rename`.
   5. Open the target folder with `.Read` and flush it with `.Stable`.
- [x] **Step 4: Run the tests again.** Expected: all pass.
- [x] **Step 5: Commit** with `git commit -m "Save image data by checksum"`.

## Task 5: Survive crashes and full disks

**Changes:** `src/blob_tests.blood`, and `src/blob.blood` if a test finds a fault

**Uses:** Blood's simulated disk: `std.sim.SimDisk`, `std.sys.SimFs`, `std.sim.Disk.crash(seed)` and `std.sim.Disk.faults(..)`

- [x] **Step 1: Write the crash test.**

```
test "a finished save survives power loss" {
    for seed in 0..64 {
        provide { std.sim.SimDisk } {
            let d = provide { std.sys.SimFs } { save_bytes("/data", "u1", "hello")? }
            std.sim.Disk.crash(seed)
            provide { std.sys.SimFs } { assert std.sys.Fs.read_text(blob_path("/data", d))? == "hello" }
        }
    }
}
```

- [x] **Step 2: Write three more tests.**

| Test name | Must be true |
|---|---|
| `power loss at any write never shows damaged data` | With `eio_at` from 1 to 20 and a crash after each, the file at `blob_path` is missing or correct |
| `full disk gives an error and shows nothing` | With `space: 4`, saving 5 bytes fails with `IoError` and `has_blob` is false |
| `full disk keeps older data` | An image saved before the disk filled up still reads back correctly |

- [x] **Step 3: Check that the tests can fail.** Remove step 2 of `commit` (the flush), run the tests and see `a finished save survives power loss` fail. Put it back.
- [x] **Step 4: Run** `blood test src/blob.blood`. Expected: all pass.
- [x] **Step 5: Commit** with `git commit -m "Prove saves survive crashes"`.

## Task 6: Tags

**Creates:** `src/tags.blood`, `src/tags_tests.blood`

**Uses:** `Digest`, `check_image_name`, `check_tag`, `has_blob`, `NotStored`

**Later tasks use:**

```
pub struct TagNotFound { name: str, tag: str }

pub fn set_tag(root: str, name: str, tag: str, d: Digest) needs { std.sys.Fs } fails { std.sys.IoError, InvalidName, NotStored }
pub fn read_tag(root: str, name: str, tag: str) -> Digest needs { std.sys.Fs } fails { std.sys.IoError, InvalidName, TagNotFound, InvalidDigest }
pub fn list_tags(root: str, name: str) -> Vec<str> needs { std.sys.Fs } fails { std.sys.IoError, InvalidName }
```

- [x] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `tag reads back` | `read_tag` returns the checksum given to `set_tag` |
| `tag can move` | After a second `set_tag`, `read_tag` returns the new checksum |
| `tag needs stored data` | `set_tag` for unknown data fails with `NotStored` and creates no file |
| `bad names touch no files` | `../../etc/passwd` as name and `../x` as tag fail with `InvalidName`, and the simulated disk is unchanged |
| `tags are listed in order` | Tags `b`, `a`, `10` are returned as `10`, `a`, `b`. An unknown name returns an empty list |
| `power loss while a tag moves` | For seeds 0 to 63, `read_tag` returns the old or the new checksum and never fails |

- [x] **Step 2: Run** `blood test src/tags.blood`. Expected: fails, functions missing.
- [x] **Step 3: Write the functions.** Write the new tag file in `uploads`, flush it, move it over the old one and flush the folder, in that order.
- [x] **Step 4: Run the tests again.** Expected: all pass.
- [x] **Step 5: Commit** with `git commit -m "Add tags"`.

## Task 7: Find and repair faults

**Creates:** `src/scan.blood`, `src/scan_tests.blood`. **Changes:** `src/main.blood`, `src/main_tests.blood`

**Later plans use:**

```
pub enum Fault {
    DamagedBlob { digest: Digest }
    UnreadableBlob { digest: Digest }
    MissingBlob { name: str, tag: str, digest: Digest }
    DamagedTag { name: str, tag: str }
    UnreadableFolder { path: str }
    LeftoverUpload { id: str }
}

pub fn scan(root: str) -> Vec<Fault> needs { std.sys.Fs } fails { std.sys.IoError }
pub fn repair(root: str, faults: [Fault]) -> u64 needs { std.sys.Fs } fails { std.sys.IoError }
```

`repair` returns how many faults it fixed. It moves damaged data to `quarantine` and removes unfinished saves. It never removes a tag, because only a new pull or the owner can decide what a tag should point to. It also leaves data alone that cannot be read, because a disk error can be temporary. A repair that fails does not stop the others, and a folder that Tinctura did not make is never removed.

- [x] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `healthy store has no faults` | `scan` returns an empty list |
| `each fault is found` | One changed byte, one missing file, one unreadable tag and one leftover upload give exactly those four faults |
| `large files are read in pieces` | A 10 MB file is checked with reads of at most 256 KiB |
| `repair keeps evidence` | Damaged data is in `quarantine`, no longer in `blobs`, and the tag still exists |
| `repair twice is safe` | The second `scan` and `repair` fix 0 faults |

- [x] **Step 2: Run** `blood test src/scan.blood`. Expected: fails, functions missing.
- [x] **Step 3: Write `scan` and `repair`.** Read files with `std.sys.Fs.read_at` and calculate the checksum piece by piece.
- [x] **Step 4: Run the tests again.** Expected: all pass.
- [x] **Step 5: Add the command** `tinctura doctor --data DIR [--repair] [--json]`. Exit code 0 means healthy, 1 means faults were found and 2 means wrong use. Test this exact output for one damaged file, where `<digest>` is its checksum:

```json
{"ok":false,"faults":[{"code":"CHECKSUM_MISMATCH","cause":"Stored data is damaged","digest":"<digest>","next":[{"action":"doctor --repair","needs":"operate"}]}]}
```

The other faults use the codes `BLOB_UNREADABLE`, `FOLDER_UNREADABLE`, `BLOB_MISSING`, `TAG_DAMAGED` and `UPLOAD_LEFTOVER`.

- [x] **Step 6: Keep `blood-lint.json` until plan 2.** It switches off the rule `unwired_export`, because nothing saves images or sets tags before then. Plan 2 deletes the file as soon as pulling uses these functions.
- [x] **Step 7: Run** `tools/check.sh`. Expected: everything passes.
- [x] **Step 8: Commit** with `git commit -m "Add doctor for the image store"`.

## When this plan is done

Plan 2 can be written when all of these are true:

- [x] All five checks in `docs/proof.md` pass
- [x] `tools/check.sh` passes on x86-64 and arm64
- [x] A second agent, which did not write the code, has written at least ten hidden tests for the store, and they pass (B3). It wrote 42, which found faults in `doctor` that are fixed now
- [x] The program size is recorded in the README, with the 20 MB limit beside it
- [x] The owner has seen `tinctura doctor` find and repair a file that was damaged on purpose

Not in this plan, on purpose: the SQLite index, the disk limit and permission checks. The index comes in plan 3, because nothing needs it before cleanup. Until plan 4, only the owner should run `doctor --repair`.
