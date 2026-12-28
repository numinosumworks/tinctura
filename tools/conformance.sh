#!/bin/bash
# Runs the official registry tests, version 1.1.1, against target/tinctura.
# They need git, Go and Python 3, and are not a part of Tinctura.
set -euo pipefail
cd "$(dirname "$0")/.."

COMMIT=a139cc423184af6078077b9b7ee336eddbd03f8f
PORT=${PORT:-5000}
WORK=$(mktemp -d)
SERVER=
stop() {
    if [ -n "$SERVER" ]; then kill -TERM "$SERVER" 2> /dev/null || true; wait "$SERVER" || true; fi
    echo "The results are in $WORK"
}
trap stop EXIT

git init -q "$WORK/spec"
git -C "$WORK/spec" fetch -q --depth 1 https://github.com/opencontainers/distribution-spec "$COMMIT"
git -C "$WORK/spec" checkout -q FETCH_HEAD
# Go compares every package with the checksums in the tests' own go.sum.
(cd "$WORK/spec/conformance" && GOTOOLCHAIN=local GOFLAGS=-mod=readonly go test -p 2 -c -o "$WORK/conformance.test")

target/tinctura serve --data "$WORK/data" --listen "127.0.0.1:$PORT" > "$WORK/log" 2>&1 &
SERVER=$!
for _ in $(seq 50); do curl -fs "http://127.0.0.1:$PORT/v2/" > /dev/null && break; sleep 0.1; done

mkdir "$WORK/report"
status=0
(cd "$WORK/spec/conformance" && env OCI_ROOT_URL="http://127.0.0.1:$PORT" \
    OCI_NAMESPACE=own/test/one OCI_CROSSMOUNT_NAMESPACE=own/test/two \
    OCI_TEST_PULL=1 OCI_TEST_PUSH=1 OCI_TEST_CONTENT_DISCOVERY=1 OCI_AUTOMATIC_CROSSMOUNT=0 \
    OCI_REPORT_DIR="$WORK/report" "$WORK/conformance.test") > "$WORK/output" 2>&1 || status=$?
if [ "$status" -ne 0 ]; then tail -n 80 "$WORK/output"; cat "$WORK/log"; fi

python3 -I tools/conformance-result.py "$WORK/report/junit.xml"
target/tinctura doctor --data "$WORK/data"
exit "$status"
