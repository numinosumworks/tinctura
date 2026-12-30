#!/bin/bash
# Tests `tinctura upgrade`, `rollback`, `backup` and `restore`: `tools/upgrade-test.sh FOLDER`, with the
# programs of tools/upgrade-builds.sh. Changes the whole system, so it only runs as an administrator on a machine
# that is thrown away. tools/install-test-in.sh starts such a machine.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "${THROWAWAY_MACHINE:-}" = yes ] || { echo 'set THROWAWAY_MACHINE=yes, only on a machine that is thrown away' >&2; exit 2; }
builds=$(realpath "$1")
place=/opt/upgrade-test
data=/var/lib/tinctura
address=127.0.0.1:5000
rm -rf $place; mkdir -p $place/kill; cp "$builds"/{old,quick,new} $place/; cp "$builds/key" $place/key; chmod 600 $place/key
work=$place/work; mkdir $work

failed() { echo "failed: $*" >&2; journalctl -u tinctura -u tinctura-upgrade --no-pager -n 30 >&2 || true; exit 1; }
passed() { echo "ok: $*"; }

# release VERSION PROGRAM: signed as the owner does it.
release() {
    local folder=$place/releases/download/v$1 kind
    rm -rf "$folder" $work/box; mkdir -p "$folder" $place/releases/latest $work/box
    cp "$2" $work/box/tinctura; chmod 755 $work/box/tinctura
    for kind in linux-x86_64 linux-x86_64-older linux-arm64 linux-arm64-older; do tar -C $work/box -czf "$folder/tinctura-$1-$kind.tar.gz" tinctura; done
    (cd "$folder" && sha256sum tinctura-*.tar.gz > SHA256SUMS && ssh-keygen -q -Y sign -n tinctura-release -f $place/key SHA256SUMS 2> /dev/null)
    ln -sfn "../download/v$1" $place/releases/latest/download
}
# broken TEXT: a version 1.1.0 that does TEXT instead of serving.
broken() {
    printf '#!/bin/sh\nnew=%s/new\nif [ "$1" != serve ]; then exec $new "$@"; fi\n%s\n' $place "$1" > $work/broken
    release 1.1.0 $work/broken
}
clean() {
    systemctl disable --now tinctura-look.timer > /dev/null 2>&1 || true
    systemctl disable --now tinctura tinctura-upgrade > /dev/null 2>&1 || true
    rm -rf /opt/tinctura /usr/local/bin/tinctura /etc/systemd/system/tinctura.service /etc/systemd/system/tinctura-upgrade.service /etc/systemd/system/tinctura-look.* $data
    systemctl daemon-reload
    systemctl reset-failed tinctura tinctura-upgrade > /dev/null 2>&1 || true
    ! getent passwd tinctura > /dev/null || userdel tinctura
    ! getent group tinctura > /dev/null || groupdel tinctura
}
answers() { curl -fsS --max-time 5 "http://$address/v2/" > /dev/null; }
is_running() { answers && [[ $(tinctura status --json) == *"\"version\":\"$1\""* ]]; }

