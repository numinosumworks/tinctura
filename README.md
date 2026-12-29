<p align="center">
  <img src="https://raw.githubusercontent.com/numinosumworks/branding/main/social/banner.png" alt="Numinosum Works: software with a shadow" width="100%">
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/numinosumworks/branding/main/works/tinctura-disc.svg" alt="Tinctura mandala: a drop spreading outward" width="160">
</p>

# Tinctura

A small container registry for homelabs, built for AI agents to install, run and repair. Written in [Blood](https://blood-lang.org).

> **Status: early development.** There is nothing to install yet. Pulling images through Tinctura works, also without internet, and so does pushing your own. It stays under a disk limit. You can choose which images always stay. The cleanup is tested on a real, full disk. An agent can look after it with a few tools, and only you can lift the emergency stop. A deleted image can be brought back for 7 days. Next is installing it with one command.

## What it will do

Tinctura keeps copies of the images you pull and stores the ones you build, so your machines can start containers without internet.

- Cache images from Docker Hub and GitHub's registry
- Store images you push
- Keep chosen images available offline
- Stay under a disk limit by itself
- Find and repair its own faults with `tinctura doctor`

An agent does the work. Tinctura itself enforces what that agent may do, and adding a login or upgrading needs the owner's approval. A deleted image can be brought back for 7 days.

## Install

Not possible yet, because there is no release. From the first one on, this command installs Tinctura as a service on Debian 12 and 13 and Ubuntu 24.04 and 26.04:

```sh
curl -fsSL https://github.com/numinosumworks/tinctura/releases/latest/download/install.sh | sudo sh
```

It checks the owner's signature before anything runs, and asks nothing. Only the server itself can connect, until you choose one of its addresses:

```sh
curl -fsSL https://github.com/numinosumworks/tinctura/releases/latest/download/install.sh | sudo sh -s -- --listen 192.168.1.5:5000
```

With more than one machine in a cluster, choose this, because `127.0.0.1` is a different machine for each of them. Run the same command again to change the address. Images are in `/var/lib/tinctura`, or in the folder you choose with `--data` at the first installation. Your agent must run as a user without `sudo`, who is in the group `tinctura`.

Tinctura starts with the server and comes back after a crash. After the third crash in an hour it stays off, and `systemctl status tinctura` says why. Then solve the cause, and start it again:

```sh
sudo systemctl reset-failed tinctura && sudo systemctl start tinctura
```

### Upgrade

```sh
sudo tinctura upgrade
```

It checks the signature, replaces the program, and watches the new version for a minute. If the new version does not work, the old one comes back by itself, also after a power cut. `tinctura status` then says why. Tags, the list of images to keep and the logs are then as they were before the upgrade, so an image that was pushed during that minute must be pushed again. Pulling from Tinctura fails for a few seconds while the program is replaced.

- `sudo tinctura upgrade --check` only says whether there is a new version.
- `sudo tinctura upgrade --announce on` looks once a day, so that `tinctura status` and your agent can tell you about a new version. It is off by default, because GitHub then sees that this server exists. Nothing is installed without you.
- `sudo tinctura rollback` goes back to the version before, once. Images that came later stay.
- Without internet: put the archive, `SHA256SUMS` and `SHA256SUMS.sig` in one folder, and run `sudo tinctura upgrade --file /path/to/the/archive`.

### Connect Docker and k3s

Run this on each machine that pulls. A machine without Tinctura needs only the program there, no service:

```sh
sudo tinctura connect docker --server 192.168.1.5:5000
sudo tinctura connect k3s --server 192.168.1.5:5000 --restart
```

Each command first shows what it changes, and needs the value it gives you. Then it pulls a test image that only Tinctura has. If that fails, the old settings come back. On the server itself you can leave out `--server`.

- **Nothing stops.** Docker loads its settings again, and containers keep running while k3s restarts.
- **When Tinctura is off,** Docker and k3s pull from the original registry.
- **Docker** can do this only for Docker Hub. For GitHub, write the address in front: `192.168.1.5:5000/ghcr.io/astral-sh/uv`.
- **Your own settings stay.** If a file cannot be changed safely, Tinctura prints the lines to add.
- **To test or undo it,** add `--check` or `--undo`.

### Uninstall

```sh
sudo tinctura uninstall
```

This undoes the connections of this machine and removes the program, the service and its user. Your images stay, unless you add `--delete-data /var/lib/tinctura`. On other machines, run `connect` with `--undo` first.

### Backup

```sh
sudo tinctura backup --to /mnt/other-disk/tinctura.tar
sudo tinctura restore --from /mnt/other-disk/tinctura.tar
```

**Tinctura is off while it makes or restores a backup.** That takes as long as reading or writing all images. Machines that can also reach the original registry pull from there meanwhile.

- **The backup** has all images, tags, settings and logs, but no unfinished uploads and no data that was found damaged. It is an ordinary tar file with a checksum at its end, so `tar -xf` also opens it. It is not encrypted, and only an administrator can read it.
- **A restore** first shows what it replaces, and needs the value it gives you. It also works on another machine, after you installed Tinctura there. The disk needs room for the old and the new data at the same time. If something goes wrong, the old data comes back.
- **To make one each night,** run the first command from a timer with a new file name each time. It never replaces a file.

## Try it

Build it with [Blood 0.0.26](https://github.com/anomalyco/blood/releases/tag/v0.0.26), then start it:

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

At most 10 changes an hour are possible, until you set [another number](docs/tools.md#limit). Each change is in `changes.log` in the data folder. In an emergency, stop all changes, pushes and cleanup. Pulling continues. Only you can lift the stop, as an administrator of the server:

```sh
target/tinctura pause --socket ./data/tinctura.sock
sudo target/tinctura resume --socket ./data/tinctura.sock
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

**A delete can be undone for 7 days.** The image is gone at once, but its data stays on the disk until then. Without a number, this lists what can be brought back:

```sh
target/tinctura undo --socket ./data/tinctura.sock
target/tinctura undo 1 --socket ./data/tinctura.sock
```

**An agent must ask you first.** Tinctura tells it to show you what goes, to warn you, and to wait for your yes in the chat. Tinctura itself cannot check that it did. After 7 days, the image is gone for good.

**Run your agent as a user who cannot use `sudo` without a password.** Tinctura lifts the stop, and changes the limit of changes in an hour, only for an administrator. It cannot check whether your agent is one.

### Give an agent access

The agent needs its own user on the server. Tinctura gets another one, so that the agent cannot open its files. Put the name of the agent's user in the place of `AGENT`:

```sh
sudo groupadd --system tinctura-agents
sudo useradd --system --shell /usr/sbin/nologin tinctura
sudo usermod -aG tinctura-agents AGENT
sudo install -m 755 target/tinctura /usr/local/bin/tinctura
sudo install -d -o tinctura -m 700 /var/lib/tinctura
sudo install -d -o tinctura -g tinctura-agents -m 2755 /run/tinctura
sudo -u tinctura tinctura serve --data /var/lib/tinctura --socket /run/tinctura/tinctura.sock
```

The last command keeps running. The folder `/run/tinctura` is gone after a restart of the server, so make it again then.

Then add an MCP server to the settings of the agent's program, with the command `tinctura` and the argument `mcp`. [Tools](docs/tools.md#agents-over-mcp) has the details. The agent must log in again before the new group counts.

- **The agent's user must not be able to use `sudo` without a password.** It must not be in the group `docker` either, because that group can change every file on the server.
- **The mode 700 matters.** Without it, every user on the server can read the names of your images in the logs.
- **To take the access away,** remove the user from the group with `sudo gpasswd -d AGENT tinctura-agents`, and end all its programs.

Only you can lift the emergency stop, or allow another number of changes in an hour. An agent that needs this shows you the command:

```sh
sudo tinctura resume
sudo tinctura limit 20
```

### When the store is full

Cleanup leaves everything from the last hour alone. When only pushed, kept and very new images are left, a push is refused, and k3s fetches new images from the internet itself. Use it only for testing for now. [Errors](docs/errors.md) explains every error code.

## Who it is for

One person with a home server, a few machines or a small k3s cluster, and an AI agent that looks after them. It will run on Linux, on x86-64 and arm64.

## Limits

- **For homelabs only.** It is not meant for production or for large companies.
- **Not for the public internet.** Traffic on the home network is not encrypted.
- **Blood is in early pre-alpha,** and its encryption is not audited. Tinctura will use it only to reach Docker Hub and other upstream registries.
- **IPv4 only** for connections to upstream registries.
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
| [Errors](docs/errors.md) | Every error code, its cause and its repair |
| [Decisions](docs/adr/README.md) | Important choices and why they were made |
| [Rules](RULES.md) | The rules this project follows, and its exceptions |
| [AGENTS.md](AGENTS.md) | Instructions for agents working on the code |

## The name

In alchemy, the red tincture changes whatever it touches, and Carl Jung wrote about it as an image of inner change. It is one of three Numinosum Works projects for homelabs, with [Nekyia](https://github.com/numinosumworks/nekyia) and [Rubedo](https://github.com/numinosumworks/rubedo).

## Licence

[Apache-2.0](LICENSE)

Questions: [hello@numinosum.works](mailto:hello@numinosum.works)
