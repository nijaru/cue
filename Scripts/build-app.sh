#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

configuration=${CUE_BUILD_CONFIG:-debug}
# SwiftPM can stamp the deployment target as the SDK, enabling legacy UI.
swift build -c "$configuration" --product CueApp \
    -Xlinker -platform_version -Xlinker macos \
    -Xlinker 15.0 -Xlinker "$(xcrun --show-sdk-version)" \
    -Xlinker -rpath -Xlinker '@executable_path/../Frameworks'

if [ ! -f Resources/AppIcon.icns ]; then
    swift Scripts/generate-icon.swift
fi

# Leave the running bundle intact if signing is cancelled or times out.
stage=$(mktemp -d .build/packaging.XXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/Cue.app"
bin=$(swift build -c "$configuration" --show-bin-path)
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$bin/CueApp" "$app/Contents/MacOS/Cue"
# A packaged app must resolve its engine from the bundle, not SwiftPM's build tree.
otool -l "$bin/CueApp" | awk '/cmd LC_RPATH/ { getline; getline; sub(/^ *path /, ""); sub(/ \(offset .*/, ""); print }' | while read -r path; do
    case "$path" in
        /*/PackageFrameworks) install_name_tool -delete_rpath "$path" "$app/Contents/MacOS/Cue" ;;
    esac
done
for framework in CTranscribe llama; do
    ditto "$bin/$framework.framework" "$app/Contents/Frameworks/$framework.framework"
done
# Preserve Sparkle's vendor signatures, including its nested helpers.
ditto "$bin/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns Resources/Signal.svg "$app/Contents/Resources/"
licenses="$app/Contents/Resources/Licenses"
mkdir -p "$licenses/transcribe.cpp"
cp LICENSE Resources/llama-LICENSE "$licenses/"
cp .build/checkouts/FloatingPermissions/LICENSE "$licenses/FloatingPermissions-LICENSE"
cp .build/artifacts/*/Sparkle/LICENSE "$licenses/Sparkle-LICENSE"
cp .build/artifacts/*/CTranscribe/TranscribeCpp.xcframework/LICENSE* "$licenses/transcribe.cpp/"

identity=${CUE_SIGN_IDENTITY:-}
if [ -z "$identity" ]; then
    if security find-identity -p codesigning | grep -Fq '"Cue Local Development"'; then
        identity='Cue Local Development'
    else
        identity=-
    fi
fi
for framework in "$app"/Contents/Frameworks/CTranscribe.framework "$app"/Contents/Frameworks/llama.framework; do
    codesign --force --sign "$identity" "$framework"
done
codesign --force --sign "$identity" "$app"
codesign --verify --deep --strict "$app"

# Release packaging must never replace the installed development build.
if [ -n "${CUE_PACKAGE_DIR:-}" ]; then
    mv "$app" "$CUE_PACKAGE_DIR/Cue.app"
    exit 0
fi

# Replace individual files rather than moving an open app or rewriting mapped pages.
for file in Frameworks Resources/Licenses Info.plist Resources/AppIcon.icns Resources/Signal.svg _CodeSignature/CodeResources MacOS/Cue; do
    target=".build/Cue.app/Contents/$file"
    mkdir -p "$(dirname "$target")"
    if [ -d "$target" ]; then mv "$target" "$stage/previous-${file##*/}"; fi
    mv -f "$app/Contents/$file" "$target"
done
codesign --verify --deep --strict .build/Cue.app
# In-place replacements leave the bundle timestamp stale for macOS icon services.
touch .build/Cue.app
