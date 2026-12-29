#!/bin/sh
# Builds the programs for tools/upgrade-test.sh: `tools/upgrade-builds.sh FOLDER`
# They differ from the real program in the version, the key and the place of the releases. `quick` also
# watches a new version for only 3 seconds, because the test needs many upgrades.
set -eu
cd "$(dirname "$0")/.."
mkdir -p "$1"
out=$(cd "$1" && pwd)
copy=$(mktemp -d)
trap 'rm -rf "$copy"' EXIT
rm -f "$out/key" "$out/key.pub"
ssh-keygen -q -t ed25519 -N '' -C test -f "$out/key"
change() {
    sed "s|$2|$3|" "$copy/src/$1" > "$copy/changed"
    ! cmp -s "$copy/changed" "$copy/src/$1" || { echo "src/$1 does not have the line that this test replaces" >&2; exit 1; }
    cat "$copy/changed" > "$copy/src/$1"
}
build() {
    rm -rf "$copy/src"
    cp -R src package.blood package.lock "$copy/"
    change release.blood '^const RELEASE_KEYS: .*' "const RELEASE_KEYS: [str; 1] = [\"$(cat "$out/key.pub")\"]"
    change upgrade.blood '^const RELEASES: .*' 'const RELEASES: str = "file:///opt/upgrade-test/releases"'
    change upgrade.blood '^const RELEASE_PROTOCOL: .*' 'const RELEASE_PROTOCOL: str = "=file"'
    change main.blood '^const VERSION: .*' "const VERSION: str = \"$2\""
    [ "$3" = 60 ] || change upgrade.blood '^const WATCH_NS: .*' "const WATCH_NS: u64 = ${3}_000_000_000"
    (cd "$copy" && blood pkg fetch > /dev/null && blood build tinctura.main -o "$out/$1")
}
build old 1.0.0 60
build quick 1.0.0 3
build new 1.1.0 3
echo "ok: built $(command ls "$out" | tr '\n' ' ')"
