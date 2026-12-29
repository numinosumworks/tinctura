#!/bin/sh
# Fails when the code uses an error code that docs/errors.md does not explain, or the other way round.
set -eu
cd "$(dirname "$0")/.."
codes='[A-Z]{3,}(_[A-Z]+)+'
used=$({ find src -name '*.blood' ! -name '*_tests.blood' -exec grep -hoE "\"$codes\"" {} + | tr -d '"'; grep -oE "stop $codes" install.sh | cut -d ' ' -f 2; } | sort -u)
explained=$(grep -oE "\`$codes\`" docs/errors.md | tr -d '`' | sort -u)
[ -n "$used" ]
if [ "$used" != "$explained" ]; then
    echo "docs/errors.md and the code differ:" >&2
    printf '%s\n' "$used" "$explained" | sort | uniq -u >&2
    exit 1
fi
echo "ok: every error code is explained"
