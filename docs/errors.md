# Errors

Every fault that Tinctura reports has a fixed code. The code is in the answer of a command, in the answer to a machine that pulls, or in the log. Agents should act on the code, not on the text beside it.

## When pulling and pushing

| Code | Cause | Repair |
|---|---|---|
| `DISK_LIMIT_REACHED` | The store is full, and only pushed images, kept images, deleted images that can still be brought back and images used in the last hour are left. Or the new data is larger than the whole limit. Everything stored still works | Raise the limit with `tinctura keep --limit`, or keep fewer images |
| `IMAGE_NOT_FOUND` | Neither the store nor the upstream registry has the image. Private images also give this. For `tinctura undo`: no deleted image has this number, or its 7 days are over | Check the name and tag. `tinctura undo` lists the numbers |
| `INVALID_NAME` | The request is not a valid registry request | Check the name |
| `INVALID_RANGE` | A machine asked for a part of a layer that does not exist | Pull again |
| `CHANGES_PAUSED` | The emergency stop is on, so pushes and changes are refused and cleanup waits. Pulling continues. A `paused.json` that cannot be read counts as a stop | The owner lifts it with [`sudo tinctura resume`](tools.md#resume) |
| `NAME_NOT_OWN` | A pushed image has a name that does not start with `own/` | Use a name such as `127.0.0.1:5000/own/app` |
| `MANIFEST_NOT_USABLE` | A pushed manifest is not a manifest, is of an unknown kind, or says something that is not true | Build the image again |
| `MANIFEST_TOO_LARGE` | A pushed manifest has more than 4 MiB | Use fewer layers or labels |
| `NOT_SUPPORTED` | A machine tried something else than pulling and pushing, such as deleting | Pull or push only. To delete a pushed image, use `tinctura delete` |
| `PARTS_MISSING` | A pushed manifest names a layer, configuration or processor that is not stored | Push the whole image |
| `TOO_MANY_UPLOADS` | 64 uploads are unfinished. Each is removed after an hour without data | Try again later |
| `UPLOAD_NOT_FOUND` | The upload does not exist, was removed after an hour without data, or was lost because Tinctura restarted | Push again |
| `UPLOAD_OUT_OF_ORDER` | A piece does not continue where the last one ended, or another request is still sending to this upload | Ask where to continue, or push again |
| `TOO_MANY_CONNECTIONS` | More than 64 machines are connected at the same time | Try again |
| `UPSTREAM_NOT_ALLOWED` | The image is not from Docker Hub or GitHub's registry | Use `docker.io` or `ghcr.io` |
| `UPSTREAM_RATE_LIMITED` | The upstream registry allows no more downloads for now. Images in the store still work | Wait, then try again |
| `UPSTREAM_UNREACHABLE` | The upstream registry cannot be reached, or gave an answer that Tinctura cannot use. Images in the store still work | Check the internet connection, then try again |
| `PUSH_NOT_ALLOWED` | A push arrived through the network, or from a web page | Push on the server itself, to `127.0.0.1` with the same port |
| `STORE_FAILED` | The store cannot be read or written, for example because the disk is full. With the log line `delete not finished`, a delete or an undo waits for the next start, push, delete or undo | Check the free space, then run `tinctura doctor` |

## From commands

| Code | Cause | Repair |
|---|---|---|
| `APPROVAL_NEEDED` | Only the owner can lift the emergency stop or set the change limit, as an administrator of the server | Tell the owner the command in `next`, such as `sudo tinctura resume`. An agent never runs it itself |
| `CANNOT_LISTEN` | The address does not belong to this computer, or the port is one that only an administrator may use. With `--wait SECONDS`, as in the service, Tinctura first waits so long for an address that the computer does not have yet. For the socket: another server uses it, something else has that name, or the path is longer than about 90 characters | Choose another address with `--listen`, or another path with `--socket` |
| `PORT_IN_USE` | Another program uses the port. `cause` names it when this user may see it | Stop that program, or choose another port with `--listen` |
| `CHANGES_NOT_SAFE` | The file `changes.log` in the data folder cannot be read or written, so nothing was changed. For a delete, it can also mean that something in the store cannot be read, so nobody can say what other images need. Pulling, pushing and cleanup continue. `tinctura pause` is the exception: it still works, and says that it could not be logged. The owner cannot lift the stop until the log works again | Check the free space and who owns the file. For a delete, run `tinctura doctor`. Tell the owner |
| `CHANGE_LIMIT_DAMAGED` | The file `change-limit.json` in the data folder cannot be read, so tools can make 10 changes in an hour | The owner sets the change limit again with `sudo tinctura limit NUMBER`. If that fails, remove `change-limit.json` from the data folder first |
| `CHANGE_LIMIT_REACHED` | Tools made as many changes in the last hour as the owner allows. Without another choice, these are 10. A time in the log up to an hour in the future also counts. A later one does not, because the clock was wrong then | Wait until the time in `until` |
| `DELETED_ENTRY_DAMAGED` | A file in the folder `deleted` of the data folder cannot be read. It belongs to a deleted image, and nobody can say which data that image needs. So no data is removed, not even by cleanup, until this is solved. Nothing is lost, and pulling, pushing, deleting and bringing back other images continue. This code is also in the log | The owner looks at the file that `tinctura status` names, and restores it from a backup. Without a backup, the owner moves it out of the data folder. Then that image cannot be restored any more. Start Tinctura again afterwards |
| `DATA_UNREADABLE` | The data folder cannot be read or changed. After `tinctura pause`, this means that the stop is not on | Check that the folder exists and belongs to Tinctura's user |
| `KEEP_LIST_DAMAGED` | The file `keep.json` in the data folder cannot be read. Until it can, no image is removed. This code is also in the log | Move `keep.json` out of the data folder and set the kept images again |
| `NOT_ALLOWED` | This user may not open the socket of the server | The owner runs `sudo usermod -aG tinctura USER`, and the user logs in again |
| `NOT_CHECKED_YET` | No check of the stored data has ended since the server started, so there is nothing to repair yet. A check is running now | Run `tinctura doctor` until it shows the time of a check |
| `PREVIEW_OUTDATED` | The value `confirm` does not belong to what the change would do now, for example because something else changed in between, or because a day has passed since the preview of a delete. Nothing was changed. | Look at the new preview in the answer, and confirm that one. |
| `REPORT_NOT_SAVED` | `tinctura report` cannot make its file in the current folder. Or a file with the same name is there already, and it was not changed | Run it again, in a folder where you can write |
| `SERVER_NOT_RUNNING` | Nothing answers on the socket, or not in time. | `systemctl status tinctura` says why. The owner starts it with `sudo systemctl reset-failed tinctura && sudo systemctl start tinctura`. When the server uses another socket, give its path with `--socket` |
| `STORE_IN_USE` | Another Tinctura uses the data folder | Stop the other one first |
| `UNKNOWN_COMMAND` | The command does not exist | Use `version`, `status`, `images`, `explain`, `doctor`, `report`, `keep`, `delete`, `undo`, `pause`, `resume`, `limit`, `install`, `upgrade`, `rollback`, `backup`, `restore`, `connect`, `uninstall`, `mcp` or `serve` |
| `WRONG_USE` | An option is missing, unknown or given twice, or a request on the socket is not as [tools.md](tools.md) says | Use the command as the answer shows |

## From `tinctura doctor`

| Code | Cause | Repair |
|---|---|---|
| `CHECKSUM_MISMATCH` | Stored data is damaged. In the log or when pulling, it can also mean that a download arrived damaged. When pushing, it means that the data does not have the promised checksum, or that a part of the image is stored but damaged, and the image was not stored | `tinctura doctor --repair`, then pull or push again |
| `BLOB_MISSING` | A tag points to data that is not stored. With the log line `undo not finished`, a part of a deleted image was lost | Pull the image again |
| `BLOB_UNREADABLE` | Stored data cannot be read | Check the disk |
| `FOLDER_UNREADABLE` | A folder in the store cannot be read | Check the disk and who owns the folder |
| `IMAGE_INCOMPLETE` | A pushed image needs data that is damaged or missing. Tinctura cannot fetch it, because only you have it. A deleted image like that cannot be brought back | Push the image again |
| `REPAIR_STOPPED` | The same fault came back for the third time in an hour, so it is not repaired again | Run `tinctura report`. The disk or the memory may be failing. An hour later, Tinctura tries again |
| `TAG_DAMAGED` | A tag cannot be read | Pull the image again |
| `UPLOAD_LEFTOVER` | A save never finished, and nobody used it for an hour | `tinctura doctor --repair`. `tinctura serve` also removes it when it starts |

The log line `cleanup stopped` means that something in the store cannot be read, so nobody can say what is still needed. Then Tinctura removes nothing until it is repaired. Run `tinctura doctor`, and `tinctura doctor --repair` when it found something. If the log names an image under `own/`, also push that same image again: without its manifest, nobody knows which layers belong to it. `tinctura doctor` names the pushed images that are not whole.

`tinctura doctor` asks the running server. When it is stopped, use `tinctura doctor --data DIR`. With `--repair`, that one needs Tinctura to be stopped.

## Codes from the registry standard

A machine that pulls or pushes receives two codes. `code` is one from the [registry standard](https://github.com/opencontainers/distribution-spec/blob/v1.1.1/spec.md#error-codes), such as `NAME_UNKNOWN`, so that Docker and k3s understand it. `detail.code` is one from the tables above.

`BLOB_UNKNOWN`, `BLOB_UPLOAD_INVALID`, `BLOB_UPLOAD_UNKNOWN`, `DIGEST_INVALID`, `MANIFEST_BLOB_UNKNOWN`, `MANIFEST_INVALID`, `MANIFEST_UNKNOWN`, `NAME_INVALID` and `NAME_UNKNOWN` belong to the standard.

## When installing

The script `install.sh` and `sudo tinctura install` give these. Except for `INSTALL_STOPPED` and `SERVICE_NOT_STARTED`, nothing was changed.

| Code | Cause | Repair |
|---|---|---|
| `ALREADY_THERE` | A user, group, folder, command or service with the name of Tinctura exists, and Tinctura did not make it | Look at what `cause` names. Rename or remove it only when nobody needs it, or choose another folder with `--data` |
| `DOWNLOAD_CHANGED` | The downloaded program is not the one in the signed list | Run the script again. If it happens again, tell the owner of Tinctura |
| `DOWNLOAD_FAILED` | GitHub cannot be reached, or this version does not exist | Check the internet connection and the version |
| `INSTALL_DAMAGED` | `/opt/tinctura/installed.json` cannot be read, so nobody can say what was installed | Restore that file from a backup |
| `INSTALL_STOPPED` | A step failed, for example because the disk is full. `cause` names it | Solve it and install again. That continues where it stopped. When the program does not run from the temporary folder, give the script another one with `sudo TMPDIR=/root sh` |
| `NO_SYSTEMD` | The system does not use systemd | Use Debian 12 or 13, or Ubuntu 24.04 or 26.04 |
| `NOT_ADMINISTRATOR` | The command ran without `sudo` | The owner runs it with `sudo`. An agent never does |
| `OTHER_VERSION_INSTALLED` | Another version is installed, or its installation was interrupted | Upgrade, or finish it with the `--version` that `next` names |
| `RELEASE_NOT_SIGNED` | The list of checksums has no right signature of the owner | Do not install this release, and tell the owner of Tinctura |
| `SERVICE_NOT_STARTED` | Everything is in place, but the service does not answer within 30 seconds | Read `sudo journalctl -u tinctura`, solve it and install again |
| `SYSTEM_NOT_SUPPORTED` | The system is not Linux on x86-64 or arm64 | Use another server |
| `TOOL_MISSING` | A program that every supported system has is missing, such as `ssh-keygen` | Install it, for example with `sudo apt install openssh-client` |

## When upgrading

`sudo tinctura upgrade` and `sudo tinctura rollback` give these, and also most codes from [When installing](#when-installing). Except for `UPGRADE_UNDONE`, nothing was changed.

| Code | Cause | Repair |
|---|---|---|
| `NOTHING_BEFORE` | There is no version to go back to. Going back works once after each upgrade | Choose a version with `sudo tinctura upgrade --version` |
| `NOT_INSTALLED` | Tinctura is not installed as a service, or the installation was interrupted | Install it with `install.sh` |
| `OLDER_VERSION` | The release is older than the version that is installed. It may have faults that are solved now | Give `--version` with exactly this version, only if you want the older one |
| `UPGRADE_REFUSED` | The program of the new version does not run on this server | Tell the owner of Tinctura |
| `UPGRADE_RUNNING` | Another command is changing Tinctura now, or an upgrade does not come to its end | Wait until it is done. After 10 minutes, read `sudo journalctl -u tinctura-upgrade` |
| `UPGRADE_UNDONE` | The new version did not work. `cause` says why. The old version is back, with its data from before the upgrade. A store that is full is no reason | When `cause` says that the old version did not answer either, read `sudo journalctl -u tinctura`: the address may no longer belong to this server. Otherwise send `tinctura report` to the owner of Tinctura, and wait for the next version |

## When making or restoring a backup

`sudo tinctura backup` and `sudo tinctura restore` give these, and also `ALREADY_THERE`, `NOT_ADMINISTRATOR`, `NOT_INSTALLED`, `UPGRADE_RUNNING`, `CHANGES_PAUSED` and `PREVIEW_OUTDATED`. The data is as it was before.

| Code | Cause | Repair |
|---|---|---|
| `BACKUP_DAMAGED` | The file is not a whole backup of Tinctura, for example because it was cut while it was copied | Copy it again, or use another backup |
| `BACKUP_FAILED` | There is no backup. `cause` says why, for example because the disk is full, or because the data folder has a link instead of a folder. Tinctura runs again, if it ran before | Solve it and make the backup again |
| `RESTORE_UNDONE` | The backup could not be used, or the restore was interrupted. `cause` says why. The data from before is there again | Solve it and restore again. The disk needs room for the old and the new data at the same time |
| `SERVICE_NOT_STARTED` | The backup is whole, but Tinctura does not answer after it. The address may no longer belong to this server | Read `sudo journalctl -u tinctura`, or choose another address with `sudo tinctura install --listen` |

## When connecting or uninstalling

`sudo tinctura connect` and `sudo tinctura uninstall` give these, and also `ALREADY_THERE`, `CHANGES_PAUSED`, `NOT_ADMINISTRATOR`, `PREVIEW_OUTDATED`, `SERVER_NOT_RUNNING` and `TOOL_MISSING`. `ALREADY_THERE` can name a copy that ends with `.before-tinctura`: your settings from before an earlier connection.

| Code | Cause | Repair |
|---|---|---|
| `NOT_CONNECTED` | Docker or k3s did not get a test image that only Tinctura has. After `connect`, the settings from before are back | Do what `next` says. Is there a proxy in the settings of Docker, or did k3s not restart yet? |
| `SETTINGS_CHANGED` | Somebody changed the file after it was connected, so Tinctura leaves it alone | Do what `next` says, and run the command again. Your other changes stay |
| `SETTINGS_NOT_CHANGED` | The settings cannot be changed safely: the file is damaged, a link or not the administrator's, or the setting is already somewhere else | Add the lines that `next` shows yourself |
