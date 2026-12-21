#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
# SwiftPM can stamp the deployment target as the SDK, enabling legacy UI.
swift build --product CueApp -Xlinker -platform_version -Xlinker macos \
    -Xlinker 15.0 -Xlinker "$(xcrun --show-sdk-version)"
# Leave the running bundle intact if signing is cancelled or times out.
stage=$(mktemp -d .build/packaging.XXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/Cue.app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build --show-bin-path)/CueApp" "$app/Contents/MacOS/Cue"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>com.nijaru.Cue</string>
    <key>CFBundleExecutable</key><string>Cue</string>
    <key>CFBundleName</key><string>Cue</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSMicrophoneUsageDescription</key><string>Cue records speech for on-device dictation when you start a recording.</string>
</dict>
</plist>
PLIST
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
for file in Info.plist _CodeSignature/CodeResources MacOS/Cue; do
    target=".build/Cue.app/Contents/$file"
    mkdir -p "$(dirname "$target")"
    mv -f "$app/Contents/$file" "$target"
done
codesign --verify --strict .build/Cue.app
