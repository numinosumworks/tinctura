#!/bin/bash
# Tests install.sh and `tinctura install`: `tools/install-test.sh PROGRAM`
# Changes the whole system, so it only runs as an administrator on a machine that is thrown away.
# tools/install-test-in.sh starts such a machine.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "${THROWAWAY_MACHINE:-}" = yes ] || { echo 'set THROWAWAY_MACHINE=yes, only on a machine that is thrown away' >&2; exit 2; }
program=$(realpath "$1")
work=$(mktemp -d)
chmod 755 "$work"
trap 'rm -rf "$work"' EXIT
version=$("$program" version | sed 's/.*"version":"\([^"]*\)".*/\1/')
address=127.0.0.1:5000

failed() { echo "failed: $*" >&2; journalctl -u tinctura --no-pager -n 20 >&2 || true; exit 1; }
passed() { echo "ok: $*"; }

# A release as GitHub and the owner make it, with keys for this test only.
ssh-keygen -q -t ed25519 -N '' -C test -f "$work/key"
ssh-keygen -q -t ed25519 -N '' -C other -f "$work/other"
release="$work/releases/download/v$version"
make_release() {
    rm -rf "$work/releases" "$work/box"
    mkdir -p "$release" "$work/releases/latest" "$work/box"
    ln -s "../download/v$version" "$work/releases/latest/download"
    local kind
    for kind in linux-x86_64 linux-x86_64-older linux-arm64 linux-arm64-older; do
        cp "$program" "$work/box/tinctura"
        # The end of the file says which archive it came from. The program does not read it.
        printf '\n%s' "$kind" >> "$work/box/tinctura"
        tar -C "$work/box" -czf "$release/tinctura-$version-$kind.tar.gz" tinctura
    done
    (cd "$release" && sha256sum tinctura-*.tar.gz > SHA256SUMS)
    sign key tinctura-release
}
sign() { rm -f "$release/SHA256SUMS.sig"; ssh-keygen -q -Y sign -n "$2" -f "$work/$1" "$release/SHA256SUMS" 2> /dev/null; }
# Only the keys and the place of the releases differ from the real script.
script() {
    sed -e "s|^releases=.*|releases=file://$work/releases|" -e "s|^protocol=.*|protocol==file|" \
        -e "s|^key_1=.*|key_1='$(cat "$work/key.pub")'|" "$PWD/install.sh" > "$work/install.sh"
    grep -q "^key_1='ssh-ed25519" "$work/install.sh" && grep -q '^releases=file:' "$work/install.sh" && grep -q '^protocol==file' "$work/install.sh"
}
install() { sh "$work/install.sh" "$@"; }

# Everything that an installation can change.
state() {
    find /opt/tinctura /usr/local/bin/tinctura /etc/systemd/system /etc/passwd /etc/group -printf '%p %M %u %g %l\n' 2> /dev/null | sort || true
    find /opt/tinctura /etc/systemd/system/tinctura.service -type f -exec sha256sum {} + 2> /dev/null | sort || true
    [ ! -e /var/lib/tinctura ] || stat -c '%n %A %U %G' /var/lib/tinctura
    getent passwd tinctura | cut -d: -f1,5- || true
    getent group tinctura | cut -d: -f1,4 || true
    systemctl is-enabled tinctura 2> /dev/null || true
    systemctl is-active tinctura 2> /dev/null || true
}
clean() {
    systemctl disable --now tinctura > /dev/null 2>&1 || true
    rm -rf /opt/tinctura /usr/local/bin/tinctura /etc/systemd/system/tinctura.service /var/lib/tinctura
    systemctl daemon-reload
    systemctl reset-failed tinctura > /dev/null 2>&1 || true
    ! getent passwd tinctura > /dev/null || userdel tinctura
    ! getent group tinctura > /dev/null || groupdel tinctura
}
answers() { curl -fsS --max-time 5 "http://$1/v2/" > /dev/null; }
# The command is refused with this code, and nothing changed.
refused() {
    local code=$1 name=$2 before said
    shift 2
    before=$(state)
    if said=$("$@" 2>&1); then failed "$name was accepted: $said"; fi
    case $said in *"\"code\":\"$code\""*) ;; *) failed "$name gave: $said" ;; esac
    [ "$before" = "$(state)" ] || failed "$name changed something: $(diff <(echo "$before") <(state))"
    passed "$name: $code"
}

