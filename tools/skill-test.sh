#!/bin/bash
# Checks the skills and the README: `tools/skill-test.sh`
# With a folder of tools/upgrade-builds.sh, it also runs every command in them as it is written, on a real
# Docker and k3s: `tools/skill-test.sh FOLDER`. That changes the whole system, so it only runs on GitHub's
# throwaway machines. There, a local server with its own certificate stands in for github.com.
set -euo pipefail
cd "$(dirname "$0")/.."
OPERATOR=skills/tinctura-operator/SKILL.md
DEVELOPER=skills/tinctura-developer/SKILL.md

fail() { echo "FAILED: $1" >&2; exit 1; }
# Each line of the shell blocks in a file.
commands() { awk '/^ *```/ { on = !on && /```sh$/; next } on { sub(/^ +/, ""); if ($0 != "") print }' "$1"; }

all=$(for file in README.md $OPERATOR $DEVELOPER; do commands "$file"; done)
for file in README.md $OPERATOR $DEVELOPER; do
    [ "$(commands "$file" | wc -l)" -ge 5 ] || fail "$file has almost no commands, so this test does not read it well"
    [ "$(wc -l < "$file")" -lt 500 ] || fail "$file has 500 lines or more"
    # A command within a sentence must be a part of one that runs below.
    while read -r inline; do
        [[ $all == *"$inline"* ]] || fail "$file names \`$inline\`, which no block has, so nothing tests it"
    done < <(grep -oE '`(sudo|tinctura|systemctl|docker) [^`]+`' "$file" | tr -d '`')
    while read -r link; do
        [ -e "$(dirname "$file")/$link" ] || fail "$file links to $link, which does not exist"
    done < <(grep -oE '\]\([^)#]+' "$file" | cut -c3- | grep -v ':' || true)
done
echo "ok: the skills and the README are short enough, and name only commands that are tested"
[ $# -gt 0 ] || exit 0

[ "${GITHUB_ACTIONS:-}" = true ] || { echo "The rest only runs on GitHub's machines" >&2; exit 2; }
builds=$(realpath "$1")
K3S_VERSION=v1.37.4+k3s1
case "$(uname -m)" in
    x86_64) K3S_FILE=k3s K3S_SHA256=ad6b0a993104a25431e33689048daa021c446e0dbe084da22ab3efe4cea65107 ;;
    aarch64) K3S_FILE=k3s-arm64 K3S_SHA256=01b36617b995c4f796072a711c52eb82631cb7340e0de07884b80ff6125118f0 ;;
    *) fail "unknown processor" ;;
esac
OWNER=$(id -un)
# The programs of tools/upgrade-builds.sh look for releases here.
PLACE=/opt/upgrade-test
WORK=$(mktemp -d)
retry() { for _ in $(seq "$1"); do if "${@:2}" > /dev/null 2>&1; then return 0; fi; sleep 1; done; return 1; }
logs() { for unit in tinctura tinctura-upgrade docker k3s; do sudo journalctl -u $unit --no-pager -n 20 >&2 || true; done; }

echo "== Preparing"
curl -fsSL --retry 3 -o "$WORK/k3s" "https://github.com/k3s-io/k3s/releases/download/${K3S_VERSION/+/%2B}/$K3S_FILE"
echo "$K3S_SHA256  $WORK/k3s" | sha256sum -c -
sudo install -m 755 "$WORK/k3s" /usr/local/bin/k3s
sudo tee /etc/systemd/system/k3s.service > /dev/null <<'U'
[Unit]
After=network-online.target
[Service]
Type=notify
KillMode=process
Delegate=yes
TimeoutStartSec=0
ExecStart=/usr/local/bin/k3s server --disable=coredns,servicelb,traefik,local-storage,metrics-server
U
sudo systemctl daemon-reload
sudo systemctl start k3s
docker pull -q alpine:3.22
docker tag alpine:3.22 my-app
sudo useradd --create-home agent
sudo mkdir -p /mnt/other-disk "$PLACE/releases/latest"
sudo chown -R "$OWNER" "$PLACE"
# The address that the documents use.
sudo ip address add 192.168.1.5/32 dev lo

