#!/bin/bash
# Pushes real images to Tinctura with Docker, Podman and buildx, starts one in k3s, and kills
# Tinctura during a push. Then fills a small disk, to test the disk limit and the cleanup.
# It changes users, disks, the firewall, Docker and k3s, so it only runs on GitHub's throwaway machines.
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
printf 'mirrors:\n  "%s":\n    endpoint: ["http://%s"]\n  ghcr.io:\n    endpoint: ["http://%s"]\n' "$NETWORK" "$NETWORK" "$NETWORK" | sudo tee /etc/rancher/k3s/registries.yaml > /dev/null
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

echo "== A small disk"
stop_tinctura() {
    note_peak
    sudo kill -TERM "$(tinctura_pid)"
    retry 10 stopped || fail "Tinctura does not stop"
}
doctor() { sudo -u tinctura /usr/local/bin/tinctura doctor --data "$DATA"; }
keep() { sudo -u tinctura /usr/local/bin/tinctura keep --socket "$DATA/tinctura.sock" --json "$@"; }
# A change is first shown and then confirmed.
change_keep() {
    local confirm
    confirm=$(keep "$@" | jq -er .confirm) || fail "keep $* shows no preview"
    keep "$@" --confirm "$confirm" | jq -e .changed > /dev/null || fail "keep $* changes nothing"
}
stop_tinctura
doctor
SMALL=/mnt/small
fallocate -l 3GiB "$WORK/disk"
mkfs.ext4 -q -m 0 "$WORK/disk"
sudo mkdir "$SMALL"
sudo mount -o loop "$WORK/disk" "$SMALL"
DATA=$SMALL/data
sudo install -d -o tinctura "$DATA"
start_tinctura

