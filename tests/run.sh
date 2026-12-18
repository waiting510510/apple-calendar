#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
file=$(mktemp -d)/main.swift
cat Tocal/Providers.swift > "$file"
sed '/^\/\/ MARK: - Calendar writer/,$d' Tocal/TocalApp.swift >> "$file"
cat Tocal/Confirmation.swift >> "$file"
cat Tocal/Screenshot.swift >> "$file"
sed '/^enum DuplicateCheck/,$d' Tocal/Duplicates.swift >> "$file"
sed '/^struct BatchRow/,$d' Tocal/Batch.swift >> "$file"
cat tests/Parser.swift >> "$file"
echo 'try checkParser(); try checkProviders(); checkCatalog(); try checkConfirmation(); checkEventIdentity(); try checkBatch()' >> "$file"
swiftc -module-cache-path "$TMPDIR/tocal-cache" "$file" -o "$file.bin"
"$file.bin"
python3 - <<'PY'
from tocal import parse_local
from datetime import date
title, start, end, loc, _ = parse_local('下周一下午两点半到4:30在3楼会议室开会')
assert (title,loc) == ('开会','3楼会议室')
assert start.weekday()==0 and 1 <= (start.date()-date.today()).days <= 7
assert (end-start).total_seconds()==7200
assert parse_local('今天07:30跑步')[1].hour==7
print('CLI PASS')
PY
bash -n scripts/add-calendar-event.sh
swiftc -module-cache-path "$TMPDIR/tocal-cache" Tocal/Updates.swift tests/UpdateTests.swift -o "$file.updates"
"$file.updates"