# release VERSION PROGRAM: signed as the owner does it, with a key for this test only.
release() {
    local folder=$PLACE/releases/download/v$1 kind
    mkdir -p "$folder" "$WORK/box"
    install -m 755 "$builds/$2" "$WORK/box/tinctura"
    for kind in linux-x86_64 linux-x86_64-older linux-arm64 linux-arm64-older; do tar -C "$WORK/box" -czf "$folder/tinctura-$1-$kind.tar.gz" tinctura; done
    (cd "$folder" && sha256sum tinctura-*.tar.gz > SHA256SUMS && ssh-keygen -q -Y sign -n tinctura-release -f "$WORK/key" SHA256SUMS)
    sed "s|^key_1=.*|key_1='$(cat "$builds/key.pub")'|" install.sh > "$folder/install.sh"
    grep -q "^key_1='ssh-ed25519" "$folder/install.sh" || fail "install.sh does not have the line that this test replaces"
}
newest() { ln -sfn "../download/v$1" "$PLACE/releases/latest/download"; }
install -m 600 "$builds/key" "$WORK/key"
release 1.0.0 quick
release 1.1.0 new

mkdir -p "$WORK/web/numinosumworks/tinctura"
ln -s "$PLACE/releases" "$WORK/web/numinosumworks/tinctura/releases"
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=github.com -addext subjectAltName=DNS:github.com \
    -keyout "$WORK/web.key" -out "$WORK/web.crt" 2> /dev/null
sudo cp "$WORK/web.crt" /usr/local/share/ca-certificates/skill-test.crt
sudo update-ca-certificates > /dev/null
sudo python3 - "$WORK" > /dev/null 2>&1 <<'P' &
import functools, http.server, ssl, sys
work = sys.argv[1]
server = http.server.ThreadingHTTPServer(("127.0.0.1", 443), functools.partial(http.server.SimpleHTTPRequestHandler, directory=work + "/web"))
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(work + "/web.crt", work + "/web.key")
server.socket = context.wrap_socket(server.socket, server_side=True)
server.serve_forever()
P
echo '127.0.0.1 github.com' | sudo tee -a /etc/hosts > /dev/null
newest 1.0.0
retry 20 curl -fsS https://github.com/numinosumworks/tinctura/releases/latest/download/install.sh || fail "the stand-in for github.com does not answer"
retry 120 sudo k3s kubectl get serviceaccount default || { logs; fail "k3s does not start"; }

# try USER COMMAND: with the groups that the user has now, as after a new login.
try() { sudo -H -u "$1" env PATH="$PATH" USER="$1" bash -c "$2" > "$WORK/out" 2>&1 < /dev/null; }
# run USER COMMAND: and then the command that confirms it, if the answer ends with one.
run() {
    local code=0 confirm
    printf '%s$ %s\n' "$1" "$2"
    try "$1" "$2" || code=$?
    # The documents say to ask again until a check has ended.
    if [ "$2" = 'tinctura doctor' ] && [ $code = 1 ]; then code=0; retry 60 try "$1" "$2" || code=$?; fi
    cat "$WORK/out"
    [ $code = 0 ] || { logs; fail "$2 ended with $code"; }
    case $2 in *'&') sleep 3 ;; esac
    confirm=$(sed -n 's/^To confirm: //p' "$WORK/out")
    [ -z "$confirm" ] || run "$1" "$confirm"
}
# run_all FILE: an agent runs what needs no administrator in the operator skill, and the owner the rest.
run_all() {
    local file=$1 line user
    echo "== $file"
    while read -r line <&3; do
        user=$OWNER
        if [ "$file" = $OPERATOR ]; then case $line in *sudo*|docker*) ;; *) user=agent ;; esac; fi
        # The new version comes out after Tinctura was installed.
        case $line in *'tinctura upgrade'*) newest 1.1.0 ;; esac
        (if [ $user = agent ]; then cd /home/agent; fi; run $user "$line")
    done 3< <(commands "$file")
    echo "ok: every command in $file works as it is written"
}
for file in README.md $OPERATOR; do
    newest 1.0.0
    sudo find /mnt/other-disk /var/lib/tinctura -mindepth 1 -delete 2> /dev/null || true
    sudo rm -rf /var/lib/tinctura
    run_all "$file"
    [ ! -e /usr/local/bin/tinctura ] || fail "Tinctura is still there after $file"
done
sudo sed -i '/^127.0.0.1 github.com$/d' /etc/hosts
run_all $DEVELOPER
pkill -f 'target/tinctura serve'
