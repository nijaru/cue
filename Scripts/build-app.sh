#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
swift build --product CueApp
app=.build/Cue.app
mkdir -p "$app/Contents/MacOS"
# Don't overwrite executable pages still mapped by a running build.
binary="$app/Contents/MacOS/Cue"
cp "$(swift build --show-bin-path)/CueApp" "$binary.new"
mv -f "$binary.new" "$binary"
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
