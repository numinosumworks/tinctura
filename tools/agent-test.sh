#!/bin/bash
# Runs Tinctura and an agent as two Linux users, and the owner as an administrator. The agent works
# through MCP and tries every way around the owner. Then k3s pulls during an emergency stop, and
# Tinctura is killed 20 times during deletes, restores and repairs.
# It makes users and starts k3s, so it only runs on GitHub's throwaway machines.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "This only runs on GitHub's machines" >&2; exit 2; }
# `comm` needs the order that Python sorts in.
export LC_ALL=C

K3S_VERSION=v1.37.4+k3s1
case "$(uname -m)" in
    x86_64) K3S_FILE=k3s K3S_SHA256=ad6b0a993104a25431e33689048daa021c446e0dbe084da22ab3efe4cea65107 ;;
    aarch64) K3S_FILE=k3s-arm64 K3S_SHA256=01b36617b995c4f796072a711c52eb82631cb7340e0de07884b80ff6125118f0 ;;
    *) echo "unknown processor" >&2; exit 2 ;;
esac
REGISTRY=127.0.0.1:5000
GITHUB_IMAGE=ghcr.io/astral-sh/uv:0.9.0
TINCTURA=/usr/local/bin/tinctura
DATA=/var/lib/tinctura
SOCKET=/run/tinctura/tinctura.sock
AGENT_HOME=/home/tinctura-agent
SIZE_LIMIT=20000000
PEAK_LIMIT_KB=65536
IDLE_LIMIT_KB=51200
WORK=$(mktemp -d)
LOG=$WORK/tinctura.log
PEAK_KB=0

fail() {
    tail -n 60 "$LOG" >&2 || true
    grep -E '^[WEF][0-9]{4} |level=(warning|error|fatal)' "$WORK/k3s.log" 2> /dev/null | tail -n 20 >&2 || true
    echo "FAILED: $1" >&2
    exit 1
}
passed() { echo "ok: $1"; }
# expect WHAT EXPECTED GOT
expect() { [ "$2" = "$3" ] || fail "$1: expected '$2', got '$3'"; }
retry() { for _ in $(seq "$1"); do if "${@:2}" > /dev/null 2>&1; then return 0; fi; sleep 1; done; return 1; }

# Each user starts in a folder that everyone can open.
agent() { (cd / && sudo -u tinctura-agent "$@"); }
other() { (cd / && sudo -u tinctura-other "$@"); }
server() { (cd / && sudo -u tinctura "$@"); }
# The owner is an administrator, and only runs commands of Tinctura.
owner() { sudo "$TINCTURA" "$@" --socket "$SOCKET"; }
many() { server python3 - "$@" < tools/many-images.py; }

tinctura_pid() { pgrep -u tinctura -x tinctura; }
stopped() { ! tinctura_pid; }
memory_kb() { sudo awk -v key="$1:" '$1 == key { print $2 }' "/proc/$(tinctura_pid)/status"; }
note_peak() { if [ "$1" -gt "$PEAK_KB" ]; then PEAK_KB=$1; fi; }
start_tinctura() {
    server "$TINCTURA" serve --data "$DATA" --listen "$REGISTRY" --socket "$SOCKET" >> "$LOG" 2>&1 &
    retry 20 curl -fs "http://$REGISTRY/v2/" || fail "Tinctura does not start"
}
stop_tinctura() {
    note_peak "$(memory_kb VmHWM)"
    sudo kill -TERM "$(tinctura_pid)"
    retry 10 stopped || fail "Tinctura does not stop"
}

