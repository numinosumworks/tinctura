#!/bin/bash
# Tests `tinctura connect` and `tinctura uninstall`: `tools/connect-test.sh PROGRAM`
# Docker and k3s are stand-ins here that read the same files, so that everything can be stopped at each step.
# tools/connect-real-test.sh does it with the real ones. It changes the whole system, so it only runs as an
# administrator on a machine that is thrown away, before anything else was installed there.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "${THROWAWAY_MACHINE:-}" = yes ] || { echo 'set THROWAWAY_MACHINE=yes, only on a machine that is thrown away' >&2; exit 2; }
place=/opt/connect-test
rm -rf $place; mkdir -p $place/kill
program=$place/tinctura
install -m 755 "$1" $program
address=127.0.0.1:5000
docker_file=/etc/docker/daemon.json
failed() { echo "failed: $*" >&2; journalctl -u tinctura --no-pager -n 10 >&2 || true; exit 1; }
passed() { echo "ok: $*"; }

# Like the real Docker, a reload keeps a setting whose key is gone.
cat > $place/load-docker <<'S'
#!/usr/bin/python3 -I
import json, os, sys
if sys.argv[1] == 'reload' and os.path.exists('/run/fail-docker'): sys.exit(1)
path, loaded = '/etc/docker/daemon.json', '/run/docker-loaded.json'
now = {} if sys.argv[1] == 'start' else json.load(open(loaded))
try: text = open(path).read()
except FileNotFoundError: text = ''
new = json.loads(text) if text.strip() else {}
for key in ('registry-mirrors', 'insecure-registries'):
    if key in new: now[key] = new[key]
json.dump(now, open(loaded, 'w'))
S
cat > /usr/local/bin/docker <<'S'
#!/usr/bin/python3 -I
import json, os, subprocess, sys
a = sys.argv[1:]
if a == ['--version']: print('Docker version 0, stand-in'); sys.exit()
mirrors = json.load(open('/run/docker-loaded.json')).get('registry-mirrors', [])
if a[0] == 'info': print(json.dumps([m.rstrip('/') + '/' for m in mirrors])); sys.exit()
if a[0] == 'pull':
    name, digest = a[-1].removeprefix('docker.io/').split('@')
    for m in mirrors:
        if os.path.exists('/run/fail-pull') and open('/run/fail-pull').read().strip() in m: continue
        if subprocess.run(['curl', '-fsS', '-o', '/dev/null', f'{m}/v2/{name}/manifests/{digest}'], stderr=subprocess.DEVNULL).returncode == 0: sys.exit()
sys.exit(1)
S
cat > /usr/local/bin/k3s <<'S'
#!/usr/bin/python3 -I
import re, shutil, subprocess, sys, os
a, loaded, config = sys.argv[1:], '/run/k3s-loaded.yaml', '/etc/rancher/k3s/config.yaml.d/tinctura.yaml'
if a[0] == 'load':
    if os.path.exists('/etc/fail-k3s') and os.path.exists(config): sys.exit(1)
    open(loaded, 'w').close()
    try: named = re.search(r'^private-registry: (.*)$', open(config).read(), re.M).group(1)
    except FileNotFoundError: sys.exit()
    shutil.copy(named, loaded); sys.exit()
if a[:2] == ['crictl', 'pull']:
    registry, name = a[2].split('/', 1); name, digest = name.split('@')
    found = re.search(r'"%s":\n    endpoint:\n      - "(.*)"' % re.escape(registry), open(loaded).read())
    if found and subprocess.run(['curl', '-fsS', '-o', '/dev/null', f'{found.group(1)}/v2/{name}/manifests/{digest}?ns={registry}'], stderr=subprocess.DEVNULL).returncode == 0: sys.exit()
