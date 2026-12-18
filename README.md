<p align="center"><img src="Tocal/icon_1024.png" width="104" alt="Tocal"></p>

# Tocal · 把通知变成 Apple 日历日程

复制一段聊天记录、会议通知或一张图片，Tocal 会整理出标题、时间、地点、备注和提醒。你可以先改原文，再核对日程，最后保存到系统日历。

| 设备 | 下载 | 使用说明 |
| --- | --- | --- |
| Mac · macOS 14 及以上 | [下载通用安装包](https://github.com/waiting510510/apple-calendar/releases/download/v1.2.0/Tocal-1.2.0-universal.dmg) · [SHA-256](https://github.com/waiting510510/apple-calendar/releases/download/v1.2.0/Tocal-1.2.0-universal.dmg.sha256) | [安装与首次打开](Tocal/README.md) |
| iPhone · 快捷指令 1.1.0 | [添加 Tocal 日程](https://raw.githubusercontent.com/waiting510510/apple-calendar/main/integrations/ios-shortcut/release/Tocal%20日程.shortcut) | [配置、手势与更新](integrations/ios-shortcut/README.md) |

**Mac 安装包使用本地自签名，未经 Apple 公证。** 首次打开可能受到系统限制。请核对来源与校验值，或按 [构建说明](Tocal/README.md#构建和验证) 自行编译。

## 第一次试用

> 明天下午三点到四点在三楼会议室开产品评审会，请带预算表，提前 15 分钟提醒。

- **Mac**　把 Tocal 拖到「应用程序」，启动后配置模型或选择本地模式。复制上面的例子，按 **⌥⌘C**。想先修改文字时，从菜单栏选「编辑原文后添加」。
- **iPhone**　打开下载的文件，点「添加快捷指令」。第一次运行时选择模型，建议选择「每次确认原文」，这样可以在发送前改字。复制例子后运行「Tocal 日程」。想用背面轻点，在「设置 → 辅助功能 → 触控 → 轻点背面」中选择手势并绑定「Tocal 日程」。

想在保存前核对每条日程，请在「写入前确认」中选择「每次确认」。请检查预览是否为明天 15:00–16:00，提醒时间 14:45。只想试用时点取消即可。智能确认可能直接写入日历。

**iPhone 统一更新**　打开「Tocal 偏好设置 → 检查更新」。从 1.0.x 升级时，先替换主指令，再检查一次。新版只提示已安装的入口，每项可单独跳过。使用独立模型连接的用户请保留它。若密钥只填在主指令里，请先确认能再次取用。[查看升级步骤](integrations/ios-shortcut/README.md#如何更新)

## 常用操作

- 在预览中切换全天日程，或修改标题、地点和时间。具体日期与「今天」「明天」冲突时，优先使用写出的日期。
- 一次复制多条安排，每条单独一行，核对后勾选需要的日程。
- iPhone 默认只写入日历。需要撤销功能时，在「日程偏好 → 撤销记录」中开启。
- Mac 从菜单栏撤销最近添加的一批。iPhone 复制 `Tocal 设置` 再运行主指令，可调整偏好、检查更新或撤销。复制 `Tocal 自检` 可离线查看版本与本地日期。

### iPhone 可选入口

只安装主指令即可使用。以下文件按需添加，请保留原名。

| 快捷指令 | 用途 |
| --- | --- |
| [Tocal 偏好设置](https://raw.githubusercontent.com/waiting510510/apple-calendar/main/integrations/ios-shortcut/release/Tocal%20偏好设置.shortcut) | 直接进入设置、测试连接、检查更新 |
| [Tocal 撤销](https://raw.githubusercontent.com/waiting510510/apple-calendar/main/integrations/ios-shortcut/release/Tocal%20撤销.shortcut) | 先在「日程偏好」开启撤销记录，可从控制中心撤销最近一次添加 |
| [Tocal 模型连接](https://raw.githubusercontent.com/waiting510510/apple-calendar/main/integrations/ios-shortcut/release/Tocal%20模型连接.shortcut) | 单独保存密钥，替换主指令时保留。安装后需[手动启用](integrations/ios-shortcut/README.md#升级时保留密钥) |

## 隐私与费用

大模型模式需要自己的 API Key，服务商可能收费。图片先在本机识别，文字和解析所需的时间、偏好会发送给所选服务商。请先移除验证码、密码或其他不宜外发的内容。模型可能误判，请核对重要日程。

Mac 将密钥保存在钥匙串。iPhone 可每次输入，也可填在快捷指令的文本动作中。**已填写的密钥在编辑器中明文可见，可能随 iCloud 同步。请勿分享个人副本。** 启用独立连接后，其他快捷指令也可能调用该模型并消耗额度。

## 开发与验证

在 macOS 上安装 Xcode 命令行工具和 Python 3，在仓库根目录执行以下命令。

```bash
bash tests/run.sh
python3 integrations/ios-shortcut/test_build.py
./build.sh
```

[Mac 打包](Tocal/README.md#构建和验证) · [生成快捷指令](integrations/ios-shortcut/README.md#在-mac-上重新生成) · [iPhone 验收单](integrations/ios-shortcut/ACCEPTANCE.md) · [发行记录](https://github.com/waiting510510/apple-calendar/releases)

仓库另含 [Python 命令行工具](tocal.py)、[OpenClaw 技能](SKILL.md) 和 [Hammerspoon 示例](integrations/hammerspoon/init.lua)。使用 Mac 应用或 iPhone 快捷指令时无需安装这些工具。

[MIT License](LICENSE)
