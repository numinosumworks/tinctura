#!/bin/sh
# Checks a built program before it goes into a release: `tools/check-release.sh v1.2.3 PROGRAM [CHANGELOG]`
# The tag, `tinctura version` and the changelog must name the same version, and the size must fit (L2).
set -eu
tag=$1 program=$2 changelog=${3:-"$(dirname "$0")/../CHANGELOG.md"}
max=20000000

fail() { echo "check-release: $*" >&2; exit 1; }

version=${tag#v}
[ "v$version" = "$tag" ] || fail "the tag $tag does not start with v"
printf '%s\n' "$version" | grep -Eqx '(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)' || fail "$version is not a version such as 1.2.3"
answer=$("$program" version) || fail "the program does not start"
[ "$answer" = "{\"v\":1,\"ok\":true,\"name\":\"tinctura\",\"version\":\"$version\"}" ] || fail "the tag says $version, but the program answers $answer"
# Only the newest version counts, which is the first heading of this level.
newest=$(sed -n 's/^## //p' "$changelog" | head -n 1)
[ "$newest" = "$version" ] || fail "the tag says $version, but the newest version in the changelog is ${newest:-missing}"
size=$(wc -c < "$program" | tr -d ' ')
[ "$size" -le "$max" ] || fail "the program has $size bytes, and the limit is $max"
echo "ok: version $version, $size bytes"
