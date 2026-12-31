#!/bin/bash
# Build local release assets. Publishing them is a separate operation.
set -euo pipefail
cd "$(dirname "$0")/.."

case "$#:${1:-}" in
    0:) channel=release ;;
    1:--download-only) channel=download ;;
    *) echo "Usage: $0 [--download-only]" >&2; exit 2 ;;
esac

plist=Scripts/Info.plist
version=$(plutil -extract CFBundleShortVersionString raw -o - "$plist")
build=$(plutil -extract CFBundleVersion raw -o - "$plist")
identifier=$(plutil -extract CFBundleIdentifier raw -o - "$plist")
feed=$(plutil -extract SUFeedURL raw -o - "$plist")
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || ! "$build" =~ ^[1-9][0-9]*$ ||
      ! "$feed" =~ ^https://github\.com/[a-zA-Z0-9._-]+/[a-zA-Z0-9._-]+/releases/latest/download/appcast\.xml$ ]]; then
    echo "请检查版本号、构建号和 GitHub 更新地址。" >&2
    exit 1
fi
update_channel=
if alpha=$(plutil -extract Pier06Alpha raw -expect integer -o - "$plist" 2>/dev/null); then
    [[ "$alpha" =~ ^[1-9][0-9]*$ ]] || { echo "Alpha 序号应为正整数。" >&2; exit 1; }
    version="$version-alpha.$alpha"
    update_channel=alpha
elif plutil -extract Pier06Alpha xml1 -o - "$plist" &>/dev/null; then
    echo "请检查 Pier06Alpha 的类型。" >&2
    exit 1
fi
base="${feed%/latest/download/appcast.xml}/download/v$version/"
archive=Pier06-macOS.zip
destination="build/$channel/v$version"
if [[ -e "$destination" || -L "$destination" ]]; then
    echo "目录已存在，请先核对已有产物或递增版本号：$destination" >&2
    exit 1
fi

mkdir -p tmp/package "build/$channel"
work=$(mktemp -d "$PWD/tmp/package/release.XXXXXX")
trap 'rm -rf "$work"' EXIT
stage="$work/assets"
mkdir "$stage"
app="build/Pier 06.app"
PIER06_APP="$app" PIER06_UNIVERSAL=1 ./Scripts/package.sh
cmp "$plist" "$app/Contents/Info.plist"
for arch in arm64 x86_64; do
    lipo "$app/Contents/MacOS/Pier06" -verify_arch "$arch"
done

if [[ -n "${PIER06_NOTARY_PROFILE:-}" ]]; then
    : "${PIER06_CODESIGN_IDENTITY:?公证需要 Developer ID Application 签名}"
    ditto -c -k --keepParent --norsrc "$app" "$work/notarize.zip"
    xcrun notarytool submit "$work/notarize.zip" --keychain-profile "$PIER06_NOTARY_PROFILE" --wait
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
else
    echo "未配置 Apple 公证。macOS 可能阻止首次打开，请在发布说明中注明签名与公证状态。" >&2
fi
ditto -c -k --keepParent --norsrc "$app" "$stage/$archive"
ditto -x -k "$stage/$archive" "$work/check"
codesign --verify --strict --deep "$work/check/Pier 06.app"
cmp "$plist" "$work/check/Pier 06.app/Contents/Info.plist"

if [[ "$channel" == release ]]; then
    tools="${PIER06_SCRATCH:-tmp/swift-build}/artifacts/sparkle/Sparkle/bin"
    key=$(plutil -extract SUPublicEDKey raw -o - "$plist")
    if [[ "$("$tools/generate_keys" --account "$identifier" -p)" != "$key" ]]; then
        echo "更新签名公钥与本机钥匙串不匹配。" >&2
        exit 1
    fi
    args=(--account "$identifier" --download-url-prefix "$base")
    if [[ -n "$update_channel" ]]; then args+=(--channel "$update_channel"); fi
    "$tools/generate_appcast" "${args[@]}" "$stage"
    xml="$stage/appcast.xml"
    if [[ "$update_channel" == alpha ]]; then
        # 应用包使用三段数字。Sparkle 的展示版本和标题同时标明 Alpha 序号。
        sed -i '' -e "/<item>/,/<\/item>/s|<title>[^<]*</title>|<title>$version</title>|" \
            -e "s|<sparkle:shortVersionString>[^<]*</sparkle:shortVersionString>|<sparkle:shortVersionString>$version</sparkle:shortVersionString>|" "$xml"
        "$tools/sign_update" --account "$identifier" "$xml"
    fi
    function field() { xmllint --nonet --xpath "string($1)" "$xml"; }
    [[ $(field '/rss/channel/*[local-name()="bundleIdentifier"]') == "$identifier" ]]
    [[ $(field '/rss/channel/item/*[local-name()="version"]') == "$build" ]]
    [[ $(field '/rss/channel/item/*[local-name()="channel"]') == "$update_channel" ]]
    [[ $(field '/rss/channel/item/title') == "$version" ]]
    [[ $(field '/rss/channel/item/*[local-name()="shortVersionString"]') == "$version" ]]
    [[ $(field '/rss/channel/item/enclosure/@url') == "$base$archive" ]]
    [[ $(field '/rss/channel/item/enclosure/@length') == "$(stat -f %z "$stage/$archive")" ]]
    signature=$(field '/rss/channel/item/enclosure/@*[local-name()="edSignature"]')
    "$tools/sign_update" --account "$identifier" --verify "$stage/$archive" "$signature"
    "$tools/sign_update" --account "$identifier" --verify "$xml"
fi

(cd "$stage" && shasum -a 256 "$archive" > SHA256SUMS.txt && shasum -a 256 -c SHA256SUMS.txt)
mv "$stage" "$destination"
echo "$destination"
