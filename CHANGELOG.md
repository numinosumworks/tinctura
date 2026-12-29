# Changelog

What changed for people who use Tinctura. Versions follow [SemVer](https://semver.org/). The newest version is first, and its number must be the same as in the program and the tag.

## 0.1.0

The first release. It is not published yet.

- Pulls images from Docker Hub and GitHub's registry, keeps a copy, and serves it without internet
- Stores images that you push under `own/`
- Stays under a disk limit, and always keeps the images that you choose
- Finds damaged data and repairs it
- Tools for agents over MCP, with a preview for each change and 7 days to undo a delete
