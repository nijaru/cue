#!/bin/sh
# Verify a clean, committed checkout builds and packages.
# Clones HEAD into a temp directory (never touches this checkout's .build)
# and runs Scripts/package.sh there. Aborts on a dirty working tree, since
# a clone would not contain uncommitted changes.
set -eu
cd "$(dirname "$0")/.."

if [ -n "$(git status --porcelain)" ]; then
    echo 'verify-clean-build: working tree is dirty; commit first so the clone matches what you are testing.' >&2
    exit 1
fi

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
git clone --quiet --no-local "$PWD" "$stage/cue"
cd "$stage/cue"
sh Scripts/package.sh
archive=$(ls .build/dist/Cue-*-macos-arm64.zip)
echo "verify-clean-build: OK ($archive)"
