#!/bin/bash
# Prepares one of GitHub's throwaway machines for tools/skill-test.sh and evals/fresh-agent.sh, which read
# this file with `.` and then call `prepare_machine FOLDER`, with a folder of tools/upgrade-builds.sh.
# It starts k3s, makes the user `agent` without administrator rights, and gives the machine the address of
# the documents. A local server with its own certificate stands in for github.com, with signed releases.
K3S_VERSION=v1.37.4+k3s1
OWNER=$(id -un)
# The programs of tools/upgrade-builds.sh look for releases here.
PLACE=/opt/upgrade-test
WORK=$(mktemp -d)
WEB=$WORK/web/numinosumworks/tinctura
CERTIFICATE=/usr/local/share/ca-certificates/skill-test.crt

retry() { for _ in $(seq "$1"); do if "${@:2}" > /dev/null 2>&1; then return 0; fi; sleep 1; done; return 1; }
logs() { for unit in tinctura tinctura-upgrade docker k3s; do sudo journalctl -u $unit --no-pager -n 20 >&2 || true; done; }

# release VERSION PROGRAM: signed as the owner does it, with a key for this test only.
release() {
    local folder=$PLACE/releases/download/v$1 kind
    mkdir -p "$folder" "$WORK/box"
    install -m 755 "$BUILDS/$2" "$WORK/box/tinctura"
    for kind in linux-x86_64 linux-x86_64-older linux-arm64 linux-arm64-older; do tar -C "$WORK/box" -czf "$folder/tinctura-$1-$kind.tar.gz" tinctura; done
    (cd "$folder" && sha256sum tinctura-*.tar.gz > SHA256SUMS && ssh-keygen -q -Y sign -n tinctura-release -f "$WORK/key" SHA256SUMS)
    sed "s|^key_1=.*|key_1='$(cat "$BUILDS/key.pub")'|" install.sh > "$folder/install.sh"
    grep -q "^key_1='ssh-ed25519" "$folder/install.sh" || fail "install.sh does not have the line that this test replaces"
}
newest() { ln -sfn "../download/v$1" "$PLACE/releases/latest/download"; }

prepare_machine() {
    local file sum
    BUILDS=$(realpath "$1")
    case "$(uname -m)" in
        x86_64) file=k3s sum=ad6b0a993104a25431e33689048daa021c446e0dbe084da22ab3efe4cea65107 ;;
        aarch64) file=k3s-arm64 sum=01b36617b995c4f796072a711c52eb82631cb7340e0de07884b80ff6125118f0 ;;
        *) fail "unknown processor" ;;
    esac
    echo "== Preparing"
    curl -fsSL --retry 3 -o "$WORK/k3s" "https://github.com/k3s-io/k3s/releases/download/${K3S_VERSION/+/%2B}/$file"
    echo "$sum  $WORK/k3s" | sha256sum -c -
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
    sudo useradd --create-home --shell /bin/bash agent
    sudo mkdir -p /mnt/other-disk "$PLACE/releases/latest"
    sudo chown -R "$OWNER" "$PLACE"
    # The address that the documents use.
    sudo ip address add 192.168.1.5/32 dev lo

    install -m 600 "$BUILDS/key" "$WORK/key"
    release 1.0.0 quick
    release 1.1.0 new
    mkdir -p "$WEB/blob/main"
    ln -s "$PLACE/releases" "$WEB/releases"
    # The skill links to these.
    cp -R docs "$WEB/blob/main/docs"
    openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=github.com -addext subjectAltName=DNS:github.com \
        -keyout "$WORK/web.key" -out "$WORK/web.crt" 2> /dev/null
    sudo install -m 644 "$WORK/web.crt" $CERTIFICATE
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
}
