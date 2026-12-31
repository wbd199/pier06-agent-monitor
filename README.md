# Pier 06 · 六号码头

Pier 06 是 macOS 上的 AI Agent 监控工具。它把 Codex、Antigravity、Claude Code 等客户端的会话变成海边工作室里的像素角色。看一眼桌面，就知道谁在工作、谁在等你确认。

[下载与安装](#下载与安装) · [支持的 14 个客户端](docs/clients.md#默认目录) · [使用指南](docs/usage.md) · [数据与隐私](#数据与隐私)

![海边工作室里，两位成员正在开会，另一位在机柜前工作](docs/images/Pier06.gif)

[静态图](docs/images/Pier06.png) · [24 秒全景](docs/images/Pier06-in-motion.mp4) · [黄昏](docs/images/Pier06-Dusk.png) · [夜晚](docs/images/Pier06-Night.png) · [换班](docs/images/Pier06-Shift.mp4) · [角色一览](docs/images/Pier06-Crew.png)

- **工位**　绿灯表示正在工作，黄色问号表示需要确认。点击角色或桌牌，查看[会话详情](docs/images/Pier06-Members.png)。
- **左上角的墙屏**　悬停查看各客户端的[实时速度和今日输出](docs/images/Pier06-Monitor.png)。点击「今日输出」查看 Token 用量明细。
- **右上角的挂钟**　悬停查看 Codex 和 Antigravity 的[额度使用进度与重置时间](docs/images/Pier06-Reset.png)。墙屏和挂钟的浮窗都可以单独置顶。

六个工位留给最近活跃的成员。去开会、去机房或在海边钓鱼时，工位仍然保留。六席都在忙时，新成员可以边工作边等座，任务和用量照常统计。

## 下载与安装

适用于搭载 Apple 芯片或 Intel 处理器的 Mac，需要 **macOS 14 或更高版本**。

### 安装包与更新

[下载正式版 ZIP](https://github.com/wbd199/pier06-agent-monitor/releases/latest/download/Pier06-macOS.zip) · [全部版本与校验文件](https://github.com/wbd199/pier06-agent-monitor/releases)

**抢先体验画中画**　[1.1.0-alpha.1 预发布版](https://github.com/wbd199/pier06-agent-monitor/releases/tag/v1.1.0-alpha.1)新增画中画和更新渠道。1.0.0 用户需要从发布页手动下载一次。安装后在「设置 → 软件更新」选择「抢先体验」，即可继续接收 Alpha 和正式版。默认渠道只接收正式版。

解压后将 `Pier 06.app` 拖到「应用程序」并打开。

**首次打开**　1.0.0 和 1.1.0-alpha.1 使用本地临时签名，未经过 Apple 公证。若 macOS 提示无法验证开发者，请先确认安装包来自上方的官方仓库并核对 SHA-256。确认信任后，可按 [Apple 的说明](https://support.apple.com/zh-cn/102445)在「系统设置 → 隐私与安全性」中选择「仍要打开」。

应用默认每 6 小时检查一次更新。菜单栏出现 ↑ 时，点开菜单选择「查看更新」，确认后才会下载。也可以右键工作室选择「检查更新…」，或在「设置 → 软件更新」关闭自动检查。

### 从源码安装

请使用包含 Swift 6.0 或更高版本编译器的 Xcode。若 Pier 06 已在运行，请先从菜单栏退出。在包含 `Package.swift` 的项目根目录执行以下命令，首次构建会下载 Sparkle。

```sh
PIER06_APP="/Applications/Pier 06.app" ./Scripts/package.sh &&
  open -g "/Applications/Pier 06.app"
```

## 首次使用

点击菜单栏的锚图标或读数，选择「设置」。默认开启 Codex 和 Antigravity，显示全部模型。一个主会话对应一名成员。

- 在「客户端」勾选其他来源，如 Gemini CLI 或 OpenCode。
- 在「模型与角色」筛选要显示的模型。
- 右键工作室，在「员工分组」中切换为[按项目或客户端分组](docs/usage.md#员工分组与换班)。
- 屏幕空间有限时，右键开启[画中画](docs/usage.md#画中画)。鼠标悬停可展开工作室，拖到屏幕左右边缘可收成一块木牌。

全部 14 个客户端均通过[离线样本验证](docs/clients.md#支持范围)，其中 Codex 和 Antigravity 还在 Mac 上做过实机验证。

**工位是空的？** 上方动图使用模拟会话。Pier 06 只显示能在本机读到的会话。先在已开启的客户端发起一个任务，再到「设置 → 客户端」检查[会话目录和读取状态](docs/clients.md#读取状态)。

## 数据与隐私

Pier 06 在本机以只读方式解析会话记录，不会回复消息、批准操作或中断任务。解析时可能读到同一条记录中的正文和工具数据。应用不另存原始日志或会话标题。详见[本机数据与隐私](docs/clients.md#本机数据与隐私)。

- **联网**　检查更新时从 GitHub Releases 获取签名清单，不发送会话、项目名或用量。查询 Antigravity 额度时，本机 CLI 可能通过已登录的账户访问服务端。
- **定位**　场景光线默认按固定时间变化。只有选择「跟随所在地」才会请求大致位置。
- **屏幕共享**　在「设置 → 工作室」打开「隐藏项目名、成员名和会话标题」，设置中的会话目录也会一起隐藏。

## 文档

| 主题 | 内容 |
| --- | --- |
| [工作室使用指南](docs/usage.md) | 状态灯、桌面操作、数据大屏、额度、分组和场景光线 |
| [客户端与数据](docs/clients.md) | 默认目录、模型筛选、用量计算、隐私和常见问题 |
| [代码结构](docs/architecture.md) | 从本地事件到工位、动作和画面的处理流程 |
| [构建与测试](docs/testing.md) | 本地打包、自动化测试、场景预览和[性能测量](docs/testing.md#性能测量) |
| [发布更新](docs/releases.md) | 通用安装包、签名、公证和 GitHub Releases |
| [美术与署名](docs/artwork.md) | 原画、角色图集、动作帧和参考作品 |

## 许可与致谢

Pier 06 自有源代码、测试和构建脚本采用 [MIT 许可证](LICENSE)。第三方代码沿用各自的许可证。场景、角色图集、图标、截图和视频不在 MIT 授权范围内。

部分会话解析、测速与额度读取代码来自 [Agent Speed v1.13.2](https://github.com/zoefix/agent-speed/tree/v1.13.2/macos/Sources/AgentSpeedCore)，详见[复用范围与许可](ThirdParty/AgentSpeed/README.md)。压缩日志由 [Zstandard](ThirdParty/Zstandard/README.md) 解码。应用更新使用 [Sparkle 2.11.2](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.2)。三者的许可证均随应用分发。

工作室角色参考了 ZipZipPipe 的视频、JerryZRic 的社区设定图和 SelinLee 的 Q 版三视图。具体来源与使用说明见[作品出处](docs/artwork.md#作品出处)。
