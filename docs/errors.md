# Errors

Every fault that Tinctura reports has a fixed code. The code is in the answer of a command, in the answer to a machine that pulls, or in the log. Agents should act on the code, not on the text beside it.

## When pulling

| Code | Cause | Repair |
|---|---|---|
| `IMAGE_NOT_FOUND` | Neither the store nor the upstream registry has the image. Private images also give this | Check the name and tag |
| `INVALID_NAME` | The request is not a valid registry request | Check the name |
| `INVALID_RANGE` | A machine asked for a part of a layer that does not exist | Pull again |
| `NOT_SUPPORTED` | A machine tried to push or delete. Tinctura can only be pulled from, for now | Pull only |
| `TOO_MANY_CONNECTIONS` | More than 64 machines are connected at the same time | Try again |
| `UPSTREAM_NOT_ALLOWED` | The image is not from Docker Hub or GitHub's registry | Use `docker.io` or `ghcr.io` |
| `UPSTREAM_RATE_LIMITED` | The upstream registry allows no more downloads for now. Images in the store still work | Wait, then try again |
| `UPSTREAM_UNREACHABLE` | The upstream registry cannot be reached, or gave an answer that Tinctura cannot use. Images in the store still work | Check the internet connection, then try again |
| `PUSH_NOT_ALLOWED` | A push arrived through the network, or from a web page | Push on the server itself, to `127.0.0.1` with the same port |
| `STORE_FAILED` | The store cannot be read or written, for example because the disk is full | Check the free space, then run `tinctura doctor` |

## From commands

| Code | Cause | Repair |
|---|---|---|
| `CANNOT_LISTEN` | The address does not belong to this computer, or another program uses the port | Choose another address with `--listen` |
| `DATA_UNREADABLE` | The data folder cannot be read or changed | Check that the folder exists and belongs to Tinctura's user |
| `STORE_IN_USE` | Another Tinctura uses the data folder | Stop the other one first |
| `UNKNOWN_COMMAND` | The command does not exist | Use `version`, `doctor` or `serve` |
| `WRONG_USE` | An option is missing, unknown or given twice | Use the command as the answer shows |

## From `tinctura doctor`

| Code | Cause | Repair |
|---|---|---|
| `CHECKSUM_MISMATCH` | Stored data is damaged. In the log or when pulling, it can also mean that a download arrived damaged | `tinctura doctor --repair`, then pull again |
| `BLOB_MISSING` | A tag points to data that is not stored | Pull the image again |
| `BLOB_UNREADABLE` | Stored data cannot be read | Check the disk |
| `FOLDER_UNREADABLE` | A folder in the store cannot be read | Check the disk and who owns the folder |
| `TAG_DAMAGED` | A tag cannot be read | Pull the image again |
| `UPLOAD_LEFTOVER` | A save never finished | `tinctura doctor --repair`. `tinctura serve` also removes it when it starts |

`tinctura doctor --repair` needs Tinctura to be stopped.

## Codes from the registry standard

A machine that pulls receives two codes. `code` is one from the [registry standard](https://github.com/opencontainers/distribution-spec/blob/v1.1.1/spec.md#error-codes), such as `NAME_UNKNOWN`, so that Docker and k3s understand it. `detail.code` is one from the tables above.

`BLOB_UNKNOWN`, `MANIFEST_UNKNOWN`, `NAME_INVALID` and `NAME_UNKNOWN` belong to the standard.
