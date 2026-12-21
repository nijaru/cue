#!/bin/sh
# Run locally after package.sh. Neither CI nor the app needs the private key.
set -eu
cd "$(dirname "$0")/.."
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
archive="Cue-$version-macos-arm64.zip"
bin=.build/artifacts/cue/Sparkle/bin
account=com.nijaru.Cue
stage=$(mktemp -d .build/feed.XXXXXX)
trap 'rm -rf "$stage"' EXIT
(cd .build/dist && shasum -a 256 -c "$archive.sha256")
cp ".build/dist/$archive" "$stage/"
unzip -p "$stage/$archive" Cue.app/Contents/Info.plist > "$stage/info.plist"
public=$("$bin/generate_keys" --account "$account" -p)
[ "$public" = "$(plutil -extract SUPublicEDKey raw "$stage/info.plist")" ] || {
    echo 'The Sparkle key does not match the packaged app.' >&2; exit 1;
}
prefix="https://github.com/nijaru/cue/releases/download/v$version/"
"$bin/generate_appcast" --account "$account" --maximum-deltas 0 --download-url-prefix "$prefix" "$stage"
feed="$stage/appcast.xml"
"$bin/sign_update" --account "$account" --verify "$feed"
[ "$(xmllint --xpath 'string(/rss/channel/item/enclosure/@url)' "$feed")" = "$prefix$archive" ]
signature=$(xmllint --xpath 'string(/rss/channel/item/enclosure/@*[local-name()="edSignature"])' "$feed")
"$bin/sign_update" --account "$account" --verify "$stage/$archive" "$signature"
mv "$feed" .build/dist/appcast.xml
