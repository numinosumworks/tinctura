#!/bin/sh
# Runs every check and stops at the first failure.
set -eu
cd "$(dirname "$0")/.."

# Downloads the packages when this computer does not have them yet. That must not change package.lock.
blood pkg fetch
git diff --exit-code package.lock
blood check
blood lint
blood test
blood build tinctura.main -o target/tinctura
tools/check-errors.sh
tools/release-test.sh
tools/skill-test.sh
