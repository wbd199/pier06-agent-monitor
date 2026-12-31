# Pier 06 · 六号码头

[![Release](https://img.shields.io/github/v/release/wbd199/pier06-agent-monitor?color=08766d)](https://github.com/wbd199/pier06-agent-monitor/releases/latest)
[![ZIP downloads](https://img.shields.io/github/downloads/wbd199/pier06-agent-monitor/Pier06-macOS.zip?label=ZIP%20downloads&color=147d92&displayAssetName=false)](https://github.com/wbd199/pier06-agent-monitor/releases)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-35485d)
[![Code license: MIT](https://img.shields.io/badge/code-MIT-b86329)](LICENSE)

六号码头是一款 macOS 桌面 AI Agent 监控工具。Codex、Antigravity、Claude Code 等客户端的会话会化身为海边工作室里的像素角色。看一眼桌面，就知道谁在写代码、谁在开会、谁在等你确认。

**[下载 macOS 版](https://github.com/wbd199/pier06-agent-monitor/releases/latest/download/Pier06-macOS.zip)** · [安装说明](#下载与安装) · [使用指南](https://github.com/wbd199/pier06-agent-monitor/blob/v1.2.0/docs/usage.md) · [支持的客户端](#支持的客户端) · [English](README.en.md)

![六号码头的日常，两位成员在开会，另一位在机柜前工作](docs/images/Pier06.gif)

[24 秒全景](docs/images/Pier06-in-motion.mp4) · [换班动画](docs/images/Pier06-Shift.mp4) · [模型娘](docs/images/Pier06-Crew.png) · [九种猫猫与花纹](docs/images/Pier06-Cats.png) · [工位动作](docs/images/Pier06-DeskActions.png)

## 核心功能

- **六个工位**　最近活跃的成员保留座位，空闲时会看书、玩街机或钓鱼。六席全忙时，新成员边工作边等座，任务和用量照常统计。
- **三种分组**　默认一个主会话对应一名成员。也可以在每个客户端内按项目合并会话，或让每个客户端只显示一名成员。
- **实时读数**　菜单栏可显示任务数或每秒输出的 Token 数，速度可看合计或指定客户端。鼠标移到左上角的墙屏，查看各客户端的实时速度、今日平均和今日输出。
- **额度与重置**　悬停右上角的挂钟，查看 Codex 和 Antigravity 的额度进度及重置时间。[墙屏和挂钟的浮窗](docs/images/Pier06-Boards.png)可分别置顶。
- **昼夜变化**　海面、窗外和室内灯光随时间渐变。默认按固定时间切换，也可手动选择城市，或跟随所在地的日出日落。

## 小屏幕上的工作室

![悬停展开画中画，移开后缩回。把小窗拖到屏幕右侧收成木牌，再悬停展开](docs/images/Pier06-WindowModes.gif)

- **[画中画](https://github.com/wbd199/pier06-agent-monitor/blob/v1.2.0/docs/usage.md#画中画)**　右键工作室，选择「画中画」，缩成 192 × 128 点的[小窗](docs/images/Pier06-Picture.png)。悬停或单击即可展开，展开尺寸与普通窗口共用。查看成员和用量时保持展开，移开鼠标后缩回原位。
- **[贴边收纳](https://github.com/wbd199/pier06-agent-monitor/blob/v1.2.0/docs/usage.md#贴边收纳)**　普通窗口和画中画都能用。右键开启后，拖到屏幕左侧或右侧，松手就会缩成[木牌](docs/images/Pier06-EdgeTab.png)。收纳时暂停场景动画，仍显示工作中、待确认、异常数量和实时总速度。重新悬停或单击可展开，拖离边缘即可恢复原窗口。

## 工作室一览

| [黄昏](docs/images/Pier06-Dusk.png) | [夜晚](docs/images/Pier06-Night.png) |
| :---: | :---: |
| ![夕阳下的海面和工作室](docs/images/Pier06-Dusk.png) | ![入夜后亮起的吊灯和码头](docs/images/Pier06-Night.png) |

把鼠标移到左上角的墙屏，点击浮窗里的「置顶」，再移到右上角的挂钟，就能同时查看实时速度、今日输出、已用额度和重置时间。

[![鼠标悬停墙屏查看各客户端的输出，置顶后悬停挂钟展开额度与重置时间](docs/images/Pier06-Boards.gif)](docs/images/Pier06-Boards.png)

演示使用模拟会话。查看[成员详情](https://github.com/wbd199/pier06-agent-monitor/blob/v1.2.0/docs/images/Pier06-Members.png) · [夜间名册](docs/images/Pier06-Members-Night.png) · [今日用量](https://github.com/wbd199/pier06-agent-monitor/blob/v1.2.0/docs/images/Pier06-Today.png) · [额度与重置](docs/images/Pier06-Reset.png)

## 下载与安装

需要 **macOS 14 或更高版本**，支持 Apple 芯片和 Intel Mac。

### 安装包与更新

1. 从 [GitHub Releases](https://github.com/wbd199/pier06-agent-monitor/releases/latest) 下载 `Pier06-macOS.zip`，同页提供 `SHA256SUMS.txt` 供校验。
2. 解压后将 `Pier 06.app` 拖到「应用程序」并打开。

**首次打开**　1.2.0 使用本地临时签名，未经过 Apple 公证。若 macOS 提示无法验证开发者，请先确认安装包来自官方仓库并核对 SHA-256。确认信任后，可按 [Apple 的说明](https://support.apple.com/zh-cn/102445)在「系统设置 → 隐私与安全性」中选择「仍要打开」。

应用默认每 6 小时检查更新，确认后才会下载。也可以右键工作室选择「检查更新…」。下载链接和应用内更新都跟随最新发布版本，可能包含标有 Alpha 或 Beta 的测试版。

### 从源码安装

使用包含 Swift 6.0 或更高版本编译器的 Xcode。先退出正在运行的六号码头，再在项目根目录执行以下命令。首次构建会下载 Sparkle。

```sh
PIER06_APP="/Applications/Pier 06.app" ./Scripts/package.sh &&
  open -g "/Applications/Pier 06.app"
```

## 快速开始

**界面语言。** 默认跟随 macOS 的首选语言，也可以在「设置 → 工作室 → 语言」中[切换 11 种语言](docs/usage.md#界面语言)，立即生效。

**角色风格。** 在「设置 → 模型与角色 → 角色风格」中切换模型娘和[猫猫](docs/artwork.md#猫猫)。每个模型对应一个猫品种，同一模型的成员用花纹区分。切换时保留工位和任务。

1. **选择客户端。** 点击菜单栏的锚图标或读数，打开「设置 → 客户端」。默认开启 Codex 和 Antigravity。在「模型与角色」中可筛选模型。
2. **发起任务。** 在已开启的客户端中启动一个本地会话。绿灯表示工作中，黄色问号表示待确认，红色感叹号表示失败。点击角色或桌牌查看详情。
3. **调整视图。** 右键工作室，在「员工分组」中切换会话、项目或客户端。点击码头前梁的船锚查看全部成员。

若要在登录 Mac 时自动打开工作室，请在「设置 → 工作室 → 启动与窗口」开启「登录时自动启动」。默认关闭。

**工位是空的？** 只有客户端在本机写入会话记录后，六号码头才能显示成员。请检查[会话目录和读取状态](docs/clients.md#读取状态)，再确认对应模型已勾选。

## 支持的客户端

| 验证方式 | 客户端 |
| --- | --- |
| Mac 实机与离线样本 | Codex、Antigravity |
| 离线样本 | Claude Code 与 Claude Desktop、DeepSeek Harness、Gemini CLI、OpenCode 2、Kimi Code CLI、千问 Go、ZCode、Grok Build、MiniMax Code、Pi Coding Agent、CodeBuddy Code、WorkBuddy |

共支持 14 个来源，Claude Code 与 Claude Desktop 共用一个入口。各客户端提供的数据不同，详见[默认目录](docs/clients.md#默认目录)和[支持范围](docs/clients.md#支持范围)。

## 数据与隐私

- **本机只读**　六号码头在本机解析会话记录，可能读到同一条记录中的正文和工具数据。应用不另存原始日志或会话标题，也不会替你回复、批准操作或中断任务。
- **联网与定位**　检查更新时从 GitHub 获取签名清单，不发送会话、项目名或用量。查询 Antigravity 额度时，本机 CLI 可能通过已登录账户联网。只有选择「跟随所在地」才会请求大致位置。
- **共享屏幕**　在「设置 → 工作室」开启「隐藏项目名、成员名和会话标题」，设置中的会话目录也会隐藏。

## 文档

[工作室使用指南](https://github.com/wbd199/pier06-agent-monitor/blob/v1.2.0/docs/usage.md) · [客户端与数据](docs/clients.md) · [美术与角色](docs/artwork.md)

[代码结构](docs/architecture.md) · [构建与测试](docs/testing.md) · [发布流程](docs/releases.md) · [版本记录](https://github.com/wbd199/pier06-agent-monitor/releases)

## 参与贡献

欢迎通过 [Issues](https://github.com/wbd199/pier06-agent-monitor/issues) 反馈问题、分享客户端兼容性结果或提出建议。报告问题时，请附上 macOS、六号码头和客户端版本，以及复现步骤、预期和实际结果。请隐去项目名和个人路径，避免上传原始会话记录或密钥。

提交 [Pull Request](https://github.com/wbd199/pier06-agent-monitor/pulls) 时，请说明改动和验证方式。界面调整可以附上使用模拟会话的截图，客户端适配可以附上脱敏的最小样本。

## 致谢

部分会话解析、测速与额度读取代码来自 [Agent Speed v1.13.2](https://github.com/zoefix/agent-speed/tree/v1.13.2/macos/Sources/AgentSpeedCore)，详见[复用范围与许可](ThirdParty/AgentSpeed/README.md)。压缩日志由 [Zstandard](ThirdParty/Zstandard/README.md) 解码，应用更新使用 [Sparkle 2.11.2](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.2)。三者的许可证均随应用分发。

工作室角色参考了 ZipZipPipe 的视频、JerryZRic 的社区设定图和 SelinLee 的 Q 版三视图。详见[作品出处](docs/artwork.md#作品出处)。

## 许可证

六号码头自有的源代码、测试和构建脚本采用 [MIT 许可证](LICENSE)。第三方代码沿用各自的许可证。场景、角色图集、图标、截图和视频不在 MIT 授权范围内。
