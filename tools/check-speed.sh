#!/bin/bash
# Pulls 100 small images, first alone and then while Tinctura checks its stored data. Fails when the
# check makes pulling more than twice as slow, or on Linux when Tinctura uses 64 MB of memory or more.
# Needs target/tinctura and 2 GB of free disk space.
set -euo pipefail
cd "$(dirname "$0")/.."

PORT=${1:-5055}
WORK=$(mktemp -d /tmp/tinctura-speed.XXXXXX)
DATA=$WORK/data
SERVER=
stop() {
    if [ -n "$SERVER" ]; then kill "$SERVER" 2> /dev/null || true; wait "$SERVER" || true; fi
    rm -rf "$WORK"
}
trap stop EXIT
fail() { echo "FAILED: $1" >&2; tail -n 20 "$WORK/log" >&2 || true; exit 1; }

mkdir "$DATA"
python3 tools/many-images.py make "$DATA" 100
echo '{"limit":10000000000,"images":[]}' > "$DATA/keep.json"
# At 50 MB a second, the check needs 40 seconds for this.
head -c 2000000000 /dev/urandom > "$WORK/big"
NAME=$(python3 -c 'import hashlib, sys; print(hashlib.file_digest(open(sys.argv[1], "rb"), "sha256").hexdigest())' "$WORK/big")
mkdir -p "$DATA/blobs/sha256/${NAME:0:2}"
mv "$WORK/big" "$DATA/blobs/sha256/${NAME:0:2}/$NAME"

target/tinctura serve --data "$DATA" --listen "127.0.0.1:$PORT" > "$WORK/log" 2>&1 &
SERVER=$!
for _ in $(seq 50); do curl -fs "http://127.0.0.1:$PORT/v2/" > /dev/null && break; sleep 0.2; done
pull_all() { python3 tools/many-images.py pull "$DATA" "$PORT" 5; }
# Starts a check when none is running, and tells whether none has ended yet.
no_result() { { target/tinctura doctor --socket "$DATA/tinctura.sock" --json || true; } | grep -qF '"checking":true,"faults":[]'; }

pull_all > /dev/null
ALONE=$(pull_all)
no_result || fail "a check ended before the test started one"
sleep 2
DURING=$(pull_all)
no_result || fail "the check ended too early, so this test shows nothing"
echo "100 images, 5 times: $ALONE ms alone, $DURING ms during a check"
[ "$DURING" -le $((ALONE * 2)) ] || fail "the check makes pulling too slow"
if [ -r "/proc/$SERVER/status" ]; then
    PEAK_KB=$(awk '$1 == "VmHWM:" { print $2 }' "/proc/$SERVER/status")
    echo "peak memory: $PEAK_KB kB"
    [ "$PEAK_KB" -lt 65536 ] || fail "Tinctura uses 64 MB of memory or more"
else
    echo "peak memory: not measured, because this is not Linux"
fi
echo "ok: the daily check is quiet"
