# Tinctura build plan 2: pull and cache

2026-12-27 · Miguel Martens

**For agentic workers:** required sub-skill is superpowers:subagent-driven-development or superpowers:executing-plans. Work through the tasks in order and tick each step.

**Goal:** Docker and k3s pull images through Tinctura. An image that was pulled once keeps working without internet.

**Architecture:** `tinctura serve` answers the registry's pull requests from the image store. What is missing is downloaded once from Docker Hub or GitHub, checked and saved, while every machine that asked for it already receives it. A tag moves to a new image only when that image is complete.

**Tech stack:** Blood 0.0.25, its standard library, and its own packages `http` and `http.tls`.

**Spec:** [Tinctura design](../design.md), step 3 of its build order, and the [rules for Blood projects](https://github.com/numinosumworks/.github/blob/main/blood/rules.md). This is the second of five plans. [Plan 1](1-proof-and-image-store.md) built the store.

## Global constraints

- Everything under “Global constraints” in plan 1 still applies, except that network access is now allowed.
- **Packages:** only `http` and `http.tls`, both from Blood 0.0.25. The owner approved them on 2026-12-27 (G4). They may use the clock, files, network, processes, random data and the scheduler. Their encryption is not audited, so every checksum is checked.
- **Upstreams:** only `docker.io` and `ghcr.io`. No request can make Tinctura contact another registry.
- **No logins.** Tinctura only fetches public images. The short-lived tokens that upstream gives to everyone are never logged or shown (S7).
- **Pull only.** Every method except `GET` and `HEAD` gets status 405. Pushing comes in plan 3.
- **Address:** `serve` listens on `127.0.0.1:5000`. Listening on the home network must be asked for with `--listen` (S8).
- **Memory:** at most 64 MB while passing on a 1 GB layer, measured as in [the proof](../proof.md).
- A fault in one request must not stop the server. Use operations that return errors, not ones that stop the program, for everything that comes from the network.

The code in this plan was written from Blood’s source and documents, not compiled. If a test does not compile, correct the spelling but keep its name, values and meaning.

## Guardrails while building

- Development on the owner’s Mac is allowed for this plan, see [RULES.md](../../RULES.md).
- Each task is one branch and one pull request, reviewed by someone other than its author (G2, B8).
- Visible tests never contact the internet. Only the checks in Task 8 do.
- After three failed attempts at the same step, stop and report (G7).
- After Task 2, stop and show the owner the measurements. Do not start Task 3 without their go-ahead.

## Facts this plan builds on

Checked on 2026-12-27 with real requests and the linked documents.

| Fact | What it means here |
|---|---|
| Docker Hub and GitHub answer `HEAD` for a tag with its checksum in `docker-content-digest`. [Docker does not count it](https://docs.docker.com/docker-hub/usage/pulls/) as a pull | Ask with `HEAD`, and download only when the checksum changed |
| Docker Hub answers 401 for an image that does not exist, not 404 | A 401 with a fresh token means `IMAGE_NOT_FOUND` |
| Docker Hub’s header said 100 pulls per 3600 seconds. Its documentation says per 6 hours | Do not build in a number. React to status 429 |
| k3s uses containerd, which [adds `?ns=docker.io`](https://github.com/containerd/containerd/blob/main/docs/hosts.md) to requests for a mirror. Docker does not | Without `ns`, the image comes from Docker Hub |
| k3s [tries the original registry last](https://docs.k3s.io/installation/private-registry) | Tests must switch that off, or they prove nothing |
| `HttpStream` stops after 60 seconds in total by default, and does not follow redirects | Set `total_ms: 0` for layers and rely on `idle_ms`. Follow redirects ourselves |

## Which upstream an image comes from

| Request | Stored under the name |
|---|---|
| `/v2/library/nginx/..?ns=docker.io` | `docker.io/library/nginx` |
| `/v2/library/nginx/..` | `docker.io/library/nginx` |
| `/v2/nginx/..` | `docker.io/library/nginx` |
| `/v2/astral-sh/uv/..?ns=ghcr.io` | `ghcr.io/astral-sh/uv` |
| `/v2/ghcr.io/astral-sh/uv/..` | `ghcr.io/astral-sh/uv` |
| `/v2/anything/..?ns=example.com` | Refused with status 404 and `UPSTREAM_NOT_ALLOWED` |

Stored names always start with their registry. Plan 3 can therefore give the owner’s own images names that never clash with them.

## What happens to a tag

| Situation | What Tinctura does |
|---|---|
| Asked upstream less than an hour ago | Serves the saved image |
| Longer ago, and the checksum is the same | Serves the saved image |
| Longer ago, and the checksum changed | Downloads the new image and serves it. The saved tag moves when the new image is complete |
| No connection, status 429 or another refusal | Serves the saved image, notes it in the log and waits a minute before asking again |
| The same, and nothing is saved | Returns an error that names the image |

An image is complete when its configuration and all its layers for at least one processor are stored. Docker and k3s skip layers they already have, so Tinctura downloads the missing ones itself after it has served an image’s manifest. Otherwise the image would work on the first machine but not on the next one.

When Tinctura last asked upstream is kept in memory only. After a restart it asks once more.

## Errors

The registry side returns the standard form, with our own code in `detail` (A3):

```json
{"errors":[{"code":"MANIFEST_UNKNOWN","message":"docker.io/library/nginx:9.99 does not exist","detail":{"code":"IMAGE_NOT_FOUND","next":[{"action":"check the name","needs":"read"}]}}]}
```

| Our code | Status | Standard code | First step offered |
|---|---|---|---|
| `IMAGE_NOT_FOUND` | 404 | `MANIFEST_UNKNOWN` or `BLOB_UNKNOWN` | Check the name |
| `INVALID_NAME` | 400 | `NAME_INVALID` | Check the name |
| `UPSTREAM_NOT_ALLOWED` | 404 | `NAME_UNKNOWN` | Use Docker Hub or GitHub |
| `UPSTREAM_RATE_LIMITED` | 429 | `TOOMANYREQUESTS` | Try again later |
| `UPSTREAM_UNREACHABLE` | 502 | `UNKNOWN` | Try again when there is a connection |
| `CHECKSUM_MISMATCH` | 502 | `UNKNOWN` | Run `doctor --repair` |
| `STORE_FAILED` | 500 | `UNKNOWN` | Run `doctor`, and check the free disk space |
| `INVALID_RANGE` | 416 | `UNKNOWN` | Ask without a range |
| `NOT_SUPPORTED` | 405 | `UNSUPPORTED` | Pull only, for now |
| `TOO_MANY_CONNECTIONS` | 503 | `UNKNOWN` | Try again |

## Review focus

These inputs are the most likely to cause trouble. Each has a test in the task named.

1. Five machines ask for the same new layer at once: it is downloaded once (Task 6).
2. A layer arrives damaged: no machine receives its last part, nothing is saved and the next request downloads it again (Task 6).
3. The first machine disconnects halfway: the download continues for the others (Task 6).
4. The internet goes away while a tag moves to a new image: the old image is still served, complete (Task 7).
5. Upstream redirects to an address on the home network: refused, and the token is never sent to another server (Task 5).
6. A machine opens a connection and sends nothing: it is closed after 30 seconds and others are not held up (Task 2).
7. `doctor --repair` runs during a download: the download is left alone (Task 1).

## Files

| Path | Job |
|---|---|
| `package.blood`, `package.lock` | The two packages and what they may use |
| `src/lock.blood` | Only one program changes the store at a time |
| `src/server.blood` | Connections, limits and reading requests |
| `src/reply.blood` | Answers and errors in the registry’s form |
| `src/pull.blood` | Which stored data answers a request |
| `src/image.blood` | Which upstream an image comes from, and what a manifest refers to |
| `src/upstream.blood` | Talks to Docker Hub and GitHub |
| `src/fetch.blood` | Downloads each piece of data once and passes it on |
| `src/cache.blood` | When to ask upstream, and when a tag moves |
| `src/main.blood` | The command `serve` |
| `tools/pull-test.sh`, `.github/workflows/pull.yml` | Real pulls with Docker and k3s |

## Task 1: Packages and a lock

**Creates:** `src/lock.blood`, `src/lock_tests.blood`. **Changes:** `package.blood`, `src/main.blood`, `src/main_tests.blood`

**Later tasks use:**

```
pub fn try_lock(root: str) -> Option<std.sys.Fs.Lock> needs { std.sys.Fs } fails { std.sys.IoError }
pub fn is_locked(root: str) -> bool needs { std.sys.Fs } fails { std.sys.IoError }
```

The lock is on the file `<data>/.store.lock`, made by Blood's own `std.sys.Fs.try_lock_path`. The operating system releases it when the program ends, also after a crash.

- [x] **Step 1: Add the packages** with `blood pkg add http` and `blood pkg add http.tls`, and only the access they print. One `Grant` per package is allowed, so leave out the repeated ones. Run `blood pkg lock` and commit `package.lock`.
- [x] **Step 2: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `only one lock at a time` | On a real folder, the second `try_lock` returns `.None`, and after `release` it succeeds |
| `doctor leaves a running server alone` | While locked, `doctor` does not report unfinished saves, and `doctor --repair` changes nothing, returns status 2 and the code `STORE_IN_USE` |
| `doctor still works without a server` | The tests of plan 1 pass unchanged |

- [x] **Step 3: Write the code** and run the tests. `doctor` without `--repair` never creates the lock file.
- [x] **Step 4: Run** `tools/check.sh`, and record the new program size in the pull request.
- [x] **Step 5: Commit** as `feat: lock the image store while it is in use`.

## Task 2: A server that survives bad connections

**Creates:** `src/server.blood`, `src/reply.blood` and their tests

**Later tasks use:**

```
pub struct Request { method: http.Method, path: str, ns: Option<str>, range: Option<str> }
pub struct Reply { status: u16, headers: str, body: Body }
pub enum Body { Bytes { data: Vec<u8> }, File { path: str, from: u64, len: u64 } }
pub shareable service Site { fn answer(req: Request) -> Reply; }
pub fn serve_on(listener: std.os.Fd, limits: Limits) needs { Site, std.sys.Fs, std.sys.Net, std.sys.Poll, std.sys.Clock, std.tasks.Tasks }
pub fn error_reply(status: u16, standard: str, code: str, message: str, move next: Step) -> Reply
```

The riskiest part of this plan: the proof handled one connection at a time. There is a fixed number of tasks in `std.tasks.PoolTasks`: 64 that each serve one connection at a time, and one that turns away the rest. So nothing piles up while the server runs for months. It stops when the surrounding scope is cancelled. Requests are read with `http.next_head`, as [decision 0004](../adr/0004-handle-uploads-below-the-web-server.md) says.

- [x] **Step 1: Write the failing tests,** on `127.0.0.1` with a free port.

| Test name | Must be true |
|---|---|
| `version check answers` | `GET /v2/` returns 200 and `HEAD /v2/` the same without a body |
| `other methods are refused` | `POST`, `PUT`, `PATCH` and `DELETE` return 405 with `NOT_SUPPORTED` |
| `bad requests do not stop the server` | Random bytes, a head above 16 KiB and a connection closed halfway each end only that connection. `/v2/` still answers |
| `a silent connection is closed` | After 30 seconds without a full request it is closed. The test shortens this time |
| `a slow reader is dropped` | A machine that takes no data for 60 seconds is disconnected. The test shortens this time |
| `too many connections are refused` | Connection 65 gets 503, and works again after another one closes |
| `connections can be reused` | Two requests on one connection both get an answer |
| `files are sent whole` | A 1 MB file arrives complete. A file shorter than promised is never made to look complete |

- [x] **Step 2: Run them.** Expected: fails, functions missing.
- [x] **Step 3: Write the server** and make the tests pass.
- [x] **Step 4: Measure,** on Linux in a container with 1 CPU and 1 GB of memory. 32 machines download a 1 GB file at the same time, 16 of them slowly. Write the peak memory and the time in the pull request. Peak memory must stay under 64 MB.
- [x] **Step 5: Commit** as `feat: add a registry server that answers the version check`.
- [x] **Step 6: Stop and show the owner the measurements.** If memory or stability fails, propose another design before going on.

## Task 3: Serve stored images

**Creates:** `src/pull.blood`, `src/pull_tests.blood`, and `media_type` in `src/image.blood`

**Uses:** `read_tag`, `open_blob`, `has_blob`, `Request`, `error_reply`

- [x] **Step 1: Write the failing tests,** with a store that holds one image.

| Test name | Must be true |
|---|---|
| `manifest by tag and by checksum` | Both return the same bytes, with `Docker-Content-Digest`, `Content-Type` and `Content-Length` |
| `head has no body` | `HEAD` returns the same headers as `GET` for manifests and layers |
| `part of a layer` | `Range: bytes=5-` and `bytes=2-4` return 206 with the right bytes and `Content-Range`. A start past the end returns 416. Anything else is ignored and returns 200 |
| `missing data is reported in a pull` | An unknown tag gives `MANIFEST_UNKNOWN` and an unknown checksum `BLOB_UNKNOWN`, both 404 |
| `bad names touch no files in a pull` | `/v2/../../etc/passwd/manifests/x` and its encoded forms return 400, and no file is opened |
| `damaged manifest is not served` | A changed byte in a stored manifest gives `CHECKSUM_MISMATCH` |

- [x] **Step 2: Write the code.** Layers are read in pieces of at most 256 KiB, or sent with `std.sys.Net.sendfile`. Layers are not checked again while serving, because Docker and k3s check them. Manifests are.
- [x] **Step 3: Run the tests and commit** as `feat: serve stored images`.

## Task 4: Names and manifests

**Creates:** `src/image.blood`, `src/image_tests.blood`

**Later tasks use:**

```
pub enum Upstream { DockerHub, GitHub }
pub struct ImageName { upstream: Upstream, path: str }
pub struct UpstreamNotAllowed { host: str }
pub fn image_name(path: str, ns: Option<str>) -> ImageName fails { InvalidName, UpstreamNotAllowed }
pub fn ImageName.stored(n: ImageName) -> str

pub struct Part { digest: Digest, size: u64 }
pub enum Manifest { Image { parts: Vec<Part> }, Index { images: Vec<Part> } }
pub struct BadManifest { cause: str }
pub fn read_manifest(bytes: [u8]) -> Manifest fails { BadManifest }
pub fn media_type(bytes: [u8]) -> str fails { BadManifest }
```

- [x] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `upstream follows the table` | Every row of “Which upstream an image comes from” |
| `all four manifest kinds are read` | Image and index, each in the OCI and the Docker form. Use small real examples |
| `other registries are refused` | `quay.io` in the name, an empty `ns`, or `docker.io@example.com` |
| `media type without a field` | An OCI manifest without `mediaType` is recognised by its fields |
| `bad manifests are refused` | Not JSON, above 4 MiB, a checksum that is not `sha256`, more than 1000 parts, or an old schema 1 manifest |
| `text in a manifest is only data` | Labels and annotations with control characters or instructions change nothing and appear in no log (S5) |

- [x] **Step 2: Write the functions,** without any network or file access.
- [x] **Step 3: Run the tests and commit** as `feat: read image names and manifests`.

## Task 5: Talk to Docker Hub and GitHub

**Creates:** `src/upstream.blood`, `src/upstream_tests.blood`

**Later tasks use** a service, so their tests can replace it with a false upstream:

```
pub enum UpstreamError { NotFound, RateLimited, Unreachable { cause: str }, Refused { status: u16 } }

pub shareable service Registry {
    fn digest_of(name: ImageName, tag: str) -> Digest fails { UpstreamError };
    fn manifest(name: ImageName, d: Digest) -> Vec<u8> fails { UpstreamError };
    fn blob(name: ImageName, d: Digest, piece: |[u8], Option<u64>| -> bool) -> u64 fails { UpstreamError };
}
```

`blob` calls `piece` for each part, with the size of the whole layer if upstream said it, and stops when that returns `false`.

- [x] **Step 1: Write the failing tests** against a small false registry on `127.0.0.1`. The setting that allows plain HTTP and private addresses exists only in tests.

| Test name | Must be true |
|---|---|
| `token is fetched and reused` | One token for several requests, and a new one after a 401 or when it expires |
| `token server is fixed` | The address in `www-authenticate` is ignored. Only `auth.docker.io` and `ghcr.io` are used |
| `redirect loses the token` | The second server receives no `Authorization` header |
| `bad redirects are refused` | To plain HTTP, to a private address, and more than 5 in a row |
| `missing image` | 404, 401 with a fresh token, and 403 from the token server (GitHub) all give `NotFound` |
| `endless redirects are refused` | After 5 redirects it stops |
| `rate limit` | 429 gives `RateLimited` |
| `no connection`, `a closed port is no connection` | A refused connection, and no answer within 5 seconds, give `Unreachable` |
| `a stalled download ends` | No data for 30 seconds gives `Unreachable`, but a slow download of any length continues. The test shortens this time |
| `large manifest is refused` | Reading stops at 4 MiB |
| `tokens stay secret` | The token appears in no error and no log |

- [x] **Step 2: Write the code.** Send an `Accept` header with all four manifest kinds.
- [x] **Step 3: Run the tests and commit** as `feat: download from docker hub and github`.

## Task 6: Download once, pass it on

**Creates:** `src/fetch.blood`, `src/log.blood`, `src/fetch_tests.blood`

**Uses:** `Registry`, `begin_save`, `Save.append`, `Save.commit`. Follows [decision 0005](../adr/0005-pass-data-on-while-downloading.md)

Four tasks of the server do the downloads, one at a time each, and write to the store. Every machine that asked reads from the growing file. The last byte is only sent after `commit` succeeded, so nobody can complete a damaged layer.

- [x] **Step 1: Write the failing tests** with a false `Registry`.

| Test name | Must be true |
|---|---|
| `five machines, one download` | Five requests at once give one upstream request and five correct copies |
| `data arrives before the download ends` | A machine receives the first piece while the false upstream still holds back the rest |
| `damaged download is never complete` | With one changed byte, no machine receives the last byte, nothing is stored, and the next request downloads again |
| `first machine leaves` | The others still receive everything, and the data is stored |
| `everyone leaves` | The download still finishes and is stored |
| `upstream stops halfway` | Every connection is closed, `uploads` is empty and the next request starts again |
| `disk full` | The same, with `STORE_FAILED` in the log. Stored images are still served |
| `empty layer` | A layer of 0 bytes is answered only after it is saved |
| `at most four downloads` | The fifth waits, also when one machine asks for ten layers |

- [x] **Step 2: Write the code.** Upload names come from `std.sys.Random`.
- [x] **Step 3: Check that the tests can fail.** Send the last byte before `commit` and see `damaged download is never complete` fail. Put it back.
- [x] **Step 4: Run the tests and commit** as `feat: download each layer once`.

## Task 7: Tags, and working offline

**Creates:** `src/cache.blood`, `src/cache_tests.blood`. **Changes:** `src/pull.blood`

**Uses:** everything above

- [x] **Step 1: Write the failing tests** with a false `Registry` and `std.sys.Clock.Test`.

| Test name | Must be true |
|---|---|
| `tag follows the table` | Every row of “What happens to a tag” |
| `works offline after one pull` | After one full pull, everything is served while the false upstream refuses every request |
| `skipped layers are fetched` | A machine asks only for the manifest. All layers for that processor are stored soon after |
| `half a new image changes nothing` | The connection ends after the new manifest and one layer. The tag still points to the old image, and it is complete |
| `restart during a new image` | The same after stopping and starting Tinctura |
| `two processors` | x86-64 and arm64 machines both pull the same tag, also offline. A third processor gets an error that names the image |
| `offline is fast` | After one failed attempt, a saved image is served without waiting for upstream for one minute |
| `memory of tags is limited` | After 10,000 different tags, at most 1,000 are remembered |

- [x] **Step 2: Write the code.** Before a tag moves, check that the image is complete, then use `set_tag`.
- [x] **Step 3: Run the tests and commit** as `feat: keep pulled images available offline`.

## Task 8: `tinctura serve`, with real Docker and k3s

**Creates:** `src/serve.blood`, `src/serve_tests.blood`, `tools/pull-test.sh`, `tools/check-errors.sh`, `.github/workflows/pull.yml`. **Changes:** `src/main.blood`, `src/main_tests.blood`, `README.md`, `docs/errors.md` (new)

- [x] **Step 1: Write the command** `tinctura serve --data DIR [--listen ADDRESS:PORT]` and its tests:
   - It creates the data folder if needed, takes the lock, and stops with `STORE_IN_USE` if it cannot.
   - At start it removes unfinished saves. It holds the lock, so none of them can be in use.
   - It logs one JSON line per event to standard error: start, stop, download, saved image served because upstream failed, and errors. Text from outside is escaped.
   - On an interrupt or stop signal it takes no new connections and gives running ones 5 seconds.
- [x] **Step 2: Delete `blood-lint.json`.** Everything in the store except `list_tags` is used now. If `list_tags` still fails the lint, ask the owner whether to remove it until plan 3 needs it. The owner decided on 2026-12-27 to keep the file until plan 3 uses `list_tags`.
- [x] **Step 3: Write `docs/errors.md`** with every code, its cause and its repair. A test checks that no code is missing.
- [x] **Step 4: Write `tools/pull-test.sh`** and run it on GitHub’s Ubuntu machines, x86-64 and arm64. Pin the versions and checksums of everything it downloads. Tinctura runs as its own user, so its internet can be cut with a firewall rule for that user alone.

| Check | Passes when |
|---|---|
| Docker as a mirror | `docker pull alpine` works, and Tinctura’s log shows that it delivered the image |
| Docker with a GitHub image | `docker pull 127.0.0.1:5000/ghcr.io/astral-sh/uv` works |
| Docker offline | After removing the images from Docker and cutting Tinctura’s internet, both can be pulled again through `127.0.0.1:5000` |
| k3s | A pod starts with an image from each upstream, with `--disable-default-registry-endpoint` |
| k3s offline | After removing the images from k3s and cutting Tinctura’s internet, both pods start again |
| Memory | The peak stays under 64 MB during all of this. Idle memory is recorded, with the limit of 50 MB beside it |

- [x] **Step 5: Run** `tools/check.sh` and `tools/pull-test.sh`. Expected: both exit 0 on both processors.
- [x] **Step 6: Commit** as `feat: add the serve command`.

`pull.yml` runs when started by hand and on changes to `src/` or itself, not on every pull request, because it uses up Docker Hub pulls.

## When this plan is done

Plan 3 can be written when all of these are true:

- [x] `tools/check.sh` and `tools/pull-test.sh` pass on x86-64 and arm64
- [x] A second agent, which did not write the code, has written at least ten hidden tests for pulling and caching, and they pass (B3)
- [x] The program size and idle memory are recorded in the README, with their limits
- [ ] The owner has pulled an image through Tinctura with the internet unplugged
- [ ] The G1 exception was looked at again

## Not in this plan, on purpose

- **Disk limit and cleanup:** plan 3. Until then the cache only grows, so use it only for testing.
- **Pushing, the tag list and the official tests:** plan 3.
- **`connect` and setting up Docker or k3s:** plan 4. The test script does it by hand.
- **Logins and private images:** later, because every pull then needs a password.
- **Installing as a system service:** plan 5.
