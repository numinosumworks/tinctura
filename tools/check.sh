#!/bin/sh
# Runs every check and stops at the first failure.
set -eu
cd "$(dirname "$0")/.."

blood check
blood lint
blood test
blood build tinctura.main -o target/tinctura
