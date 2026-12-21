#!/bin/sh
# Run locally after package.sh. Neither CI nor the app needs the private key.
set -eu
cd "$(dirname "$0")/.."
rm -f .build/dist/appcast.xml
version=$(python3 Scripts/version.py --signable)
archive="Cue-$version-macos-arm64.zip"
bin=.build/artifacts/cue/Sparkle/bin
account=com.nijaru.Cue
stage=$(mktemp -d .build/feed.XXXXXX)
trap 'rm -rf "$stage"' EXIT
cp ".build/dist/$archive" "$stage/"
(cd "$stage" && shasum -a 256 "$archive") | cmp - ".build/dist/$archive.sha256"
unzip -p "$stage/$archive" Cue.app/Contents/Info.plist > "$stage/info.plist"
python3 Scripts/version.py --check "$stage/info.plist" >/dev/null
build=$(plutil -extract CFBundleVersion raw "$stage/info.plist")
[ "$(plutil -extract SURequireFeedBundleIdentifier raw "$stage/info.plist")" = true ]
public=$("$bin/generate_keys" --account "$account" -p)
[ "$public" = "$(plutil -extract SUPublicEDKey raw "$stage/info.plist")" ] || {
    echo 'The Sparkle key does not match the packaged app.' >&2; exit 1;
}
prefix="https://github.com/nijaru/cue/releases/download/v$version/"
"$bin/generate_appcast" --account "$account" --maximum-deltas 0 --download-url-prefix "$prefix" "$stage"
feed="$stage/appcast.xml"
"$bin/sign_update" --account "$account" --verify "$feed"
[ "$(xmllint --xpath "string(/rss/channel/*[local-name()='bundleIdentifier'])" "$feed")" = "$account" ] || {
    echo 'The signed feed does not identify Cue.' >&2; exit 1;
}
item='/rss/channel/item'
[ "$(xmllint --xpath "count($item)" "$feed")" = 1 ]
[ "$(xmllint --xpath "string($item/*[local-name()='version'])" "$feed")" = "$build" ]
[ "$(xmllint --xpath "string($item/*[local-name()='shortVersionString'])" "$feed")" = "$version" ]
[ "$(xmllint --xpath "string($item/enclosure/@url)" "$feed")" = "$prefix$archive" ]
signature=$(xmllint --xpath 'string(/rss/channel/item/enclosure/@*[local-name()="edSignature"])' "$feed")
"$bin/sign_update" --account "$account" --verify "$stage/$archive" "$signature"
cmp "$stage/$archive" ".build/dist/$archive"
mv "$feed" .build/dist/appcast.xml
