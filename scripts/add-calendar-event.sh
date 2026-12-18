#!/usr/bin/env bash
set -euo pipefail

# add-calendar-event.sh — 在 macOS「日历」App 中创建事件（通过 osascript）
# 用法:
#   add-calendar-event.sh "标题" "开始" "结束" [日历名] [地点] [备注]
# 日历名省略时默认用「日历」；找不到该名称时退回第一个可写日历。

TITLE="${1:?缺少标题}"
START_DT="${2:?缺少开始时间，格式 YYYY-MM-DD HH:MM}"
END_DT="${3:?缺少结束时间，格式 YYYY-MM-DD HH:MM}"
CALENDAR_NAME="${4:-日历}"
LOCATION="${5:-}"
NOTES="${6:-}"

# 解析 "YYYY-MM-DD HH:MM" -> "年 月 日 时 分"（去掉前导零，避免 AppleScript 误解）
parse_dt() {
  date -j -f "%Y-%m-%d %H:%M" "$1" "+%Y %-m %-d %-H %-M" 2>/dev/null
}

START_C="$(parse_dt "$START_DT")" || { echo "无法解析开始时间: $START_DT" >&2; exit 2; }
END_C="$(parse_dt "$END_DT")"     || { echo "无法解析结束时间: $END_DT" >&2; exit 2; }
[ -n "$START_C" ] || { echo "无法解析开始时间: $START_DT" >&2; exit 2; }
[ -n "$END_C" ]   || { echo "无法解析结束时间: $END_DT" >&2; exit 2; }

# 转义 AppleScript 字符串里的反斜杠和双引号
esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
TITLE_ESC="$(esc "$TITLE")"
CAL_ESC="$(esc "$CALENDAR_NAME")"
LOC_ESC="$(esc "$LOCATION")"
NOTES_ESC="$(esc "$NOTES")"

# 组装事件属性：地点/备注仅在非空时带上
PROPS="summary:\"$TITLE_ESC\", start date:d1, end date:d2"
[ -n "$LOCATION" ] && PROPS="$PROPS, location:\"$LOC_ESC\""
[ -n "$NOTES" ] && PROPS="$PROPS, description:\"$NOTES_ESC\""

read -r S_Y S_MO S_D S_H S_MI <<< "$START_C"
read -r E_Y E_MO E_D E_H E_MI <<< "$END_C"

osascript <<APPLESCRIPT
set d1 to current date
set day of d1 to 1
set year of d1 to $S_Y
set month of d1 to $S_MO
set day of d1 to $S_D
set hours of d1 to $S_H
set minutes of d1 to $S_MI
set seconds of d1 to 0

set d2 to current date
set day of d2 to 1
set year of d2 to $E_Y
set month of d2 to $E_MO
set day of d2 to $E_D
set hours of d2 to $E_H
set minutes of d2 to $E_MI
set seconds of d2 to 0

tell application "Calendar"
  set targetCal to missing value
  try
    set targetCal to (first calendar whose name is "$CAL_ESC")
  end try
  if targetCal is missing value then
    set targetCal to (first calendar whose writable is true)
  end if
  make new event at end of events of targetCal with properties {$PROPS}
end tell
APPLESCRIPT
