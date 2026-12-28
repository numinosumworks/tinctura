# Tinctura build plan 3: push and cleanup

2026-12-28 · Miguel Martens

**For agentic workers:** required sub-skill is superpowers:subagent-driven-development or superpowers:executing-plans. Work through the tasks in order and tick each step.

**Goal:** Tinctura stores the images you push, stays under a disk limit by itself and never removes an image you pushed or chose to keep.

**Architecture:** Pushed data is read in small pieces and saved like a download. An image becomes visible when all its parts are stored. One small file per image records that it exists and when it was last used. From these files Tinctura builds a list in memory, which tells cleanup what may go.

**Tech stack:** Blood 0.0.25, its standard library, and its own packages `http` and `http.tls`. No new package.

**Spec:** [Tinctura design](../design.md), steps 4 and 5 of its build order, and the [rules for Blood projects](https://github.com/numinosumworks/.github/blob/main/blood/rules.md). This is the third of five plans. [Plan 1](1-proof-and-image-store.md) built the store and [plan 2](2-pull-and-cache.md) pulling.

## What the owner decided

Decided on 2026-12-28, before building started.

| Question | Answer |
|---|---|
| Keep the list of images in memory, without SQLite? | Yes, [decision 0006](../adr/0006-keep-the-index-in-memory.md) |
| Do pushed images get names that start with `own/`? | Yes, [decision 0007](../adr/0007-names-of-pushed-images.md) |
| Does an older version stay when you push the same tag again? | Yes, until plan 4 lets the owner approve its removal |

## Global constraints

- Everything under “Global constraints” in plans 1 and 2 still applies, except “Pull only”.
- **Who may push:** only programs on the server itself ([decision 0003](../adr/0003-keep-management-off-the-network.md)).
- **What may be removed:** only cached images that the owner did not choose to keep. No request or command in this plan deletes an image. `DELETE` stays refused with status 405.
- **When in doubt, remove nothing.** If a manifest, a record or the keep list cannot be read, cleanup stops and says so.
- **Memory:** at most 64 MB while a 1 GB layer is pushed, and 50 MB when idle.
- GB means 1,000,000,000 bytes.

The code in this plan was written from Blood’s source and documents, not compiled. If a test does not compile, correct the spelling but keep its name, values and meaning.

## Guardrails while building

- Development on the owner’s Mac is allowed for this plan, see [RULES.md](../../RULES.md).
- Each task is one branch and one pull request, reviewed by someone other than its author (G2, B8).
- Visible tests never contact the internet. The official tests and real pushes run on GitHub’s machines.
- After three failed attempts at the same step, stop and report (G7).
- After Task 5, stop and show the owner the results of the official tests. Do not start Task 6, which removes data, without their go-ahead.

## Facts this plan builds on

Checked on 2026-12-28 in the linked sources, or measured.

| Fact | What it means here |
|---|---|
| Blood’s network functions do not tell who connected. Finding out needs C functions, which are not allowed | A connection may push when it arrives at a local address, `127.0.0.1`. That address cannot be reached from the network |
| A web page open on the server can also send requests to `127.0.0.1`. Browsers add the header `Origin` to requests that change something, and Docker and Podman have no reason to | Refuse a push with that header |
| Docker and Podman send a layer in one `PATCH` without its size, then an empty `PUT` ([measured](../proof.md)) | The disk limit must be checked while saving |
| [Docker usernames](https://docs.docker.com/accounts/create-account/) have at least 4 characters | `own` can never be someone’s account on Docker Hub |
| [containerd](https://github.com/containerd/containerd/blob/v2.2.0/core/remotes/docker/resolver.go), which k3s uses, asks the next registry after any status above 399 | When the disk limit is reached, k3s still gets new images, directly from the internet |
| The [official tests](https://github.com/opencontainers/distribution-spec/tree/v1.1.1/conformance), version 1.1.1, push every part before the manifest that names it. Their discovery category also needs the list of referrers | Refuse a manifest with missing parts. Add the referrers list |
| The official tests accept status 405 for every delete | Leaving out deletes does not make them fail |
| The [standard](https://github.com/opencontainers/distribution-spec/blob/v1.1.1/spec.md) wants tags sorted without looking at capitals | `list_tags` sorts by bytes, so sort again before answering |
| Blood has no function for the size of a disk. `df -Pk` gives it on every Linux | Start `df`. The access to start programs is already allowed |
| Reading and checking 5,000 manifests took 0.6 seconds, and 9 seconds the first time, on the owner’s Mac | A homelab has a few hundred. No database is needed to find them |
| A test program with `bsqlite` was 4.2 MB, against 0.3 MB without | SQLite would about triple Tinctura’s size, now 1.8 to 2.1 MB |

## Names

| Request | Meaning |
|---|---|
| `/v2/own/myapp/..` | The owner’s image `own/myapp`. Never asked for upstream |
| `/v2/own/myapp/..?ns=docker.io` | Docker Hub’s image `own/myapp`, as in plan 2 |
| `/v2/own/..` without a second part | Docker Hub’s image `library/own`, as in plan 2 |
| Everything else | As in plan 2 |

So the owner types `docker push 127.0.0.1:5000/own/myapp:1`, and machines pull `<server>:5000/own/myapp:1`.

## Where a push may arrive

| `--listen` | What happens |
|---|---|
| Not given, or an address starting with `127.` | Pulling and pushing at that address |
| An address on the home network, such as `192.168.1.5:5000` | Pulling there. Pulling and pushing at `127.0.0.1` with the same port |
| `0.0.0.0:5000` | Pulling only, because this address already covers `127.0.0.1`. The log says how to allow pushing |

Every program and user on the server can push. A tunnel or proxy that runs on the server also counts as the server. The README says so.

## What happens to disk space

The space used is everything in the data folder’s `blobs`, `uploads` and `quarantine`. The limit is 20% of the disk and at most 50 GB, unless the owner chose another. Tinctura also always leaves 1 GB of the disk free, so the real limit becomes lower when other programs fill the disk.

| Situation | What Tinctura does |
|---|---|
| New data fits | Saves it |
| New data does not fit | Removes the cached images that were not used for the longest time, until it fits |
| A cached image was used in the last hour | Leaves it, so that no running pull is disturbed |
| A push asked in the last hour whether a layer exists | Leaves that layer, because the manifest that needs it may still follow |
| An image is kept, or its name starts with `own/` | Never removes it |
| A layer belongs to more than one image | Removes it with the last of them |
| Nothing more may be removed and it still does not fit | Refuses new data with `DISK_LIMIT_REACHED` and logs it. Everything stored still works |
| Data belongs to no image for more than an hour, such as after a broken push | Removes it |

## Errors

| Our code | Status | Standard code | First step offered |
|---|---|---|---|
| `PUSH_NOT_ALLOWED` | 403 | `DENIED` | Push from the server itself, to `127.0.0.1` |
| `NAME_NOT_OWN` | 403 | `DENIED` | Use a name that starts with `own/` |
| `UPLOAD_NOT_FOUND` | 404 | `BLOB_UPLOAD_UNKNOWN` | Push again |
| `UPLOAD_OUT_OF_ORDER` | 416 | `BLOB_UPLOAD_INVALID` | Ask where to continue |
| `TOO_MANY_UPLOADS` | 429 | `TOOMANYREQUESTS` | Try again later |
| `CHECKSUM_MISMATCH` in a push | 400 | `DIGEST_INVALID` | Push again |
| `MANIFEST_NOT_USABLE` | 400 | `MANIFEST_INVALID` | Build the image again |
| `MANIFEST_TOO_LARGE` | 413 | `MANIFEST_INVALID` | Use fewer layers or labels |
| `PARTS_MISSING` | 400 | `MANIFEST_BLOB_UNKNOWN` | Push the whole image |
| `DISK_LIMIT_REACHED` | 507 | `UNKNOWN` | Raise the limit or keep fewer images |
| `KEEP_LIST_DAMAGED` | Command and log only | | Set the kept images again |

## Review focus

These inputs are the most likely to cause trouble. Each has a test in the task named.

1. An image is removed while its layers are still needed by another one (Task 6).
2. A pushed image’s manifest is damaged, so its layers look as if they belong to nothing: they stay (Task 6).
3. The keep list is damaged or half written: cleanup removes nothing (Task 6 and 7).
4. Docker is told that a layer already exists, and cleanup wants to remove it before the manifest arrives (Task 6).
5. A push arrives through the network address, or from a web page on the server: refused before any data is saved (Task 2).
6. A push claims a size or part that is not true: nothing becomes visible (Task 3).
7. Power fails between any two steps of a push or a cleanup (Tasks 4 and 6).
8. A pushed image has the same name as one on Docker Hub: neither replaces the other (Task 1).

## Files

| Path | Job |
|---|---|
| `src/image.blood` | Which names are the owner’s, and everything a manifest refers to |
| `src/catalog.blood` | The images in the store, their parts and last use |
| `src/server.blood` | Reading request bodies, and which address may push |
| `src/upload.blood` | Uploads that are not finished yet |
| `src/push.blood` | Answers to push requests |
| `src/discover.blood` | The tag list and the referrers list |
| `src/space.blood` | The disk limit and cleanup |
| `src/keep.blood` | The list of images to keep, and the command `keep` |
| `src/scan.blood`, `src/main.blood`, `src/serve.blood` | `doctor` for pushed images, and the new command and address |
| `tools/conformance.sh`, `.github/workflows/conformance.yml` | The official tests |
| `tools/push-test.sh`, `.github/workflows/push.yml` | Real pushes, and cleanup on a small disk |

## Task 1: Own names and a list of images

**Creates:** `src/catalog.blood`, `src/catalog_tests.blood`. **Changes:** `src/image.blood`, `src/pull.blood`, `src/cache.blood`, `src/serve.blood` and their tests

**Later tasks use:**

```
pub enum Named { Own { name: str }, Cached { image: ImageName } }
pub fn read_name(path: str, ns: Option<str>) -> Named fails { InvalidName, UpstreamNotAllowed }
pub fn references(bytes: [u8]) -> References fails { BadManifest }
pub struct References { parts: Vec<Part>, is_index: bool, subject: Option<Digest>, artifact_type: str }
pub shareable service Catalog {
    fn load();
    fn add(name: str, tag: Option<str>, d: Digest) fails { std.sys.IoError, InvalidName, NotStored, BadManifest };
    fn used(name: str, d: Digest);
    fn referrers(name: str, subject: Digest) -> Vec<Digest>;
}
pub layer Catalog.Files(root: str): Catalog needs { Log, std.sys.Fs, std.sys.Clock }
```

An image’s record is the empty file `<data>/images/<name>/_images/<checksum>`. Its modification time is the image’s last use. The record is written before the tag, and `add` does both. Everything else, such as which layers an image has, is read from the manifests when Tinctura starts and kept in memory. Nothing can get out of step, and `doctor` has no index to repair.

`references` also returns the build records that `read_manifest` leaves out. Otherwise cleanup would think that they belong to nothing.

- [x] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `own names follow the table` | Every row of “Names” |
| `own images are never asked for upstream` | An unknown `own/x` gives `IMAGE_NOT_FOUND`, and the false upstream receives no request |
| `own and cached images do not clash` | `own/nginx` and Docker Hub’s `nginx` have the same tag and different contents. Each request gets the right one |
| `the list survives a restart` | After stopping and starting, images, parts and last use are the same |
| `images from plan 2 are found` | A store with tags but without records gets its records at the first start |
| `a request by checksum inside an index` | Pulling a tag and then the manifest for one processor counts as use of one image, not two |
| `last use is written at most once a minute` | A hundred pulls in a minute change the file once |
| `power loss while adding an image` | At every step the tag points to the old or the new image, and a record never names a missing manifest of a pushed image |

- [x] **Step 2: Write the code.** The list is read before Tinctura accepts connections.
- [x] **Step 3: Measure** the start time and idle memory with 1,000 images of 15 layers, and write both in the pull request.
- [x] **Step 4: Run the tests and commit** as `feat: keep a list of stored images`.

## Task 2: Receive data, only from the server itself

**Changes:** `src/server.blood`, `src/reply.blood`, `src/serve.blood` and their tests

**Later tasks use:**

```
pub struct Request { .., query: Vec<(str, str)>, content_type: str, content_range: Option<str> }
pub shareable service Site {
    ..
    /// Answers `POST`, `PUT` and `PATCH`. `piece` gives the next piece, at most 256 KiB, and `.None`
    /// when the data is complete.
    fn receive(req: Request, piece: || -> Result<Option<Vec<u8>>, std.sys.IoError>) -> Reply;
}
```

The server reads a body only when the answer needs it, piece by piece, as [decision 0004](../adr/0004-handle-uploads-below-the-web-server.md) says. Both listeners share the 64 places for connections and one set of downloads.

- [x] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `bodies arrive whole` | A body of 1 MB arrives unchanged, with a known length and chunked, and the next request on the connection works |
| `pushing needs the local address` | Every row of “Where a push may arrive”, with real addresses of this computer |
| `a web page cannot push` | A `POST`, `PATCH` or `PUT` with the header `Origin` gives `PUSH_NOT_ALLOWED` |
| `a refused body is not saved` | A refused push of 10 MB gets its answer, and then the connection closes. No file was made |
| `a sender that stops is dropped` | No data for 30 seconds ends the connection. The test shortens this time |
| `a wrong length ends the connection` | A body that is shorter than promised, or chunked in a wrong way, fails, and `/v2/` still answers |
| `continue is answered` | A request with `Expect: 100-continue` gets the go-ahead only when the push is allowed |
| `server faults are logged` | `STORE_FAILED` and `TOO_MANY_CONNECTIONS` appear in the log. Plan 2 left this open |

- [x] **Step 2: Write the code.** `POST`, `PATCH` and `PUT` are answered with 405 until Task 3.
- [x] **Step 3: Run the tests and commit** as `feat: read request bodies on the local address`.

## Task 3: Push layers

**Creates:** `src/upload.blood`, `src/push.blood` and their tests. **Changes:** `src/blob.blood`

**Uses:** `begin_save`, `Save.append`, `Save.commit`, `Site.receive`

| Request | Answer |
|---|---|
| `POST /v2/<name>/blobs/uploads/` | 202 and the address of a new upload |
| The same with `?digest=` | 201 if the layer is stored, otherwise 202. The standard allows it, and clients then send the data with `PUT` |
| The same with `?mount=<checksum>&from=<name>` | 201 if the layer is stored, otherwise 202 |
| `PATCH <upload>` | 202 and `Range`. A `Content-Range` that does not continue where the last piece ended gives 416 |
| `GET <upload>` | 204 and `Range` |
| `PUT <upload>?digest=` | 201 when the checksum is right |

An upload’s number is made from 128 random bits and looked up in memory. It is never used to build a path from a request. Between two requests, Tinctura keeps the size and the running checksum, so data is never read twice.

- [x] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `push a layer in every way` | One `PATCH`, several `PATCH`es, and all data in the `PUT` give the same stored layer |
| `pieces must be in order` | A missing, repeated or overlapping piece gives 416 and changes nothing. The right piece still works after it |
| `a wrong checksum stores nothing` | `CHECKSUM_MISMATCH`, and no file is left |
| `a broken connection can continue` | After a cut in a `PATCH`, `GET` tells how much was saved and the rest can follow |
| `only own names can be pushed` | `library/nginx` and `ghcr.io/a/b` give `NAME_NOT_OWN` |
| `an upload belongs to its name` | An upload started for `own/a` is unknown under `own/b` |
| `one request at a time` | Two `PATCH`es to the same upload at once: one is refused, and the data is not mixed |
| `uploads are limited` | Upload 65 gives `TOO_MANY_UPLOADS`. An upload without data for an hour is removed |
| `bad upload numbers touch no files` | `../x`, its encoded forms and random text give 404, and no file is opened |
| `power loss during a push` | At every step the layer is complete or absent |

- [x] **Step 2: Write the code.**
- [x] **Step 3: Measure** the peak memory while four 1 GB layers are pushed at the same time, on Linux in a container with 1 CPU and 1 GB of memory. It must stay under 64 MB.
- [x] **Step 4: Run the tests and commit** as `feat: store pushed layers`.

## Task 4: Push manifests, list tags and referrers

**Creates:** `src/discover.blood`, `src/discover_tests.blood`. **Changes:** `src/push.blood`, `src/pull.blood`. **Deletes:** `blood-lint.json`

`PUT /v2/<name>/manifests/<tag or checksum>` checks the manifest, checks that every part is stored, saves the manifest and calls `Catalog.add`. Only then can the image be pulled. A missing `subject` is allowed, as the standard demands.

| List | Answer |
|---|---|
| `GET /v2/<name>/tags/list` | The stored tags, with `n`, `last` and `Link`. An unknown name gives 404. For a cached image these are only the saved tags, not all tags upstream |
| `GET /v2/own/../referrers/<checksum>` | 200 with an index, also when it is empty. Filters by `artifactType`. An answer above 1 MB continues on a next page |
| The same for a cached image | 404. Clients then use the older way, which already works |

- [x] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `push then pull` | An image pushed by tag, one by checksum and one for two processors come back byte for byte |
| `an incomplete image is refused` | With one missing layer, configuration or processor: `PARTS_MISSING`. The tag still points to the old image |
| `a bad manifest is refused` | Not JSON, an unknown kind, another `Content-Type` than the manifest states, or a checksum that does not match the address. Nothing is stored |
| `a large manifest is refused` | 4 MiB works. One byte more gives 413 |
| `pushing a tag again` | The tag moves. The old image can still be pulled by its checksum |
| `tags are listed as the standard says` | `B`, `a` and `C` come back as `a`, `B`, `C`. `n=0`, `n=2`, `last=` and `Link` work, also with a `last` that does not exist |
| `referrers are listed` | Images with a `subject` are found, also when the subject itself is missing, with their annotations and filtered by kind |
| `power loss while an image becomes visible` | At every step the tag gives the whole old or the whole new image |

- [x] **Step 2: Write the code,** and delete `blood-lint.json`. `list_tags` is used now.
- [x] **Step 3: Run the tests and commit** as `feat: store pushed images`.

## Task 5: The official tests and real pushes

**Creates:** `tools/conformance.sh`, `tools/push-test.sh`, `.github/workflows/conformance.yml`, `.github/workflows/push.yml`. **Changes:** `README.md`, `docs/errors.md`

- [x] **Step 1: Write `tools/conformance.sh`.** It gets the official tests at commit `a139cc423184af6078077b9b7ee336eddbd03f8f` (version 1.1.1), builds them with the machine’s Go, starts Tinctura and runs the pull, push and content discovery categories with the names `own/test/one` and `own/test/two`. Go checks the tests’ own packages with their `go.sum`. None of this becomes part of Tinctura.
- [x] **Step 2: Do not trust a green result alone.** The script reads `junit.xml` and fails when a test failed, when fewer tests ran than expected, or when one was skipped that is not on a short list in the script. Only the delete category, the optional automatic mounting and three tests that can never run together with their counterpart may be on that list.
- [x] **Step 3: Write `tools/push-test.sh`** for GitHub’s Ubuntu machines, as in plan 2.

| Check | Passes when |
|---|---|
| Docker | `docker push 127.0.0.1:5000/own/app:1` works, and after removing it from Docker it can be pulled and started |
| Podman | The same with `podman push --tls-verify=false` |
| Two processors | An image for x86-64 and arm64, pushed with `docker buildx`, is complete |
| k3s | A pod starts with `own/app` through the machine’s network address |
| From the network | A push to the machine’s network address is refused with `PUSH_NOT_ALLOWED` |
| Kill during a push | Tinctura is killed halfway through a push. After a restart nothing half is visible, and pushing again works |
| Memory | The peak stays under 64 MB while a 1 GB layer is pushed |

- [x] **Step 4: Run** both on x86-64 and arm64. The official tests run on every pull request, because they need no Docker Hub pulls. Expected: exit 0.
- [x] **Step 5: Commit** as `test: run the official registry tests`.
- [x] **Step 6: Stop and show the owner the results.**

## Task 6: The disk limit and cleanup

**Creates:** `src/space.blood`, `src/clean.blood`, their tests, and reading the list in `src/keep.blood`. **Changes:** `src/catalog.blood`, `src/fetch.blood`, `src/upload.blood`, `src/push.blood`, `src/cache.blood`

**Later tasks use:**

```
pub struct DiskFull { limit: u64 }
pub shareable service Space {
    /// Makes room for `bytes` more, and counts them as used.
    fn reserve(bytes: u64) fails { DiskFull, std.sys.IoError };
    fn release(bytes: u64);
    /// Of the reserved bytes, `stored` are now in the store.
    fn settle(reserved: u64, stored: u64);
    /// Removes what is no longer needed. Called about once a minute.
    fn tidy();
    fn state() -> SpaceState fails { std.sys.IoError };
}
pub struct SpaceState { used: u64, limit: u64 }
pub fn default_limit(disk_bytes: u64) -> u64
```

A download reserves its whole size first, because the manifest tells it. Data larger than the whole limit is refused at once, and nothing is removed for it. A push reserves 16 MiB at a time, or only what it needs when that does not fit. `df` runs at most once a minute. If it fails, the limit is 10 GB and the log says so.

An image is removed in this order, and each step is flushed to disk before the next: its tags, its record, then the data that no other image needs. Checking what is needed and removing it happen under the same lock as `Catalog.add`. Power loss at any step leaves data without an image, which is removed later, and never an image without data.

- [x] **Step 1: Write the failing tests,** with `std.sys.SimFs`, a false `df` and `std.sys.Clock.Test`.

| Test name | Must be true |
|---|---|
| `cleanup follows the table` | Every row of “What happens to disk space” |
| `default limit` | 100 GB gives 20 GB, 250 GB gives 50 GB and 4,000 GB gives 50 GB |
| `the oldest goes first` | Of five images, exactly the ones used longest ago are removed, and no more than needed |
| `shared layers stay` | Two images share a layer. After one is removed, the other can be pulled whole without upstream |
| `a damaged manifest protects its layers` | With one manifest that cannot be read, no data without an image is removed, and the log names the image |
| `a damaged keep list stops cleanup` | Nothing is removed, and the log shows `KEEP_LIST_DAMAGED` |
| `a layer that Docker skips stays` | Docker asks whether a cached layer exists. Cleanup runs, then the manifest arrives, and the pushed image is complete |
| `an image being pulled stays` | Cleanup during a pull does not break it |
| `the limit holds while many save` | Eight downloads and pushes at once never use more than the limit |
| `a full store still serves` | With `DISK_LIMIT_REACHED`, every stored image can be pulled, and a push of an existing image works |
| `a disk filled by others` | With 500 MB free, cached images are removed until 1 GB is free |
| `something too large removes nothing` | Data that can never fit is refused, and every image stays |
| `a broken download gives its room back` | After a broken or damaged download, no space counts as used |
| `power loss during cleanup` | At every step, each image is whole or gone. After a restart the rest is removed |

- [x] **Step 2: Write the code.**
- [x] **Step 3: Run the tests and commit** as `feat: stay under a disk limit`.

## Task 7: `tinctura keep`, and `doctor` for pushed images

**Creates:** `src/keep_tests.blood`. **Changes:** `src/keep.blood`, `src/main.blood`, `src/scan.blood` and their tests, `docs/errors.md`

| Command | What it does |
|---|---|
| `tinctura keep --data DIR` | Shows the limit, the space used, the kept images and whether each is stored |
| `.. --add NAME:TAG` | Keeps an image. Accepts the names that Docker uses, such as `nginx:1.29` |
| `.. --remove NAME:TAG` | Stops keeping it. It is not deleted now, but cleanup may remove it later |
| `.. --limit 30GB` or `--limit default` | Sets the limit |

The list is the file `<data>/keep.json`, replaced in one step and flushed. It works while the server runs, which reads the file again before each image it removes. When a kept tag moves to a newer image, the newer one is kept. One run makes at most one change, and `--json` gives the answer as JSON.

- [x] **Step 1: Write the failing tests.**

| Test name | Must be true |
|---|---|
| `kept images stay` | An image kept while the server runs survives the next cleanup |
| `keep says what is missing` | An image that is not stored is listed with `stored: false` and the step “pull it once” |
| `keep refuses wrong use` | Unknown options, a bad name, `own/x`, a limit of 0 or `-5GB`, and more than 1,000 images. The file is unchanged |
| `two keep commands at once` | Both changes are in the file |
| `keep does not guess` | A damaged list gives `KEEP_LIST_DAMAGED`, and no option changes it. The answer tells the owner to move the file away and set the kept images again |
| `a limit below what is stored` | Cached images go at the next cleanup. Own and kept images stay, and the answer warns about it |
| `doctor names damaged own images` | A damaged layer of a pushed image is reported with the names of the images that must be pushed again. `--repair` sets it aside and keeps the tag |
| `an own image without its manifest` | `doctor` names it, also when it is an old version without a tag |
| `power loss while keeping` | The file holds the old or the new list |

- [x] **Step 2: Write the code.**
- [x] **Step 3: Run the tests and commit** as `feat: choose which images stay`.

## Task 8: Cleanup on a real disk

**Changes:** `tools/push-test.sh`, `tools/many-images.py`, `README.md`, `docs/design.md`

- [x] **Step 1: Add these checks** to `tools/push-test.sh`, on a separate 3 GB disk made from a file.

| Check | Passes when |
|---|---|
| Limit | More images are pulled than fit. The space used, measured with `du`, stays under the limit and the newest images work offline |
| Kept and own | A kept and a pushed image are still there, whole |
| Full | When only kept and own images are left, a push gives `DISK_LIMIT_REACHED`, and k3s still starts a new image directly from the internet |
| Other programs | Another file fills the disk. Tinctura keeps answering |
| Kill during cleanup | Tinctura is killed 20 times at random moments. Each time, `doctor` finds no missing or damaged data, and every image that is left is whole. At least 10 kills come while images are being removed |

- [x] **Step 2: Measure** the program size, idle memory and peak memory, and update the README.
- [x] **Step 3: Update the README and the design:** how to push, who can push, what cleanup removes, and the result of decision 0006.
- [x] **Step 4: Run** `tools/check.sh`, `tools/conformance.sh`, `tools/push-test.sh` and `tools/pull-test.sh`. Expected: all exit 0 on both processors.
- [x] **Step 5: Commit** as `feat: prove cleanup on a real disk`.

## When this plan is done

Plan 4 can be written when all of these are true, except one that the owner moved:

- [x] All four scripts pass on x86-64 and arm64
- [x] The official tests for pull, push and content discovery pass, with only the allowed skips
- [x] A second agent, which did not write the code, has written at least fifteen hidden tests for pushing and cleanup, and they pass (B3). It wrote 31. They found 15 faults, two of them in the first fixes, and all are fixed
- [x] The program size and memory use are recorded in the README, with their limits
- [ ] Moved to before the first release, because the owner has no second machine now: the owner has pushed an image of their own and pulled it on another machine. Until then, only `tools/push-test.sh` covers this: k3s starts a pushed image through the network address of the same machine
- [x] The G1 exception was looked at again

## Not in this plan, on purpose

- **Deleting an image,** also an old version of a pushed one: plan 4, because the owner must approve it. Until then `keep` shows how much space own images use.
- **Permission checks and approvals:** plan 4. Until then only the owner should run `keep` and `doctor --repair`.
- **Pushing from other machines:** later. It needs a password, and the network is not encrypted.
- **Downloading a kept image by itself:** pull it once instead.
- **All tags of a cached image from upstream:** the list shows only what is saved.
- **A tag that moves while a second processor’s image is incomplete:** a known limit of plan 2. It only matters offline.