# start PROGRAM: installed, with images, tags, a kept and a deleted image and another change limit.
start() {
    clean
    mkdir -p $data; cp -a $work/store/. $data/
    "$1" install > /dev/null || failed 'cannot install'
    push own/mine 1; push own/gone 1
    confirmed keep --add docker.io/library/app:v3
    confirmed delete own/gone:1
    tinctura limit 7 > /dev/null || failed 'cannot set the limit'
    contents > $work/before
}
push() {
    local layer config manifest file digest where
    printf '%s' "layer of $1" > $work/layer; printf '{"architecture":"arm64","os":"linux","rootfs":{"type":"layers","diff_ids":[]}}' > $work/config
    layer=$(sha256sum $work/layer | cut -d ' ' -f 1); config=$(sha256sum $work/config | cut -d ' ' -f 1)
    for file in layer config; do
        digest=$(sha256sum $work/$file | cut -d ' ' -f 1)
        where=$(curl -fsS -D - -o /dev/null -X POST "http://$address/v2/$1/blobs/uploads/" | tr -d '\r' | sed -n 's/^[Ll]ocation: //p')
        case $where in http*) ;; *) where=http://$address$where ;; esac
        curl -fsS -o /dev/null -X PUT -H 'Content-Type: application/octet-stream' --data-binary @$work/$file "$where$(case $where in *\?*) echo '&' ;; *) echo '?' ;; esac)digest=sha256:$digest" || failed "cannot push to $1"
    done
    manifest='{"schemaVersion":2,"mediaType":"application/vnd.oci.image.manifest.v1+json","config":{"mediaType":"application/vnd.oci.image.config.v1+json","digest":"sha256:'$config'","size":'$(stat -c %s $work/config)'},"layers":[{"mediaType":"application/vnd.oci.image.layer.v1.tar","digest":"sha256:'$layer'","size":'$(stat -c %s $work/layer)'}]}'
    curl -fsS -o /dev/null -X PUT -H 'Content-Type: application/vnd.oci.image.manifest.v1+json' --data-binary "$manifest" "http://$address/v2/$1/manifests/$2" || failed "cannot push $1"
}
# A change with its preview.
confirmed() {
    local said code
    said=$(tinctura "$@" --json || true)
    code=$(printf '%s' "$said" | sed -n 's/.*"confirm":"\([^"]*\)".*/\1/p')
    [ -n "$code" ] || failed "$* gives no value to confirm: $said"
    tinctura "$@" --confirm "$code" > /dev/null || failed "cannot $*"
}
# What the owner would miss.
contents() {
    (cd $data && find tags -type f -exec sha256sum {} + | sort -k 2)
    curl -fsS "http://$address/v2/own/mine/manifests/1" | sha256sum
    curl -fsS "http://$address/v2/library/app/manifests/v3" | sha256sum
    tinctura status --json | grep -oE '"(cached|pushed|kept|count|change_limit)":[0-9]+'
    tinctura images --find app:v3 --json | grep -o '"kept":[a-z]*' || true
    tinctura undo --json | grep -o 'own/gone' | sort -u
}
same() { contents > $work/after || failed "$1: cannot read the images"; diff $work/before $work/after || failed "$1: something is missing"; }
# went_back NAME CAUSE: the upgrade is refused by itself within two minutes, and `status` says why.
went_back() {
    local said
    SECONDS=0
    local code=0
    said=$(tinctura upgrade 2>&1) || code=$?
    [ $code = 2 ] || failed "$1 ended with $code: $said"
    [ $SECONDS -le 120 ] || failed "$1 took $SECONDS seconds"
    [[ $said == *'"code":"UPGRADE_UNDONE"'*"$2"* ]] || failed "$1 gave: $said"
    is_running 1.0.0 || failed "$1: the old version does not run"
    [[ $(tinctura status) == *'Upgrade undone:'*"$2"* ]] || failed "$1: status does not say why"
    same "$1"
    passed "$1: back after $SECONDS seconds"
}
refused() {
    local code=$1 name=$2 before said
    shift 2
    before=$(readlink /opt/tinctura/current; systemctl show -p MainPID tinctura)
    local status=0
    said=$("$@" 2>&1) || status=$?
    [ $status = 2 ] || failed "$name ended with $status: $said"
    [[ $said == *"\"code\":\"$code\""* ]] || failed "$name gave: $said"
    [ "$before" = "$(readlink /opt/tinctura/current; systemctl show -p MainPID tinctura)" ] && [ ! -e /opt/tinctura/download ] || failed "$name changed something"
    passed "$name: $code"
}

mkdir $work/store
python3 tools/many-images.py make $work/store 20 > /dev/null
echo '{"limit":10000000000,"images":[]}' > $work/store/keep.json
touch $work/store/.store.lock

# Upgrade and rollback, with everything still there.
clean
refused NOT_INSTALLED 'nothing is installed' $place/old upgrade
start $place/old
refused NOT_ADMINISTRATOR 'not an administrator' setpriv --reuid=65534 --regid=65534 --clear-groups tinctura upgrade
refused NOTHING_BEFORE 'a rollback without an upgrade' tinctura rollback
refused DOWNLOAD_FAILED 'no release' tinctura upgrade
release 1.1.0 $place/new
[[ $(tinctura upgrade --check) == 'Version 1.1.0 is available'* ]] || failed 'the check does not see the new version'
[[ $(tinctura upgrade --check --json) == '{"v":1,"ok":true,"text":"Version 1.1.0 is available'* ]] || failed 'the check with --json'

