<p align="center">
  <img src="https://raw.githubusercontent.com/numinosumworks/branding/main/social/banner.png" alt="Numinosum Works: software with a shadow" width="100%">
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/numinosumworks/branding/main/works/tinctura-disc.svg" alt="Tinctura mandala: a drop spreading outward" width="160">
</p>

# Tinctura

A small container registry for homelabs, built for AI agents to install, run and repair. Written in [Blood](https://blood-lang.org).

> **Status: early development.** There is nothing to install yet. Pulling images through Tinctura works, also without internet, and so does pushing your own. It stays under a disk limit. You can choose which images always stay. The cleanup is tested on a real, full disk. Next are permissions and the interface for agents.

## What it will do

Tinctura keeps copies of the images you pull and stores the ones you build, so your machines can start containers without internet.

- Cache images from Docker Hub and GitHub's registry
- Store images you push
- Keep chosen images available offline
- Stay under a disk limit by itself
- Find and repair its own faults with `tinctura doctor`

An agent does the work. Tinctura itself enforces what that agent may do, and adding a login or upgrading needs the owner's approval. A deleted image can be brought back for 7 days.

## Try it

Build it with [Blood 0.0.25](https://github.com/anomalyco/blood/releases/tag/v0.0.25), then start it:

```sh
blood build tinctura.main -o target/tinctura
target/tinctura serve --data ./data
docker pull 127.0.0.1:5000/library/alpine
docker pull 127.0.0.1:5000/ghcr.io/astral-sh/uv
```

Push your own images under a name that starts with `own/`, on the server itself:

```sh
docker tag my-app 127.0.0.1:5000/own/my-app:1
docker push 127.0.0.1:5000/own/my-app:1
```

Podman needs `podman push --tls-verify=false`, because there is no encryption.

Only this computer can connect, unless you add `--listen ADDRESS:PORT` with an address of the server, such as `192.168.1.5:5000`. There are no logins yet. **Everyone who can reach that address can pull,** also the images you pushed. **Everything that runs on the server can push,** also a tunnel or proxy there. With `--listen 0.0.0.0:5000`, nobody can push.

Tinctura uses at most 20% of the disk, and never more than 50 GB. When it is full, the pulled images that were not used for the longest time are removed. Pushed images always stay. Choose which pulled images stay too. Tinctura first shows what a change will do, with the command that confirms it:

```sh
target/tinctura keep --add nginx:1.29 --socket ./data/tinctura.sock
target/tinctura keep --limit 30GB --socket ./data/tinctura.sock
target/tinctura keep --socket ./data/tinctura.sock
```

At most 10 changes an hour are possible, until you set another number on the owner page. Each change is in `changes.log` in the data folder. In an emergency, stop all changes, pushes and cleanup. Pulling continues. Only you can lift the stop, on the owner page:

```sh
target/tinctura pause --socket ./data/tinctura.sock
```

Ask the running server how it is doing, what is stored, and why a pull failed or an image is gone. [Tools](docs/tools.md) explains the answer:

```sh
target/tinctura status --socket ./data/tinctura.sock
target/tinctura images --socket ./data/tinctura.sock
target/tinctura explain nginx:1.29 --socket ./data/tinctura.sock
```

When something is wrong, collect it in one file. It has no names of images and no addresses, unless you add `--with-names`. Nothing is sent. Read the file before you or an agent sends it to anyone:

```sh
target/tinctura report --socket ./data/tinctura.sock
```

Cleanup never removes images that you pushed. You or an agent can delete one. The first answer only shows what goes, and the command that it ends with deletes it:

```sh
target/tinctura delete own/app:1 --socket ./data/tinctura.sock
```

**A delete can be undone for 7 days.** The image is gone at once, but its data stays on the disk until then. Without a number, this lists what can be restored:

```sh
target/tinctura restore --socket ./data/tinctura.sock
target/tinctura restore 1 --socket ./data/tinctura.sock
```

**An agent must ask you first.** Tinctura tells it to show you what goes, to warn you, and to wait for your yes in the chat. Tinctura itself cannot check that it did. After 7 days, the image is gone for good.

**The owner page** lifts the emergency stop and sets how many changes an hour are possible. It needs the owner code, which only you know. To set the code, print a link that works once, and open it in a browser on the same computer:

```sh
target/tinctura owner-link --data ./data
```

Afterwards, open the page from your own bookmark, `http://127.0.0.1:5001`. **Never enter the code on a page that an agent opened for you,** because it could be a false one. The page is never open to the network. From another device, start a tunnel first, and then use the same link and the same bookmark there:

```sh
ssh -L 5001:127.0.0.1:5001 SERVER
```

[Tools](docs/tools.md#the-owner-page) says what to do when you forgot the code, or when the page keeps refusing it.

Cleanup leaves everything from the last hour alone. When only pushed, kept and very new images are left, a push is refused, and k3s fetches new images from the internet itself. Use it only for testing for now. [Errors](docs/errors.md) explains every error code.

## Who it is for

One person with a home server, a few machines or a small k3s cluster, and an AI agent that looks after them. It will run on Linux, on x86-64 and arm64.

## Limits

- **For homelabs only.** It is not meant for production or for large companies.
- **Not for the public internet.** Traffic on the home network is not encrypted.
- **Blood is in early pre-alpha,** and its encryption is not audited. Tinctura will use it only to reach Docker Hub and other upstream registries.
- **IPv4 only** for connections to upstream registries.
- **An agent with administrator rights on the server can go around Tinctura.** Run the agent as a normal user.

## Size

| | x86-64 | arm64 | Limit |
|---|---|---|---|
| Program on Linux | 2.4 MB | 2.1 MB | 20 MB |
| Memory when idle | 6.9 MB | 6.2 MB | 50 MB |
| Highest memory use while Docker and k3s pull | 11.6 MB | 10.9 MB | 67 MB |
| Highest memory use while pushing and cleaning up | 17.5 MB | 17.2 MB | 67 MB |

Measured on GitHub's machines on 2026-12-28, at the end of build plan 3. Every check on GitHub prints the current size, and [the pull test](tools/pull-test.sh) and [the push test](tools/push-test.sh) print the memory use.

## Documents

| Document | What it holds |
|---|---|
| [Design](docs/design.md) | The goal, the choices made and what was left out |
| [Build plan 1](docs/plans/1-proof-and-image-store.md) | The first of five plans, done: the test and the image store |
| [Build plan 2](docs/plans/2-pull-and-cache.md) | The second, done: pull images through Tinctura, also offline |
| [Build plan 3](docs/plans/3-push-and-cleanup.md) | The third, done: store images you push, and stay under a disk limit |
| [Build plan 4](docs/plans/4-agent-interface.md) | The fourth: tools for agents, and what only the owner may do |
| [Build plan 5](docs/plans/5-install-and-release.md) | The fifth: install, connect, upgrade and the first release |
| [Errors](docs/errors.md) | Every error code, its cause and its repair |
| [Decisions](docs/adr/README.md) | Important choices and why they were made |
| [Rules](RULES.md) | The rules this project follows, and its exceptions |
| [AGENTS.md](AGENTS.md) | Instructions for agents working on the code |

## The name

In alchemy, the red tincture changes whatever it touches, and Carl Jung wrote about it as an image of inner change. It is one of three Numinosum Works projects for homelabs, with [Nekyia](https://github.com/numinosumworks/nekyia) and [Rubedo](https://github.com/numinosumworks/rubedo).

## Licence

[Apache-2.0](LICENSE)

Questions: [hello@numinosum.works](mailto:hello@numinosum.works)
