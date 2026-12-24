#!/bin/sh
# Preflight checks for Cue build, test, and release scripts.
# Usage: sh Scripts/preflight.sh build|test|package|sign
set -eu
cd "$(dirname "$0")/.."

mode=${1:-build}
case "$mode" in
    build|test|package|sign) ;;
    *) echo "preflight: unknown mode: $mode (expected build|test|package|sign)" >&2; exit 2 ;;
esac

fail() {
    echo "preflight: $*" >&2
    exit 1
}

# Parse a dotted version (e.g. 6.4.4 or 26.7.5) into major and minor.
major_minor() {
    printf '%s' "$1" | awk -F. '{ print $1, $2 }'
}
at_least() {
    # $1 = required major, $2 = required minor, $3 = actual version string
    req_major=$1; req_minor=$2
    set -- $(major_minor "$3")
    if [ "$1" -gt "$req_major" ]; then return 0; fi
    if [ "$1" -eq "$req_major" ] && [ "$2" -ge "$req_minor" ]; then return 0; fi
    return 1
}

echo "==> preflight ($mode)"
echo "    $(uname -srm)"

# macOS 15 or later (Package.swift platforms, LSMinimumSystemVersion).
macos_version=$(sw_vers -productVersion 2>/dev/null) || fail "sw_vers not available; Cue requires macOS."
at_least 15 0 "$macos_version" || fail "macOS $macos_version found; Cue requires macOS 15 or later."
echo "    macOS $macos_version"

# Apple Silicon is required only for package.sh; the binary targets are universal.
if [ "$mode" = package ] && [ "$(uname -m)" != arm64 ]; then
    fail "package.sh requires Apple Silicon (arm64); found $(uname -m)."
fi
if [ "$(uname -m)" != arm64 ]; then
    echo "    warning: non-arm64 host; app builds are universal, but release packaging is Apple Silicon only." >&2
fi

# Swift 6.3 or later (FloatingPermissions declares swift-tools-version 6.3).
swift_version=$(swift --version 2>/dev/null | head -n 1 | sed -E 's/.*version ([0-9]+\.[0-9]+).*/\1/') \
    || fail "swift not available; install Xcode 26 or later or a standalone Swift 6.3+ toolchain."
[ -n "$swift_version" ] || fail "could not parse swift --version output."
at_least 6 3 "$swift_version" || fail "Swift $swift_version found; Cue requires Swift 6.3 or later (install Xcode 26 or later, or a standalone Swift 6.3+ toolchain)."
echo "    Swift $swift_version"

developer_dir=$(xcode-select -p 2>/dev/null) || fail "xcode-select failed; install the Command Line Tools or Xcode."
echo "    developer directory: $developer_dir"
case "$developer_dir" in
    *CommandLineTools*)
        if [ "$mode" = test ]; then
            echo "    warning: CLT-only installation. Swift Testing may fail intermittently on clean runs" >&2
            echo "      (swiftlang/swift-build#1870). Retry once, or install full Xcode or a standalone Swift toolchain for tests." >&2
        fi
        ;;
esac

sdk_version=$(xcrun --show-sdk-version 2>/dev/null) || fail "xcrun --show-sdk-version failed; install the Command Line Tools or Xcode."
echo "    SDK $sdk_version"

for tool in ditto codesign otool install_name_tool plutil security; do
    command -v "$tool" >/dev/null 2>&1 || fail "$tool not available; install the Command Line Tools or Xcode."
done

case "$mode" in
    package|sign)
        command -v python3 >/dev/null 2>&1 || fail "python3 not available (needed by Scripts/version.py)."
        command -v shasum >/dev/null 2>&1 || fail "shasum not available (needed by package.sh / sign-updates.sh)."
        ;;
    sign)
        command -v xmllint >/dev/null 2>&1 || fail "xmllint not available (needed by sign-updates.sh)."
        command -v unzip >/dev/null 2>&1 || fail "unzip not available (needed by sign-updates.sh)."
        ;;
esac

echo "preflight: OK"