# Announcing a new version: only when the owner turned it on.
shows_new() { [[ $(tinctura status --json) == *'"new_version":{"version":"1.1.0","next":[{"action":"sudo tinctura upgrade","needs":"owner"}]}'* ]]; }
[[ $(setpriv --reuid=65534 --regid=65534 --clear-groups tinctura upgrade --version 1.1.0 || true) == *'{"action":"sudo tinctura upgrade --version 1.1.0","needs":"owner"}'* ]] || failed 'the step for the owner is not exact'
! shows_new || failed 'status shows a new version, although nobody turned that on'
mv $place/releases $place/away
refused DOWNLOAD_FAILED 'announcing without internet' tinctura upgrade --announce on
[ ! -e /etc/systemd/system/tinctura-look.timer ] || failed 'announcing is on, although it was refused'
mv $place/away $place/releases
for turn in first second; do tinctura upgrade --announce on > /dev/null || failed "announcing, the $turn time"; done
shows_new || failed 'status does not show the new version'
[[ $(tinctura status) == *'New version: "1.1.0". Next: sudo tinctura upgrade'* ]] || failed 'status as text'
systemctl is-enabled --quiet tinctura-look.timer && systemctl is-active --quiet tinctura-look.timer || failed 'nothing looks every day'
rm /opt/tinctura/newest.json
systemctl start tinctura-look.service || failed 'the daily check'
shows_new && is_running 1.0.0 || failed 'the daily check found nothing, or installed something'
mv $place/releases $place/away
systemctl start tinctura-look.service || failed 'the daily check without internet'
mv $place/away $place/releases
for turn in first second; do tinctura upgrade --announce off > /dev/null || failed "no announcing, the $turn time"; done
[ -z "$(find /etc/systemd /opt/tinctura -name 'tinctura-look*' -o -name newest.json)" ] && ! shows_new || failed 'something still looks for new versions'
tinctura upgrade --announce on > /dev/null || failed 'announcing again'
passed 'announcing a new version'

