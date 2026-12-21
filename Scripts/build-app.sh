#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

configuration=${CUE_BUILD_CONFIG:-debug}
# SwiftPM can stamp the deployment target as the SDK, enabling legacy UI.
swift build -c "$configuration" --product CueApp \
    -Xlinker -platform_version -Xlinker macos \
    -Xlinker 15.0 -Xlinker "$(xcrun --show-sdk-version)"

if [ ! -f Resources/AppIcon.icns ]; then
    swift Scripts/generate-icon.swift
fi

# Leave the running bundle intact if signing is cancelled or times out.
stage=$(mktemp -d .build/packaging.XXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/Cue.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c "$configuration" --show-bin-path)/CueApp" "$app/Contents/MacOS/Cue"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"

identity=${CUE_SIGN_IDENTITY:-}
if [ -z "$identity" ]; then
    if security find-identity -p codesigning | grep -Fq '"Cue Local Development"'; then
        identity='Cue Local Development'
    else
        identity=-
    fi
fi
codesign --force --sign "$identity" "$app"
codesign --verify --strict "$app"

# Replace individual files rather than moving an open app or rewriting mapped pages.
for file in Info.plist Resources/AppIcon.icns _CodeSignature/CodeResources MacOS/Cue; do
    target=".build/Cue.app/Contents/$file"
    mkdir -p "$(dirname "$target")"
    mv -f "$app/Contents/$file" "$target"
done
codesign --verify --strict .build/Cue.app