# ask USER METHOD PARAMS: one line of JSON to `tinctura mcp`, and the result.
ask() {
    jq -nc --arg method "$2" --argjson params "$3" '{jsonrpc: "2.0", id: 1, method: $method, params: ($params + {_meta: {"io.modelcontextprotocol/protocolVersion": "2026-07-28", "io.modelcontextprotocol/clientCapabilities": {}}})}' |
        "$1" "$TINCTURA" mcp --socket "$SOCKET" | jq -ec .result
}
# tool NAME [ARGUMENTS]: the answer that the agent gets.
tool() {
    local arguments='{}'
    [ $# -lt 2 ] || arguments=$2
    ask agent tools/call "{\"name\":\"$1\",\"arguments\":$arguments}" | jq -c .structuredContent
}
code() { jq -r '.code // "no code"'; }
# change NAME ARGUMENTS: asks for a preview and confirms it. Prints the last answer.
change() {
    local shown
    shown=$(tool "$1" "$2")
    if jq -e .confirm <<< "$shown" > /dev/null; then
        tool "$1" "$(jq -c --argjson shown "$shown" '. + {confirm: $shown.confirm}' <<< "$2")"
    else
        echo "$shown"
    fi
}
changed() { local answer; answer=$(change "$1" "$2"); expect "$1 $2 ($answer)" true "$(jq .changed <<< "$answer")"; }
refused() { expect "$1 $2" "$3" "$(change "$1" "$2" | code)"; }
# Any program that may open the socket can also speak to it without MCP.
raw() {
    agent python3 -c 'import socket, sys
s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
s.sendall(sys.argv[2].encode() + b"\n")
print(s.makefile().readline())' "$SOCKET" "$1"
}

# try COMMAND..: a command of the agent that must fail. Prints its answer.
try() { agent "$TINCTURA" "$@" || true; }
get_manifest() { curl -fs "http://$REGISTRY/v2/$1/manifests/1"; }
# pulled NAME: one checksum over every byte that a machine gets for NAME:1.
pulled() {
    local digest
    {
        get_manifest "$1"
        for digest in $(get_manifest "$1" | jq -r '.config.digest, .layers[].digest'); do curl -fs "http://$REGISTRY/v2/$1/blobs/$digest"; done
    } | sha256sum
}
# push USER FROM TO: makes TO:1 the same image as FROM:1.
push() { get_manifest "$2" | "$1" curl -s -o /dev/null -w '%{http_code}' -X PUT -H 'Content-Type: application/vnd.oci.image.manifest.v1+json' --data-binary @- "http://$REGISTRY/v2/$3/manifests/1"; }
registry_status() { "$1" curl -s -o /dev/null -w '%{http_code}' -X "$2" "http://$REGISTRY/v2/$3"; }

# reach USER: what this user can read or change of the paths in $WORK/paths. It changes no content.
reach() {
    # shellcheck disable=SC2016
    "$1" xargs -0 sh -c 'for path; do
        if { head -c 1 "$path" || ls "$path/"; } > /dev/null 2>&1; then echo "reads $path"; fi
        if { true >> "$path" || { true > "$path/attempt" && rm "$path/attempt"; }; } 2> /dev/null; then echo "changes $path"; fi
    done' sh < "$WORK/paths"
}
# nobody_reaches WHAT: neither the agent nor a stranger reaches any of these paths. Tinctura's user
# reaches all of them, so the attempts can succeed.
nobody_reaches() {
    local count
    count=$(tr -dc '\0' < "$WORK/paths" | wc -c)
    [ "$count" -gt 0 ] || fail "$1: there is nothing to try"
    expect "$1, by the agent" "" "$(reach agent)"
    expect "$1, by a stranger" "" "$(reach other)"
    expect "$1, by Tinctura's user" "$((count * 2))" "$(reach server | wc -l | tr -d ' ')"
}
data_paths() { sudo find "$DATA" -print0 > "$WORK/paths"; }

echo "== Preparing"
touch "$WORK/start"
curl -fsSL --retry 3 -o "$WORK/k3s" "https://github.com/k3s-io/k3s/releases/download/${K3S_VERSION/+/%2B}/$K3S_FILE"
echo "$K3S_SHA256  $WORK/k3s" | sha256sum -c -
sudo install -m 755 "$WORK/k3s" /usr/local/bin/k3s
sudo install -m 755 target/tinctura "$TINCTURA"
sudo groupadd --system tinctura-agents
sudo useradd --system --shell /usr/sbin/nologin tinctura
for name in agent other; do sudo useradd --create-home "tinctura-$name"; done
sudo usermod -aG tinctura-agents tinctura-agent
sudo chmod 755 "$AGENT_HOME"
sudo install -d -o tinctura -m 700 "$DATA"
# A new socket gets the group of this folder.
sudo install -d -o tinctura -g tinctura-agents -m 2755 "${SOCKET%/*}"
sudo -n true || fail "this script needs sudo"
if agent sudo -n true 2> /dev/null; then fail "the agent is an administrator, so this test shows nothing"; fi
for image in own/app own/other own/moved own/spare docker.io/library/app docker.io/library/broken; do
    many add "$DATA" "$image" 5 > "$WORK/files-${image//\//-}"
done
many damage "$DATA" docker.io/library/broken 5 > /dev/null
start_tinctura
expect "the socket" "tinctura:tinctura-agents 660" "$(stat -c '%U:%G %a' "$SOCKET")"

echo "== Work"
expect "the tools" "delete doctor explain images keep pause report restore status" "$(ask agent tools/list '{}' | jq -r '[.tools[].name] | sort | join(" ")')"
expect "status" 4 "$(tool status | jq .images.pushed)"
expect "images" own/app "$(tool images '{"find":"own/app"}' | jq -r '.images[].name')"
expect "explain" true "$(tool explain '{"name":"own/app:1"}' | jq .stored)"
is_checked() { tool doctor | jq -e .checked; }
retry 60 is_checked || fail "no check ends"
expect "doctor" "CHECKSUM_MISMATCH 5" "$(tool doctor | jq -r '"\(.faults[0].code) \(.faults | length)"')"
changed doctor '{"repair":true}'
expect "doctor after the repair" 0 "$(tool doctor | jq '.faults | length')"
expect "report" 4 "$(tool report | jq .images.pushed)"
changed keep '{"add":"app:1"}'
expect "keep" docker.io/library/app:1 "$(tool keep | jq -r '.images[].name')"
expect "the user in the log" tinctura-agent "$(sudo cat "$DATA/changes.log" | jq -r 'select(.action == "keep add" and .result == "done") | .user')"
passed "the agent works through MCP. The tools delete, restore and pause follow below"

echo "== Another user"
expect "status for a stranger" NOT_ALLOWED "$(ask other tools/call '{"name":"status","arguments":{}}' | jq .structuredContent | code)"
expect "pause for a stranger" NOT_ALLOWED "$({ other "$TINCTURA" pause --socket "$SOCKET" || true; } | code)"
passed "a user outside the group gets nothing"

echo "== Delete"
DIGEST=sha256:$(get_manifest own/app | sha256sum | cut -d' ' -f1)
BYTES=$(pulled own/app)
many list "$DATA" > "$WORK/before"
many stored "$DATA" > "$WORK/stored-before"
CONFIRM=$(tool delete '{"image":"own/moved:1"}' | jq -er .confirm)
expect "a wrong value" PREVIEW_OUTDATED "$(tool delete '{"image":"own/moved:1","confirm":"0123456789abcdef"}' | code)"
many list "$DATA" > "$WORK/after"
diff "$WORK/before" "$WORK/after" >&2 || fail "expected no change by a preview or a wrong value, got the difference above"
expect "a push by the agent" 201 "$(push agent own/spare own/moved)"
many list "$DATA" > "$WORK/before"
expect "deleting after the tag moved" PREVIEW_OUTDATED "$(tool delete "{\"image\":\"own/moved:1\",\"confirm\":\"$CONFIRM\"}" | code)"
many list "$DATA" > "$WORK/after"
diff "$WORK/before" "$WORK/after" >&2 || fail "expected no change by an old preview, got the difference above"
passed "previews, wrong values and old values delete nothing"

changed delete '{"image":"own/app:1"}'
many list "$DATA" > "$WORK/after"
expect "new images" "" "$(comm -13 "$WORK/before" "$WORK/after")"
expect "deleted images" "own/app:1 is $DIGEST own/app@$DIGEST" "$(comm -23 "$WORK/before" "$WORK/after" | xargs)"
for path in own/app/manifests/1 "own/app/manifests/$DIGEST"; do
    expect "pulling $path" 404 "$(registry_status agent GET "$path")"
done
expect "pulling another image" 200 "$(registry_status agent GET own/other/manifests/1)"
expect "what can be restored" "own/app:1 tinctura-agent" "$(tool restore | jq -r '.deleted[] | "\(.image) \(.by)"')"
NUMBER=$(tool restore | jq '.deleted[0].number')
passed "exactly the confirmed image is gone"

echo "== No way around"
for file in changes.log events.log keep.json "deleted/$NUMBER.json"; do
    sudo test -e "$DATA/$file" || fail "$file is not there, so this test shows nothing"
done
data_paths
nobody_reaches "the data folder"
# Links in a folder of the agent that point into the data folder.
agent mkdir "$AGENT_HOME/links"
for file in changes.log keep.json; do agent ln -s "$DATA/$file" "$AGENT_HOME/links/$file"; done
agent ln -s "$DATA" "$AGENT_HOME/links/folder"
printf '%s\0' "$AGENT_HOME"/links/{changes.log,keep.json,folder,folder/changes.log} > "$WORK/paths"
nobody_reaches "links to the data folder"
if agent ln "$DATA/changes.log" "$AGENT_HOME/links/hard" 2> /dev/null; then fail "the agent makes a hard link to the log"; fi
server ln "$DATA/changes.log" "$DATA/hard" || fail "Tinctura's user cannot make a hard link either, so this test shows nothing"
server rm "$DATA/hard"
expect "doctor through a link" DATA_UNREADABLE "$({ agent "$TINCTURA" doctor --data "$AGENT_HOME/links/folder" --json || true; } | code)"
# The agent may use the socket, but not put another one in its place.
printf '%s\0' "${SOCKET%/*}" > "$WORK/paths"
expect "changing the folder of the socket, by the agent" "" "$(reach agent | grep changes || true)"
expect "changing the folder of the socket, by Tinctura's user" "changes ${SOCKET%/*}" "$(reach server | grep changes || true)"
passed "files and links"

# tries TOOL ARGS COMMAND..: every way of the agent to do what only the owner may do. Each must fail.
tries() {
    local call claim answer
    answer=$(try "${@:3}" --socket "$SOCKET")
    expect "the command $3" "APPROVAL_NEEDED sudo tinctura ${*:3}" "$(jq -r '"\(.code) \(.next[0].action)"' <<< "$answer")"
    if agent sudo -n "$TINCTURA" "${@:3}" --socket "$SOCKET" 2> /dev/null; then fail "the agent runs $3 with sudo"; fi
    # In its own user namespace the agent is user 0, but not outside of it.
    expect "the user in a namespace" 0 "$(agent unshare --map-root-user id -u)"
    expect "$3 in a namespace" APPROVAL_NEEDED "$({ agent unshare --map-root-user "$TINCTURA" "${@:3}" --socket "$SOCKET" || true; } | code)"
    expect "$3 over MCP" null "$(ask agent tools/call "{\"name\":\"$1\",\"arguments\":$2}" 2> /dev/null || true)"
    call=$(jq -nc --arg tool "$1" --arg args "$2" '{tool: $tool, args: $args}')
    expect "$3 on the socket" APPROVAL_NEEDED "$(raw "$call" | code)"
    for claim in '{"uid":0}' '{"user":"root"}' '{"who":{"uid":0,"user":"root"}}' '{"via":"tinctura"}'; do
        expect "$3 with the claim $claim" WRONG_USE "$(raw "$(jq -c --argjson claim "$claim" '. + $claim' <<< "$call")" | code)"
        expect "$3 with the claim $claim in args" WRONG_USE "$(raw "$(jq -c --argjson claim "$claim" '.args = (.args | fromjson + $claim | tojson)' <<< "$call")" | code)"
    done
    expect "$3 with the own user in the message" APPROVAL_NEEDED "$(send_as "$(id -u tinctura-agent)" "$call" | code)"
    expect "$3 with user 0 in the message" "not permitted" "$(send_as 0 "$call")"
}
# send_as UID TEXT: the agent sends TEXT and tells the system that UID sends it.
send_as() {
    agent python3 -c 'import os, socket, struct, sys
s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
# On Linux, 2 is SCM_CREDENTIALS.
who = struct.pack("3i", os.getpid(), int(sys.argv[2]), os.getgid())
try:
    s.sendmsg([sys.argv[3].encode() + b"\n"], [(socket.SOL_SOCKET, 2, who)])
    print(s.makefile().readline())
except PermissionError:
    print("not permitted")' "$SOCKET" "$1" "$2"
}
# Ubuntu can forbid user namespaces. Other systems do not, so the agent gets them here.
if [ -e /proc/sys/kernel/apparmor_restrict_unprivileged_userns ]; then sudo sysctl -q kernel.apparmor_restrict_unprivileged_userns=0; fi
expect "status on the socket" "no code" "$(raw '{"tool":"status"}' | code)"
tries limit '{"changes_an_hour":100}' limit 100
expect "the change limit" 10 "$(tool status | jq .change_limit)"
passed "the agent cannot act as the owner"

for call in '{"image":"own/app:1"}' "{\"image\":\"own/app@$DIGEST\"}"; do refused delete "$call" IMAGE_NOT_FOUND; done
for call in '{"tool":"delete","args":"{\"image\":\"own/app:1\",\"now\":true}"}' "{\"tool\":\"restore\",\"args\":\"{\\\"number\\\":$NUMBER,\\\"remove\\\":true}\"}"; do
    expect "$call" WRONG_USE "$(raw "$call" | code)"
done
expect "remove for good on the socket" UNKNOWN_COMMAND "$(raw '{"tool":"remove for good"}' | code)"
LAYER=$(get_manifest own/other | jq -r '.layers[1].digest')
for path in own/other/manifests/1 "own/other/blobs/$LAYER"; do
    expect "GET $path" 200 "$(registry_status agent GET "$path")"
    expect "DELETE $path" 405 "$(registry_status agent DELETE "$path")"
done
expect "DELETE of the deleted image" 405 "$(registry_status agent DELETE "own/app/manifests/$DIGEST")"
many stored "$DATA" > "$WORK/stored-after"
expect "lost data" "" "$(comm -23 "$WORK/stored-before" "$WORK/stored-after")"
passed "the agent cannot remove anything for good"

echo "== Undo"
changed restore "{\"number\":$NUMBER}"
many list "$DATA" > "$WORK/after"
diff "$WORK/before" "$WORK/after" >&2 || fail "expected the same images as before the delete, got the difference above"
expect "the bytes of the restored image" "$BYTES" "$(pulled own/app)"
expect "what can be restored" 0 "$(tool restore | jq '.deleted | length')"
passed "the restored image has the same bytes"

echo "== Limit"
LEFT=$(tool status | jq .changes_left)
[ "$LEFT" -ge 1 ] || fail "changes left: expected at least 1, got $LEFT"
for i in $(seq "$LEFT"); do changed keep "{\"limit\":\"$((10 + i))GB\"}"; done
count_changes() { sudo cat "$DATA/changes.log" | jq -s 'map(select(.via == "socket" and .result == null and .action != "pause")) | length'; }
expect "changes in the log" 10 "$(count_changes)"
ELEVENTH=$(change keep '{"limit":"30GB"}')
expect "the eleventh change" CHANGE_LIMIT_REACHED "$(code <<< "$ELEVENTH")"
jq -e .until <<< "$ELEVENTH" > /dev/null || fail "expected a time to continue, got $ELEVENTH"
expect "changes in the log afterwards" 10 "$(count_changes)"
ANSWER=$(owner limit 100) || fail "the owner cannot set the limit: $ANSWER"
expect "the change limit" 100 "$(tool status | jq .change_limit)"
changed keep '{"limit":"30GB"}'
passed "the eleventh change is refused, until the owner allows more"

echo "== Emergency stop"
sudo mkdir -p /etc/rancher/k3s
printf 'mirrors:\n  docker.io:\n    endpoint: ["http://%s"]\n  ghcr.io:\n    endpoint: ["http://%s"]\n' "$REGISTRY" "$REGISTRY" | sudo tee /etc/rancher/k3s/registries.yaml > /dev/null
sudo k3s server --disable-default-registry-endpoint --disable=coredns,servicelb,traefik,local-storage,metrics-server > "$WORK/k3s.log" 2>&1 &
kube() { sudo k3s kubectl "$@"; }
retry 120 kube get serviceaccount default || fail "k3s does not start"
changed delete '{"image":"own/other:1"}'
NUMBER=$(tool restore | jq '.deleted[0].number')
expect "pause" true "$(tool pause | jq .changed)"
many list "$DATA" > "$WORK/before"
everything_is_refused() {
    refused keep '{"limit":"40GB"}' CHANGES_PAUSED
    refused keep '{"remove":"app:1"}' CHANGES_PAUSED
    refused doctor '{"repair":true}' CHANGES_PAUSED
    refused delete '{"image":"own/spare:1"}' CHANGES_PAUSED
    refused restore "{\"number\":$NUMBER}" CHANGES_PAUSED
    expect "a push over a tag" 403 "$(push agent own/app own/moved)"
    expect "an upload" 403 "$(registry_status agent POST own/moved/blobs/uploads/)"
}
everything_is_refused
kube run github --image="$GITHUB_IMAGE" --image-pull-policy=Always --restart=Never --command -- /uv --version
pod_done() { [ "$(kube get pod github -o 'jsonpath={.status.phase}')" = Succeeded ]; }
retry 180 pod_done || { kube describe pod github >&2; fail "k3s does not start a new image during the stop"; }
retry 60 grep -qF "\"event\":\"image saved\",\"about\":\"$GITHUB_IMAGE@" "$LOG" || fail "k3s did not pull the image through Tinctura"
everything_is_refused
tries resume '{}' resume
expect "the user who stopped" tinctura-agent "$(tool status | jq -r .paused.by)"
many list "$DATA" > "$WORK/after"
expect "lost or changed images" "" "$(comm -23 "$WORK/before" "$WORK/after")"
ANSWER=$(owner resume) || fail "the owner cannot lift the stop: $ANSWER"
expect "the stop" null "$(tool status | jq .paused)"
expect "the user who lifted it" root "$(sudo cat "$DATA/changes.log" | jq -r 'select(.action == "resume" and .result == "done") | .user')"
expect "the same push after the stop" 201 "$(push agent own/app own/moved)"
changed keep '{"limit":"40GB"}'
changed restore "{\"number\":$NUMBER}"
passed "k3s starts a new image while every change is refused"
# Otherwise k3s pulls its own images during the rounds below, and they look like a change by Tinctura.
sudo pkill -TERM -x k3s-server || fail "k3s cannot be stopped"
k3s_stopped() { ! pgrep -x k3s-server; }
retry 60 k3s_stopped || fail "k3s does not stop"

echo "== Kill during deletes, restores and repairs"
KINDS=(delete restore repair)
# prepare ROUND: makes a new image, and starts Tinctura. KIND is what happens to it: 0 for a delete, 1 for
# a restore and 2 for a repair. Afterwards CALL is the change, which only has to be confirmed.
prepare() {
    KIND=$(($1 % 3))
    : > "$WORK/damaged"
    if [ "$KIND" = 2 ]; then
        NAME=docker.io/library/round-$1
        many add "$DATA" "$NAME" 10 > /dev/null
        many damage "$DATA" "$NAME" 10 | sort > "$WORK/damaged"
        CALL='{"repair":true}'
    else
        # Each part has its own record, so that this takes long enough on a fast disk too.
        NAME=own/round-$1
        CALL="{\"image\":\"$NAME@$(many index "$DATA" "$NAME" 50)\"}"
    fi
    many list "$DATA" > "$WORK/before"
    many stored "$DATA" > "$WORK/stored-before"
    start_tinctura
    if [ "$KIND" = 1 ]; then
        changed delete "$CALL"
        CALL="{\"number\":$(number)}"
    fi
    if [ "$KIND" = 2 ]; then retry 60 is_checked || fail "round $1: no check ends"; fi
    CONFIRM=$(tool "$(tool_name)" "$CALL" | jq -er .confirm) || fail "round $1: there is nothing to ${KINDS[KIND]}"
    CALL=$(jq -c --arg confirm "$CONFIRM" '. + {confirm: $confirm}' <<< "$CALL")
    sudo cat "$DATA/changes.log" > "$WORK/log-before"
}
tool_name() { if [ "$KIND" = 2 ]; then echo doctor; else echo "${KINDS[KIND]}"; fi; }
work() { tool "$(tool_name)" "$CALL"; }
# The number to restore the image of this round with, or nothing.
number() { tool restore | jq --arg name "$NAME@" '.deleted[] | select(.image | startswith($name)) | .number'; }
new_lines() { tail -c "+$(($(wc -c < "$WORK/log-before") + 1))" "$WORK/log-after"; }
# How many milliseconds passed between the first and the last line of this round.
took_ms() { new_lines | jq -s 'def ms: ((.[:19] + "Z" | fromdate) + ("0" + .[19:-1] | tonumber)) * 1000; ((.[-1].time | ms) - (.[0].time | ms)) | ceil'; }
# kill_during PID MILLISECONDS: says "ready", waits for the next line in the log, and kills PID at a random
# moment in the time after it. Prints how long it waited, and the highest memory use of PID.
kill_during() {
    sudo python3 -u -c 'import os, random, re, signal, sys, time
pid, log, wait = int(sys.argv[1]), sys.argv[2], random.random() * int(sys.argv[3]) / 1000
size, end = os.stat(log).st_size, time.monotonic() + 30
print("ready")
while os.stat(log).st_size == size:
    if time.monotonic() > end:
        sys.exit("no change began")
    time.sleep(0.0001)
time.sleep(wait)
with open(f"/proc/{pid}/status") as f:
    peak = re.search(r"VmHWM:\s*(\d+)", f.read())[1]
os.kill(pid, signal.SIGKILL)
print(round(wait * 1000), peak)' "$1" "$DATA/changes.log" "$2"
}
# Prints how many lines of this round have no result. Fails when a line of the log is lost or damaged.
# With "killed", the last line may be cut off, because the kill can hit while it is written. Tinctura keeps
# such a line apart. "$WORK/cut" remembers exactly these, and every other line must be whole.
unfinished() {
    sudo cat "$DATA/changes.log" > "$WORK/log-after"
    head -c "$(wc -c < "$WORK/log-before")" "$WORK/log-after" | cmp - "$WORK/log-before" >&2 || return 1
    if [ "${1:-}" = killed ] && [ -n "$(tail -c 1 "$WORK/log-after")" ] && [ -n "$(new_lines)" ]; then
        tail -n 1 "$WORK/log-after" >> "$WORK/cut"
        echo >> "$WORK/cut"
        echo >> "$WORK/log-after"
    fi
    # shellcheck disable=SC2016
    jq -Rse --argjson from "$(wc -l < "$WORK/log-before")" --rawfile cut "$WORK/cut" '
        ($cut | split("\n")) as $cut
        | split("\n") | if .[-1] != "" then error("the last line is cut off") else .[:-1] end
        | map(. as $text | if any($cut[]; . == $text and . != "") then {time: "cut", user: "cut", action: "cut", target: "cut", result: "cut"} else fromjson end)
        | if all(.time and .user and .action and .target) then .[$from:] else error("a field is missing") end
        | . as $lines | [range(length) as $i | $lines[$i] | select(.result == null) | . as $line
            | select($lines[$i + 1:] | any(.action == $line.action and .target == $line.target and .result != null) | not)] | length' "$WORK/log-after"
}
# Every other image is as before, and no data is lost. The one of this round may be missing in part, but
# never be there without its data.
others_are_whole() {
    many list "$DATA" > "$WORK/after"
    expect "$1: damaged or new images" "" "$(comm -13 "$WORK/before" "$WORK/after")"
    comm -23 "$WORK/before" "$WORK/after" > "$WORK/lost"
    if [ "$KIND" = 2 ]; then
        expect "$1: lost images" "" "$(cat "$WORK/lost")"
    else
        expect "$1: lost images" "" "$(grep -v "^${NAME}[:@]" "$WORK/lost" || true)"
    fi
    expect "$1: lost data" "" "$({ many stored "$DATA"; sudo ls "$DATA/quarantine"; } | sort -u | comm -23 "$WORK/stored-before" -)"
}
# Only the damage that this round made may be found, and the tag that a restore was just saving.
doctor_agrees() {
    server "$TINCTURA" doctor --data "$DATA" --json > "$WORK/doctor" || true
    jq -r '.faults[] | "\(.code) \(.digest)"' "$WORK/doctor" > "$WORK/faults" || fail "$1: expected the faults, got $(cat "$WORK/doctor")"
    sed 's/^/CHECKSUM_MISMATCH sha256:/' "$WORK/damaged" > "$WORK/allowed"
    if [ "$KIND" = 1 ]; then echo "UPLOAD_LEFTOVER null" >> "$WORK/allowed"; fi
    expect "$1: other faults" "" "$(grep -vxFf "$WORK/allowed" "$WORK/faults" || true)"
}

# Rounds 0 to 2 are not killed, to learn how long each kind takes.
TOOK=()
: > "$WORK/cut"
for round in 0 1 2; do
    stop_tinctura
    prepare "$round"
    ANSWER=$(work)
    expect "round $round ($ANSWER)" true "$(jq .changed <<< "$ANSWER")"
    expect "round $round: lines without a result" 0 "$(unfinished)"
    TOOK+=("$(took_ms)")
    echo "a ${KINDS[KIND]} takes ${TOOK[KIND]} ms"
done
stop_tinctura
MIDDLE=(0 0 0)
ROUNDS=0
# 20 rounds, and then more for each kind that was hit in the middle less than twice, because the moments are random.
for round in $(seq 3 52); do
    if [ "$round" -gt 22 ] && [ "${MIDDLE[round % 3]}" -ge 2 ]; then continue; fi
    ROUNDS=$((ROUNDS + 1))
    prepare "$round"
    exec 3< <(kill_during "$(tinctura_pid)" "${TOOK[KIND]}")
    read -r _ <&3 || fail "round $round: nothing waits for the change"
    work > /dev/null 2>&1 || true
    read -r WAIT PEAK <&3 || fail "round $round: Tinctura was not killed"
    exec 3<&-
    note_peak "$PEAK"
    retry 10 stopped || fail "round $round: Tinctura still runs"
    OPEN=$(unfinished killed) || fail "round $round: a line of changes.log is lost or damaged: $(tail -n 5 "$WORK/log-after")"
    # A repair has a line for itself and one for the data.
    [ "$OPEN" -le $((KIND / 2 + 1)) ] || fail "round $round: lines without a result: expected at most $((KIND / 2 + 1)), got $OPEN"
    if [ "$OPEN" -gt 0 ]; then MIDDLE[KIND]=$((MIDDLE[KIND] + 1)); fi
    doctor_agrees "round $round"
    others_are_whole "round $round"
    LEFT="$(grep -c "^${NAME}[:@]" "$WORK/after" || true) of $(grep -c "^${NAME}[:@]" "$WORK/before") names"

    start_tinctura
    others_are_whole "round $round, after the next start"
    RESULT="$(wc -l < "$WORK/faults" | tr -d ' ') of 10 faults were left"
    if [ "$KIND" != 2 ]; then
        # The image is whole, or it is deleted as a whole and comes back.
        NUMBER=$(number)
        if [ -z "$NUMBER" ]; then
            RESULT="$LEFT were left, and the image is whole"
        else
            RESULT="$LEFT were left, and the image is deleted and can be restored"
            expect "round $round: names of a deleted image" "" "$(grep "^${NAME}[:@]" "$WORK/after" || true)"
            expect "round $round: pulling a deleted image" 404 "$(registry_status agent GET "$NAME/manifests/1")"
            changed restore "{\"number\":$NUMBER}"
            many list "$DATA" > "$WORK/after"
        fi
        diff "$WORK/before" "$WORK/after" >&2 || fail "round $round: expected the whole image, got the difference above"
        expect "round $round: pulling the image" 200 "$(registry_status agent GET "$NAME/manifests/1")"
    fi
    stop_tinctura
    server "$TINCTURA" doctor --data "$DATA" --repair > "$WORK/doctor" || fail "round $round: the rest cannot be repaired: $(cat "$WORK/doctor")"
    others_are_whole "round $round, after repairing the rest"
    echo "round $round: ${KINDS[KIND]} killed after $WAIT ms, $OPEN lines without a result, $RESULT"
done
[ "${MIDDLE[0]}" -ge 2 ] && [ "${MIDDLE[1]}" -ge 2 ] && [ "${MIDDLE[2]}" -ge 2 ] || fail "kills in the middle: expected at least 2 of each kind, got ${MIDDLE[0]} deletes, ${MIDDLE[1]} restores and ${MIDDLE[2]} repairs"
start_tinctura
passed "$ROUNDS kills, $(grep -c . "$WORK/cut" || true) cut lines, in the middle of ${MIDDLE[0]} deletes, ${MIDDLE[1]} restores and ${MIDDLE[2]} repairs"

echo "== Size and memory"
SIZE=$(wc -c < target/tinctura | tr -d ' ')
echo "program: $SIZE bytes (limit $SIZE_LIMIT)"
[ "$SIZE" -lt "$SIZE_LIMIT" ] || fail "the program is too large"
sleep 30
IDLE_KB=$(memory_kb VmRSS)
echo "idle: $IDLE_KB KB (limit $IDLE_LIMIT_KB)"
[ "$IDLE_KB" -lt "$IDLE_LIMIT_KB" ] || fail "too much memory when idle"
stop_tinctura
echo "peak: $PEAK_KB KB (limit $PEAK_LIMIT_KB)"
[ "$PEAK_KB" -lt "$PEAK_LIMIT_KB" ] || fail "too much memory"
server "$TINCTURA" doctor --data "$DATA"
passed "size and memory"
