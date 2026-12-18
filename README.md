<p align="center">
  <img src="Tocal/Tocal.iconset/icon_128x128@2x.png" width="92" alt="Tocal 日历图标">
</p>
<h1 align="center">Tocal</h1>
<p align="center"><strong>复制一条通知，添加到 Apple 日历。</strong><br>
文字和截图都可以。Tocal 帮你整理时间、地点、备注和提醒。</p>

<p align="center">
  <a href="https://github.com/waiting510510/apple-calendar/releases/download/v1.3.1/Tocal-1.3.1-universal.dmg"><img src="docs/download-mac.svg" width="216" alt="下载 Mac 通用安装包"></a>
  &nbsp;
  <a href="https://raw.githubusercontent.com/waiting510510/apple-calendar/main/integrations/ios-shortcut/release/Tocal%20%E6%97%A5%E7%A8%8B.shortcut"><img src="docs/download-iphone.svg" width="216" alt="下载 iPhone 快捷指令 Tocal 日程"></a>
</p>
<p align="center">
  <a href="Tocal/README.md">Mac 安装指南</a> ·
  <a href="integrations/ios-shortcut/README.md">iPhone 使用指南</a> ·
  <a href="https://github.com/waiting510510/apple-calendar/releases">版本记录</a>
</p>

## 第一次使用

### Mac

1. [下载 Mac 版 1.3.1](https://github.com/waiting510510/apple-calendar/releases/download/v1.3.1/Tocal-1.3.1-universal.dmg)，打开 DMG，把 Tocal 拖到「应用程序」。适用于 macOS 14 及以上，支持 Apple 芯片和 Intel。
2. 打开 Tocal，选择服务商和模型，填入 API Key 并保存。想先离线试用，可选择「本地」模式。
3. 复制文字或图片，按 **⌥⌘C**。以后点菜单栏的日历加号就能打开设置。

**首次打开提示**　Mac 版使用自签名，未经 Apple 公证。请先核对[校验文件](https://github.com/waiting510510/apple-calendar/releases/download/v1.3.1/Tocal-1.3.1-universal.dmg.sha256)和[首次打开说明](Tocal/README.md#首次打开)。

### iPhone

<img align="right" src="docs/iphone-qr.png" width="124" alt="用 iPhone 扫码下载 Tocal 日程快捷指令">

1. 用 iPhone 扫右侧二维码，或[下载「Tocal 日程」1.1.4](https://raw.githubusercontent.com/waiting510510/apple-calendar/main/integrations/ios-shortcut/release/Tocal%20%E6%97%A5%E7%A8%8B.shortcut)。打开文件，点「添加快捷指令」。**只装这一个就能用。**
2. 运行一次，选择模型、发送方式和密钥用法。需要所选服务商的 API Key，调用可能收费。
3. 复制通知，运行「Tocal 日程」。想用背面轻点，在「设置 → 辅助功能 → 触控 → 轻点背面」中选择轻点两下或三下，绑定「Tocal 日程」。

<br clear="right">

## 试一条日程

只想看效果时，先把「写入前确认」设为「每次确认」，预览后点「取消」。智能确认可能直接添加。

> 2027 年 3 月 16 日下午三点到四点，在三楼会议室开产品评审会。请带预算表，提前 15 分钟提醒。

<p align="center">
  <img src="docs/mac-preview.png" width="390" alt="Mac 日程预览。产品评审会，3 月 16 日 15:00 至 16:00，三楼会议室，14:45 提醒，备注为请带预算表。">
</p>

一次复制多条安排时，每条写一行，识别后勾选需要的日程。也可以在预览里修改原文、调整提醒或改成全天。

## iPhone 可选快捷指令

按需添加，保留原名。已装过「Tocal 模型连接」的用户请保留原件，重新下载替换会清空手填密钥。

| 想做什么 | 添加哪个入口 |
| --- | --- |
| 经常用同一把密钥，更新主指令时保留它 | [Tocal 模型连接](https://raw.githubusercontent.com/waiting510510/apple-calendar/main/integrations/ios-shortcut/release/Tocal%20%E6%A8%A1%E5%9E%8B%E8%BF%9E%E6%8E%A5.shortcut) · [如何启用](integrations/ios-shortcut/README.md#升级时保留密钥) |
| 修改提醒、切换模型或检查更新 | [Tocal 偏好设置](https://raw.githubusercontent.com/waiting510510/apple-calendar/main/integrations/ios-shortcut/release/Tocal%20%E5%81%8F%E5%A5%BD%E8%AE%BE%E7%BD%AE.shortcut) |
| 从控制中心撤销最近添加的日程 | [Tocal 撤销](https://raw.githubusercontent.com/waiting510510/apple-calendar/main/integrations/ios-shortcut/release/Tocal%20%E6%92%A4%E9%94%80.shortcut) · 先在「日程偏好」中开启撤销记录 |

## 常见问题

<details>
<summary><strong>iPhone 下载后没看到「添加快捷指令」怎么办？</strong></summary>

打开「文件 → 下载项」，轻点下载的 `.shortcut` 文件。安装后可在「快捷指令」里搜索 Tocal。若浏览器使用了其他下载位置，请从浏览器的下载列表打开。

</details>

<details>
<summary><strong>如何在发送前改字、保存前确认？</strong></summary>

Mac 可从菜单栏选择「编辑原文后添加」。iPhone 可在「隐私与发送方式」中选择发送前核对原文。只装了主指令时，复制 `Tocal 设置` 再运行「Tocal 日程」就能进入设置。

想逐条检查识别结果，在 Mac 设置或 iPhone「日程偏好」中选择「每次确认」。请核对重要日程的时间和提醒。

</details>

<details>
<summary><strong>已经安装过，如何更新？</strong></summary>

**Mac**　从菜单栏选择「检查更新」。没有该入口时，请用上方 Mac 下载链接手动升级。安装前先退出旧版，再将新版拖入「应用程序」替换。查看 [Mac 更新说明](Tocal/README.md#检查更新)。

**iPhone**　运行「Tocal 偏好设置 → 检查更新」，按提示逐项确认。1.0.x 用户先替换主指令，再检查一次。仅保存在主指令里的密钥请先备份。查看 [iPhone 升级步骤](integrations/ios-shortcut/README.md#如何更新)。

</details>

## 隐私与费用

- **Mac 本地模式**无需 API Key。大模型模式使用你自己的 API Key，费用由所选服务商收取。
- 图片在设备上识别。大模型模式会把日程文字、当前时间和解析需要的设置发给所选服务商。请先移除验证码、密码等敏感内容。
- Mac 把密钥保存在钥匙串。iPhone 可以每次输入。**填在快捷指令编辑器里的密钥明文可见，可能随 iCloud 同步，请勿分享个人副本。** 启用独立连接后，其他快捷指令也可能调用模型并消耗额度。

<details>
<summary><strong>开发、构建与验证</strong></summary>

在 macOS 安装 Xcode 命令行工具和 Python 3，在仓库根目录执行以下命令。

```bash
bash tests/run.sh
python3 integrations/ios-shortcut/test_build.py
./build.sh
```

[Mac 打包](Tocal/README.md#构建和验证) · [生成快捷指令](integrations/ios-shortcut/README.md#在-mac-上重新生成) · [iPhone 验收单](integrations/ios-shortcut/ACCEPTANCE.md)

其他集成包括 [Python 命令行工具](tocal.py)、[OpenClaw 技能](SKILL.md) 和 [Hammerspoon 示例](integrations/hammerspoon/init.lua)。

</details>

[MIT License](LICENSE)
