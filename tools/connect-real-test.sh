#!/bin/bash
# Connects a real Docker and a real k3s with `tinctura connect`, pulls through Tinctura, pulls from the
# original while Tinctura is off, and removes everything again. Needs target/tinctura.
# It runs after tools/restart-test.sh, which installs k3s, and only on GitHub's throwaway machines.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "This only runs on GitHub's machines" >&2; exit 2; }

HUB_IMAGE=docker.io/library/alpine:3.22
GITHUB_IMAGE=ghcr.io/astral-sh/uv:0.9.0
# Others for k3s, because only the first pull of an image is in the log.
K3S_HUB_IMAGE=docker.io/library/busybox:1.37
K3S_GITHUB_IMAGE=ghcr.io/astral-sh/uv:0.9.1
HOME_ADDRESS=$(hostname -I | tr ' ' '\n' | grep -E '^[0-9.]+$' | head -n 1)
SERVER=$HOME_ADDRESS:5000
BEGAN=$(date '+%Y-%m-%d %H:%M:%S')

fail() {
    sudo journalctl -u tinctura --no-pager -n 40 >&2 || true
    sudo journalctl -u k3s --no-pager -n 20 >&2 || true
    sudo journalctl -u docker --no-pager -n 20 >&2 || true
    echo "FAILED: $1" >&2
    exit 1
}
passed() { echo "ok: $1"; }
retry() { for _ in $(seq "$1"); do if "${@:2}" > /dev/null 2>&1; then return 0; fi; sleep 1; done; return 1; }
kube() { sudo k3s kubectl "$@"; }
pod_done() { [ "$(kube get pod "$1" -o 'jsonpath={.status.phase}')" = Succeeded ]; }
run_pods() {
    kube run hub --image="$K3S_HUB_IMAGE" --image-pull-policy=Always --restart=Never --command -- true
    kube run github --image="$K3S_GITHUB_IMAGE" --image-pull-policy=Always --restart=Never --command -- /uv --version
    for pod in hub github; do retry 240 pod_done "$pod" || { kube describe pod "$pod" >&2; fail "$1: pod $pod does not finish"; }; done
    kube delete pod hub github --wait=true > /dev/null
}
forget_images() {
    docker image rm -f "$HUB_IMAGE" "$SERVER/$GITHUB_IMAGE" > /dev/null 2>&1 || true
    for image in "$K3S_HUB_IMAGE" "$K3S_GITHUB_IMAGE"; do sudo k3s crictl rmi "$image" > /dev/null 2>&1 || true; done
}
# Whether Tinctura pulled this image for somebody.
saved() { sudo journalctl -u tinctura --since "$BEGAN" -o cat --no-pager | grep -qF "\"event\":\"image saved\",\"about\":\"$1@"; }
confirmed() {
    local value
    value=$(sudo "$@" --json | jq -r .confirm)
    sudo "$@" --confirm "$value"
}
not_connected() { local said; if said=$(sudo tinctura connect "$1" --check --server "$SERVER"); then fail "$2: $1 pulls through Tinctura"; fi; case $said in *NOT_CONNECTED*) ;; *) fail "$2: $said" ;; esac; }
settings() { sudo find /etc/docker /etc/rancher /opt/tinctura -type f -not -name k3s.yaml -exec stat -c '%n %a %U %G' {} + -exec sha256sum {} + 2> /dev/null | sort; }

