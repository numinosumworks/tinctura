#!/bin/bash
# Pushes real images to Tinctura with Docker, Podman and buildx, starts one in k3s, and kills
# Tinctura during a push. It changes users, Docker and k3s, so it only runs on GitHub's throwaway machines.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "This only runs on GitHub's machines" >&2; exit 2; }

K3S_VERSION=v1.37.4+k3s1
case "$(uname -m)" in
    x86_64) K3S_FILE=k3s OTHER=arm64 K3S_SHA256=ad6b0a993104a25431e33689048daa021c446e0dbe084da22ab3efe4cea65107 ;;
    aarch64) K3S_FILE=k3s-arm64 OTHER=amd64 K3S_SHA256=01b36617b995c4f796072a711c52eb82631cb7340e0de07884b80ff6125118f0 ;;
    *) echo "unknown processor" >&2; exit 2 ;;
esac
LOCAL=127.0.0.1:5000
NETWORK=$(ip -4 route get 1.1.1.1 | awk '{for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1)}'):5000
DATA=/var/lib/tinctura
PEAK_LIMIT_KB=65536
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
    sudo -u tinctura /usr/local/bin/tinctura serve --data "$DATA" --listen "$NETWORK" >> "$LOG" 2>&1 &
    retry 20 curl -fs "http://$LOCAL/v2/" || fail "Tinctura does not start"
}
stopped() { ! tinctura_pid; }
status() { curl -s -o "$WORK/answer" -w '%{http_code}' "$@"; }
runs() { [ "$("$@")" = "it runs" ]; }

echo "== Preparing"
curl -fsSL --retry 3 -o "$WORK/k3s" "https://github.com/k3s-io/k3s/releases/download/${K3S_VERSION/+/%2B}/$K3S_FILE"
echo "$K3S_SHA256  $WORK/k3s" | sha256sum -c -
sudo install -m 755 "$WORK/k3s" /usr/local/bin/k3s
sudo install -m 755 target/tinctura /usr/local/bin/tinctura
sudo useradd --system --shell /usr/sbin/nologin tinctura
sudo install -d -o tinctura "$DATA"
start_tinctura

# A tiny program, so that no image has to come from Docker Hub.
mkdir "$WORK/app"
cat > "$WORK/app/main.go" << 'GO'
package main

import "fmt"

func main() { fmt.Println("it runs") }
GO
for arch in amd64 arm64; do CGO_ENABLED=0 GOARCH=$arch go build -o "$WORK/app/app-$arch" "$WORK/app/main.go"; done
printf 'FROM scratch\nARG TARGETARCH\nCOPY app-$TARGETARCH /app\nENTRYPOINT ["/app"]\n' > "$WORK/app/Dockerfile"
mkdir "$WORK/big"
head -c 1000000000 /dev/urandom > "$WORK/big/data"
printf 'FROM scratch\nCOPY data /data\n' > "$WORK/big/Dockerfile"

echo "== Docker"
docker version --format 'Docker {{.Server.Version}}'
docker build -q -t "$LOCAL/own/app:1" "$WORK/app"
docker push -q "$LOCAL/own/app:1"
docker image rm -f "$LOCAL/own/app:1" > /dev/null
if docker image inspect "$LOCAL/own/app:1" > /dev/null 2>&1; then fail "Docker still has the image"; fi
runs docker run --rm "$LOCAL/own/app:1" || fail "the pushed image does not run in Docker"
passed "Docker"

echo "== Podman"
podman --version
podman build -q --build-arg "TARGETARCH=$(dpkg --print-architecture)" -t "$LOCAL/own/podman:1" "$WORK/app"
podman push -q --tls-verify=false "$LOCAL/own/podman:1"
podman rmi -f "$LOCAL/own/podman:1" > /dev/null
if podman image exists "$LOCAL/own/podman:1"; then fail "Podman still has the image"; fi
podman pull -q --tls-verify=false "$LOCAL/own/podman:1"
runs podman run --rm "$LOCAL/own/podman:1" || fail "the pushed image does not run in Podman"
passed "Podman"

