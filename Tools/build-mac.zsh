#!/bin/zsh
# Run from the source copy. The build never replaces another copy of Journey.
set -eu
cd "${0:A:h}/.."
case "${1:-build}" in
    build|test) ;;
    *) echo 'Run zsh Tools/build-mac.zsh [build|test]' >&2; exit 2 ;;
esac
work="$(mktemp -d "${TMPDIR:-/tmp}/JourneyMac.XXXXXXXX")"
echo "Working directory: $work"
if ! xcrun --sdk macosx metal --version >/dev/null 2>&1; then
    # This is the macOS library built for these exact shader sources.
    # Check both content and file list, including newly added shaders.
    if ! shasum -a 256 MyApp/*.metal Tools/Metal/default.metallib | cmp -s - Tools/Metal/sha256.txt; then
        echo 'The Metal sources changed. Install the Metal Toolchain in Xcode to rebuild them.' >&2
        exit 1
    fi
    echo 'Using the verified, bundled macOS shader library.'
    ditto "Journey.xcodeproj" "$work/Journey.xcodeproj"
    ditto Tests "$work/Tests"
    mkdir -p "$work/MyApp"
    rsync -a --exclude='*.metal' MyApp/ "$work/MyApp/"
    cp Tools/Metal/default.metallib "$work/MyApp/"
    cd "$work"
fi
if [[ "${1:-build}" == test ]]; then
    exec /bin/zsh Tests/run.zsh
fi
xcodebuild -quiet -project "Journey.xcodeproj" -scheme MyApp -configuration Release \
    -destination 'platform=macOS' -derivedDataPath "$work/DerivedData" \
    PRODUCT_NAME=Journey PRODUCT_MODULE_NAME=MyApp \
    ARCHS=arm64 CODE_SIGN_IDENTITY=- build
app="$work/DerivedData/Build/Products/Release/Journey.app"
codesign --verify --strict --deep "$app"
echo "$app"
