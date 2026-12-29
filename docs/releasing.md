# Releasing Tinctura

Only the owner publishes a release (G3). GitHub builds it, and the owner signs the list of checksums on their own computer. Without that signature, no server installs it. See [decision 0010](adr/0010-the-owner-signs-releases.md).

## Once: make the two keys

Use a computer that only you use, not a server. Each command asks for a passphrase. Choose a different one for each key, and keep both in your password manager.

```sh
ssh-keygen -t ed25519 -C tinctura-release -f ~/.ssh/tinctura-release
ssh-keygen -t ed25519 -C tinctura-spare -f ~/.ssh/tinctura-spare
```

- **The first key** signs every release. It stays on your computer.
- **The spare** is for the day when the first one is lost or stolen. Copy `tinctura-spare` to a USB stick, check that the copy can be read, keep it in another place, and delete the file from the computer.
- **Never** put a file without `.pub` on GitHub, on a server or in a chat, and never give it to an agent.

Only the two public halves, which end in `.pub`, go into `RELEASE_KEYS` in `src/release.blood` and into `key_1` and `key_2` in `install.sh`:

```sh
cat ~/.ssh/tinctura-release.pub ~/.ssh/tinctura-spare.pub
```

## Each release

1. In a pull request, set the new version in `VERSION` in `src/main.blood` and at the top of `CHANGELOG.md`. Merge it.
2. Tag that commit on `main`, and push the tag. This example is for 0.1.0:

   ```sh
   git switch main && git pull
   git tag v0.1.0 && git push origin v0.1.0
   ```

3. Wait for the workflow `release`. It builds the four archives and a draft. It fails when the versions differ or a program is over 20 MB.
4. Download the list, and compare it with the one that the job "list of checksums" printed. They must be the same.

   ```sh
   gh release download v0.1.0 --pattern SHA256SUMS
   cat SHA256SUMS
   ```

5. Sign it. This makes the file `SHA256SUMS.sig`.

   ```sh
   ssh-keygen -Y sign -n tinctura-release -f ~/.ssh/tinctura-release SHA256SUMS
   ```

6. Add the signature to the draft, and publish it.

   ```sh
   gh release upload v0.1.0 SHA256SUMS.sig
   gh release edit v0.1.0 --draft=false
   ```

## When a key is lost or stolen

Sign the next release with the other key. That release brings a new spare and no longer accepts the old key. When a key was stolen, also warn everyone who uses Tinctura, because a server accepts it until it has the new release.
