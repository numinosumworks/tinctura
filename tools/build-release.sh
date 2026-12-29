#!/bin/sh
# Builds one archive of a release: `tools/build-release.sh v1.2.3 linux-x86_64|linux-x86_64-older|linux-arm64|linux-arm64-older FOLDER`
# Runs on Linux with that processor. The older ones also run on x86-64
# without AVX2 and on arm64 such as a Raspberry Pi 4 (BL5).
set -eu
cd "$(dirname "$0")/.."
tag=$1 kind=$2 out=$3

case "$kind:$(uname -s):$(uname -m)" in
    linux-x86_64:Linux:x86_64 | linux-arm64:Linux:aarch64) ;;
    linux-x86_64-older:Linux:x86_64 | linux-arm64-older:Linux:aarch64) export BLOOD_CPU=generic ;;
    *) echo "build-release: cannot build $kind on $(uname -sm)" >&2; exit 2 ;;
esac

blood pkg fetch
git diff --exit-code package.lock
blood build tinctura.main -o "target/$kind/tinctura"
tools/check-release.sh "$tag" "target/$kind/tinctura"

mkdir -p "$out"
archive="$out/tinctura-${tag#v}-$kind.tar.gz"
# The same program gives the same archive: no names, times or order of this computer.
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime=@0 --mode=0755 -C "target/$kind" -cf - tinctura | gzip -n > "$archive"
sha256sum "$archive"
