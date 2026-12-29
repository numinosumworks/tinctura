# Architecture decision records

The important choices in this project, and why they were made. How and when to write one, with a template, is in the [shared ADR instructions](https://github.com/numinosumworks/.github/blob/main/adr/README.md). Decisions that apply to every project are there too.

| Number | Decision | Status |
|---|---|---|
| [0001](0001-store-images-as-files-with-a-small-index.md) | Store images as files with a small index | Accepted |
| [0002](0002-run-outside-the-cluster.md) | Run outside the cluster it serves | Accepted |
| [0003](0003-keep-management-off-the-network.md) | Keep management off the network | Accepted |
| [0004](0004-handle-uploads-below-the-web-server.md) | Handle uploads below Blood's web server | Accepted |
| [0005](0005-pass-data-on-while-downloading.md) | Pass image data on while it is downloading | Accepted |
| [0006](0006-keep-the-index-in-memory.md) | Keep the index in memory | Accepted |
| [0007](0007-names-of-pushed-images.md) | Names of pushed images start with `own/` | Accepted |
| [0008](0008-reach-management-through-a-unix-socket.md) | Reach management through a Unix socket | Accepted |
| [0009](0009-approve-with-an-owner-code.md) | Approve on a local page with an owner code | Replaced by 0012 |
| [0010](0010-the-owner-signs-releases.md) | The owner signs releases with an SSH key | Accepted |
| [0011](0011-delete-with-an-undo.md) | Delete after a yes in the chat, with an undo | Accepted, its command replaced by 0015 |
| [0012](0012-the-owner-uses-sudo.md) | The owner uses sudo instead of a page | Accepted |
| [0013](0013-screens-for-people.md) | A screen in the terminal, not in the browser | Accepted |
| [0014](0014-scan-images-in-a-separate-service.md) | Scan images in a separate service, and wait for a safe way to hand them over | Accepted |
| [0015](0015-undo-and-restore.md) | `undo` brings a deleted image back, `restore` is only for backups | Accepted |
| [0016](0016-own-registry-file-for-k3s.md) | A registry file of our own for k3s | Accepted |
| [0017](0017-keep-choices-with-the-data.md) | Keep the owner's choices with the data | Accepted |
