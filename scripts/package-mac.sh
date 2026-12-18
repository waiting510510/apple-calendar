#!/bin/bash
# Create an isolated universal DMG. Signing and checksum generation do not notarize the app.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(plutil -extract CFBundleShortVersionString raw Tocal/Info.plist)
mkdir -p dist/mac
stage=$(mktemp -d "$PWD/dist/mac/stage.XXXXXXXX")
app="$stage/Tocal.app"
ARCHS="arm64 x86_64" APP_OUTPUT="$app" ./build.sh
lipo "$app/Contents/MacOS/Tocal" -verify_arch arm64 x86_64
ln -s /Applications "$stage/Applications"
dmg="$PWD/dist/mac/Tocal-$version-universal.dmg"
hdiutil create -ov -format UDZO -fs HFS+ -volname "Tocal $version" -srcfolder "$stage" "$dmg"
if [[ "${SIGN_IDENTITY:-}" == 'Developer ID Application:'* ]]; then
    codesign --timestamp --sign "$SIGN_IDENTITY" "$dmg"
fi
hdiutil verify "$dmg"
bash scripts/verify-mac.sh "$dmg"
(
    cd "$(dirname "$dmg")"
    file=$(basename "$dmg")
    shasum -a 256 "$file" > "$file.sha256"
    shasum -a 256 -c "$file.sha256"
)
echo "App: $app"
echo "DMG: $dmg"