echo "== From the network"
[ "$(status -X POST "http://$NETWORK/v2/own/app/blobs/uploads/")" = 403 ] || fail "a push from the network is not refused"
grep -q PUSH_NOT_ALLOWED "$WORK/answer" || fail "a push from the network gets another error"
[ "$(status "http://$NETWORK/v2/own/app/manifests/1")" = 200 ] || fail "the network cannot pull"
passed "a push from the network is refused"

echo "== Kill during a push"
docker build -q -t "$LOCAL/own/big:1" "$WORK/big"
docker push -q "$LOCAL/own/big:1" > "$WORK/push" 2>&1 &
PUSH=$!
half_arrived() { [ "$(sudo du -sm "$DATA/uploads" | cut -f1)" -ge 300 ]; }
retry 120 half_arrived || fail "the push does not start"
sudo kill -KILL "$(tinctura_pid)"
kill "$PUSH" 2> /dev/null || true
if wait "$PUSH"; then fail "the push was done before Tinctura was killed"; fi
retry 10 stopped || fail "Tinctura still runs"
[ -n "$(sudo ls "$DATA/uploads")" ] || fail "nothing was half saved, so this test shows nothing"
start_tinctura
if [ -n "$(sudo ls "$DATA/uploads")" ]; then fail "half a layer is left"; fi
[ "$(status "http://$LOCAL/v2/own/big/tags/list")" = 404 ] || fail "half an image is visible"
runs docker run --rm --pull always -q "$LOCAL/own/app:1" || fail "an older image is lost"
docker push -q "$LOCAL/own/big:1"
note_peak
LAYER=$(curl -fs "http://$LOCAL/v2/own/big/manifests/1" | jq -r '.layers[0].digest')
[ "sha256:$(curl -fs "http://$LOCAL/v2/own/big/blobs/$LAYER" | sha256sum | cut -d' ' -f1)" = "$LAYER" ] || fail "the large layer is damaged"
passed "pushing again after a kill"

echo "== k3s"
sudo mkdir -p /etc/rancher/k3s
printf 'mirrors:\n  "%s":\n    endpoint: ["http://%s"]\n' "$NETWORK" "$NETWORK" | sudo tee /etc/rancher/k3s/registries.yaml > /dev/null
sudo k3s server --disable=coredns,servicelb,traefik,local-storage,metrics-server > "$WORK/k3s.log" 2>&1 &
kube() { sudo k3s kubectl "$@"; }
retry 120 kube get serviceaccount default || fail "k3s does not start"
kube run app --image="$NETWORK/own/app:1" --image-pull-policy=Always --restart=Never
pod_done() { [ "$(kube get pod app -o 'jsonpath={.status.phase}')" = Succeeded ]; }
retry 180 pod_done || { kube describe pod app >&2; fail "the pod does not finish"; }
[ "$(kube logs app)" = "it runs" ] || fail "the pod says something else"
passed "k3s through the network address"

echo "== Two processors"
# Docker can only hold images for another processor in its newer image store.
[ -f /etc/docker/daemon.json ] || echo '{}' | sudo tee /etc/docker/daemon.json > /dev/null
jq '.features["containerd-snapshotter"] = true' /etc/docker/daemon.json > "$WORK/daemon.json"
sudo cp "$WORK/daemon.json" /etc/docker/daemon.json
sudo systemctl restart docker
docker buildx build -q --platform linux/amd64,linux/arm64 --push -t "$LOCAL/own/both:1" "$WORK/app"
curl -fs "http://$LOCAL/v2/own/both/manifests/1" > "$WORK/index"
[ "$(jq -r '[.manifests[].platform.architecture | select(. != "unknown")] | sort | join(" ")' "$WORK/index")" = "amd64 arm64" ] || fail "the index does not hold two processors"
for manifest in $(jq -r '.manifests[].digest' "$WORK/index"); do
    curl -fs "http://$LOCAL/v2/own/both/manifests/$manifest" > "$WORK/manifest" || fail "$manifest is missing"
    for part in $(jq -r '.config.digest, .layers[].digest' "$WORK/manifest"); do
        [ "sha256:$(curl -fs "http://$LOCAL/v2/own/both/blobs/$part" | sha256sum | cut -d' ' -f1)" = "$part" ] || fail "$part is missing or damaged"
    done
done
docker pull -q --platform "linux/$OTHER" "$LOCAL/own/both:1"
runs docker run --rm --pull always -q "$LOCAL/own/both:1" || fail "the image for two processors does not run"
passed "two processors"

echo "== Memory"
note_peak
echo "peak: $PEAK_KB KB (limit $PEAK_LIMIT_KB)"
[ "$PEAK_KB" -lt "$PEAK_LIMIT_KB" ] || fail "too much memory"
passed "memory"

sudo kill -TERM "$(tinctura_pid)"
retry 10 stopped || fail "Tinctura does not stop"
sudo -u tinctura /usr/local/bin/tinctura doctor --data "$DATA"
