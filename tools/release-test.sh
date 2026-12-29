#!/bin/sh
# Tests tools/check-release.sh with small stand-ins for the program.
set -eu
cd "$(dirname "$0")/.."
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT

program() { printf '#!/bin/sh\necho '"'"'{"v":1,"ok":true,"name":"tinctura","version":"%s"}'"'"'\n' "$1" > "$folder/program"; chmod +x "$folder/program"; }
changelog() { printf '# Changelog\n\n## %s\n\n- Text\n\n## 0.9.0\n' "$1" > "$folder/changelog"; }
check() { tools/check-release.sh "$1" "$folder/program" "$folder/changelog" 2>&1; }
accepted() { check "$1" > /dev/null || { echo "failed: $2"; exit 1; }; }
# Each refusal must have its own reason, so that no other mistake makes the test pass.
refused() { if said=$(check "$1"); then echo "failed: $3 was accepted"; exit 1; fi; case $said in *"$2"*) ;; *) echo "failed: $3 gave: $said"; exit 1 ;; esac; }

# the version is said once
program 1.2.3; changelog 1.2.3
accepted v1.2.3 'the same version everywhere'
refused v1.2.4 'but the program answers' 'another tag'
refused 1.2.3 'does not start with v' 'a tag without v'
refused v1.2 'is not a version' 'a short version'
refused v01.2.3 'is not a version' 'a zero in front'
program 1.2.4
refused v1.2.3 'but the program answers' 'another program'
program 1.2.3; changelog 1.2.4
refused v1.2.3 'newest version in the changelog is 1.2.4' 'another changelog'
changelog 1.2.30
refused v1.2.3 'newest version in the changelog is 1.2.30' 'a longer version'
: > "$folder/changelog"
refused v1.2.3 'in the changelog is missing' 'an empty changelog'

# a release over budget
changelog 1.2.3
fill() { program 1.2.3; echo exit >> "$folder/program"; head -c "$(($1 - $(wc -c < "$folder/program")))" /dev/zero >> "$folder/program"; }
fill 20000000
accepted v1.2.3 'exactly 20 MB'
fill 20000001
refused v1.2.3 'the limit is 20000000' 'one byte over 20 MB'

# The real changelog and source agree, so that a tag for this version can be built.
source=$(sed -n 's/^const VERSION: str = "\(.*\)"$/\1/p' src/main.blood)
newest=$(sed -n 's/^## //p' CHANGELOG.md | head -n 1)
[ -n "$source" ] && [ "$source" = "$newest" ] || { echo "failed: the source says $source, the changelog $newest"; exit 1; }
# The script and the program accept the same keys.
keys() { grep -oE 'ssh-ed25519 AAAA[A-Za-z0-9+/=]+' "$1" | sort || true; }
[ "$(keys install.sh)" = "$(keys src/release.blood)" ] || { echo 'failed: install.sh and src/release.blood have different keys'; exit 1; }
echo 'ok: a release needs one version and at most 20 MB'