tinctura pause > /dev/null
refused CHANGES_PAUSED 'an upgrade during the emergency stop' tinctura upgrade
tinctura resume > /dev/null
SECONDS=0; said=$(tinctura upgrade) || failed "the upgrade: $said"
echo "$said"; [ $SECONDS -ge 60 ] || failed 'the new version was not watched for a minute'
is_running 1.1.0 || failed 'the new version does not run'
same 'the upgrade'
[[ $(tinctura status --json) == *'"last_upgrade":{"from":"1.0.0","to":"1.1.0"}'* ]] && ! shows_new || failed 'status does not say what the upgrade did'
passed "upgrade in $SECONDS seconds"
[[ $(tinctura upgrade) == *'already installed' ]] || failed 'the same version again'
release 1.0.0 $place/old
refused OLDER_VERSION 'an older version' tinctura upgrade
tinctura rollback || failed 'the rollback'
is_running 1.0.0 || failed 'the old version does not run after the rollback'
same 'the rollback'
[[ $(tinctura status --json) == *'"last_upgrade":{"from":"1.1.0","to":"1.0.0"}'* ]] || failed 'status does not say what the rollback did'
refused NOTHING_BEFORE 'a second rollback' tinctura rollback
passed 'rollback'
tinctura uninstall --confirm "$(tinctura uninstall --json | sed -n 's/.*"confirm":"\([^"]*\)".*/\1/p')" > /dev/null || failed 'the removal while it announces'
[ -z "$(find /etc/systemd -name 'tinctura*')" ] || failed 'the removal leaves something that looks for new versions'
start $place/old
passed 'removal while it announces'

# Changed releases.
release 1.1.0 $place/new; list=$place/releases/download/v1.1.0
printf '\n' >> $list/SHA256SUMS
refused RELEASE_NOT_SIGNED 'a changed list' tinctura upgrade
release 1.1.0 $place/new; for file in $list/*.tar.gz; do printf x >> "$file"; done
refused DOWNLOAD_CHANGED 'a changed archive' tinctura upgrade
release 1.1.0 $place/new; rm -rf $place/releases/download/v9.0.0; cp -r $list $place/releases/download/v9.0.0
refused DOWNLOAD_CHANGED 'an old release under a new number' tinctura upgrade --version 9.0.0
rm -r $place/releases/download/v9.0.0
printf '#!/bin/sh\nexit 1\n' > $work/dead; release 1.1.0 $work/dead
refused UPGRADE_REFUSED 'a program that does not run at all' tinctura upgrade
printf '\177ELF of another processor' > $work/other; release 1.1.0 $work/other
refused UPGRADE_REFUSED 'a program for another processor' tinctura upgrade
[ ! -e /opt/tinctura/versions/1.1.0 ] || failed 'the refused program is left'

# Broken versions go back by themselves.
broken 'exit 1'
went_back 'a version that does not start' 'does not answer'
broken '$new "$@" & sleep 30; kill -9 $!; exit 1'
went_back 'a version that crashes after 30 seconds' 'stopped by itself'
broken 'exec '$place'/quick "$@"'
went_back 'a version that answers wrongly' 'gives a wrong status'
broken "mv $data/tags $data/labels; rm -f $data/keep.json $data/change-limit.json; exec \$new \"\$@\""
went_back 'a version that cannot read the data' 'does not know a stored image'
broken "mkdir -p $data/other; exec \$new serve --data $data/other --listen $address --socket /run/tinctura/tinctura.sock"
went_back 'a version with another data folder' 'does not know a stored image'
[ ! -e $data/other ] || failed 'files of the broken version are left'

# From a file, without internet.
release 1.1.0 $place/new
kind=$(case $(uname -m) in x86_64) echo linux-x86_64-older ;; *) echo linux-arm64-older ;; esac)
mkdir $work/file; mv $list/* $work/file/
start $place/quick
tinctura upgrade --file $work/file/tinctura-1.1.0-$kind.tar.gz > /dev/null || failed 'an upgrade from a file'
is_running 1.1.0 || failed 'the version from the file does not run'
release 1.0.0 $place/quick; cp $place/releases/download/v1.0.0/* $work/file/
older=$work/file/tinctura-1.0.0-$kind.tar.gz
refused OLDER_VERSION 'an older version from a file' tinctura upgrade --file "$older"
[[ $(tinctura upgrade --file "$older" || true) == *"sudo tinctura upgrade --version 1.0.0 --file $older,"* ]] || failed 'the step for an older file does not name the file'
refused WRONG_USE 'a file without its full path' tinctura upgrade --file "${older#/}"
rm -r $place/releases/download/v1.0.0
passed 'from a file'

# Killed before or after each program that the service runs: the old or the new version runs, never none.
for tool in systemctl cp sync curl tar find chown chmod; do
    real=$(command -v $tool)
    cat > $place/kill/$tool <<S
#!/bin/sh
n=\$((\$(cat $work/count) + 1)); echo \$n > $work/count
[ "\$n:\$(cat $work/when)" != "\$(cat $work/at):before" ] || { echo "before $tool \$*" > $work/killed; kill -9 \$PPID; exit 1; }
$real "\$@"; code=\$?
[ "\$n:\$(cat $work/when)" != "\$(cat $work/at):after" ] || { echo "after $tool \$*" > $work/killed; kill -9 \$PPID; }
exit \$code
S
    chmod +x $place/kill/$tool
done
can_be_killed() {
    mkdir -p /etc/systemd/system/tinctura-upgrade.service.d
    printf '[Service]\nEnvironment=PATH=%s/kill:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin\nRestartSec=100ms\n' $place > /etc/systemd/system/tinctura-upgrade.service.d/kill.conf
    systemctl daemon-reload
}
# kills FIRST_BROKEN: over the whole way of a good (0) or a broken (1) version.
kills() {
    local at when points=0 old=0 new=0
    if [ "$1" = 1 ]; then broken "mv $data/tags $data/labels; exec \$new \"\$@\""; else release 1.1.0 $place/new; fi
    start $place/quick
    can_be_killed
    for at in $(seq 1 80); do
        # Every second is watched, so there are many points that are the same.
        for when in before after; do
            echo 0 > $work/count; echo "$at" > $work/at; echo $when > $work/when; rm -f $work/killed
            tinctura upgrade > $work/said 2>&1 || true
            [ -e $work/killed ] || break 2
            [ ! -e /opt/tinctura/upgrade.json ] || failed "$(cat $work/killed): the upgrade has no end: $(cat $work/said)"
            if is_running 1.0.0; then old=$((old + 1)); elif is_running 1.1.0; then new=$((new + 1)); else failed "killed $(cat $work/killed): nothing runs"; fi
            [ "$(systemctl is-active tinctura)" = active ] || failed "killed $(cat $work/killed): the service is off"
            same "killed $(cat $work/killed)"
            points=$((points + 1))
            echo 0 > $work/at
            if is_running 1.1.0; then tinctura rollback > /dev/null || failed "no rollback after a kill $(cat $work/killed)"; fi
        done
    done
    rm -r /etc/systemd/system/tinctura-upgrade.service.d; systemctl daemon-reload
    [ $points -ge 20 ] || failed "only $points points"
    [ "$1" = 0 ] || [ $new = 0 ] || failed 'a broken version stayed'
    passed "killed at $points points of an upgrade $([ "$1" = 0 ] && echo 'that works' || echo 'that is undone'): $old times the old version runs, $new times the new one"
}
kills 0
kills 1

# Killed at the very end, where the upgrade runs no other program, so these files are put back as they were then.
unfinished() { printf '{"v":1,"from":"%s","to":"%s","step":"%s","boot":"%s","is_back":%s}' "$1" "$2" "$3" "$4" "$5" > /opt/tinctura/upgrade.json; systemctl start tinctura-upgrade; }
boot=$(cat /proc/sys/kernel/random/boot_id)
release 1.1.0 $place/new; start $place/quick
ln -s versions/1.0.0 /opt/tinctura/upgrader
unfinished 1.0.0 1.1.0 ready another-start false
[ ! -e /opt/tinctura/upgrade.json ] && is_running 1.0.0 || failed 'an upgrade that never began before a restart'
[[ $(tinctura status) == *'was not tried, because the server restarted before'* ]] || failed 'status does not say that the upgrade was not tried'
tinctura upgrade > /dev/null
unfinished 1.0.0 1.1.0 trial "$boot" false
[ ! -e /opt/tinctura/upgrade.json ] && is_running 1.1.0 || failed 'an upgrade that was killed at its end'
same 'an upgrade that was killed at its end'
tinctura rollback > /dev/null
unfinished 1.1.0 1.0.0 trial "$boot" true
[ ! -e /opt/tinctura/upgrade.json ] && is_running 1.0.0 || failed 'a rollback that was killed at its end'
refused NOTHING_BEFORE 'a rollback after that' tinctura rollback
passed 'killed at the very end'

# Backup: one file that also opens without Tinctura, and the service runs again.
start $place/quick
cd $work
said=$(tinctura backup --to backup.tar) || failed "the backup: $said"
cd - > /dev/null
echo "$said"
[ "$(stat -c '%a %U' $work/backup.tar)" = '600 root' ] || failed 'others can read the backup'
is_running 1.0.0 || failed 'does not run after the backup'
same 'the backup'
[ "$(tar -tf $work/backup.tar | grep -c '^blobs/sha256/../.')" = "$(find $data/blobs -type f | wc -l)" ] || failed 'data is missing in the backup'
refused ALREADY_THERE 'a backup over a file' tinctura backup --to $work/backup.tar
refused WRONG_USE 'a backup inside the data folder' tinctura backup --to $data/backup.tar
refused NOT_ADMINISTRATOR 'a backup, not an administrator' setpriv --reuid=65534 --regid=65534 --clear-groups tinctura backup --to /tmp/backup.tar
mkdir $work/small; mount -t tmpfs -o size=20k tmpfs $work/small
code=0; said=$(tinctura backup --to $work/small/backup.tar) || code=$?
[ $code = 2 ] && [[ $said == *'"code":"BACKUP_FAILED"'* ]] || failed "a full disk gave $code: $said"
[ -z "$(command ls -A $work/small)" ] || failed 'a part of the backup is left'
umount $work/small
is_running 1.0.0 || failed 'does not run after a failed backup'
systemctl stop tinctura
[[ $(tinctura backup --to $work/off.tar --json) == '{"v":1,"ok":true,'* ]] || failed 'a backup with --json'
[ "$(systemctl is-active tinctura || true)" = inactive ] || failed 'the backup started a Tinctura that was off'
passed 'backup'

# Another machine: another user number, another data folder, and images of its own.
first=$data
clean; useradd --system filler
data=/srv/tinctura; rm -rf $data
$place/quick install --data $data > /dev/null || failed 'cannot install on the other machine'
push own/late 1
refused WRONG_USE 'a restore without a file' tinctura restore --from $work/none.tar
before=$(find $data -type f | sort)
said=$(tinctura restore --from $work/backup.tar)
code=$(printf '%s' "$said" | sed -n 's/.*--confirm \([0-9a-f]*\)$/\1/p')
[ -n "$code" ] && [ "$before" = "$(find $data -type f | sort)" ] || failed "the preview: $said"
refused PREVIEW_OUTDATED 'a wrong value' tinctura restore --from $work/backup.tar --confirm 0123456789abcdef
damaged() { refused BACKUP_DAMAGED "$1" tinctura restore --from $work/damaged.tar --confirm "$code"; same_files "$1"; }
same_files() { [ "$before" = "$(find $data -type f | sort)" ] || failed "$1 changed the data"; }
size=$(stat -c %s $work/backup.tar)
cp $work/backup.tar $work/damaged.tar; printf X | dd of=$work/damaged.tar bs=1 seek=$((size / 2)) conv=notrunc 2> /dev/null
damaged 'one wrong byte'
head -c $((size - 1000)) $work/backup.tar > $work/damaged.tar; damaged 'a backup that was cut'
: > $work/damaged.tar; damaged 'an empty file'
tar -C $data -cf $work/damaged.tar tags; damaged 'another tar file'
tinctura pause > /dev/null
refused CHANGES_PAUSED 'a restore during the emergency stop' tinctura restore --from $work/backup.tar --confirm "$code"
tinctura resume > /dev/null
tinctura restore --from $work/backup.tar --confirm "$code" || failed 'the restore'
is_running 1.0.0 || failed 'does not run after the restore'
same 'the restore'
! curl -fs -o /dev/null "http://$address/v2/own/late/manifests/1" || failed 'an image of the other machine is left'
[ -z "$(find $data ! -user tinctura -print -quit)" ] && [ "$(stat -c %a $data)" = 700 ] || failed 'the data has another owner'
[ -z "$(find $data -maxdepth 1 \( -name .replaced -o -name .from-backup \))" ] || failed 'the old data is left'
count=0
while read -r file; do
    name=${file#$data/tags/}; name=${name#docker.io/}
    curl -fsS -o $work/manifest "http://$address/v2/${name%/_tags/*}/manifests/${name##*/}" || failed "cannot pull $name"
    for digest in $(grep -oE 'sha256:[0-9a-f]{64}' $work/manifest | sort -u); do
        curl -fsS "http://$address/v2/${name%/_tags/*}/blobs/$digest" | sha256sum | grep -q "^${digest#sha256:} " || failed "cannot pull $digest of $name"
    done
    count=$((count + 1))
done < <(find $data/tags -type f)
[ $count -ge 20 ] || failed "only $count images were pulled"
passed "restored on another machine, and $count images pulled"

# A backup that is whole, but cannot be used: the data from before comes back.
marked() { printf '\ntinctura-backup 1 sha256:%s\n' "$(sha256sum "$1" | cut -d ' ' -f 1)" >> "$1"; }
confirm_of() { tinctura restore --from "$1" --json | sed -n 's/.*"confirm":"\([0-9a-f]*\)".*/\1/p'; }
unusable() {
    local code=0 said
    marked $work/bad.tar
    said=$(tinctura restore --from $work/bad.tar --confirm "$(confirm_of $work/bad.tar)") || code=$?
    [ $code = 2 ] && [[ $said == *'"code":"RESTORE_UNDONE"'* ]] || failed "$1 gave $code: $said"
    is_running 1.0.0 || failed "$1: does not run"
    same "$1"
    passed "$1: the data from before is back"
}
mkdir $work/bad; ln -s /etc/shadow $work/bad/keep.json; tar -C $work/bad -cf $work/bad.tar keep.json
unusable 'a link in the backup'
rm $work/bad/keep.json; echo x > $work/bad/uploads; tar -C $work/bad -cf $work/bad.tar uploads
unusable 'data that Tinctura cannot start with'

# Killed during a backup and a restore: all data from before or all from the backup, and Tinctura runs.
push own/late 1
contents > $work/late
systemctl stop tinctura; rm -rf $work/state; cp -a $data $work/state; systemctl start tinctura
can_be_killed
points=0; old=0; new=0
for job in backup restore; do
    for at in $(seq 1 60); do for when in before after; do
        rm -f $work/killed.tar; echo 0 > $work/count; echo "$at" > $work/at; echo $when > $work/when; rm -f $work/killed
        code=0
        if [ $job = backup ]; then tinctura backup --to $work/killed.tar > $work/said 2>&1 || code=$?; else tinctura restore --from $work/backup.tar --confirm "$(confirm_of $work/backup.tar)" > $work/said 2>&1 || code=$?; fi
        [ -e $work/killed ] || break 2
        echo 0 > $work/at; what="$job killed $(cat $work/killed)"
        [ ! -e /opt/tinctura/job.json ] && [ ! -e /opt/tinctura/swapping ] || failed "$what: no end: $(cat $work/said)"
        for _ in $(seq 100); do ! is_running 1.0.0 2> /dev/null || break; sleep 0.1; done
        is_running 1.0.0 || failed "$what: nothing runs"
        [ -z "$(find $data -maxdepth 1 \( -name .replaced -o -name .from-backup \))" ] && [ ! -e $work/killed.tar.part ] || failed "$what: something is left"
        contents > $work/after
        if cmp -s $work/late $work/after; then old=$((old + 1)); [ $job = backup ] || [ $code = 2 ] || failed "$what: says that it worked"
        elif [ $job = restore ] && cmp -s $work/before $work/after; then
            new=$((new + 1)); [ $code = 0 ] || failed "$what: says that it did not work"
            systemctl stop tinctura; rm -rf $data; cp -a $work/state $data; systemctl start tinctura
            for _ in $(seq 100); do ! answers 2> /dev/null || break; sleep 0.1; done
        else failed "$what: $(diff $work/late $work/after)"; fi
        if [ $job = backup ]; then [ $code = 0 ] && [ -e $work/killed.tar ] || { [ $code = 2 ] && [ ! -e $work/killed.tar ]; } || failed "$what: $code, $(cat $work/said)"; fi
        points=$((points + 1))
    done; done
done
rm -r /etc/systemd/system/tinctura-upgrade.service.d; systemctl daemon-reload
[ $points -ge 20 ] || failed "only $points points"
passed "killed at $points points of a backup and a restore: $old times the data from before, $new times the backup"

# The power goes while the data is in pieces. Tinctura must not start with half of it.
contents > $work/late
systemctl stop tinctura
mkdir $data/.replaced; mv $data/blobs $data/tags $data/.replaced/; touch /opt/tinctura/swapping
printf '{"v":1,"job":"restore","file":"%s","step":"out","boot":"another-start","was_on":true}' $work/backup.tar > /opt/tinctura/job.json
systemctl start tinctura
[ "$(systemctl is-active tinctura || true)" = inactive ] || failed 'starts with half of the data'
systemctl start tinctura-upgrade
is_running 1.0.0 || failed 'does not run after half a restore'
contents > $work/after; diff $work/late $work/after || failed 'something is missing after half a restore'
passed 'half a restore is undone after a power cut'
mkdir -p $data/.replaced/tags; touch $data/.replaced/tags/old
printf '{"v":1,"job":"restore","file":"%s","step":"kept","boot":"another-start","was_on":true}' $work/backup.tar > /opt/tinctura/job.json
systemctl start tinctura-upgrade
contents > $work/after; diff $work/late $work/after || failed 'a finished restore was undone'
[ ! -e $data/.replaced ] && [ ! -e /opt/tinctura/job.json ] && grep -q '"ok":true' /opt/tinctura/job-result.json || failed 'a finished restore has no end'
passed 'a restore that was done stays after a power cut'
clean; userdel filler; data=$first

# What is no fault of the new version, and what a backup must not do.
ends() { # ends NAME CODE TEXT COMMAND: status 2 with this code and text, and no job is left.
    local name=$1 code=$2 text=$3 said status=0
    shift 3; SECONDS=0
    said=$("$@" 2>&1) || status=$?
    [ $status = 2 ] && [[ $said == *"\"code\":\"$code\""*"$text"* ]] || failed "$name gave $status: $said"
    [ $SECONDS -le 150 ] && [ ! -e /opt/tinctura/job.json ] && [ ! -e /opt/tinctura/upgrade.json ] || failed "$name has no end after $SECONDS seconds"
    passed "$name: $code after $SECONDS seconds"
}
push_code() {
    local where
    where=$(curl -fsS -D - -o /dev/null -X POST "http://$address/v2/own/new/blobs/uploads/" | tr -d '\r' | sed -n 's/^[Ll]ocation: //p')
    case $where in http*) ;; *) where=http://$address$where ;; esac
    curl -s -o /dev/null -w '%{http_code}' -X PUT --data-raw x "$where$(case $where in *\?*) echo '&' ;; *) echo '?' ;; esac)digest=sha256:$(printf x | sha256sum | cut -d ' ' -f 1)"
}
upgraded() { tinctura upgrade > $work/said || failed "$1: $(cat $work/said)"; is_running 1.1.0 || failed "$1: the new version does not run"; passed "$1"; }
release 1.1.0 $place/new

