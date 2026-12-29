#!/bin/sh
# Runs tools/connect-test.sh and tools/install-test.sh in a container with systemd: `tools/install-test-in.sh IMAGE PROGRAM BUILDS`,
# such as debian:13, and tools/upgrade-test.sh with the folder BUILDS from tools/upgrade-builds.sh.
set -eu
cd "$(dirname "$0")/.."
image=$1 program=$2 builds=$3
name=tinctura-install-test-$$
trap 'docker rm -f "$name" > /dev/null 2>&1 || true' EXIT
docker build -q --load -t "$name" - > /dev/null <<D
FROM $image
RUN apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -qq -y systemd systemd-sysv curl ca-certificates openssh-client python3 procps passwd util-linux hostname iproute2 > /dev/null
CMD ["/sbin/init"]
D
docker run -d --name "$name" --memory=1g --cpus=2 --privileged --cgroupns=private --tmpfs /run --tmpfs /tmp:exec -v "$PWD:/src:ro" "$name" > /dev/null
ready() {
    i=0
    until docker exec "$name" systemctl is-system-running 2> /dev/null | grep -Eq 'running|degraded'; do i=$((i + 1)); [ $i -lt 60 ] || { echo 'systemd did not start' >&2; docker logs "$name" >&2; exit 1; }; sleep 1; done
}
ready
docker exec -e THROWAWAY_MACHINE=yes "$name" /src/tools/connect-test.sh "/src/$program"
docker exec -e THROWAWAY_MACHINE=yes -e LEAVE_INSTALLED=yes "$name" /src/tools/install-test.sh "/src/$program"
# The whole system starts again.
docker restart "$name" > /dev/null
ready
docker exec "$name" curl -fsS --retry 10 --retry-connrefused --retry-delay 1 -o /dev/null http://127.0.0.1:5000/v2/ || { echo 'failed: does not answer after the system started again' >&2; exit 1; }
docker exec "$name" tinctura status
echo "ok: runs again after a restart of $image"
# The whole system stops in the middle of an upgrade.
docker exec -e THROWAWAY_MACHINE=yes -e LEAVE_INSTALLED=yes "$name" /src/tools/upgrade-test.sh "/src/$builds"
docker kill "$name" > /dev/null
docker start "$name" > /dev/null
ready
docker exec "$name" sh -c 'i=0; while [ -e /opt/tinctura/upgrade.json ]; do i=$((i + 1)); [ $i -lt 60 ] || exit 1; sleep 1; done' || { echo 'failed: the upgrade has no end after the system stopped' >&2; exit 1; }
docker exec "$name" curl -fsS --retry 10 --retry-connrefused --retry-delay 1 -o /dev/null http://127.0.0.1:5000/v2/own/mine/manifests/1 || { echo 'failed: an image is gone after the system stopped' >&2; exit 1; }
said=$(docker exec "$name" tinctura status)
case $said in 'Tinctura 1.0.0,'*'was interrupted'*) ;; *) echo "failed: after the system stopped: $said" >&2; exit 1 ;; esac
echo "ok: the old version runs after $image stopped in the middle of an upgrade"
