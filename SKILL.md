---
name: apple-calendar
description: 在苹果日历（macOS「日历」App / Apple Calendar）中创建日程事件。当用户要求「添加日程」「创建日历事件」「安排会议」「加个提醒到日历」「记到苹果日历」「把 XX 写到日历」，或在微信等渠道里要求把某事项记到苹果日历时使用。Creates events in the macOS Calendar app via osascript.
metadata:
  {
    "openclaw": { "os": ["darwin"], "emoji": "📅" },
  }
user-invocable: false
---

# Apple Calendar（苹果日历）

在 macOS「日历」App 中新建事件，底层用 `osascript` 调用 Calendar 的 AppleScript 接口。

## 何时使用

仅当需要**新建**事件时（不是查询、不是删除）：
- 「明天下午 3 点开会」「帮我加到日历」「记一个提醒」
- 微信里收到「把 XX 记到苹果日历」

## 第一步：先确认今天的日期（必须执行）

在换算任何时间之前，**必须先**用 `exec` 执行下面的命令，拿到今天的真实日期，**禁止凭记忆猜测年份**：

```bash
date "+%Y-%m-%d %H:%M %A"
```

## 年份规则（最重要，最容易出错）

- 用户只给「月-日」而**没给年份**时，**年份 = `date` 命令输出的当前年份**。
- 例如 `date` 输出是 `2026-09-28`，用户说「9月25日至10月15日」，就写 `2026-09-25` 到 `2026-10-15`，**绝不是 2025 或 2024**。
- 绝对不要用模型训练记忆里的年份（如 2024/2025）去填，年份只认 `date` 的输出。

## 创建事件

调用技能自带脚本（用 `{baseDir}` 引用，不要写死路径）：

```bash
bash {baseDir}/scripts/add-calendar-event.sh "标题" "YYYY-MM-DD HH:MM" "YYYY-MM-DD HH:MM" [日历名]
```

参数说明：
- 标题：事件名称（自由文本，脚本会自动转义）。
- 开始时间、结束时间：24 小时制，格式 `YYYY-MM-DD HH:MM`。
- 日历名：可选，默认「日历」；找不到该名称时退回第一个可写日历。

## 执行方式（重要）

- 用 `exec` 工具执行上述命令即可，脚本内部只调用 `osascript` 控制「日历」，不需要加 `sudo`。
- 完整示例：`exec` 工具，`command` 填 `bash {baseDir}/scripts/add-calendar-event.sh "科目二考试" "2026-09-04 12:00" "2026-09-04 15:00"`，其余字段留空。
- 执行成功后，脚本会返回一个 `event id ...`，即创建成功；无需再做其他操作，也不要再重复查询或重复添加。

## 时间换算

先把用户说的相对时间换算成绝对时间，再调用脚本：
- 先按「第一步」用 `date` 确认今天。
- 「明天」「后天」「下周一」→ 对应日期。
- 「下午 3 点」→ 15:00；「晚上 8 点」→ 20:00。
- 若用户只给开始时间没给时长，默认 1 小时；全天事项用 00:00 到 23:59。

## 查询日历（只读）

```bash
osascript -e 'tell application "Calendar" to get {name, writable} of every calendar'
```

## 注意事项

- 首次通过 gateway 运行时，macOS 可能弹出「自动化」授权，需允许其控制「日历」。
- 默认不设提醒；如需提醒或重复事件（每天/每周），告知用户当前 skill 暂不支持。
