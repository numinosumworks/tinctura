# Proof results

2026-12-27 · Task 2 of [build plan 1](plans/1-proof-and-image-store.md)

Can Blood move large images without holding them in memory? **Yes.** Peak memory stayed under 4 MB in every test, and the limit is 64 MB. All five checks pass.

## Results

| Check | Needed to continue | Measured | Result |
|---|---|---|---|
| Peak memory during each 1 GB upload | Under 64 MB | Highest: 2.3 MB with a known length, 2.5 MB chunked | Passed |
| Checksum after each upload and download | Correct | All correct, compared with `sha256sum` on the saved files | Passed |
| `docker push` of a 1 GB layer | Finishes without errors | Docker Engine finished on x86-64 (24.8 s, peak 2.4 MB) and arm64 (29.0 s, peak 2.2 MB). `podman push` also works | Passed |
| Download from Docker Hub, including its redirect | Works | `library/nginx:latest`, 32,042,804 bytes, redirect 307 to `production.cloudfront.docker.com`, peak 3.5 MB | Passed |
| Download from `ghcr.io`, including its redirect | Works | `astral-sh/uv:latest`, 18,725,931 bytes, redirect 307 to `pkg-containers.githubusercontent.com`, peak 3.5 MB | Passed |

Peak memory is `VmHWM` from `/proc`. Each test ran in a new process. On the Mac, the uploads took 1.4 s (known length) and 1.8 s (chunked).

## Pushing without HTTPS

Docker Engine allows plain HTTP on `127.0.0.1`. Podman does not, and needs `podman push --tls-verify=false`. Without it, Podman stops before sending any data:

```
http: server gave HTTP response to HTTPS client
```

## Where it ran

- Blood 0.0.25, with its packages `http` and `http.tls` from the same release
- Linux 7.2.7 arm64, in containers with 1 CPU and 1 GB of memory (512 MB for the push), in a Podman virtual machine on an Apple M3 Pro
- Podman 6.2.0 client, 6.1.4 server
- Uploads and `docker push` also on GitHub's Ubuntu 24.04 machines, x86-64 and arm64, with Docker Engine 28.0.4: [test run](https://github.com/numinosumworks/tinctura/actions/runs/52117013286)

## What this means for the design

- **Uploads:** Blood's own web server is not needed for them. `http.next_head`, `std.sys.Net.recv_upto` and `http.ChunkedDecoder` are enough, with pieces of 256 KiB.
- **Docker and Podman send layers chunked,** in one `PATCH`, followed by an empty `PUT` with the checksum. The size is not known in advance, so the disk limit has to be checked while saving.
- **Downloads need `http.tls`,** a package that plan 1 did not name. Plan 2 needs the owner's approval for it (G4). Its encryption is not audited.
- **Redirects** are not followed by `HttpStream`. Tinctura has to do it and must not send the login token to the second server.

## Not tested

- Downloads on Linux x86-64
- Several uploads at the same time: the test program handled one connection at a time
- Slow or broken connections, and downloads of 1 GB or more
- Flushing to disk: the test program did not do it, so real saves will be slower