sys.exit(1)
S
chmod +x $place/load-docker /usr/local/bin/docker /usr/local/bin/k3s
printf '[Unit]\nStartLimitIntervalSec=0\n[Service]\nExecStartPre=%s start\nExecStart=/bin/sleep infinity\nExecReload=%s reload\n' $place/load-docker $place/load-docker > /etc/systemd/system/docker.service
printf '[Unit]\nStartLimitIntervalSec=0\n[Service]\nExecStartPre=/usr/local/bin/k3s load\nExecStart=/bin/sleep infinity\n' > /etc/systemd/system/k3s.service
mkdir -p /etc/docker /etc/rancher/k3s
owner_settings() { printf '{ "debug":true,\n   "registry-mirrors": ["https://other.example"], "log-opts": {"max-size": "10m"} }' > $docker_file; chmod 640 $docker_file; chgrp adm $docker_file; }
owner_settings
systemctl daemon-reload; systemctl start docker k3s

# Every file and setting of the system, except where programs keep notes for themselves.
machine() {
    local skip=(-path /var/lib/tinctura -o -path $place -o -path /var/lib/systemd -o -name 'passwd-' -o -name 'group-' -o -name 'shadow-' -o -name 'gshadow-')
    find /etc /opt /usr/local /usr/lib/systemd /srv /home /root /var/lib /var/spool \( "${skip[@]}" \) -prune -o -printf '%p %M %u %g %l\n' | sort
    find /etc /opt /usr/local /usr/lib/systemd /srv /home /root /var/lib /var/spool \( "${skip[@]}" \) -prune -o -type f -exec sha256sum {} + | sort
    systemctl list-unit-files --no-legend --no-pager | sort
}
# What the programs use now.
in_use() { python3 -I -c 'import json; print(json.load(open("/run/docker-loaded.json")).get("registry-mirrors", []))'; cat /run/k3s-loaded.yaml; }
is_as() { machine > $place/now; diff "$place/$1" $place/now || failed "$2: the machine is not as it was before"; }
not_in_use() { [ "$(in_use)" = "$(cat $place/clean-use)" ] || failed "$1: a program still uses Tinctura: $(in_use)"; }
answers() { for _ in $(seq 100); do ! curl -fs -o /dev/null "http://$address/v2/" || return 0; sleep 0.1; done; failed 'Tinctura does not answer'; }
refused() {
    local code=$1 name=$2 before said
    shift 2
    before=$(machine)
    if said=$("$@" 2>&1); then failed "$name was accepted: $said"; fi
    case $said in *"\"code\":\"$code\""*) ;; *) failed "$name gave: $said" ;; esac
    [ "$before" = "$(machine)" ] || failed "$name changed something"
    passed "$name: $code"
}
# Runs a command as somebody does who confirms the preview.
confirmed() {
    local said value before
    before=$(machine)
    said=$("$@") || { echo "$said"; return 1; }
    [ "$before" = "$(machine)" ] || failed "the preview of $* changed something"
    value=$(printf '%s' "$said" | sed -n 's/.*--confirm \([0-9a-f]*\)$/\1/p')
    if [ -z "$value" ]; then echo "$said"; else "$@" --confirm "$value"; fi
}
connect() { $program connect "$@"; }
machine > $place/clean; in_use > $place/clean-use

refused WRONG_USE 'connect without Tinctura here' connect docker
refused SERVER_NOT_RUNNING 'connect to nothing' connect docker --server $address
refused SERVER_NOT_RUNNING 'the check without a server' connect docker --server $address --check
chmod 755 $place
for command in 'connect docker' uninstall; do
    # shellcheck disable=SC2086
    refused NOT_ADMINISTRATOR "$command, not an administrator" setpriv --reuid=65534 --regid=65534 --clear-groups $program $command
done
case $($program uninstall) in *'not installed here'*) ;; *) failed 'uninstall without an installation' ;; esac

$program install > /dev/null || failed 'install'
machine > $place/installed
refused NOT_CONNECTED 'the check before' connect docker --check
refused NOT_CONNECTED 'the check of k3s before' connect k3s --check
refused PREVIEW_OUTDATED 'a wrong value' connect docker --confirm 0123456789abcdef

