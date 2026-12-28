# 0014. Scan images in a separate service, and wait for a safe way to hand them over

- **Status:** Proposed
- **Date:** 2026-12-29

## Context

The owner wants to know which stored images have known security problems, and wants one SBOM, a list of all packages, in the format SPDX for each image. The design left scanning out of the first version. We [tested Grype and Syft](../experiments/scanning.md):

- Grype finds the problems, and fails clearly when its database is missing, damaged or older than 5 days.
- The database is a download of 244 MB and needs 4.2 GB of disk. Grype itself is 89 MB. Tinctura may have 20 MB.
- A scan through the registry counts as a use of the image, and can make Tinctura download more. Cleanup would then remove the wrong images when the disk limit is reached. That last part follows from the code and was not tested.
- A scanner reads files from strangers and can be taken over. As another Linux user, it could not touch Tinctura's data or socket. But through `127.0.0.1` it replaced an image that the owner had pushed.
- Both programs can also read an image from a folder, without any network. They found the same packages and problems, and "last used" stayed the same.

## Decision

Scanning is an optional part, off by default. It is **not built now**. It waits for two things:

1. Build plan 5 is done, because the scanner needs a service and a user of its own.
2. Tinctura has a safe way to hand over an image: an export that copies one stored image into a folder.

**Open question for the owner: SPDX or CycloneDX?** Grype cannot make SPDX.

- **Add Syft** and get SPDX, as asked for. It is a second program of 86 MB to check and update.
- **Accept CycloneDX,** the other common standard. Grype makes it alone, with the same packages.

Our advice is CycloneDX, unless something that the owner uses needs SPDX. The rest of this decision is the same for both.

When it is built:

- Tinctura copies a new image into a folder outside its data folder. Only the scanner's group can read it, and nobody but Tinctura can change it. The copy goes after the scan.
- The scanner reads the image **once** and keeps its SBOM. Later it checks only the SBOM, with a newer database.
- The scanner runs as its own service and user, without any network, and with limits for memory, time and disk. It never gets access to the data folder or the socket.
- The database is downloaded in a separate step, only after the owner turned scanning on.
- The versions and checksums of the programs are fixed in Tinctura's own signed release. We check Anchore's signature before each new version.
- Tinctura treats each result as untrusted text. It uses only the JSON, shows how many packages were checked and how old the data is, and "not checked" for every failure. It never says "no problems".

## Options considered

How the scanner gets an image, and which gaps that closes:

| Option | Pushing over the owner's images | Last use | Extra downloads | Use of the normal address | Tested |
|---|---|---|---|---|---|
| (a) Scan once, then check only the SBOM | Open during the scan | Changes once for each image | Possible during the scan | Open during the scan | Yes |
| (b) A folder with a copy | Closed | Closed | Closed | Closed, no network needed | Yes, with a script of our own |
| **(a) and (b) together, proposed** | Closed | Closed | Closed | Closed | Each part, but not a saved SBOM with a newer database |
| (c) Only the network address, where pushing is refused | Closed, if `127.0.0.1` is blocked for the scanner, and only when Tinctura listens on the network | Open | Open | Open | Only that pushing is refused |
| (d) A second address that only looks | Closed, if the normal address is blocked for the scanner | Closed | Closed | Closed, in the same way | No |

- **(a) and (b)** need one new command and no new port. (b) alone would copy each image again for every check. The copy needs as much disk as the packed image: 48.5 MB for Debian, and up to 1.2 seconds.
- **(c)** needs no change in Tinctura, but closes only one gap.
- **(d) is the alternative** if the export turns out to be hard to build. It listens on the server only, but it is a new port that every local user can reach. [Decision 0008](0008-reach-management-through-a-unix-socket.md) refused such a port for management. This one would only show images that every local user can already pull, so it fits as long as it never gets a command. [Decision 0012](0012-the-owner-uses-sudo.md) removed a second port to have less to keep safe, and this would bring one back.
- **(d) also needs more than another port.** systemd's `IPAddressAllow` filters addresses, not ports, so the port for pushing on the same address would stay open. It needs an address of its own such as `127.0.0.2`, a firewall rule for the scanner's user, or a network of its own. None of these was tested.

Who starts the scanner, and when:

| Option | Good | Bad |
|---|---|---|
| Wait, then a separate service | A hijacked scanner cannot change images. The last use stays right | Scanning comes later |
| Build it now as a separate service | Sooner | On the default address, the scanner can push over the owner's images, and its scans count as uses |
| Tinctura starts Grype itself | No second service | A hostile image that takes over Grype has all rights of Tinctura |
| Drop it | Nothing to build, and 4.2 GB of disk less | The owner must scan by hand |

## Consequences

**Rules that need an exception from the owner:**

- L1, because this is a second program with a second data folder.
- L2, because Grype and its database are far over the budget of 20 MB.
- G1, because the exception in [RULES.md](../../RULES.md) covers only the tests and the plan. Building needs a new one, or a closed-off environment.

**Rules that need an approval from the owner:**

- G4: Grype is a new dependency, and Syft another one.
- L5: the download tells Anchore the version of Grype and the internet address of the home.

**Rules that the plan must solve:**

- S9 and U4: who updates Grype between two releases of Tinctura? With fixed checksums, nobody does. A fault in Grype then needs a new release of Tinctura, which the owner installs. Letting Grype update itself would run a program that Tinctura's release does not cover.
- U6: `uninstall` must also remove the second user, the service, the folder with copies and the 4.2 GB of the database.
- U5: the database and the copies must not be in the backup.
- L4: scanning stops 5 days after the last download, while pulls continue.
- S5: results contain text from images.

**Other consequences:**

- The export must check that an image is complete, must not count as a use, and must stop cleanup from removing a part while it copies.
- The server needs about 5.7 GB of free disk for the first download. For an image of 1.2 GB, a scan needed 1.5 GB more for a while, and the copy comes on top.
- An image can hide problems on purpose, and a hijacked scanner can give wrong results. Scanning finds forgotten updates, not attackers.
- Look at this again when build plan 5 is done.
