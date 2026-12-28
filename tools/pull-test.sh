#!/bin/bash
# Pulls real images through Tinctura with Docker and k3s, then again without internet. Then enters 20
# owner codes, after which the memory must go back down.
# It changes users, the firewall, Docker and k3s, so it only runs on GitHub's throwaway machines.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "This only runs on GitHub's machines" >&2; exit 2; }

K3S_VERSION=v1.37.4+k3s1
case "$(uname -m)" in
    x86_64) K3S_FILE=k3s K3S_SHA256=ad6b0a993104a25431e33689048daa021c446e0dbe084da22ab3efe4cea65107 ;;
    aarch64) K3S_FILE=k3s-arm64 K3S_SHA256=01b36617b995c4f796072a711c52eb82631cb7340e0de07884b80ff6125118f0 ;;
    *) echo "unknown processor" >&2; exit 2 ;;
esac
REGISTRY=127.0.0.1:5000
HUB_IMAGE=library/alpine:latest
GITHUB_IMAGE=ghcr.io/astral-sh/uv:0.9.0
PEAK_LIMIT_KB=65536
IDLE_LIMIT_KB=51200
WORK=$(mktemp -d)
LOG=$WORK/tinctura.log
PEAK_KB=0

fail() {
    echo "FAILED: $1" >&2
    tail -n 60 "$LOG" >&2 || true
    tail -n 30 "$WORK/k3s.log" >&2 || true
    exit 1
}
passed() { echo "ok: $1"; }
retry() { for _ in $(seq "$1"); do if "${@:2}" > /dev/null 2>&1; then return 0; fi; sleep 1; done; return 1; }
tinctura_pid() { pgrep -u tinctura -x tinctura; }
memory_kb() { sudo awk -v key="$1:" '$1 == key { print $2 }' "/proc/$(tinctura_pid)/status"; }
note_peak() { local now; now=$(memory_kb VmHWM); if [ "$now" -gt "$PEAK_KB" ]; then PEAK_KB=$now; fi; }