UV=ghcr.io/astral-sh/uv
uv_name() { echo "$UV:$1-debian-slim"; }
pull_uv() {
    docker pull -q "$LOCAL/$(uv_name "$1")" > /dev/null
    docker image rm -f "$LOCAL/$(uv_name "$1")" > /dev/null
    retry 60 grep -qF "\"event\":\"image saved\",\"about\":\"$(uv_name "$1")@" "$LOG" || fail "uv $1 is not saved"
}
has_uv() { sudo test -e "$DATA/tags/$UV/_tags/$1-debian-slim"; }
# Tinctura leaves everything from the last hour alone, so the files get older and it starts again.
two_hours_later() {
    stop_tinctura
    sudo find "$DATA/blobs" "$DATA/images" -type f -exec sh -c 'for f; do touch -d "@$(($(stat -c %Y "$f") - 7200))" "$f"; done' sh {} +
    start_tinctura
}
# `du` fails when a file disappears while it looks, which is normal here.
used() { { sudo du -sb "$DATA/blobs" "$DATA/uploads" "$DATA/quarantine" 2> /dev/null || true; } | awk '{ sum += $1 } END { print sum }'; }
push_random() {
    head -c "$2" /dev/urandom > "$WORK/big/data"
    docker build -q -t "$LOCAL/own/$1:1" "$WORK/big" > /dev/null
    docker push -q "$LOCAL/own/$1:1"
}
layer_is_whole() {
    # Docker's newer image store pushes an index, also for one processor.
    local image layer
    image=$(curl -fs "http://$LOCAL/v2/own/$1/manifests/1" | jq -r '[.manifests[]? | select(.platform.architecture != "unknown")][0].digest // "1"')
    layer=$(curl -fs "http://$LOCAL/v2/own/$1/manifests/$image" | jq -r '.layers[0].digest')
    [ "sha256:$(curl -fs "http://$LOCAL/v2/own/$1/blobs/$layer" | sha256sum | cut -d' ' -f1)" = "$layer" ]
}

change_keep --add "$(uv_name 0.5.0)"
LIMIT=$(keep | jq .limit)
echo "limit: $LIMIT bytes"
[ "$LIMIT" -gt 580000000 ] && [ "$LIMIT" -lt 660000000 ] || fail "the limit is not 20% of the disk"
# Folders count in \`du\` but not in the limit: at most 260 of 4096 bytes.
( while sleep 0.1; do used; done ) > "$WORK/used" 2> /dev/null &
SAMPLER=$!
push_random large 350000000 > /dev/null
for version in 0.5.0 0.5.20 0.6.0 0.6.10 0.7.0; do pull_uv "$version"; done
two_hours_later
for version in 0.7.10 0.8.0 0.8.20; do pull_uv "$version"; done
kill "$SAMPLER"
MOST=$(sort -n "$WORK/used" | tail -n 1)
echo "most used: $MOST bytes in $(wc -l < "$WORK/used") looks"
[ "$MOST" -le $((LIMIT + 260 * 4096)) ] || fail "more than the limit was used"
[ "$MOST" -gt 500000000 ] || fail "the limit was never near, so this test shows nothing"
if has_uv 0.5.20; then fail "the oldest image is still there"; fi
for version in 0.5.0 0.7.10 0.8.0 0.8.20; do has_uv "$version" || fail "uv $version was removed"; done
doctor

stop_tinctura
for tables in iptables ip6tables; do sudo "$tables" -I OUTPUT ! -o lo -m owner --uid-owner tinctura -j REJECT; done
if sudo -u tinctura curl -s -o /dev/null --max-time 10 https://ghcr.io/v2/; then fail "Tinctura's internet is not cut"; fi
start_tinctura
for version in 0.5.0 0.7.10 0.8.0 0.8.20; do
    docker pull -q "$LOCAL/$(uv_name "$version")" > /dev/null || fail "uv $version does not work offline"
    docker run --rm "$LOCAL/$(uv_name "$version")" uv --version | grep -F "uv $version" > /dev/null || fail "uv $version does not run"
done
layer_is_whole large || fail "the pushed image is not whole"
for tables in iptables ip6tables; do sudo "$tables" -D OUTPUT ! -o lo -m owner --uid-owner tinctura -j REJECT; done
passed "the limit holds, and the newest, kept and pushed images work offline"

echo "== A disk filled by others"
two_hours_later
sudo fallocate -l "$(($(df --output=avail -B1 "$SMALL" | tail -n 1) - 1000000))" "$SMALL/other"
two_hours_later
only_staying() { ! has_uv 0.7.10 && ! has_uv 0.8.0 && ! has_uv 0.8.20; }
retry 90 only_staying || fail "the cached images are not removed when the disk is full"
has_uv 0.5.0 || fail "the kept image was removed"
layer_is_whole large || fail "the pushed image is not whole on a full disk"
[ "$(status -X POST "http://$LOCAL/v2/own/app/blobs/uploads/")" = 202 ] || fail "Tinctura does not answer on a full disk"
sudo unlink "$SMALL/other"
two_hours_later
passed "Tinctura keeps answering on a disk filled by others"

echo "== Only kept and pushed images"
push_random fill "$((LIMIT - $(keep | jq .own_and_kept) - 5000000))" > /dev/null
echo "stored: $(keep | jq -c '[.used, .own_and_kept, .limit]')"
if push_random refused 30000000 > "$WORK/push" 2>&1; then fail "a push above the limit is not refused"; fi
grep -qF '"event":"push failed","about":"own/refused","code":"DISK_LIMIT_REACHED"' "$LOG" || fail "the push failed for another reason"
kube run uv --image="$(uv_name 0.9.5)" --image-pull-policy=Always --restart=Never --command -- uv --version
uv_done() { [ "$(kube get pod uv -o 'jsonpath={.status.phase}')" = Succeeded ]; }
retry 180 uv_done || { kube describe pod uv >&2; fail "k3s does not start a new image when Tinctura is full"; }
grep -F '"event":"download failed"' "$LOG" | grep -F DISK_LIMIT_REACHED > /dev/null || fail "k3s did not ask Tinctura first"
if has_uv 0.9.5; then fail "the new image is in the full store"; fi
for name in large fill; do layer_is_whole "$name" || fail "own/$name is not whole"; done
has_uv 0.5.0 || fail "the kept image was removed"
doctor
passed "a full store refuses new images, and k3s fetches them itself"

echo "== Kill during cleanup"
stop_tinctura
many() { sudo -u tinctura python3 - "$@" < tools/many-images.py; }
LEFT=0
INTERRUPTED=0
for round in $(seq 20); do
    if [ "$LEFT" -lt 100 ]; then
        DATA=$SMALL/many-$round
        sudo install -d -o tinctura "$DATA"
        many make "$DATA" 400
        LEFT=400
    fi
    BEFORE=$LEFT
    sudo -u tinctura /usr/local/bin/tinctura serve --data "$DATA" --listen "$NETWORK" >> "$LOG" 2>&1 &
    until tinctura_pid > /dev/null; do sleep 0.01; done
    sleep "0.$(printf '%03d' $((RANDOM % 700 + 50)))"
    sudo kill -KILL "$(tinctura_pid)"
    retry 10 stopped || fail "Tinctura still runs"
    doctor > "$WORK/doctor" || { cat "$WORK/doctor" >&2; fail "round $round: doctor finds faults"; }
    LEFT=$(many check "$DATA") || fail "round $round: an image is not whole"
    echo "round $round: $BEFORE cached images before, $LEFT after"
    if [ "$LEFT" -lt "$BEFORE" ] && [ "$LEFT" -gt 20 ]; then INTERRUPTED=$((INTERRUPTED + 1)); fi
done
[ "$INTERRUPTED" -ge 10 ] || fail "only $INTERRUPTED of 20 kills came during the cleanup"
start_tinctura
below_limit() { [ "$(keep | jq .used)" -le 100000 ]; }
retry 60 below_limit || fail "the cleanup does not finish"
many check "$DATA" > /dev/null || fail "an image is not whole"
[ "$(many unused "$DATA")" = 0 ] || fail "data without an image is left"
passed "20 kills, $INTERRUPTED of them during the cleanup"

echo "== Memory"
note_peak
echo "peak: $PEAK_KB KB (limit $PEAK_LIMIT_KB)"
[ "$PEAK_KB" -lt "$PEAK_LIMIT_KB" ] || fail "too much memory"
passed "memory"

stop_tinctura
doctor
