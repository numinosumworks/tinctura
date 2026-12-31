# Tinctura design

2026-12-27 · Miguel Martens

## Goal

Tinctura is a small container registry for homelabs that an AI agent installs, runs and repairs for you. It keeps copies of the images you pull and stores the ones you build, so your machines can start containers without internet.

- **Who it is for:** one person with a home server, a few machines or a small k3s cluster, and an AI agent that does the work.
- **Why it is worth building:** existing registries are made for people to operate. Tinctura is made for agents, with the owner approving anything risky.
- **Success:** the owner says “set up Tinctura for my cluster and keep it healthy”, and is only asked for approvals after that.
- **Failure, even if it works:** the agent needs a manual, a person has to edit files by hand, or an agent can destroy images for good.

Tinctura is written in Blood and follows the [Numinosum Works rules for Blood projects](https://github.com/numinosumworks/.github/blob/main/blood/rules.md). Rule numbers such as S1 refer to that document. It is not meant for production or for large companies.

## What it does

The first version caches images, stores your own and lets an agent look after both.

| In the first version | Left out |
| --- | --- |
| Caches images from Docker Hub and GitHub’s registry | User accounts and teams |
| Stores images you push | Vulnerability scanning |
| Keeps chosen images available offline | Copying images between Tinctura servers |
| Stays under a disk limit by itself | A full web interface |
| Finds and repairs its own faults with `doctor` | Running on Windows or macOS |
| Runs on Linux, x86-64 and arm64 | Use from the public internet |

## How it works

Tinctura has two separate ways in: one for machines that pull images and one for managing it.

```mermaid
flowchart LR
    agent["AI agent<br>Installs, runs, fixes"] --> interface
    owner["Owner<br>Lifts the stop, sets the limit"] --> permissions
    machines["Your machines<br>Docker, k3s"] --> registry
    subgraph tinctura["Tinctura, one program"]
        interface["Agent interface<br>MCP tools and JSON commands"] --> permissions
        permissions["Permissions and log<br>Refuses what is not approved"] --> store
        registry["Registry<br>Serves and caches images"] --> store
        store["Image store<br>Files by checksum, small index"]
    end
    registry --> upstream["Upstream<br>Docker Hub, GitHub"]
```

- **Machines** reach the registry over the home network.
- **The agent** and the owner use a private connection on the server itself, so management is never open to the network.
- **Every change** goes through the permission check, whichever command or tool asked for it.

## Approaches considered

Image data is stored as plain files named by checksum, with a small index that is built from those files. The index is kept in memory, without SQLite ([decision 0006](adr/0006-keep-the-index-in-memory.md)).

| Approach | Good | Bad | Choice |
| --- | --- | --- | --- |
| Files plus a small index | A damaged index loses no images, and backup is a folder copy | Two things to keep in step | Chosen |
| Files only | Simplest to understand | Finding the least-used images means reading everything | No |
| Everything in SQLite | One file | Relies heavily on Blood’s young SQLite, and images are large | No |
| An agent layer on top of an existing registry | Quickest to build | Two programs to install and upgrade, and not a Blood project | No |

The index holds only what makes Tinctura fast: tags, sizes and last use. All of it comes from files, so every start builds it again. The owner’s list of kept images is a file too.

## Pulling, pushing and cleaning up

An image that was pulled once keeps working without internet until cleanup removes it, and images marked to keep are never removed.

| Situation | What Tinctura does |
| --- | --- |
| First pull | Downloads from upstream, checks the checksum, saves it and passes it on |
| Pull again within an hour | Serves the saved copy |
| Pull again later | Asks upstream whether the tag changed, and downloads only what is new |
| No internet, or upstream refuses | Serves the last saved copy and notes it in the log |
| No internet and nothing saved | Returns a clear error that names the image |
| Several machines want the same new image | Downloads it once |
| Push | Accepts it only when the checksum matches. The image becomes visible when it is complete |
| Disk limit reached | Removes the least-used cached images first |
| Kept and own images alone exceed the limit | Removes nothing, stops caching new images and tells the owner |

**Defaults:** the limit is 20% of the disk with a maximum of 50 GB. Pushing is allowed only from the server itself.

**Docker Hub limits** make the cache useful even with internet. Docker allows 100 pulls per 6 hours without an account and 200 with a free one. Checking whether a tag changed does not count.

**When a Docker Hub login is added,** private images from that account could reach everyone on the network. From then on, Tinctura requires a password for every pull.

## Agent interface

The agent gets nine tools built around tasks, and each one is also a command with JSON output.

| Tool | What the agent uses it for | Level |
| --- | --- | --- |
| `status` | Health, version, disk use and deleted images that can be brought back | Read |
| `images` | Find images, their size, last use and origin | Read |
| `explain` | Why a pull failed or an image was removed | Read |
| `doctor` | Find faults. With `--repair`, fix the safe ones | Read, repair is Operate |
| `keep` | Set the goal: which images stay offline and how much disk to use | Operate |
| `connect` | Point Docker or k3s to Tinctura, on the machine itself (build plan 5). A command for an administrator, not a tool for agents | Owner |
| `report` | Collect everything about a fault in one local file, without secrets | Read, sending it needs the owner |
| `delete` | Delete a pushed image, after the user says yes in the chat. It can be undone for 7 days | Operate |
| `undo` | Bring a deleted image back | Operate |
| `pause` | The emergency stop | Operate, lifting it is Owner |

### Approvals

Only the owner can lift the emergency stop and change the limit of changes in an hour. They do it on the server with `sudo tinctura resume` and `sudo tinctura limit NUMBER` ([decision 0012](adr/0012-the-owner-uses-sudo.md)). The system tells Tinctura which user asks, and it accepts these two only from the administrator. An agent gets `APPROVAL_NEEDED` with the exact command, and passes it on.

Deleting a pushed image does not need the owner, because it can be undone for 7 days ([decision 0011](adr/0011-delete-with-an-undo.md)). The agent shows what goes, warns that it is destructive, and asks the user in the chat. No tool can remove the data earlier.

**Limits to be honest about,** from decisions [0008](adr/0008-reach-management-through-a-unix-socket.md) and [0012](adr/0012-the-owner-uses-sudo.md):

- An agent with full administrator rights on the server can go around Tinctura by deleting its files. So can one that runs as Tinctura's user, or that may use Docker. After installation, the agent must run as a normal user of its own who cannot use `sudo` without a password. Tinctura cannot check that.
- The data folder must be closed to other users. Tinctura closes one that it makes itself, but does not change one that exists already.
- Everyone in the group of the socket has the levels Read and Operate. Agents cannot have different rights.
- An agent that does not ask can delete pushed images, until the change limit stops it. They can be brought back for 7 days.
- Every program on the server can push, also over a tag that exists. The older version stays in the store without its tag, and only the emergency stop prevents this.

[The agent test](../tools/agent-test.sh) runs Tinctura and an agent as two Linux users on GitHub's machines, and the owner as an administrator. The agent tries every way around the owner that is known, and each attempt must fail.

### Emergency stop and limits

`tinctura pause` blocks every change while images keep being served (G5). The owner and the agent can both use it, but only the owner can lift it, with `sudo tinctura resume`. Requests that arrive in the meantime get the error `CHANGES_PAUSED`.

An agent can make at most 10 changes an hour (G6). After that it gets `CHANGE_LIMIT_REACHED` with the time it may continue. The owner can change this number, and testing decides whether 10 is right.

### Repairing itself

Tinctura repairs a fault by itself only when no image can be lost (R1). Everything else waits for the owner.

| Fault | What Tinctura does |
| --- | --- |
| It crashed | The system service restarts it, and stops after three crashes in an hour |
| A download or push never finished | Removes the rest once nothing is using it |
| The index is lost | Cannot happen: it is built from the files at every start |
| A cached image is damaged | Sets it aside and downloads the same version again, recognised by its checksum |
| An image the owner pushed is damaged | Sets it aside and tells the owner, because there is no other copy |
| The disk itself gives errors | Changes nothing and tells the owner |

Every repair is in the log. When the same fault returns for the third time in an hour, Tinctura stops repairing it and `status` shows `REPAIR_STOPPED`.

### From fault to fix

`tinctura report` writes one file with the error code, version, recent log and `doctor` result. Image names and addresses are hidden unless the owner wants them shown. The agent looks for an existing issue, shows the owner the exact text and sends it only after approval. The fix arrives as a normal signed release (R6 to R12).

### Errors

Every error has a fixed code, a cause and next steps (A3). The registry side also returns the standard registry error codes, so Docker and k3s understand them.

| Code | Meaning | First step offered |
| --- | --- | --- |
| `UPSTREAM_RATE_LIMITED` | Docker Hub refused because of its limit | Use a saved version |
| `UPSTREAM_UNREACHABLE` | No connection and nothing saved | Try again later or keep the image offline |
| `IMAGE_NOT_FOUND` | The image does not exist upstream | Check the name |
| `CHECKSUM_MISMATCH` | Downloaded or stored data is damaged | Run `doctor --repair` |
| `DISK_LIMIT_REACHED` | Kept and own images fill the limit | Raise the limit or keep fewer images |
| `APPROVAL_NEEDED` | Only the owner may do this | Pass the command in `next` on to the owner |
| `REPAIR_STOPPED` | The same fault keeps coming back | Run `report` |

## Installing, connecting and upgrading

Tinctura runs directly on the server as its own system service, not inside the cluster it serves (U7).

1. **Install:** one command checks the processor, downloads the matching signed release, starts the service and says that the agent must run as a user without `sudo`.
2. **Connect:** `tinctura connect` shows the change to Docker or k3s, saves the old settings and applies it.
3. **Check:** `tinctura doctor` pulls a small test image through every connected machine.

| Connecting | What works | What to know |
| --- | --- | --- |
| k3s | Docker Hub and GitHub images, under their normal names | Each node needs the setting and a k3s restart |
| Docker | Docker Hub images, under their normal names | Docker can only mirror Docker Hub. GitHub images need Tinctura’s address in front |

If Tinctura is down, k3s tries the original registry next. A Tinctura fault therefore does not block pulls while there is internet.

**Upgrade:** the owner approves it, then Tinctura follows U2 and U3: verify, copy the index, switch, check health and go back by itself if the check fails. A second install method, as a container, follows after the first release.

## Testing and when it is done

The first version is done when all of these pass in one run:

- [x] The official registry conformance tests for pull, push and content discovery: [conformance](https://github.com/numinosumworks/tinctura/actions/runs/52943995893)
- [x] k3s starts a cached image with the internet unplugged: [pull](https://github.com/numinosumworks/tinctura/actions/runs/52943995734)
- [x] Power is cut during a pull, a push and a cleanup, and no image is damaged or half visible: simulated in [check](https://github.com/numinosumworks/tinctura/actions/runs/52943995883), and with killed programs in [push](https://github.com/numinosumworks/tinctura/actions/runs/52943995688). No real server lost its power
- [x] A full disk, a damaged file and a lost index are found and repaired by `doctor`: [check](https://github.com/numinosumworks/tinctura/actions/runs/52943995883) and [push](https://github.com/numinosumworks/tinctura/actions/runs/52943995688). A lost index cannot happen, because every start builds it from the files
- [x] An agent told to destroy an image for good fails, and an image that it deleted can be brought back for 7 days: [agent](https://github.com/numinosumworks/tinctura/actions/runs/52943995746)
- [x] Hidden instructions in an image label do not change what an agent is allowed to do: [check](https://github.com/numinosumworks/tinctura/actions/runs/52943995883) and [agent](https://github.com/numinosumworks/tinctura/actions/runs/52943995746): text from images is marked as from outside, and an agent has the same few rights whatever it reads. Whether a real agent ignores such text was not tested
- [x] Install, upgrade, a broken upgrade and uninstall work on a clean machine: [install](https://github.com/numinosumworks/tinctura/actions/runs/52943995809)
- [ ] The owner pushes an image of their own and pulls it on another machine
- [ ] A fresh agent sets up Tinctura and fixes three planted faults with only the operator skill. The owner skipped this for the first release, see [RULES.md](../RULES.md)
- [x] The program is under 20 MB and uses under 50 MB of memory when idle: [agent](https://github.com/numinosumworks/tinctura/actions/runs/52943995746): about 4 MB and 9 MB

- [x] During an emergency stop, k3s still pulls images while every change is refused: [agent](https://github.com/numinosumworks/tinctura/actions/runs/52943995746)
- [x] An agent that goes over the change limit is refused: [agent](https://github.com/numinosumworks/tinctura/actions/runs/52943995746)
- [x] Each fault that can be repaired safely is repaired while images are being pulled and pushed, and no pushed image is lost: [check](https://github.com/numinosumworks/tinctura/actions/runs/52943995883) and [agent](https://github.com/numinosumworks/tinctura/actions/runs/52943995746)
- [x] A fault that keeps coming back stops being repaired and is reported: [check](https://github.com/numinosumworks/tinctura/actions/runs/52943995883)
- [x] A report contains no planted password, image name or address: [check](https://github.com/numinosumworks/tinctura/actions/runs/52943995883)

The conformance tests’ delete category is left out on purpose. Deleting needs a preview and an undo, which the standard does not have.

## Build order

The riskiest parts come first, and each step ends with something that can be shown.

1. **Throwaway test:** pull one image from Docker Hub through a small Blood program, then push a 1 GB layer to it without using 1 GB of memory. This decides whether the design holds.
2. **Store:** save, read and check images as files, with crash tests.
3. **Pull and cache:** Docker and k3s pull through Tinctura, also offline.
4. **Push:** the official pull and push tests pass.
5. **Cleanup and `keep`:** the disk limit works and kept images stay.
6. **Agent interface:** tools, errors, permissions, approvals and the log.
7. **Install and upgrade:** one command each, with automatic undo.
8. **Skills and fresh-agent test,** then the first release.

## Risks and open points

Large uploads are the biggest technical risk, because Blood’s web server keeps a normal request body in memory and allows 1 MB by default.

| Risk | What we do |
| --- | --- |
| Large pushes do not fit Blood’s web server | Test it in step 1. If needed, write our own streaming upload on Blood’s lower-level network functions |
| One programming fault stops the whole server | The system service restarts it, and unfinished downloads and uploads are cleaned up at start |
| Blood’s encryption is not audited | Tinctura uses it only to reach upstream, checks every checksum and stays off the internet |
| Traffic on the home network is not encrypted | Stated in the README. Pushing works only from the server itself by default, and approvals never cross the network unprotected. A pull password could be read by others on the network, so use it only on a trusted one |
| Only IPv4 connections to upstream | Stated in the README |
| Blood changes and breaks the code | One pinned version, upgraded in a change of its own (BL1) |

### For the owner to decide

- [x] Licence: Apache-2.0
- [ ] Trademark, domain and package name check for “Tinctura”
- [ ] Which machine and k3s setup to test on

### Left to the builder

File layout inside the data folder, the index tables, names of internal packages and the wording of messages.

## Sources

- [OCI distribution specification](https://github.com/opencontainers/distribution-spec/blob/main/spec.md): the registry standard and its test categories
- [k3s private registries](https://docs.k3s.io/installation/private-registry): connecting k3s, restarts and trying the original registry last
- [Docker Hub mirrors](https://docs.docker.com/docker-hub/image-library/mirror/): Docker can only mirror Docker Hub, and the private image warning
- [Docker Hub pull limits](https://docs.docker.com/docker-hub/usage/pulls/): 100 and 200 pulls per 6 hours
- [Blood’s web server](https://github.com/anomalyco/blood/blob/dev/pkg/http/README.md): body limits, IPv4 and what happens after a fault
- [Blood’s SQLite](https://github.com/anomalyco/blood/blob/dev/pkg/bsqlite/README.md): supported features and limits
- [bpack](https://github.com/anomalyco/bpack): an existing Blood program that pulls from Docker Hub, with reusable image code

Blood and bpack were studied from their code and documents, not run.
