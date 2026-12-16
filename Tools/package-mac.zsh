#!/bin/zsh
# Build outside the checkout. Validate the exact archive that will be uploaded.
set -eu
setopt pipefail
cd "${0:A:h}/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/JourneyPackage.XXXXXXXX")
/bin/zsh Tools/build-mac.zsh | tee "$work/build.log"
app=$(tail -1 "$work/build.log")
plist="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
[[ "$version" == <->.<->.<-> && "$(plutil -extract CFBundleIdentifier raw "$plist")" == app.journeyphotos.mac ]]
[[ "$(lipo -archs "$app/Contents/MacOS/Journey")" == arm64 ]]
for res in Journey-LICENSE.txt ThirdPartyNotices.txt RadixColors-LICENSE.txt GeoNames-LICENSE.txt DepthAnythingV2-LICENSE.txt JourneyExamples.json default.metallib; do
    test -s "$app/Contents/Resources/$res"
done
name="Journey-$version-macOS-arm64.zip"
ditto -c -k --norsrc --noextattr --keepParent "$app" "$work/$name"
ditto -x -k "$work/$name" "$work/expanded"
codesign --verify --deep --strict "$work/expanded/Journey.app"
mkdir -p dist
cp "$work/$name" dist/
(cd dist && shasum -a 256 "$name" > "$name.sha256" && shasum -a 256 -c "$name.sha256")
echo "dist/$name"
