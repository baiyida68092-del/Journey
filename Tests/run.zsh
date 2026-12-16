#!/bin/zsh
# Runs against the real macOS target without launching the user's app or photo library.
set -eu
setopt extendedglob
cd "${0:A:h}/.."
scratch="$(mktemp -d "${TMPDIR:-/tmp}/JourneyChecks.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT
derived="${JOURNEY_TEST_DERIVED_DATA:-$scratch/DerivedData}"
xcodebuild -quiet -project "Journey.xcodeproj" -scheme MyApp -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath "$derived" CODE_SIGNING_ALLOWED=NO build

products="$derived/Build/Products/Debug"
objects="$derived/Build/Intermediates.noindex/Journey.build/Debug/MyApp.build/Objects-normal/$(uname -m)"
app="$scratch/Checks.app"
ditto "$products/MyApp.app" "$app"
plutil -replace CFBundleIdentifier -string app.local.journey.checks "$app/Contents/Info.plist"
xcrun swiftc -module-name JourneyChecks -parse-as-library -I "$products" \
  Tests/JourneyChecks.swift "$objects"/(*.o~MyApp.o)(.) -o "$app/Contents/MacOS/MyApp"
"$app/Contents/MacOS/MyApp"