start $place/quick
systemctl stop tinctura; echo '{"limit":1,"images":[]}' > $data/keep.json; systemctl start tinctura
for _ in $(seq 100); do ! answers 2> /dev/null || break; sleep 0.1; done
[ "$(push_code)" = 507 ] || failed "the store is not full: $(push_code)"
tinctura backup --to $work/full.tar > /dev/null || failed 'a backup of a full store'
tinctura restore --from $work/full.tar --confirm "$(confirm_of $work/full.tar)" > $work/said || failed "a full store is not restored: $(cat $work/said)"
upgraded 'a full store is restored and upgraded'

start $place/quick
digest=$(tinctura images --limit 1 --json | grep -oE 'sha256:[0-9a-f]{64}' | head -n 1); hex=${digest#sha256:}
file=$(find $data/blobs -name "$hex"); [ -n "$file" ] || failed "no file of $digest"
chmod u+w "$file"; echo damaged > "$file"
upgraded 'an image that was damaged before'

start $place/quick
broken "rm -rf $data/tags; exec \$new \"\$@\""
systemctl stop tinctura
went_back 'a version that loses all tags, while Tinctura was off' 'does not know a stored image'
release 1.1.0 $place/new

ip address add 10.77.0.1/32 dev lo
tinctura install --listen 10.77.0.1:5000 > /dev/null || failed 'another address'
ip address del 10.77.0.1/32 dev lo; systemctl restart tinctura
ends 'a backup without the address' SERVICE_NOT_STARTED "The backup is whole and in $work/away.tar" tinctura backup --to $work/away.tar
[ "$(confirm_of $work/away.tar | wc -c)" = 17 ] || failed 'the backup without the address is not whole'
ends 'an upgrade without the address' UPGRADE_UNDONE 'did not answer on 10.77.0.1:5000' tinctura upgrade
tinctura install --listen $address > /dev/null || failed 'the address cannot be repaired'
is_running 1.0.0 || failed 'does not run with the right address'
same 'the address was gone'

tinctura pause > /dev/null; tinctura backup --to $work/paused.tar > /dev/null || failed 'a backup during the emergency stop'; tinctura resume > /dev/null
[[ $(tinctura restore --from $work/paused.tar --confirm "$(confirm_of $work/paused.tar)") == *'The emergency stop was on'*'sudo tinctura resume' ]] || failed 'a restore does not say that the emergency stop is on'
tinctura resume > /dev/null
cp $work/paused.tar $data/inside.tar
refused WRONG_USE 'a restore from inside the data folder' tinctura restore --from $data/inside.tar
rm $data/inside.tar

mkdir $work/theirs; chown 65534 $work/theirs
setpriv --reuid=65534 --regid=65534 --clear-groups sh -c "cd $work/theirs; until mv backup.tar.part taken 2> /dev/null; do :; done; echo mine > backup.tar.part" &
ends 'a backup that somebody replaces' BACKUP_FAILED 'somebody put another file' tinctura backup --to $work/theirs/backup.tar
wait
[ "$(cat $work/theirs/backup.tar)" = mine ] && [ "$(stat -c '%a %U' $work/theirs/taken)" = '600 root' ] || failed 'somebody else can read the backup'

systemctl stop tinctura; mv $data/blobs /srv/blobs; ln -s /srv/blobs $data/blobs; systemctl start tinctura
ends 'a backup with a link' BACKUP_FAILED 'is a link' tinctura backup --to $work/link.tar
[ ! -e $work/link.tar ] && [ ! -e $work/link.tar.part ] || failed 'a backup without the data is left'
systemctl stop tinctura; rm $data/blobs; mv /srv/blobs $data/blobs; systemctl start tinctura
clean

# An upgrade that is in the middle when the whole system stops. The caller starts the system again.
if [ "${LEAVE_INSTALLED:-}" = yes ]; then
    release 1.1.0 $place/new; start $place/old
    tinctura upgrade > /dev/null 2>&1 &
    for _ in $(seq 300); do ! grep -q '"step":"trial"' /opt/tinctura/upgrade.json 2> /dev/null || break; sleep 0.1; done
    sleep 3; grep -q '"step":"trial"' /opt/tinctura/upgrade.json || failed 'the upgrade is not in the middle'
    sync
else
    clean; rm -rf $place
fi
echo "ok: upgrade on $(. /etc/os-release; echo "$PRETTY_NAME") $(uname -m)"
