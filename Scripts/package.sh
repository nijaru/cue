#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
[ "$(uname -m)" = arm64 ] || { echo 'Build on Apple Silicon.' >&2; exit 1; }
mkdir -p .build
stage=$(mktemp -d .build/distribution.XXXXXX)
trap 'rm -rf "$stage"' EXIT
CUE_PACKAGE_DIR="$stage" CUE_BUILD_CONFIG=release CUE_SIGN_IDENTITY=- sh Scripts/build-app.sh
app="$stage/Cue.app"
version=$(python3 Scripts/version.py --check "$app/Contents/Info.plist")
archive="Cue-$version-macos-arm64.zip"

# Both direct and cask installs use this bundle. Keep source builds off the release channel.
plist="$app/Contents/Info.plist"
plutil -insert SUFeedURL -string 'https://github.com/nijaru/cue/releases/latest/download/appcast.xml' "$plist"
plutil -insert SUPublicEDKey -string 'kc0yCi3znRpXegMPDvjoxYdp0YNwIajuL4vHXus2liw=' "$plist"
plutil -insert SUVerifyUpdateBeforeExtraction -bool YES "$plist"
plutil -insert SURequireSignedFeed -bool YES "$plist"
plutil -insert SUEnableAutomaticChecks -bool YES "$plist"
plutil -insert SUScheduledCheckInterval -integer 86400 "$plist"
plutil -insert SUAllowsAutomaticUpdates -bool YES "$plist"

# Share the app's speech framework with the command-line executable.
swift build -c release --product cue -Xlinker -rpath -Xlinker '@executable_path/../Frameworks'
mkdir -p "$app/Contents/Helpers"
cp .build/checkouts/swift-argument-parser/LICENSE.txt "$app/Contents/Resources/Licenses/swift-argument-parser-LICENSE"
cli="$app/Contents/Helpers/cue"
cp "$(swift build -c release --show-bin-path)/cue" "$cli"
otool -l "$cli" | awk '/cmd LC_RPATH/ { getline; getline; sub(/^ *path /, ""); sub(/ \(offset .*/, ""); print }' | while read -r path; do
    case "$path" in
        /*/PackageFrameworks) install_name_tool -delete_rpath "$path" "$cli" ;;
    esac
done
# Strip SwiftPM's local debug paths before signing the final executables.
strip -S "$app/Contents/MacOS/Cue" "$cli"
codesign --force --sign - "$cli"
codesign --force --sign - "$app"
ditto -c -k --keepParent --norsrc "$app" "$stage/$archive"
ditto -x -k "$stage/$archive" "$stage/check"
check="$stage/check/Cue.app"
codesign --verify --deep --strict "$check"
for resource in Signal.svg AppIcon.icns; do
    cmp "Resources/$resource" "$check/Contents/Resources/$resource"
done
ln -s "$PWD/$check/Contents/Helpers/cue" "$stage/check/cue"
cue="$stage/check/cue"
"$cue" --help
"$cue" models --help
"$cue" --generate-completion-script zsh > "$stage/cue.zsh"
test -s "$stage/cue.zsh"
# Invalid options must not contaminate redirected transcript output.
if "$cue" transcribe --model nano --model ultra sample.wav > "$stage/stdout" 2> "$stage/stderr"; then
    exit 1
fi
test ! -s "$stage/stdout"
grep -q 'at most once' "$stage/stderr"
mkdir -p .build/dist
# Never pair a rebuilt archive with an earlier signature.
rm -f .build/dist/appcast.xml
mv "$stage/$archive" .build/dist/
(cd .build/dist && shasum -a 256 "$archive" > "$archive.sha256" && shasum -a 256 -c "$archive.sha256")
