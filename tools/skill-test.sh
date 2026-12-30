#!/bin/bash
# Checks the skills and the README: `tools/skill-test.sh`
# With a folder of tools/upgrade-builds.sh, it also runs every command in them as it is written, on a real
# Docker and k3s: `tools/skill-test.sh FOLDER`. That changes the whole system, so it only runs on GitHub's
# throwaway machines, as tools/test-machine.sh prepares them.
set -euo pipefail
cd "$(dirname "$0")/.."
OPERATOR=skills/tinctura-operator/SKILL.md
DEVELOPER=skills/tinctura-developer/SKILL.md

fail() { echo "FAILED: $1" >&2; exit 1; }
# Each line of the shell blocks in a file.
commands() { awk '/^ *```/ { on = !on && /```sh$/; next } on { sub(/^ +/, ""); if ($0 != "") print }' "$1"; }

all=$(for file in README.md $OPERATOR $DEVELOPER; do commands "$file"; done)
for file in README.md $OPERATOR $DEVELOPER; do
    [ "$(commands "$file" | wc -l)" -ge 5 ] || fail "$file has almost no commands, so this test does not read it well"
    [ "$(wc -l < "$file")" -lt 500 ] || fail "$file has 500 lines or more"
    # A command within a sentence must be a part of one that runs below.
    while read -r inline; do
        [[ $all == *"$inline"* ]] || fail "$file names \`$inline\`, which no block has, so nothing tests it"
    done < <(grep -oE '`(sudo|tinctura|systemctl|docker) [^`]+`' "$file" | tr -d '`')
    while read -r link; do
        [ -e "$(dirname "$file")/$link" ] || fail "$file links to $link, which does not exist"
    done < <(grep -oE '\]\([^)#]+' "$file" | cut -c3- | grep -v ':' || true)
done
echo "ok: the skills and the README are short enough, and name only commands that are tested"
[ $# -gt 0 ] || exit 0

[ "${GITHUB_ACTIONS:-}" = true ] || { echo "The rest only runs on GitHub's machines" >&2; exit 2; }
. tools/test-machine.sh
prepare_machine "$1"

# try USER COMMAND: with the groups that the user has now, as after a new login.
try() { sudo -H -u "$1" env PATH="$PATH" USER="$1" bash -c "$2" > "$WORK/out" 2>&1 < /dev/null; }
# run USER COMMAND: and then the command that confirms it, if the answer ends with one.
run() {
    local code=0 confirm
    printf '%s$ %s\n' "$1" "$2"
    try "$1" "$2" || code=$?
    # The documents say to ask again until a check has ended.
    if [ "$2" = 'tinctura doctor' ] && [ $code = 1 ]; then code=0; retry 60 try "$1" "$2" || code=$?; fi
    cat "$WORK/out"
    [ $code = 0 ] || { logs; fail "$2 ended with $code"; }
    case $2 in *'&') sleep 3 ;; esac
    confirm=$(sed -n 's/^To confirm: //p' "$WORK/out")
    [ -z "$confirm" ] || run "$1" "$confirm"
}
# run_all FILE: an agent runs what needs no administrator in the operator skill, and the owner the rest.
run_all() {
    local file=$1 line user
    echo "== $file"
    while read -r line <&3; do
        user=$OWNER
        if [ "$file" = $OPERATOR ]; then case $line in *sudo*|docker*) ;; *) user=agent ;; esac; fi
        # The new version comes out after Tinctura was installed.
        case $line in *'tinctura upgrade'*) newest 1.1.0 ;; esac
        (if [ $user = agent ]; then cd /home/agent; fi; run $user "$line")
    done 3< <(commands "$file")
    echo "ok: every command in $file works as it is written"
}
for file in README.md $OPERATOR; do
    newest 1.0.0
    sudo find /mnt/other-disk /var/lib/tinctura -mindepth 1 -delete 2> /dev/null || true
    sudo rm -rf /var/lib/tinctura
    run_all "$file"
    [ ! -e /usr/local/bin/tinctura ] || fail "Tinctura is still there after $file"
done
sudo sed -i '/^127.0.0.1 github.com$/d' /etc/hosts
run_all $DEVELOPER
pkill -f 'target/tinctura serve'
