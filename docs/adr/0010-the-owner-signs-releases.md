# 0010. The owner signs releases with an SSH key

- **Status:** Proposed
- **Date:** 2026-12-28

## Context

Whoever can change a release can run a program on every server that installs it. GitHub builds the releases, and agents work in this repository. So a release must be signed (S9), and no agent may be able to publish one that installs (G3). The public key is in the install script and in every installed program, so changing the way of signing later is hard.

## Decision

GitHub builds the archives and a list of their checksums, as a draft. The owner signs the list on their own computer with an SSH key of type Ed25519 that is used for nothing else: `ssh-keygen -Y sign -n tinctura-release`. The key is never on GitHub or on a server. The install script checks the signature with `ssh-keygen`, and `tinctura upgrade` checks it in the program. Without a right signature, nothing runs and nothing changes.

## Options considered

| Option | Good | Bad |
|---|---|---|
| An SSH key of the owner | `ssh-keygen` is on almost every Linux server, and no new package is needed | The owner must keep the key safe and sign each release by hand |
| GitHub's attestations | Nothing to keep safe | Needs the program `gh` on every server, and whoever controls the repository can make one |
| A key stored at GitHub | Releases need no work by hand | An agent or a changed workflow could sign |
| Only checksums | Simple | Whoever changes the archive also changes the checksum |

## Consequences

- When the key is lost, installed programs cannot upgrade by themselves. The owner then makes a new key, and each server is installed again with the new script. The data stays.
- When the key is stolen, the same steps are needed, and the owner must warn everyone who uses Tinctura.
- The signature covers what GitHub built. It does not prove that the build was right, so the owner compares the checksums with the build log before signing.
- The first install trusts the script that the user downloads from GitHub.
- The program checks signatures with Blood's cryptography, which is not audited.
