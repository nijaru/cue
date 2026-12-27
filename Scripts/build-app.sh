#!/bin/sh
set -eu
set -o pipefail
cd "$(dirname "$0")/.."

step() { echo "==> $1"; }
die() { echo "build-app: $*" >&2; exit 1; }

configuration=${CUE_BUILD_CONFIG:-debug}
mode=build
[ -n "${CUE_PACKAGE_DIR:-}" ] && mode=package
if [ -n "${CUE_PACKAGE_DIR:-}" ] && [ -e "$CUE_PACKAGE_DIR/Cue.app" ]; then
    echo 'Stage into an empty directory, not an installed app.' >&2
    exit 1
fi

sh Scripts/preflight.sh "$mode"

step "resolve dependencies"
swift package resolve

# The bin path is deterministic for a configuration; resolve it once.
bin=$(swift build -c "$configuration" --show-bin-path)

step "build CueApp ($configuration)"
# SwiftPM can stamp the deployment target as the SDK, enabling legacy UI.
swift build -c "$configuration" --product CueApp \
    -Xlinker -platform_version -Xlinker macos \
    -Xlinker 15.0 -Xlinker "$(xcrun --show-sdk-version)" \
    -Xlinker -rpath -Xlinker '@executable_path/../Frameworks'

[ -f Resources/AppIcon.icns ] || die 'Resources/AppIcon.icns missing; restore it from git or regenerate it with: swift Scripts/generate-icon.swift'