clean
script || failed 'install.sh does not have the lines that this test replaces'
make_release

# Clear errors, and nothing changed.
refused NOT_ADMINISTRATOR 'not an administrator' setpriv --reuid=65534 --regid=65534 --clear-groups sh "$work/install.sh"
cp "$program" "$work/tinctura" && chmod 755 "$work/tinctura"
refused NOT_ADMINISTRATOR 'the program, not an administrator' setpriv --reuid=65534 --regid=65534 --clear-groups "$work/tinctura" install
mv /run/systemd/system "$work/system"
refused NO_SYSTEMD 'no systemd' install
refused NO_SYSTEMD 'the program, no systemd' "$program" install
mv "$work/system" /run/systemd/system
mkdir "$work/few"
for tool in uname id curl tar gzip sha256sum mktemp grep sed rm cat; do ln -s "$(command -v $tool)" "$work/few/$tool"; done
sed "s|^PATH=.*|PATH=$work/few|" "$work/install.sh" > "$work/few.sh"
refused TOOL_MISSING 'no ssh-keygen' /bin/sh "$work/few.sh"
python3 -m http.server 5000 --bind 127.0.0.1 > /dev/null 2>&1 & other=$!
for _ in $(seq 50); do ! curl -s -o /dev/null http://127.0.0.1:5000/ || break; sleep 0.1; done
refused CANNOT_LISTEN 'port in use' install
kill $other; wait $other 2> /dev/null || true
refused CANNOT_LISTEN 'an address of another computer' install --listen 203.0.113.7:5000
refused WRONG_USE 'a port only for administrators' install --listen 127.0.0.1:80
useradd --system tinctura
refused ALREADY_THERE 'user exists already' install
userdel tinctura
mkdir -p /var/lib/tinctura && touch /var/lib/tinctura/mine
refused ALREADY_THERE 'folder exists already' install
rm -r /var/lib/tinctura
mkdir "$work/target" && ln -s "$work/target" /var/lib/tinctura
refused ALREADY_THERE 'folder is a link' install
rm /var/lib/tinctura
touch /usr/local/bin/tinctura
refused ALREADY_THERE 'command exists already' install
rm /usr/local/bin/tinctura
touch /etc/systemd/system/tinctura.service
refused ALREADY_THERE 'service exists already' install
rm /etc/systemd/system/tinctura.service
for folder in relative / /home/data /tmp/data '/srv/a b' /srv/../etc '/srv/%n'; do refused WRONG_USE "data in $folder" install --data "$folder"; done
refused WRONG_USE 'an unknown option' install --what 1

