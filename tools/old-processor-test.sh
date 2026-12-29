#!/bin/sh
# Runs a program on an emulated older processor, where it stores and serves data: `tools/old-processor-test.sh PROGRAM`
# Needs qemu-user. The processors are a Raspberry Pi 4 and an x86-64 from 2008, without AVX.
set -eu
case $(uname -m) in aarch64) run='qemu-aarch64 -cpu cortex-a72' ;; *) run='qemu-x86_64 -cpu Nehalem' ;; esac
folder=$(mktemp -d)
trap 'kill "$server" 2> /dev/null || true; rm -rf "$folder"' EXIT
server=
$run "$1" version
$run "$1" serve --data "$folder/data" --listen 127.0.0.1:5077 > "$folder/log" 2>&1 & server=$!
i=0
until curl -fs -o /dev/null http://127.0.0.1:5077/v2/; do i=$((i + 1)); [ $i -lt 100 ] && kill -0 "$server" 2> /dev/null || { echo "failed: does not start: $(cat "$folder/log")"; exit 1; }; sleep 0.2; done
# A push makes it calculate a checksum.
head -c 3000000 /dev/urandom > "$folder/blob"
digest=sha256:$(sha256sum "$folder/blob" | cut -d ' ' -f 1)
place=$(curl -fsS -D - -o /dev/null -X POST http://127.0.0.1:5077/v2/own/test/blobs/uploads/ | tr -d '\r' | sed -n 's/^[Ll]ocation: //p')
case $place in http*) ;; *) place=http://127.0.0.1:5077$place ;; esac
case $place in *\?*) place="$place&digest=$digest" ;; *) place="$place?digest=$digest" ;; esac
curl -fsS -o /dev/null -X PUT -H 'Content-Type: application/octet-stream' --data-binary "@$folder/blob" "$place"
curl -fsS "http://127.0.0.1:5077/v2/own/test/blobs/$digest" | cmp - "$folder/blob"
echo "ok: works on ${run##* }"
