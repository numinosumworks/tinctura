#!/bin/bash
# Tests `tinctura upgrade` and `tinctura rollback`: `tools/upgrade-test.sh FOLDER`, with the programs of
# tools/upgrade-builds.sh. Changes the whole system, so it only runs as an administrator on a machine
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
    systemctl disable --now tinctura tinctura-upgrade > /dev/null 2>&1 || true
    rm -rf /opt/tinctura /usr/local/bin/tinctura /etc/systemd/system/tinctura.service /etc/systemd/system/tinctura-upgrade.service $data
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
    [ "$before" = "$(readlink /opt/tinctura/current; systemctl show -p MainPID tinctura)" ] || failed "$name changed something"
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
tinctura pause > /dev/null
refused CHANGES_PAUSED 'an upgrade during the emergency stop' tinctura upgrade
tinctura resume > /dev/null
SECONDS=0; said=$(tinctura upgrade) || failed "the upgrade: $said"
echo "$said"; [ $SECONDS -ge 60 ] || failed 'the new version was not watched for a minute'
is_running 1.1.0 || failed 'the new version does not run'
same 'the upgrade'
passed "upgrade in $SECONDS seconds"
[[ $(tinctura upgrade) == *'already installed' ]] || failed 'the same version again'
release 1.0.0 $place/old
refused OLDER_VERSION 'an older version' tinctura upgrade
tinctura rollback || failed 'the rollback'
is_running 1.0.0 || failed 'the old version does not run after the rollback'
same 'the rollback'
refused NOTHING_BEFORE 'a second rollback' tinctura rollback
passed 'rollback'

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
passed 'from a file'

# Killed before or after each program that the upgrade runs: the old or the new version runs, never none.
for tool in systemctl cp sync curl; do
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
# kills FIRST_BROKEN: over the whole way of a good (0) or a broken (1) version.
kills() {
    local at when points=0 old=0 new=0
    if [ "$1" = 1 ]; then broken "mv $data/tags $data/labels; exec \$new \"\$@\""; else release 1.1.0 $place/new; fi
    start $place/quick
    mkdir -p /etc/systemd/system/tinctura-upgrade.service.d
    printf '[Service]\nEnvironment=PATH=%s/kill:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin\nRestartSec=100ms\n' $place > /etc/systemd/system/tinctura-upgrade.service.d/kill.conf
    systemctl daemon-reload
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
