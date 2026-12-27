#!/bin/sh
# Runs every check and stops at the first failure.
set -eu
cd "$(dirname "$0")/.."

# Downloads the packages in package.lock when this computer does not have them yet.
blood pkg fetch --frozen
blood check
blood lint
blood test
blood build tinctura.main -o target/tinctura