# Docker.
connect docker
confirmed connect docker || failed 'connect docker'
python3 -I - <<'S' || failed "the settings: $(cat $docker_file)"
import json
assert json.load(open('/etc/docker/daemon.json')) == {'debug': True, 'registry-mirrors': ['http://127.0.0.1:5000', 'https://other.example'], 'log-opts': {'max-size': '10m'}}
S
[ "$(stat -c '%a %U %G' $docker_file)" = '640 root adm' ] && [ "$(stat -c '%a %U %G' $docker_file.before-tinctura)" = '640 root adm' ] || failed 'the owner or the permissions'
connect docker --check || failed 'the check'
before=$(machine)
case $(connect docker) in *'already connected'*) ;; *) failed 'connecting twice' ;; esac
[ "$before" = "$(machine)" ] || failed 'the second time changed something'
systemctl stop tinctura; refused SERVER_NOT_RUNNING 'the check while Tinctura is off' connect docker --check; systemctl start tinctura; answers
said=$(connect docker --undo --json)
[[ $said == '{"v":1,"ok":true,"changed":false,"effects":{'*'"confirm":"'* ]] || failed "the preview as JSON: $said"
confirmed connect docker --undo || failed 'undo'
is_as installed 'undo'; not_in_use 'undo'
case $(connect docker --undo) in *'was not connected'*) ;; *) failed 'undo twice' ;; esac
passed 'Docker'

# Changed by somebody else, before and after.
confirmed connect docker > /dev/null
sed -i 's/10m/20m/' $docker_file
refused SETTINGS_CHANGED 'undo of a changed file' connect docker --undo
case $(connect docker) in *'already connected'*) ;; *) failed 'a changed file that still has Tinctura' ;; esac
sed -i 's/20m/10m/' $docker_file; confirmed connect docker --undo > /dev/null || failed 'undo after it was changed back'
for text in '{' '[]' '{"registry-mirrors":"x"}'; do echo "$text" > $docker_file; refused SETTINGS_NOT_CHANGED "settings $text" connect docker; done
case $(connect docker || true) in *'http://127.0.0.1:5000'*) ;; *) failed 'the lines to add are missing' ;; esac
owner_settings; mv $docker_file $docker_file.real; ln -s daemon.json.real $docker_file
refused SETTINGS_NOT_CHANGED 'settings that are a link' connect docker
rm $docker_file $docker_file.real
owner_settings; chown nobody $docker_file; refused SETTINGS_NOT_CHANGED 'settings of somebody else' connect docker; rm $docker_file
systemctl restart docker
for before in none empty; do
    [ $before = none ] || : > $docker_file
    confirmed connect docker > /dev/null || failed "$before settings"
    connect docker --check > /dev/null || failed "$before settings: the check"
    confirmed connect docker --undo > /dev/null || failed "$before settings: undo"
    if [ $before = none ]; then [ ! -e $docker_file ] || failed 'a file is left'; else [ -e $docker_file ] && [ ! -s $docker_file ] || failed 'an empty file is not empty again'; fi
done
owner_settings
sed -i 's|^ExecStart=.*|ExecStart=/bin/sh -c "sleep infinity" --registry-mirror=x|' /etc/systemd/system/docker.service; systemctl daemon-reload; systemctl restart docker
refused SETTINGS_NOT_CHANGED 'Docker with an option in its command' connect docker
sed -i 's|^ExecStart=.*|ExecStart=/bin/sleep infinity|' /etc/systemd/system/docker.service; systemctl daemon-reload; systemctl restart docker
systemctl stop docker
confirmed connect docker > /dev/null || failed 'Docker that is off'
systemctl start docker; connect docker --check > /dev/null || failed 'Docker that was off: the check'
confirmed connect docker --undo > /dev/null
is_as installed 'other settings'; not_in_use 'other settings'
passed 'other settings of Docker'