# Changed downloads.
archive=$(case $(uname -m) in x86_64) echo linux-x86_64 ;; *) echo linux-arm64 ;; esac)
for file in "$release/tinctura-$version-$archive.tar.gz" "$release/tinctura-$version-$archive-older.tar.gz"; do printf x >> "$file"; done
refused DOWNLOAD_CHANGED 'a changed archive' install
make_release
printf '\n' >> "$release/SHA256SUMS"
refused RELEASE_NOT_SIGNED 'a changed list' install
make_release; sign other tinctura-release
refused RELEASE_NOT_SIGNED 'another key' install
make_release; sign key file
refused RELEASE_NOT_SIGNED 'another purpose' install
rm "$release/SHA256SUMS.sig"
refused DOWNLOAD_FAILED 'no signature' install
make_release
refused DOWNLOAD_FAILED 'a version that does not exist' install --version 99.0.0
refused WRONG_USE 'a strange version' install --version ../1
mkdir -p "$work/releases/download/v99.0.0"; cp "$release"/* "$work/releases/download/v99.0.0/"
refused DOWNLOAD_CHANGED 'an old release under a new number' install --version 99.0.0
sed "s|^key_1=.*|key_1=|" "$work/install.sh" > "$work/nokey.sh"
refused RELEASE_NOT_SIGNED 'a script without keys' sh "$work/nokey.sh"
sed '$d' "$work/install.sh" > "$work/cut.sh"
before=$(state); sh "$work/cut.sh" || true
[ "$before" = "$(state)" ] || failed 'a script that was cut changed something'
passed 'a script that was cut does nothing'

# One command, no question.
said=$(install < /dev/null) || failed "install: $said"
echo "$said"
answers $address || failed 'the registry does not answer'
case $said in *'user without sudo'*) ;; *) failed 'the output does not speak about sudo' ;; esac
[ "$(tinctura version)" = "$("$program" version)" ] || failed 'the command tinctura'
[ "$(systemctl is-enabled tinctura)" = enabled ] || failed 'does not start with the server'
[ -z "$(command ls -d /tmp/tinctura-install.* 2> /dev/null)" ] || failed 'files of the script are left'
passed 'install'

# The right program for this processor.
echo "this processor got: $(tail -n 1 /opt/tinctura/current/tinctura)"
pick() {
    sed "s|/proc/cpuinfo|$work/cpuinfo|; s|\$(uname -m)|$1|" "$work/install.sh" > "$work/pick.sh"
    printf '%s\n' "$2" > "$work/cpuinfo"
    { sed '$d' "$work/pick.sh"; echo archive_kind; } | sh
}
v3='flags : fpu avx avx2 bmi1 bmi2 f16c fma abm movbe xsave'
[ "$(pick x86_64 "$v3")" = linux-x86_64 ] || failed 'a new x86-64 processor'
for one in avx2 bmi1 bmi2 f16c fma abm movbe; do
    [ "$(pick x86_64 "${v3/ $one/}")" = linux-x86_64-older ] || failed "x86-64 without $one"
done
[ "$(pick aarch64 'Features : fp asimd aes sha2 crc32 atomics asimddp')" = linux-arm64 ] || failed 'a new arm64 processor'
[ "$(pick aarch64 'Features : fp asimd evtstrm crc32 cpuid')" = linux-arm64-older ] || failed 'a Raspberry Pi 4'
passed 'older processor'

# Again.
before=$(state); started=$(systemctl show -p ActiveEnterTimestampMonotonic tinctura)
said=$(install) || failed "the second time: $said"
case $said in *'already installed'*) ;; *) failed "the second time says: $said" ;; esac
[ "$before" = "$(state)" ] && [ "$started" = "$(systemctl show -p ActiveEnterTimestampMonotonic tinctura)" ] || failed 'the second time changed something'
refused WRONG_USE 'another data folder later' install --data /srv/tinctura
passed 'again'

# Locked in. These commands run with the same limits as the service.
pid=$(systemctl show -p MainPID --value tinctura)
[ "$(ps -o user= -p "$pid" | tr -d ' ')" = tinctura ] || failed 'the service has another user'
grep -Eq '^CapEff:\s0+$' "/proc/$pid/status" && grep -Eq '^CapBnd:\s0+$' "/proc/$pid/status" && grep -Eq '^NoNewPrivs:\s1$' "/proc/$pid/status" || failed 'the service has rights'
[ "$(systemctl show -p MemoryMax --value tinctura)" = 268435456 ] || failed 'the memory limit'
echo secret > /home/secret; chmod 644 /home/secret
inside() { nsenter -t "$pid" -m setpriv --reuid=tinctura --regid=tinctura --clear-groups --no-new-privs --bounding-set=-all sh -c "$1"; }
as_root_inside() { nsenter -t "$pid" -m sh -c "$1"; }
inside 'touch /var/lib/tinctura/x && rm /var/lib/tinctura/x && touch /run/tinctura/x && rm /run/tinctura/x' || failed 'the service cannot write to its folders'
! inside 'cat /home/secret' 2> /dev/null || failed 'the service can read /home'
# Also an administrator cannot write there, so it is the service's view and not only the owner of a file.
for place in /etc /usr /opt/tinctura /var/lib /srv /root /home; do ! as_root_inside "touch $place/x" 2> /dev/null || failed "the service can write to $place"; done
rm /home/secret
passed 'locked in'

# Only the group may use the socket.
runs_as() { setpriv --reuid=65534 --regid=65534 "$@"; }
! runs_as --clear-groups tinctura status > /dev/null 2>&1 || failed 'everyone may use the socket'
runs_as --groups="$(getent group tinctura | cut -d: -f3)" tinctura status > /dev/null || failed 'the group may not use the socket'
passed 'the socket is for its group'

# Only at home.
home=$(hostname -I | tr ' ' '\n' | grep -E '^[0-9.]+$' | head -n 1)
[ -n "$home" ] || failed 'this machine has no address'
! curl -s -o /dev/null --max-time 2 "http://$home:5000/v2/" || failed 'the network can connect'
install --listen "$home:5001" > /dev/null || failed 'another address'
answers "$home:5001" || failed 'the chosen address does not answer'
! curl -s -o /dev/null --max-time 2 "http://$address/v2/" || failed 'the old address still answers'
case $(install) in *'already installed'*"$home:5001"*) ;; *) failed 'the address was forgotten' ;; esac
passed 'only at home'

# Interrupted: killed before or after each program that it runs.
clean
install > /dev/null; wanted=$(state)
real_path=$PATH
mkdir "$work/kill"
for tool in getent useradd chown chmod systemctl stat; do
    real=$(command -v $tool)
    cat > "$work/kill/$tool" <<S
#!/bin/sh
n=\$((\$(cat "$work/count") + 1)); echo \$n > "$work/count"
[ "\$n:\$(cat "$work/when")" != "\$(cat "$work/at"):before" ] || { echo "before $tool \$*" > "$work/killed"; kill -9 \$PPID; exit 1; }
$real "\$@"; code=\$?
[ "\$n:\$(cat "$work/when")" != "\$(cat "$work/at"):after" ] || { echo "after $tool \$*" > "$work/killed"; kill -9 \$PPID; }
exit \$code
S
    chmod +x "$work/kill/$tool"
done
points=0
for at in $(seq 1 40); do
    for when in before after; do
        clean
        echo 0 > "$work/count"; echo "$at" > "$work/at"; echo "$when" > "$work/when"; rm -f "$work/killed"
        { PATH="$work/kill:$real_path" "$program" install > /dev/null 2>&1; } 2> /dev/null || true
        [ -e "$work/killed" ] || break 2
        said=$(install 2>&1) || failed "after a kill $(cat "$work/killed"): $said"
        [ "$wanted" = "$(state)" ] || failed "after a kill $(cat "$work/killed"): $(diff <(echo "$wanted") <(state))"
        points=$((points + 1))
    done
done
[ "$points" -ge 10 ] || failed "only $points points"
passed "interrupted at $points points"

# The images of an earlier installation are found again.
touch /var/lib/tinctura/mark
systemctl disable --now tinctura > /dev/null 2>&1; rm -rf /opt/tinctura /usr/local/bin/tinctura /etc/systemd/system/tinctura.service; systemctl daemon-reload; userdel tinctura
useradd --system filler
install > /dev/null || failed 'with the data of an earlier installation'
[ "$(stat -c %U /var/lib/tinctura/mark)" = tinctura ] || failed 'the old data has another owner'
userdel filler
passed 'old data is used again'
clean
echo "ok: install on $(. /etc/os-release; echo "$PRETTY_NAME") $(uname -m)"