start_tinctura() {
    sudo -u tinctura /usr/local/bin/tinctura serve --data /var/lib/tinctura --listen "$REGISTRY" >> "$LOG" 2>&1 &
    retry 20 curl -fs "http://$REGISTRY/v2/" || fail "Tinctura does not start"
}
stop_tinctura() {
    note_peak
    sudo kill -TERM "$(tinctura_pid)"
    for _ in $(seq 10); do tinctura_pid > /dev/null || return 0; sleep 1; done
    fail "Tinctura does not stop"
}
can_reach_internet() { sudo -u tinctura curl -s -o /dev/null --max-time 10 https://ghcr.io/v2/; }
cut_internet() {
    sudo iptables -I OUTPUT ! -o lo -m owner --uid-owner tinctura -j REJECT
    sudo ip6tables -I OUTPUT ! -o lo -m owner --uid-owner tinctura -j REJECT
    if can_reach_internet; then fail "Tinctura's internet is not cut"; fi
}
restore_internet() {
    sudo iptables -D OUTPUT ! -o lo -m owner --uid-owner tinctura -j REJECT
    sudo ip6tables -D OUTPUT ! -o lo -m owner --uid-owner tinctura -j REJECT
    can_reach_internet || fail "Tinctura's internet is not back"
}
# Starts again without internet, so that Tinctura has to notice that upstream is gone.
go_offline() { stop_tinctura; cut_internet; : > "$LOG"; start_tinctura; }
served_saved() { grep -qF "\"event\":\"saved image served\",\"about\":\"$1\"" "$LOG"; }
saved() { grep -qF "\"event\":\"image saved\",\"about\":\"$1@" "$LOG"; }

forget_docker_images() { docker image ls -aq | sort -u | xargs -r docker image rm -f > /dev/null; [ -z "$(docker image ls -aq)" ] || fail "Docker still has images"; }

kube() { sudo k3s kubectl "$@"; }
pod_done() { [ "$(kube get pod "$1" -o 'jsonpath={.status.phase}')" = Succeeded ]; }
run_pods() {
    kube run hub --image="docker.io/$HUB_IMAGE" --image-pull-policy=Always --restart=Never --command -- true
    kube run github --image="$GITHUB_IMAGE" --image-pull-policy=Always --restart=Never --command -- /uv --version
    for pod in hub github; do
        retry 180 pod_done "$pod" || { kube describe pod "$pod" >&2; fail "pod $pod does not finish ($1)"; }
    done
}
forget_k3s_images() {
    kube delete pod hub github --wait=true > /dev/null
    sudo k3s ctr -n k8s.io images ls -q | xargs -r sudo k3s ctr -n k8s.io images rm --sync > /dev/null
    [ -z "$(sudo k3s ctr -n k8s.io images ls -q)" ] || fail "k3s still has images"
}

echo "== Preparing"
curl -fsSL --retry 3 -o "$WORK/k3s" "https://github.com/k3s-io/k3s/releases/download/${K3S_VERSION/+/%2B}/$K3S_FILE"
echo "$K3S_SHA256  $WORK/k3s" | sha256sum -c -
sudo install -m 755 "$WORK/k3s" /usr/local/bin/k3s
sudo install -m 755 target/tinctura /usr/local/bin/tinctura
sudo useradd --system --shell /usr/sbin/nologin tinctura
sudo install -d -o tinctura /var/lib/tinctura
can_reach_internet || fail "no internet to begin with"
start_tinctura

echo "== Docker"
[ -f /etc/docker/daemon.json ] || echo '{}' | sudo tee /etc/docker/daemon.json > /dev/null
jq --arg mirror "http://$REGISTRY" '."registry-mirrors" = [$mirror]' /etc/docker/daemon.json > "$WORK/daemon.json"
sudo cp "$WORK/daemon.json" /etc/docker/daemon.json
sudo systemctl restart docker
docker version --format 'Docker {{.Server.Version}}'
forget_docker_images
docker pull -q alpine
retry 60 saved "docker.io/$HUB_IMAGE" || fail "Docker did not pull alpine through Tinctura"
passed "Docker as a mirror"
docker pull -q "$REGISTRY/$GITHUB_IMAGE"
retry 60 saved "$GITHUB_IMAGE" || fail "the GitHub image is not saved"
passed "Docker with a GitHub image"

forget_docker_images
go_offline
docker pull -q "$REGISTRY/$HUB_IMAGE"
docker pull -q "$REGISTRY/$GITHUB_IMAGE"
served_saved "docker.io/$HUB_IMAGE" || fail "alpine did not come from the store"
docker run --rm "$REGISTRY/$HUB_IMAGE" true
docker run --rm "$REGISTRY/$GITHUB_IMAGE" --version
passed "Docker offline"
stop_tinctura
restore_internet
start_tinctura

echo "== k3s"
sudo mkdir -p /etc/rancher/k3s
printf 'mirrors:\n  docker.io:\n    endpoint: ["http://%s"]\n  ghcr.io:\n    endpoint: ["http://%s"]\n' "$REGISTRY" "$REGISTRY" | sudo tee /etc/rancher/k3s/registries.yaml > /dev/null
sudo k3s server --disable-default-registry-endpoint --disable=coredns,servicelb,traefik,local-storage,metrics-server > "$WORK/k3s.log" 2>&1 &
retry 120 kube get serviceaccount default || fail "k3s does not start"
kube version
run_pods online
passed "k3s"

forget_k3s_images
go_offline
run_pods offline
# k3s first asks for its own pause image. After that Docker Hub is left alone for a minute, so
# alpine is served without a line in the log.
grep -qF '"event":"saved image served","about":"docker.io/' "$LOG" || fail "k3s did not use the saved images of Docker Hub"
served_saved "$GITHUB_IMAGE" || fail "k3s did not use the saved GitHub image"
passed "k3s offline"

echo "== The owner page"
PAGE=http://127.0.0.1:5001
CODE="a code for this test"
send() { curl -s -o "$WORK/page" -w '%{http_code}' -H "Origin: $PAGE" "${@:2}" "$PAGE$1"; }
shown() { curl -fs "$PAGE/" | sed -n 's/.*name="shown" value="\([0-9a-f]*\)".*/\1/p'; }
LINK=$(sudo -u tinctura /usr/local/bin/tinctura owner-link --data /var/lib/tinctura)
[ "$(send /setup --data "link=${LINK#*link=}" --data-urlencode "code=$CODE" --data-urlencode "again=$CODE")" = 200 ] || fail "the owner code cannot be set"
for limit in $(seq 11 30); do
    [ "$(send /limit --data "limit=$limit" --data "shown=$(shown)" --data-urlencode "code=$CODE")" = 200 ] || { cat "$WORK/page" >&2; fail "code number $((limit - 10)) is refused"; }
done
if grep -qF "$CODE" "$LOG"; then fail "the owner code is in the log"; fi
passed "20 owner codes"

echo "== Memory"
note_peak
sleep 30
IDLE_KB=$(memory_kb VmRSS)
echo "idle: $IDLE_KB KB (limit $IDLE_LIMIT_KB)"
[ "$IDLE_KB" -lt "$IDLE_LIMIT_KB" ] || fail "too much memory when idle"
echo "peak: $PEAK_KB KB (limit $PEAK_LIMIT_KB)"
[ "$PEAK_KB" -lt "$PEAK_LIMIT_KB" ] || fail "too much memory"
passed "memory goes back down"

stop_tinctura
sudo -u tinctura /usr/local/bin/tinctura doctor --data /var/lib/tinctura