echo "== Preparing"
for table in iptables ip6tables; do sudo "$table" -D OUTPUT ! -o lo -m owner --uid-owner tinctura -j REJECT; done
sudo rm /etc/rancher/k3s/registries.yaml
sudo sed -i 's/ --disable-default-registry-endpoint//' /etc/systemd/system/k3s.service
sudo systemctl daemon-reload
sudo systemctl stop tinctura
sudo find /var/lib/tinctura -mindepth 1 -delete
sudo target/tinctura install --listen "$SERVER"
sudo systemctl restart k3s
retry 120 kube get serviceaccount default || fail "k3s does not start"
kube delete pod --all --wait=true > /dev/null
[ -e /etc/docker/daemon.json ] || echo '{}' | sudo tee /etc/docker/daemon.json > /dev/null
cat /etc/docker/daemon.json
docker version --format 'Docker {{.Server.Version}}'
BEFORE=$(sudo sha256sum /etc/docker/daemon.json)
docker run -d --name stays "$HUB_IMAGE" sleep 100000 > /dev/null
STARTED=$(docker inspect -f '{{.State.StartedAt}}' stays)
kube run stays --image="$HUB_IMAGE" --command -- sleep 100000
retry 120 kube wait --for=condition=Ready pod/stays --timeout=1s || fail "the pod does not start"
POD_STARTED=$(kube get pod stays -o 'jsonpath={.status.containerStatuses[0].state.running.startedAt}')
not_connected docker "before"
not_connected k3s "before"

echo "== Connecting"
confirmed tinctura connect docker
confirmed tinctura connect k3s --restart
sudo cat /etc/docker/daemon.json
sudo tinctura connect docker --check
sudo tinctura connect k3s --check
[ "$(docker inspect -f '{{.State.StartedAt}}' stays)" = "$STARTED" ] || fail "connecting stopped a container"
retry 60 kube get pod stays || fail "k3s does not answer"
[ "$(kube get pod stays -o 'jsonpath={.status.containerStatuses[0].state.running.startedAt}')" = "$POD_STARTED" ] || fail "connecting stopped a pod"
passed "connected, and every container still runs"

docker rm -f stays > /dev/null
kube delete pod stays --wait=true > /dev/null
forget_images
docker pull -q "$HUB_IMAGE"
retry 60 saved "$HUB_IMAGE" || fail "Docker did not ask Tinctura"
docker pull -q "$SERVER/$GITHUB_IMAGE"
retry 60 saved "$GITHUB_IMAGE" || fail "Docker did not ask Tinctura for the image of GitHub"
passed "Docker pulls through Tinctura"
run_pods "connected"
for image in "$K3S_HUB_IMAGE" "$K3S_GITHUB_IMAGE"; do retry 60 saved "$image" || fail "k3s did not ask Tinctura for $image"; done
passed "k3s pulls through Tinctura"

echo "== Tinctura is off"
sudo systemctl stop tinctura
forget_images
docker pull -q "$HUB_IMAGE" || fail "Docker does not pull from Docker Hub"
run_pods "while Tinctura is off"
sudo systemctl start tinctura
passed "Docker and k3s pull from the original while Tinctura is off"

echo "== Undo"
confirmed tinctura connect docker --undo
[ "$(sudo sha256sum /etc/docker/daemon.json)" = "$BEFORE" ] || fail "daemon.json is not as it was before"
retry 30 curl -fs "http://$SERVER/v2/" || fail "Tinctura does not start"
not_connected docker "after the undo"
# Docker still knows without a restart that this machine needs no encryption.
docker pull -q "127.0.0.1:5000/$GITHUB_IMAGE" || fail "Docker forgot this machine"
sudo systemctl restart docker || fail "Docker does not start with its old settings"
confirmed tinctura connect docker
confirmed tinctura uninstall
[ "$(sudo sha256sum /etc/docker/daemon.json)" = "$BEFORE" ] || fail "daemon.json is not as it was before the installation"
left=$(settings | grep -i tinctura || true)
[ -z "$left" ] && [ ! -e /usr/local/bin/tinctura ] && ! getent passwd tinctura || fail "something is left: $left"
sudo systemctl restart k3s
retry 120 kube get serviceaccount default || fail "k3s does not start after the removal"
forget_images
docker pull -q "$HUB_IMAGE" || fail "Docker does not pull after the removal"
run_pods "after the removal"
sudo systemctl stop k3s
passed "everything is as it was before, and Docker and k3s pull without Tinctura"
