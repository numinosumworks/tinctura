<p align="center">
  <img src="https://raw.githubusercontent.com/numinosumworks/branding/main/social/banner.png" alt="Numinosum Works: software with a shadow" width="100%">
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/numinosumworks/branding/main/works/tinctura-disc.svg" alt="Tinctura mandala: a drop spreading outward" width="160">
</p>

# Tinctura

A small container registry for homelabs, built for AI agents to install, run and repair. Written in [Blood](https://blood-lang.org).

> **Status: early development.** There is nothing to install yet. Everything below works and is tested on every supported system, but the first release is not published.

- Caches images from Docker Hub and GitHub's registry, so your machines can start containers without internet
- Stores images you push
- Keeps chosen images available offline
- Stays under a disk limit by itself
- Finds and repairs its own faults

An agent does the daily work. Tinctura itself limits what that agent may do: each change is shown first and logged, there are at most 10 an hour, and a deleted image can be brought back for 7 days. Installing, connecting and upgrading need you.

## Install

From the first release on, this installs Tinctura as a service on Debian 12 and 13 and Ubuntu 24.04 and 26.04. It checks the owner's signature before anything runs, and asks nothing:

```sh
curl -fsSL https://github.com/numinosumworks/tinctura/releases/latest/download/install.sh | sudo sh
```

Only the server itself can connect, until you choose one of its addresses. Put yours in the place of `192.168.1.5` here and below:

```sh
curl -fsSL https://github.com/numinosumworks/tinctura/releases/latest/download/install.sh | sudo sh -s -- --listen 192.168.1.5:5000
```

Run the same command again to change the address. Images are in `/var/lib/tinctura`, or in the folder you choose with `--data` at the first installation.

Tinctura starts with the server and comes back after a crash. After the third crash in an hour it stays off, and `systemctl status tinctura` says why. Then solve the cause, and start it again:

```sh
sudo systemctl reset-failed tinctura && sudo systemctl start tinctura
```

### Connect Docker and k3s

Run this on each machine that pulls. A machine without Tinctura needs only the program there, no service:

```sh
sudo tinctura connect docker --server 192.168.1.5:5000
sudo tinctura connect k3s --server 192.168.1.5:5000 --restart
```

Each command first shows what it changes, and ends with the command that confirms it. Then it pulls a test image that only Tinctura has. If that fails, the old settings come back. On the server itself you can leave out `--server`.

- **Nothing stops.** Docker loads its settings again, and containers keep running while k3s restarts.
- **When Tinctura is off,** Docker and k3s pull from the original registry.
- **Docker** can do this only for Docker Hub. For GitHub, write the address in front: `192.168.1.5:5000/ghcr.io/astral-sh/uv`.
- **Your own settings stay.** If a file cannot be changed safely, Tinctura prints the lines to add.
- **To test or undo it,** add `--check` or `--undo`.

### Give an agent access

Your agent needs its own user on the server, here called `agent`:

```sh
sudo usermod -aG tinctura agent
```

After its next login, it can use Tinctura. Give it [the operator skill](skills/tinctura-operator/SKILL.md), which teaches it to run Tinctura. For its tools over MCP, add a server with the command `tinctura` and the argument `mcp` to the settings of its program. [Tools](docs/tools.md#agents-over-mcp) has the details.

- **The agent's user must not be able to use `sudo` without a password,** and must not be in the group `docker`. With either, it can go around Tinctura, and Tinctura cannot check that.

To take the access away, run this and end all programs of that user:

```sh
sudo gpasswd -d agent tinctura
```

## Use

Give yourself access too, and log in again:

```sh
sudo usermod -aG tinctura "$USER"
```

Ask how Tinctura is doing, what is stored, and why a pull failed or an image is gone:

```sh
tinctura status
tinctura images
tinctura explain nginx:1.29
```

Push your own images on the server itself, under a name that starts with `own/`:

```sh
docker tag my-app 127.0.0.1:5000/own/my-app:1
docker push 127.0.0.1:5000/own/my-app:1
```

Podman needs the option `--tls-verify=false`, because there is no encryption. Other machines pull it as `192.168.1.5:5000/own/my-app:1`.

Tinctura uses at most 20% of the disk, and never more than 50 GB. When it is full, the pulled images that were not used for the longest time are removed, but none from the last hour. Pushed images always stay. Choose which pulled images stay too, or another limit. Each change is shown first, and the answer ends with the command that confirms it:

```sh
tinctura keep --add nginx:1.29
tinctura keep --limit 30GB
tinctura keep
```

Delete an image that you pushed, and bring it back within 7 days. Until then, its data stays on the disk:

```sh
tinctura delete own/my-app:1
tinctura undo
tinctura undo 1
```

In an emergency, stop all changes, pushes and cleanup. Pulling continues. Your agent can do this too, but only you can lift the stop, or allow another number of changes in an hour:

```sh
tinctura pause
sudo tinctura resume
sudo tinctura limit 20
```

When something is wrong, collect it in one file. It has no names of images and no addresses. Nothing is sent, and you should read the file before anyone sends it:

```sh
tinctura report
```

### Backup

```sh
sudo tinctura backup --to /mnt/other-disk/tinctura.tar
sudo tinctura restore --from /mnt/other-disk/tinctura.tar
```

**Tinctura is off while it makes or restores a backup.** That takes as long as reading or writing all images. Machines that can also reach the original registry pull from there meanwhile.

- **The backup** has all images, tags, settings and logs, but no unfinished uploads and no data that was found damaged. It is an ordinary tar file with a checksum at its end, so `tar -xf` also opens it. It is not encrypted, and only an administrator can read it.
- **A restore** first shows what it replaces, and needs the value it gives you. It also works on another machine, after you installed Tinctura there. The disk needs room for the old and the new data at the same time. If something goes wrong, the old data comes back.
- **To make one each night,** run the first command from a timer with a new file name each time. It never replaces a file.

### Upgrade

```sh
sudo tinctura upgrade
```

It checks the signature, replaces the program, and watches the new version for a minute. If the new version does not work, the old one comes back by itself, also after a power cut. `tinctura status` then says why. Tags, the list of images to keep and the logs are then as they were before the upgrade, so an image that was pushed during that minute must be pushed again. Pulling from Tinctura fails for a few seconds while the program is replaced.

Without internet, put the archive, `SHA256SUMS` and `SHA256SUMS.sig` in one folder, and add `--file` with the path of the archive.

You can also only look for a new version, go back once to the version before, or let Tinctura look once a day:

```sh
sudo tinctura upgrade --check
sudo tinctura rollback
sudo tinctura upgrade --announce on
```

The last one lets `status` and your agent tell you about a new version. It is off by default, because GitHub then sees that this server exists. Nothing is installed without you.

### Uninstall

```sh
sudo tinctura uninstall
```

This undoes the connections of this machine and removes the program, the service and its user. Your images stay, unless you add `--delete-data` with their folder, `/var/lib/tinctura`. On other machines, run `connect` with `--undo` first.

## Who it is for

One person with a home server, a few machines or a small k3s cluster, and an AI agent that looks after them. It runs on Linux, on x86-64 and arm64.

## Limits

- **For homelabs only.** It is not meant for production or for large companies.
- **For your home network only, never the public internet.** Nothing between your machines is encrypted, and there are no logins. Everyone who can reach the address can pull, also the images you pushed.
- **Everything that runs on the server can push,** also a tunnel or proxy there. With `--listen 0.0.0.0:5000`, nobody can push.
- **Blood is in early pre-alpha,** and its encryption library is not audited. Tinctura uses it to reach Docker Hub and GitHub's registry, and to check the signature of an upgrade.
- **IPv4 only** for connections to upstream registries.
- **A full store can refuse images.** When only pushed, kept, deleted and very new images are left, a push is refused, and other machines fetch new images from the internet themselves.
- **An agent with administrator rights on the server can go around Tinctura.** So can one that runs as Tinctura's user. [Give it its own user](#give-an-agent-access).
- **All agents have the same rights.** Everyone in the group of the socket can use every tool.
- **An agent can replace an image that you pushed.** Every program on the server can push, also to a tag that exists. That needs no approval, and only the emergency stop prevents it. The older version stays, without its tag.
- **An agent that does not ask can delete images that you pushed.** You can bring them back for 7 days. `tinctura status` shows how many there are.

## Size

| | x86-64 | arm64 | Limit |
|---|---|---|---|
| Program on Linux | 3.6 MB | 3.1 MB | 20 MB |
| Memory when idle | 9.0 MB | 8.2 MB | 50 MB |
| Highest memory use while Docker and k3s pull | 13.6 MB | 14.1 MB | 67 MB |
| Highest memory use while pushing and cleaning up | 19.7 MB | 19.0 MB | 67 MB |
| Highest memory use while an agent works, with deletes and repairs | 15.4 MB | 13.7 MB | 67 MB |

Measured on GitHub's machines on 2026-12-28, at the end of build plan 4. Every check on GitHub prints the current size. [The pull test](tools/pull-test.sh), [the push test](tools/push-test.sh) and [the agent test](tools/agent-test.sh) print the memory use.

## Documents

| Document | What it holds |
|---|---|
| [Design](docs/design.md) | The goal, the choices made and what was left out |
| [Build plan 1](docs/plans/1-proof-and-image-store.md) | The first of five plans, done: the test and the image store |
| [Build plan 2](docs/plans/2-pull-and-cache.md) | The second, done: pull images through Tinctura, also offline |
| [Build plan 3](docs/plans/3-push-and-cleanup.md) | The third, done: store images you push, and stay under a disk limit |
| [Build plan 4](docs/plans/4-agent-interface.md) | The fourth, done: tools for agents, and what only the owner may do |
| [Build plan 5](docs/plans/5-install-and-release.md) | The fifth: install, connect, upgrade and the first release |
| [Build plan 6](docs/plans/6-screens.md) | Later, after the first release: a screen in the terminal |
| [Build plan 7](docs/plans/7-scanning.md) | Later, after the first release: scan images for known problems |
| [Operator skill](skills/tinctura-operator/SKILL.md) | How an agent installs, runs, repairs and upgrades Tinctura |
| [Developer skill](skills/tinctura-developer/SKILL.md) | How to build Tinctura from source and change its code |
| [Tools](docs/tools.md) | Every tool and every field of its answers |
| [Errors](docs/errors.md) | Every error code, its cause and its repair |
| [Decisions](docs/adr/README.md) | Important choices and why they were made |
| [Rules](RULES.md) | The rules this project follows, and its exceptions |
| [AGENTS.md](AGENTS.md) | Instructions for agents working on the code |

## The name

In alchemy, the red tincture changes whatever it touches, and Carl Jung wrote about it as an image of inner change. It is one of the Numinosum Works projects for homelabs, with [Nekyia](https://github.com/numinosumworks/nekyia), [Sigillum](https://github.com/numinosumworks/sigillum), [Rosarium](https://github.com/numinosumworks/rosarium), [Vas](https://github.com/numinosumworks/vas), [Circulatio](https://github.com/numinosumworks/circulatio) and [Draconis](https://github.com/numinosumworks/draconis).

## Licence

[Apache-2.0](LICENSE)

Questions: [hello@numinosum.works](mailto:hello@numinosum.works)