# Leave the running bundle intact if signing is cancelled or times out.
stage=$(mktemp -d .build/packaging.XXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/Cue.app"

step "package $app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$bin/CueApp" "$app/Contents/MacOS/Cue"
# A packaged app must resolve its engine from the bundle, not SwiftPM's build tree.
delete_package_rpath() {
    otool -l "$1" | awk '/cmd LC_RPATH/ { getline; getline; if ($1 == "path") { sub(/^ *path /, ""); sub(/ \(offset .*/, ""); print } }' | while read -r path; do
        case "$path" in
            /*/PackageFrameworks) install_name_tool -delete_rpath "$path" "$1" ;;
        esac
    done
    if otool -l "$1" | grep -q 'PackageFrameworks'; then
        die "PackageFrameworks rpath remains in $1 after cleanup."
    fi
}
delete_package_rpath "$app/Contents/MacOS/Cue"
for framework in CTranscribe llama Sparkle; do
    [ -d "$bin/$framework.framework" ] || die "$bin/$framework.framework missing after build; run swift package resolve and rebuild."
    ditto "$bin/$framework.framework" "$app/Contents/Frameworks/$framework.framework"
done
# Thin the re-signed engines to the host architecture. The xcframeworks ship
# universal slices, but this distribution is Apple Silicon only; Sparkle is
# left untouched so its vendor signature survives.
if [ "$(uname -m)" = arm64 ]; then
    for framework in CTranscribe llama; do
        binary="$app/Contents/Frameworks/$framework.framework/Versions/A/$framework"
        tmp="$stage/$framework-arm64"
        lipo -thin arm64 -output "$tmp" "$binary" || die "lipo -thin arm64 failed for $framework."
        mv "$tmp" "$binary"
    done
fi
cp Resources/Info.plist "$app/Contents/Info.plist"
if plutil -extract SUFeedURL raw "$app/Contents/Info.plist" >/dev/null 2>&1; then
    echo 'Source builds must not include an update feed.' >&2
    exit 1
fi
cp Resources/AppIcon.icns Resources/Signal.svg Resources/silero-vad-v6.2-F32.gguf "$app/Contents/Resources/"
licenses="$app/Contents/Resources/Licenses"
mkdir -p "$licenses/transcribe.cpp"
cp LICENSE Resources/llama-LICENSE Resources/silero-vad-LICENSE "$licenses/"
[ -f .build/checkouts/FloatingPermissions/LICENSE ] || die '.build/checkouts/FloatingPermissions/LICENSE missing; run swift package resolve first.'
cp .build/checkouts/FloatingPermissions/LICENSE "$licenses/FloatingPermissions-LICENSE"
sparkle_license=$(find .build/artifacts -path '*/Sparkle/LICENSE' -type f | sort)
[ "$(printf '%s\n' "$sparkle_license" | grep -c .)" = 1 ] || die "expected exactly one Sparkle license under .build/artifacts, found: $sparkle_license"
cp "$sparkle_license" "$licenses/Sparkle-LICENSE"
transcribe_licenses=$(find .build/artifacts -path '*/CTranscribe/TranscribeCpp.xcframework/LICENSE*' -type f | sort)
[ -n "$transcribe_licenses" ] || die 'no TranscribeCpp licenses found under .build/artifacts; run swift package resolve first.'
printf '%s\n' "$transcribe_licenses" | while IFS= read -r license; do
    cp "$license" "$licenses/transcribe.cpp/"
done

identity=${CUE_SIGN_IDENTITY:-}
if [ -z "$identity" ]; then
    if security find-identity -p codesigning | grep -Fq '"Cue Local Development"'; then
        identity='Cue Local Development'
    else
        identity=-
        echo 'build-app: no "Cue Local Development" identity found; signing ad hoc.' >&2
        echo '  macOS permissions may reset between builds. Set CUE_SIGN_IDENTITY to a stable identity.' >&2
    fi
fi
step "sign ($identity)"
for framework in "$app"/Contents/Frameworks/CTranscribe.framework "$app"/Contents/Frameworks/llama.framework; do
    codesign --force --sign "$identity" "$framework"
done
# Staged installs include the CLI. Only package.sh enables the release feed.
if [ -n "${CUE_PACKAGE_DIR:-}" ]; then
    step "build cue CLI ($configuration)"
    swift build -c "$configuration" --product cue -Xlinker -rpath -Xlinker '@executable_path/../Frameworks'
    mkdir -p "$app/Contents/Helpers"
    [ -f .build/checkouts/swift-argument-parser/LICENSE.txt ] || die '.build/checkouts/swift-argument-parser/LICENSE.txt missing; run swift package resolve first.'
    cp .build/checkouts/swift-argument-parser/LICENSE.txt "$app/Contents/Resources/Licenses/swift-argument-parser-LICENSE"
    cli="$app/Contents/Helpers/cue"
    cp "$bin/cue" "$cli"
    delete_package_rpath "$cli"
    # Strip SwiftPM's local debug paths before signing the final executables.
    if [ "$configuration" = release ]; then strip -S "$app/Contents/MacOS/Cue" "$cli"; fi
    codesign --force --sign "$identity" "$cli"
fi
codesign --force --sign "$identity" "$app"
codesign --verify --deep --strict "$app"

# Release packaging must never replace the installed development build.
if [ -n "${CUE_PACKAGE_DIR:-}" ]; then
    mv "$app" "$CUE_PACKAGE_DIR/Cue.app"
    exit 0
fi

# Swap the staged bundle into .build/Cue.app, keeping the previous bundle
# until the new one verifies, so a failure restores the old app.
target=.build/Cue.app
previous=.build/Cue.app.previous
if [ -e "$previous" ]; then
    if [ ! -e "$target" ]; then
        mv "$previous" "$target"
    elif codesign --verify --deep --strict "$target"; then
        rm -rf "$previous"
    else
        die "Interrupted swap: check $target and $previous before rebuilding."
    fi
fi
if [ -e "$target" ]; then
    mv "$target" "$previous"
fi
if ! mv "$app" "$target" || ! codesign --verify --deep --strict "$target"; then
    if [ -e "$target" ]; then mv "$target" "$stage/failed-Cue.app"; fi
    if [ -e "$previous" ]; then
        mv "$previous" "$target"
        die "Failed to install $target; previous bundle restored."
    fi
    die "Failed to install $target."
fi
rm -rf "$previous"
step "installed $target"
