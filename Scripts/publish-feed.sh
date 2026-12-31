#!/bin/bash
# Publish the latest signed release (stable or Alpha) to the opt-in feed.
set -euo pipefail
cd "$(dirname "$0")/.."

tag=${1:?Usage: Scripts/publish-feed.sh vX.Y.Z[-alpha.N]}
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-alpha\.[0-9]+)?$ ]]
dir="build/release/$tag"
xml="$dir/appcast.xml"
identifier=$(plutil -extract CFBundleIdentifier raw -o - Scripts/Info.plist)
tools="${PIER06_SCRATCH:-tmp/swift-build}/artifacts/sparkle/Sparkle/bin"
"$tools/sign_update" --account "$identifier" --verify "$xml"
function field() { xmllint --nonet --xpath "string($1)" "$xml"; }
[[ $(field '/rss/channel/*[local-name()="bundleIdentifier"]') == "$identifier" ]]
[[ $(field '/rss/channel/item/*[local-name()="shortVersionString"]') == "${tag#v}" ]]
preview=false
if [[ "$tag" == *-alpha.* ]]; then preview=true; fi
[[ $(gh release view "$tag" --json isDraft,isPrerelease --jq '[.isDraft,.isPrerelease] | @tsv') == "false"$'\t'"$preview" ]]
gh release download "$tag" --pattern appcast.xml --output - | cmp "$xml" -

# The feed branch contains only appcast.xml. Leave the source checkout and index intact.
blob=$(git hash-object -w "$xml")
tree=$(printf '100644 blob %s\tappcast.xml\n' "$blob" | git mktree)
previous=$(git ls-remote --heads origin refs/heads/updates | cut -f1)
if [[ -n "$previous" ]]; then
    git fetch --quiet origin refs/heads/updates
    if [[ $(git rev-parse "$previous:appcast.xml") == "$blob" ]]; then exit 0; fi
    path='/rss/channel/item/*[local-name()="version"]'
    old=$(git show "$previous:appcast.xml" | xmllint --nonet --xpath "string($path)" -)
    [[ $(field "$path") -gt "$old" ]] || { echo "构建号必须递增。" >&2; exit 1; }
    commit=$(git commit-tree "$tree" -p "$previous" -m "Publish $tag update feed")
else
    commit=$(git commit-tree "$tree" -m "Publish $tag update feed")
fi
git push origin "$commit:refs/heads/updates"
