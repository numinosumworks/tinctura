# Changelog

What changed for people who use Tinctura. Versions follow [SemVer](https://semver.org/). The newest version is first, and its number must be the same as in the program and the tag.

## 0.1.0

The first release. It is not published yet.

- Pulls images from Docker Hub and GitHub's registry, keeps a copy, and serves it without internet
- Stores images that you push under `own/`
- Stays under a disk limit, and always keeps the images that you choose
- Finds damaged data and repairs it
- One command installs it as a service on Debian 12 and 13 and Ubuntu 24.04 and 26.04, on x86-64 and arm64. Older processors, such as in a Raspberry Pi 4, get their own program
- One command upgrades it. A version that does not work goes back by itself, and `sudo tinctura rollback` goes back later
- `status` shows what the last upgrade did, and a new version if you turn that on with `sudo tinctura upgrade --announce on`
- One command makes a backup, and one restores it, also on another machine
- `sudo tinctura connect` points Docker or k3s to Tinctura, tests it and can undo it
- `sudo tinctura uninstall` puts the machine back as it was, and keeps the images
- Tools for agents over MCP, with a preview for each change and 7 days to undo a delete
- A skill that teaches an agent to install, run, repair and upgrade Tinctura, and one for changing its code
