#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="${APP_OUTPUT:-dist/Tocal.app}"
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
    # Preserve the local signing identity on upgrades, even when self-signed.
    if security find-identity -p codesigning | grep -F '"Tocal Code Signing"' >/dev/null; then
        identity='Tocal Code Signing'
    else
        identity=-
        echo 'Local ad-hoc build. Set SIGN_IDENTITY for a persistent signing identity.' >&2
    fi
fi
mkdir -p "$app/Contents/"{MacOS,Resources}
cp Tocal/Info.plist "$app/Contents/"
cp Tocal/AppIcon.icns "$app/Contents/Resources/"
plutil -lint "$app/Contents/Info.plist"
architectures=()
for arch in ${ARCHS:-$(uname -m)}; do
    [[ "$arch" == arm64 || "$arch" == x86_64 ]] || exit 2
    architectures+=("$arch")
done
work=$(mktemp -d)
trap 'rm -f "$work/arm64" "$work/x86_64"; rmdir "$work"' EXIT
inputs=()
for arch in "${architectures[@]}"; do
    swiftc -target "$arch-apple-macos14.0" -parse-as-library -swift-version 5 -O \
        -module-cache-path "${TMPDIR:-/tmp}/tocal-cache" -o "$work/$arch" Tocal/*.swift "$@"
    inputs+=("$work/$arch")
done
lipo -create "${inputs[@]}" -output "$app/Contents/MacOS/Tocal"
sign_args=(--force --options runtime --sign "$identity")
if [[ "$identity" == 'Developer ID Application:'* ]]; then sign_args+=(--timestamp); fi
codesign "${sign_args[@]}" "$app"
codesign --verify --strict --all-architectures "$app"
lipo -archs "$app/Contents/MacOS/Tocal"
