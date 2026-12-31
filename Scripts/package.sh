#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export COPYFILE_DISABLE=1
scratch="${PIER06_SCRATCH:-tmp/swift-build}"
output="${PIER06_APP:-build/Pier 06.app}"
options=(--disable-keychain --scratch-path "$scratch" -c release)
if [[ "${PIER06_UNIVERSAL:-0}" == 1 ]]; then
    options+=(--arch arm64 --arch x86_64)
fi
swift build "${options[@]}"
products="$(swift build "${options[@]}" --show-bin-path)"
binary="$products/Pier06"

mkdir -p tmp/package "$(dirname "$output")"
work="$(mktemp -d "$PWD/tmp/package/pier06.XXXXXX")"
app="$work/Pier 06.app"
icons="$work/Pier06.iconset"
resources="$app/Contents/Resources"
function clean_staging_directory() {
    if [[ -d "$work/previous.app" && ! -e "$output" ]]; then
        mv "$work/previous.app" "$output" || return
    fi
    rm -rf "$work"
}
trap clean_staging_directory EXIT

mkdir -p "$icons" "$app/Contents/MacOS" "$resources"
for points in 16 32 128 256 512; do
    "$binary" --icon "$icons/icon_${points}x${points}.png" "$points"
    "$binary" --icon "$icons/icon_${points}x${points}@2x.png" "$((points * 2))"
done
iconutil -c icns "$icons" -o "$resources/Pier06.icns"
framework="$app/Contents/Frameworks/Sparkle.framework"
mkdir -p "$app/Contents/Frameworks"
ditto "$products/Sparkle.framework" "$framework"
install -m 644 "$scratch/artifacts/sparkle/Sparkle/LICENSE" "$resources/Sparkle-LICENSE.txt"
install -m 755 "$binary" "$app/Contents/MacOS/Pier06"
# Only strip the copy being distributed. Keep SwiftPM's debugging information for local builds.
xcrun strip -S "$app/Contents/MacOS/Pier06"
if LC_ALL=C grep -aFq -e "$PWD/" -e "$HOME/" -e '/Users/' "$app/Contents/MacOS/Pier06"; then
    printf '主程序中发现本机目录路径，已停止打包。\n' >&2
    exit 1
fi
install -m 644 Scripts/Info.plist "$app/Contents/Info.plist"
"$binary" --preview "$resources/StudioDay.png" 1536 0 background
for localization in Resources/*.lproj; do
    ditto "$localization" "$resources/${localization##*/}"
done
for asset in Reference PearlPoses DeskProps {Pearl,Iris,Claude,DeepSeek,Kimi,Qwen,GLM,Grok,MiniMax,Studio}{Desk,Walk}; do
    install -m 644 "Artwork/Runtime/$asset.png" "$resources/$asset.png"
done
for asset in {KhaoManee,Ragdoll,Bengal,RussianBlue,Siamese,ScottishFold,Bobtail,Selkirk,Devon}Cat; do
    sips --resampleWidth 1080 "Artwork/Runtime/$asset.png" --out "$resources/$asset.png" >/dev/null
done
sips --resampleWidth 900 Artwork/Runtime/CatPortraits.png --out "$resources/CatPortraits.png" >/dev/null
install -m 644 LICENSE "$resources/Pier06-Code-LICENSE.txt"
install -m 644 ThirdParty/AgentSpeed/LICENSE "$resources/AgentSpeed-LICENSE.txt"
install -m 644 ThirdParty/Zstandard/LICENSE "$resources/Zstandard-LICENSE.txt"
plutil -lint "$app/Contents/Info.plist"
if [[ -n "${PIER06_CODESIGN_IDENTITY:-}" ]]; then
    sign=(codesign --force --sign "$PIER06_CODESIGN_IDENTITY" --timestamp --options runtime)
    nested="$framework/Versions/Current"
    "${sign[@]}" "$nested/XPCServices/Installer.xpc"
    "${sign[@]}" --preserve-metadata=entitlements "$nested/XPCServices/Downloader.xpc"
    "${sign[@]}" "$nested/Autoupdate"
    "${sign[@]}" "$nested/Updater.app"
    "${sign[@]}" "$framework"
    "${sign[@]}" "$app"
else
    codesign --force --sign - --timestamp=none "$app"
fi
codesign --verify --deep --strict "$app"
"$app/Contents/MacOS/Pier06" --preview "$work/check.png" 624 0
test -s "$work/check.png"

if [[ -e "$output" || -L "$output" ]]; then
    identifier="$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist")"
    if [[ -L "$output" || ! -d "$output" || "${output##*/}" != "Pier 06.app" ]] ||
       [[ "$(plutil -extract CFBundleIdentifier raw -o - "$output/Contents/Info.plist")" != "$identifier" ]]; then
        printf '无法覆盖 %s，请检查应用名称和标识。\n' "$output" >&2
        exit 1
    fi
    mv "$output" "$work/previous.app"
fi
mv "$app" "$output"
echo "$output"
