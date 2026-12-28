# 0010. The owner signs releases with an SSH key

- **Status:** Accepted
- **Date:** 2026-12-28

## Context

Whoever can change a release can run a program on every server that installs it. GitHub builds the releases, and agents work in this repository. So a release must be signed (S9), and no agent may be able to publish one that installs (G3). The public keys are in the install script and in every installed program, so changing the way of signing later is hard.

## Decision

GitHub builds the archives and a list of their checksums, as a draft. The owner signs the list on their own computer with an SSH key of type Ed25519 that is used for nothing else: `ssh-keygen -Y sign -n tinctura-release`. There are two such keys, each with its own passphrase: one for every release, and a spare that is kept offline in another place. A signature from either one is enough. Neither key is ever on GitHub or on a server. The install script checks the signature with `ssh-keygen`, and `tinctura upgrade` checks it in the program. Without a right signature, nothing runs and nothing changes.

## Options considered

| Option | Good | Bad |
|---|---|---|
| Two SSH keys of the owner, one of them a spare | `ssh-keygen` is on almost every Linux server, and no new package is needed. Losing one key does not stop upgrades | The owner must keep both keys safe and sign each release by hand |
| One SSH key of the owner | One key less to keep safe | When it is lost, every server must be installed again |
| GitHub's attestations | Nothing to keep safe | Needs the program `gh` on every server, and whoever controls the repository can make one |
| A key stored at GitHub | Releases need no work by hand | An agent or a changed workflow could sign |
| Only checksums | Simple | Whoever changes the archive also changes the checksum |

## Consequences

- When one key is lost, the owner signs the next release with the other. That release brings a new spare key and no longer accepts the lost one.
- When one key is stolen, the steps are the same, and the owner must also warn everyone who uses Tinctura. A server accepts the stolen key until it has the new release.
- When both keys are lost, each server must be installed again with a new script. The data stays.
- The signature covers what GitHub built. It does not prove that the build was right, so the owner compares the checksums with the build log before signing.
- The first install trusts the script that the user downloads from GitHub.
- The program checks signatures with Blood's cryptography, which is not audited.