# k3s.
for case in 'registries.yaml:mirrors' 'config.yaml:private-registry: /x' 'config.yaml.d/a.yaml:private-registry: /x'; do
    mkdir -p /etc/rancher/k3s/config.yaml.d; echo "${case#*:}" > "/etc/rancher/k3s/${case%%:*}"
    refused SETTINGS_NOT_CHANGED "k3s with ${case%%:*}" connect k3s
    rm -r /etc/rancher/k3s/config.yaml.d; rm -f /etc/rancher/k3s/*.yaml
done
confirmed connect k3s || failed 'connect k3s'
refused NOT_CONNECTED 'the check before k3s restarts' connect k3s --check
systemctl restart k3s; connect k3s --check || failed 'the check after k3s restarted'
case $(connect k3s) in *'already connected'*) ;; *) failed 'connecting k3s twice' ;; esac
confirmed connect k3s --undo --restart || failed 'undo of k3s'
is_as installed 'undo of k3s'; not_in_use 'undo of k3s'
touch /etc/fail-k3s
if said=$(confirmed connect k3s --restart); then failed 'k3s that does not start was accepted'; fi
case $said in *NOT_CONNECTED*) ;; *) failed "k3s that does not start: $said" ;; esac
rm /etc/fail-k3s
is_as installed 'k3s that does not start'; not_in_use 'k3s that does not start'
[ "$(systemctl is-active k3s)" = active ] || failed 'k3s does not run again'
confirmed connect k3s --restart || failed 'connect k3s with a restart'
passed 'k3s'

# Another address: the old connection goes first.
confirmed connect docker > /dev/null
$program install --listen 127.0.0.1:5001 > /dev/null
for target in docker 'k3s --restart'; do
    # shellcheck disable=SC2086
    confirmed connect $target --server 127.0.0.1:5001 > $place/said || failed "$target with another address: $(cat $place/said)"
    connect "${target%% *}" --check > /dev/null || failed "$target: the check with another address"
done
! grep -rq 5000 /etc/docker/daemon.json /etc/rancher || failed 'the old address is left'
$program install --listen $address > /dev/null
for target in docker 'k3s --restart'; do
    # shellcheck disable=SC2086
    confirmed connect $target --server $address > /dev/null
done
passed 'another address'

# A second server that does not work: the first connection comes back.
in_use > $place/first; before=$(machine)
ip address add 10.77.0.1/32 dev lo
$program install --listen 0.0.0.0:5000 > /dev/null; answers
echo 10.77.0.1 > /run/fail-pull; touch /etc/fail-k3s
for target in docker 'k3s --restart'; do
    # shellcheck disable=SC2086
    if said=$(confirmed connect $target --server 10.77.0.1:5000 2>&1); then failed "$target with a server that does not work: $said"; fi
    case $said in *NOT_CONNECTED*'settings from before are back'*) ;; *) failed "$target with a server that does not work: $said" ;; esac
done
rm /run/fail-pull /etc/fail-k3s
$program install --listen $address > /dev/null; answers; ip address del 10.77.0.1/32 dev lo
systemctl restart k3s
[ "$before" = "$(machine)" ] && in_use | diff $place/first - || failed 'the first connection is not back'
connect docker --check > /dev/null && connect k3s --check > /dev/null || failed 'the first connection does not work'
passed 'the first connection comes back'

# Docker that does not load its settings: the file is as before.
confirmed connect docker --undo > /dev/null; before=$(machine)
touch /run/fail-docker
if said=$(confirmed connect docker 2>&1); then failed "Docker does not load its settings: $said"; fi
case $said in *NOT_CONNECTED*) ;; *) failed "Docker does not load its settings: $said" ;; esac
[ "$before" = "$(machine)" ] || failed 'a refused connection leaves something'
rm /run/fail-docker

# The owner changes another setting and takes the address out, as the answer says.
confirmed connect docker > /dev/null; sed -i 's/10m/20m/' $docker_file
refused SETTINGS_CHANGED 'the undo after a change' connect docker --undo
sed -i "s|\"http://$address\",||; /http:..$address/d" $docker_file
cp $docker_file $place/by-hand
confirmed connect docker --undo > $place/said || failed "the undo after the address was removed: $(cat $place/said)"
cmp $docker_file $place/by-hand && [ ! -e $docker_file.before-tinctura ] || failed 'the settings of the owner are gone'
if in_use | sed -n 1p | grep -q "$address"; then failed 'Docker still uses Tinctura'; fi
confirmed connect docker > /dev/null || failed 'connect after a change by hand'
confirmed connect docker --undo > /dev/null; cmp $docker_file $place/by-hand || failed 'the second undo'
owner_settings; systemctl restart docker; confirmed connect docker > /dev/null
mv $docker_file $place/moved; ln -s $place/moved $docker_file
refused SETTINGS_CHANGED 'the undo of a link' connect docker --undo
rm $docker_file; mv $place/moved $docker_file
passed 'settings that the owner changed'

# k3s is gone.
mv /etc/systemd/system/k3s.service $place/k3s.service; systemctl daemon-reload; systemctl stop k3s 2> /dev/null || true
confirmed connect k3s --undo --restart > $place/said || failed "the undo without k3s: $(cat $place/said)"
[ ! -e /etc/rancher/k3s/tinctura-registries.yaml ] || failed 'the files of k3s are left'
mv $place/k3s.service /etc/systemd/system/k3s.service; systemctl daemon-reload; systemctl restart k3s
confirmed connect k3s --restart > /dev/null
passed 'the undo after k3s was removed'

# Uninstall, with an agent in the group.
useradd --system agent; usermod -aG tinctura agent
echo mine > /var/lib/tinctura/mark
tinctura pause > /dev/null; refused CHANGES_PAUSED 'uninstall during the emergency stop' tinctura uninstall; tinctura resume > /dev/null
refused WRONG_USE 'the name of another folder' tinctura uninstall --delete-data /srv
tinctura uninstall
confirmed tinctura uninstall || failed 'uninstall'
userdel agent; systemctl restart k3s
is_as clean 'uninstall'; not_in_use 'uninstall'
[ "$(cat /var/lib/tinctura/mark)" = mine ] && [ "$(stat -c '%a %U %G' /var/lib/tinctura)" = '700 root root' ] && [ -z "$(find /var/lib/tinctura ! -user root)" ] || failed 'the data'
! getent passwd tinctura > /dev/null && ! getent group tinctura > /dev/null || failed 'the user or the group is left'
case $($program uninstall) in *'not installed here'*) ;; *) failed 'uninstall twice' ;; esac
$program install > /dev/null || failed 'install after uninstall'
[ "$(stat -c %U /var/lib/tinctura/mark)" = tinctura ] || failed 'the data is not used again'
confirmed tinctura uninstall --delete-data /var/lib/tinctura || failed 'uninstall with the data'
[ ! -e /var/lib/tinctura ] || failed 'the data is left'
is_as clean 'uninstall with the data'
passed 'uninstall'

# Changed settings stay.
$program install > /dev/null; confirmed connect docker > /dev/null
mv $docker_file $place/away
case $(tinctura uninstall) in *'its settings stay as they are now'*'daemon.json.before-tinctura is removed'*) ;; *) failed 'the preview without daemon.json' ;; esac
mv $place/away $docker_file; sed -i 's/10m/20m/' $docker_file
said=$(confirmed tinctura uninstall) || failed "uninstall with changed settings: $said"
case $said in *"$docker_file still has $address"*) ;; *) failed "uninstall does not say what stays: $said" ;; esac
grep -q 20m $docker_file && [ -e $docker_file.before-tinctura ] || failed 'the changed settings are gone'
$program install > /dev/null; answers; owner_settings
refused ALREADY_THERE 'a copy that is left' connect docker
confirmed tinctura uninstall > /dev/null
rm $docker_file.before-tinctura; owner_settings; systemctl restart docker
is_as clean 'uninstall with changed settings'
passed 'uninstall leaves settings that somebody changed'

# Killed before or after each program that it runs. The next run finishes it, or undoes it.
real_path=$PATH
for tool in systemctl cp sync rmdir chown userdel groupdel getent docker stat; do
    real=$(command -v $tool)
    cat > $place/kill/$tool <<S
#!/bin/sh
n=\$((\$(cat $place/count) + 1)); echo \$n > $place/count
[ "\$n:\$(cat $place/when)" != "\$(cat $place/at):before" ] || { echo "before $tool \$*" > $place/killed; kill -9 \$PPID; exit 1; }
$real "\$@"; code=\$?
[ "\$n:\$(cat $place/when)" != "\$(cat $place/at):after" ] || { echo "after $tool \$*" > $place/killed; kill -9 \$PPID; }
exit \$code
S
    chmod +x $place/kill/$tool
done
# kill_each COMMAND..: each time from the state that `prepare` makes, and then `finish` must end well.
kill_each() {
    local points=0 at when value
    for at in $(seq 1 80); do for when in before after; do
        prepare > $place/said 2>&1 || failed "cannot prepare: $(cat $place/said)"
        value=$($program "$@" | sed -n 's/.*--confirm \([0-9a-f]*\)$/\1/p'); [ -n "$value" ] || failed "$*: no preview"
        echo 0 > $place/count; echo "$at" > $place/at; echo $when > $place/when; rm -f $place/killed
        { PATH="$place/kill:$real_path" $program "$@" --confirm "$value" > /dev/null 2>&1; } 2> /dev/null || true
        [ -e $place/killed ] || break 2
        finish "$* killed $(cat $place/killed)"
        points=$((points + 1))
    done; done
    [ $points -ge 6 ] || failed "$*: only $points points"
    passed "$*: killed at $points points"
}
again() { local what=$1; shift; confirmed "$@" > $place/said 2>&1 || failed "$what: $(cat $place/said)"; }
disconnected() { is_as installed "$1"; systemctl restart k3s; not_in_use "$1"; }
$program install > /dev/null; machine > $place/installed
turn=0
prepare() { true; }
finish() {
    # In turn, connect again before the undo, or undo at once.
    turn=$((1 - turn))
    if [ $turn = 1 ]; then again "$1, then again" connect docker; connect docker --check > /dev/null || failed "$1: the check"; fi
    again "$1, then undo" connect docker --undo
    disconnected "$1"
}
kill_each connect docker
again 'after the kills' connect docker --undo
prepare() { confirmed connect docker; }
kill_each connect docker --undo
prepare() { true; }
finish() { again "$1, then undo" connect k3s --undo; disconnected "$1"; }
kill_each connect k3s
again 'after the kills' connect k3s --undo
prepare() { answers_after_install; confirmed connect docker; confirmed connect k3s; }
answers_after_install() { $program install && answers; }
finish() { again "$1, then again" $program uninstall; systemctl restart k3s; is_as clean "$1"; not_in_use "$1"; }
kill_each uninstall
systemctl restart k3s; is_as clean 'uninstall after the kills'
# The end of a removal that was killed is also finished by a new installation.
$program install > /dev/null; systemctl disable --now tinctura tinctura-upgrade > /dev/null 2>&1
rm /etc/systemd/system/tinctura.service /etc/systemd/system/tinctura-upgrade.service /opt/tinctura/installed.json /usr/local/bin/tinctura
systemctl daemon-reload; userdel tinctura; touch /opt/tinctura/removing
$program install > /dev/null || failed 'install after a removal that was killed'
again 'the last uninstall' tinctura uninstall --delete-data /var/lib/tinctura; is_as clean 'at the end'

systemctl stop docker k3s
rm -rf $place /usr/local/bin/docker /usr/local/bin/k3s /etc/systemd/system/docker.service /etc/systemd/system/k3s.service /etc/docker /etc/rancher /run/docker-loaded.json /run/k3s-loaded.yaml
systemctl daemon-reload
echo "ok: connect and uninstall on $(. /etc/os-release; echo "$PRETTY_NAME") $(uname -m)"
