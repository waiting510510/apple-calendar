#!/bin/bash
# Inspect the actual mounted artifact without starting the user's app.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(plutil -extract CFBundleShortVersionString raw Tocal/Info.plist)
dmg="${1:-dist/mac/Tocal-$version-universal.dmg}"
mountpoint=$(mktemp -d)
trap 'rmdir "$mountpoint"' EXIT
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mountpoint" "$dmg" >/dev/null
trap 'hdiutil detach "$mountpoint" >/dev/null && rmdir "$mountpoint"' EXIT
[[ $(readlink "$mountpoint/Applications") == /Applications ]]
app="$mountpoint/Tocal.app"
codesign --verify --deep --strict --all-architectures "$app"
lipo "$app/Contents/MacOS/Tocal" -verify_arch arm64 x86_64
cmp Tocal/Info.plist "$app/Contents/Info.plist"
cmp Tocal/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
python3 - "$app" <<'PY'
from pathlib import Path
import sys
app = Path(sys.argv[1])
expected = {'Contents/Info.plist','Contents/Resources/AppIcon.icns',
            'Contents/MacOS/Tocal','Contents/_CodeSignature/CodeResources'}
actual = {str(p.relative_to(app)) for p in app.rglob('*') if p.is_file()}
assert expected == actual, actual ^ expected
assert not any(p.is_symlink() for p in app.rglob('*'))
print("App contents PASS")
PY
echo "Tocal $version • arm64 + x86_64 • signature and icon OK"
shasum -a 256 "$dmg"
