#!/bin/bash
# Installs Tinctura and k3s as services. Then both start again at once, k3s first and without internet, and
# k3s has to get images that Tinctura saved before (U7). Needs target/tinctura.
# It changes the firewall and starts k3s, so it only runs on GitHub's throwaway machines.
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
HUB_IMAGE=docker.io/library/alpine:3.22
GITHUB_IMAGE=ghcr.io/astral-sh/uv:0.9.0
WORK=$(mktemp -d)

fail() {
    sudo journalctl -u tinctura --no-pager -n 40 >&2 || true
    sudo journalctl -u k3s --no-pager -n 30 >&2 || true
    echo "FAILED: $1" >&2
    exit 1
}
retry() { for _ in $(seq "$1"); do if "${@:2}" > /dev/null 2>&1; then return 0; fi; sleep 1; done; return 1; }
kube() { sudo k3s kubectl "$@"; }
pod_done() { [ "$(kube get pod "$1" -o 'jsonpath={.status.phase}')" = Succeeded ]; }
# Without Tinctura, not even the image that k3s needs for every pod can be pulled.
pull_fails() { kube get events --field-selector "involvedObject.name=$1,type=Warning" -o 'jsonpath={.items[*].message}' | grep -q 'failed to pull image'; }
run_pods() {
    kube run hub --image="$HUB_IMAGE" --image-pull-policy=Always --restart=Never --command -- true
    kube run github --image="$GITHUB_IMAGE" --image-pull-policy=Always --restart=Never --command -- /uv --version
}
pods_done() { for pod in hub github; do retry 240 pod_done "$pod" || { kube describe pod "$pod" >&2; fail "$1: pod $pod does not finish"; }; done; }
can_reach_internet() { sudo -u tinctura curl -s -o /dev/null --max-time 10 https://ghcr.io/v2/; }

sudo target/tinctura install
curl -fsSL --retry 3 -o "$WORK/k3s" "https://github.com/k3s-io/k3s/releases/download/${K3S_VERSION/+/%2B}/$K3S_FILE"
echo "$K3S_SHA256  $WORK/k3s" | sha256sum -c -
sudo install -m 755 "$WORK/k3s" /usr/local/bin/k3s
sudo mkdir -p /etc/rancher/k3s
printf 'mirrors:\n  docker.io:\n    endpoint: ["http://%s"]\n  ghcr.io:\n    endpoint: ["http://%s"]\n' "$REGISTRY" "$REGISTRY" | sudo tee /etc/rancher/k3s/registries.yaml > /dev/null
# As the installer of k3s writes it. The option for the default registry makes sure that every image comes
# through Tinctura.
sudo tee /etc/systemd/system/k3s.service > /dev/null <<'U'
[Unit]
Wants=network-online.target
After=network-online.target
[Service]
Type=notify
KillMode=process
Delegate=yes
LimitNOFILE=1048576
TasksMax=infinity
TimeoutStartSec=0
Restart=always
RestartSec=5s
ExecStart=/usr/local/bin/k3s server --disable-default-registry-endpoint --disable=coredns,servicelb,traefik,local-storage,metrics-server
U
sudo systemctl daemon-reload
sudo systemctl start k3s
retry 120 kube get serviceaccount default || fail "k3s does not start"
run_pods
pods_done "with internet"
echo "ok: k3s pulls through the service"

# k3s loses its images, and wants them again while Tinctura is off.
kube delete pod hub github --wait=true > /dev/null
sudo k3s ctr -n k8s.io images ls -q | xargs -r sudo k3s ctr -n k8s.io images rm --sync > /dev/null
[ -z "$(sudo k3s ctr -n k8s.io images ls -q)" ] || fail "k3s still has images"
sudo systemctl stop tinctura
run_pods
retry 60 pull_fails github || fail "k3s does not try to pull while Tinctura is off"
if pod_done github; then fail "k3s gets an image from somewhere else"; fi
sudo systemctl stop k3s
for table in iptables ip6tables; do sudo "$table" -I OUTPUT ! -o lo -m owner --uid-owner tinctura -j REJECT; done
if can_reach_internet; then fail "Tinctura's internet is not cut"; fi

BEGAN=$(date '+%Y-%m-%d %H:%M:%S')
sudo systemctl start --no-block k3s
sleep 5
sudo systemctl start --no-block tinctura
retry 180 kube get serviceaccount default || fail "k3s does not start again"
pods_done "without internet"
sudo journalctl -u tinctura --since "$BEGAN" -o cat --no-pager | grep -F '"event":"saved image served"' | grep -qF "$GITHUB_IMAGE" || fail "the image did not come from Tinctura"
[ "$(systemctl show -p NRestarts --value tinctura)" = 0 ] || fail "Tinctura crashed"
sudo tinctura status
echo "ok: k3s starts first, without internet, and gets its images from Tinctura"
