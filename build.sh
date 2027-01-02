#!/bin/sh
set -eu

project=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
destination=${1:-"$project/.build"}
app="$destination/QuotaBar.app"
resources="$app/Contents/Resources"
iconset=$(mktemp -d "${TMPDIR:-/tmp}/quotabar-icon.XXXXXX")
trap 'rm -r "$iconset"' EXIT

swift build --package-path "$project" -c release
products=$(swift build --package-path "$project" -c release --show-bin-path)
mkdir -p "$app/Contents/MacOS" "$resources" "$iconset/QuotaBar.iconset"
install -m 755 "$products/QuotaBar" "$app/Contents/MacOS/QuotaBar"
cp "$project/Support/Info.plist" "$app/Contents/Info.plist"
copy_provider_icon() {
    provider=$1
    source_icon=$2
    extracted="$iconset/$provider.iconset"
    if [ -r "$source_icon" ] &&
        iconutil -c iconset "$source_icon" -o "$extracted" 2>/dev/null &&
        [ -f "$extracted/icon_128x128.png" ]; then
        cp "$extracted/icon_128x128.png" "$resources/provider-$provider.png"
    fi
}

chatgpt_icon="/Applications/ChatGPT.app/Contents/Resources/icon-chatgpt.png"
if [ -r "$chatgpt_icon" ]; then
    cp "$chatgpt_icon" "$resources/provider-codex.png"
fi
copy_provider_icon antigravity "/Applications/Antigravity.app/Contents/Resources/icon.icns"
copy_provider_icon claude "/Applications/Claude.app/Contents/Resources/electron.icns"
copy_provider_icon grok "/Applications/Grok Build.app/Contents/Resources/Cursor.icns"
swift "$project/Support/Icon.swift" "$iconset/QuotaBar.iconset"
iconutil -c icns "$iconset/QuotaBar.iconset" -o "$resources/QuotaBar.icns"
codesign --force --sign - "$app"
printf '%s\n' "$app"
