#!/bin/bash
# Only sign fresh builds. Never export a user's installed copy.
set -euo pipefail
cd "$(dirname "$0")"
python3 test_build.py
tmp=$(mktemp -d)
for k in main settings connection undo; do
    case "$k" in
      main) title='Tocal 日程' ;;
      settings) title='Tocal 偏好设置' ;;
      connection) title='Tocal 模型连接' ;;
      undo) title='Tocal 撤销' ;;
    esac
    if [[ "$k" == main ]]; then python3 build.py "$tmp/$k.shortcut"; else python3 build.py "--$k" "$tmp/$k.shortcut"; fi
    plutil -lint "$tmp/$k.shortcut"
    for attempt in 1 2 3; do
        if shortcuts sign --mode anyone --input "$tmp/$k.shortcut" --output "$tmp/$k-$attempt.shortcut"; then
            cp "$tmp/$k-$attempt.shortcut" "$tmp/$title.shortcut"
            break
        fi
    done
    test -s "$tmp/$title.shortcut"
done
mkdir -p release
cp "$tmp"/Tocal*.shortcut release/
python3 -c 'from build import VERSION;print(VERSION)' >release/version.txt
python3 -c 'from build import manifest_text;print(manifest_text(),end="")' >release/components.txt
cd release
shasum -a 256 Tocal*.shortcut > SHA256SUMS
shasum -a 256 -c SHA256SUMS
