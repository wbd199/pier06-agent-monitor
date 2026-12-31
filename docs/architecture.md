# 代码结构

[Package.swift](../Package.swift) 定义两个 Swift 目标和一个 C 目标。`Pier06` 是 macOS 菜单栏应用，`Pier06Core` 负责读取本机会话和计算状态，`CZstd` 负责解码 Zstandard 压缩日志。只有应用目标依赖 Sparkle。

## 目录

| 路径 | 职责 |
| --- | --- |
| [Sources/Pier06](../Sources/Pier06/) | 应用入口、窗口、场景、角色、设置和预览 |
| [Sources/Pier06Core](../Sources/Pier06Core/) | 客户端接入、事件处理、用量和工位分配 |
| [Tests](../Tests/) | 核心逻辑测试和场景测试，运行方法见[构建与测试](testing.md) |
| [Artwork](../Artwork/) | 概念原画和构建所需的 PNG，详见[美术资源](artwork.md) |
| [Resources](../Resources/) | 各语言的界面文案和系统定位权限说明 |
| [Scripts](../Scripts/) | 组装应用包、生成图标、签名和[生成更新清单](releases.md) |
| [ThirdParty](../ThirdParty/) | 第三方来源说明、许可证和 Zstandard 解码器 |
| [docs](./) | 使用指南、技术说明和[预览媒体](images/) |

[AppUpdates](../Sources/Pier06/App/AppUpdates.swift) 为菜单栏、右键菜单和设置提供同一个 Sparkle 更新会话。更新检查与会话监听相互独立，预览、状态查询和窗口自检都不启动更新服务。

## 从会话到画面

1. [main.swift](../Sources/Pier06/main.swift) 读取接入设置。[Desktop](../Sources/Pier06/App/Desktop.swift) 建立菜单栏、工作室窗口和状态监听。命令行预览及窗口自检入口在 [Preview](../Sources/Pier06/Preview/)。
2. [Monitor](../Sources/Pier06Core/Monitoring/Monitor.swift) 在串行队列中处理文件变动，定时触发 [Reader](../Sources/Pier06Core/Monitoring/Reader.swift) 补查索引和追加记录。Antigravity 额度命令在独立队列执行。
3. [Clients](../Sources/Pier06Core/Clients/) 解析各客户端的会话和工具事件。[Usage](../Sources/Pier06Core/Usage/) 汇总速度、今日用量和额度。读取结果组成 [Snapshot](../Sources/Pier06Core/Model/Agent.swift)，界面只接收快照。
4. [Studio](../Sources/Pier06/Scene/Studio.swift) 根据[员工分组](../Sources/Pier06Core/Model/EmployeeGroup.swift)组织成员。[Seating](../Sources/Pier06Core/Model/Seating.swift) 分配工位和装扮，[Movement](../Sources/Pier06/Characters/Movement.swift) 计算目的地、路线和换班次序。
5. [StudioView](../Sources/Pier06/App/StudioView.swift) 绘制场景、角色和读数。大屏、挂钟和成员详情使用 [Panels](../Sources/Pier06/Panels/) 中的视图。显示选项和来源开关由 [Settings](../Sources/Pier06/Settings/) 管理。

## 客户端适配

[ConnectionPlan](../Sources/Pier06Core/Monitoring/Connections.swift) 分开处理客户端开关、目录和模型筛选。客户端决定读取范围，模型决定展示和汇总范围。例如，Antigravity 的桌面、CLI 和 IDE 共用一个开关，同一会话出现在多个入口时取较新状态。

`Platform.storage` 按数据存放方式选择读取流程。Codex 和 Antigravity 使用索引与会话文件，OpenCode、ZCode 和 MiniMax 使用 SQLite，其余客户端使用日志。是否能查询额度单独判断。

- **Codex** 从 `state_5.sqlite`、`thread_history_1.sqlite` 和 JSONL、JSONL.zst 文件读取。目录监听可发现尚未进入索引的会话。缺少回合索引和 `task_started` 时，需看到本会话的模型输出或工具调用才判断开工。已归档会话不占工位，状态库仍指向可读日志时，当天用量仍可计入。
- **Antigravity** 从 `antigravity`、`antigravity-cli`、`antigravity-ide` 目录下的 `conversation_summaries.db` 与会话库读取。摘要缺失时，使用步骤元数据补查。

部分扫描器、文件监听和速率计算来自 [Agent Speed v1.13.2](https://github.com/zoefix/agent-speed/tree/5664ed334afbb8dec4393f4d89ed6b313e2b3f84/macos/Sources/AgentSpeedCore)。[选用的 Swift 源码](../Sources/Pier06Core/AgentSpeed/)随 Pier06Core 一起编译，来源与修改范围见[第三方说明](../ThirdParty/AgentSpeed/README.md)。

| 其他客户端 | 解析方式 | 关键行为 |
| --- | --- | --- |
| Claude Code 与 Desktop | 本地会话解析 | 先读修改时间较早的会话。按消息 ID 合并分段和更正。重放历史记录时，已中断的回合保持结束状态。 |
| DeepSeek Harness | DshLine 和压缩流 | 同时读取普通和压缩日志，忽略重复写入的回复，避免误判下一次生成的状态。 |
| Gemini CLI | GeminiLine | 支持 JSON 和 JSONL，处理检查点更正、回滚、工具结束和子任务完成事件。通过 `.project_root` 获取项目名。 |
| OpenCode 2 | 只读 SQLite | 上下文压缩调用按其自身模型计量，保留当前员工模型和工作状态。 |
| Kimi Code CLI | v2 wire 事件 | 按 `agentId` 区分来源，合并消息与步骤镜像，从 `state.json` 补项目名。 |
| 千问 Go | 第二版事件 | 仅统计服务商用量，排除隐藏账户、无效时间和重复工具结果。保留实际报告的推理量。 |
| ZCode | 只读 SQLite | 支持两种数据库结构。只累计已结束的 `model_usage`，输入已含缓存。 |
| Grok Build | 本地会话解析 | 通过摘要识别父子关系，排除子任务重复用量，普通分支按调用去重，各模型单独统计。 |
| MiniMax Code | 只读 SQLite | 使用 MinimaxMessage 和 MinimaxAdvisor 解析消息与顾问调用，跨配置去重，按完成时间计量。 |
| Pi Coding Agent | PiLine 和工具 ID 解析 | 自动补充自定义目录，统计工具、压缩、分支摘要等调用，按条目和时间识别分支副本。 |
| CodeBuddy Code | WorkBuddyLine 和 WorkBuddyUsage | 与 WorkBuddy 共用会话格式。时间戳异常时仍保留有效用量，忽略已放弃的片段。 |
| WorkBuddy | 与 CodeBuddy 共用解析器 | 识别国际版目录，跳过云端镜像。并行工具全部返回后，成员恢复生成状态。 |

来源开关和目录选择参考 Agent Speed 1.13.2 的 [AppSettings](https://github.com/zoefix/agent-speed/blob/v1.13.2/macos/Sources/AgentSpeed/Settings/AppSettings.swift#L71-L81)。文件布局和计数参考同一版本的[来源发现与会话规范](https://github.com/zoefix/agent-speed/blob/v1.13.2/spec/METRICS.md#L21-L65)。各来源的默认路径和测量方式见[客户端与数据](clients.md)。

## 工位与动作

工位归属、角色位置和任务状态独立计算。协作成员可以临时进入会议区，主会话去机房或休闲时仍保留原工位。等待用户操作的时间不计入空闲。

| 成员开工时 | 工位分配 |
| --- | --- |
| 有空位 | 直接入座 |
| 六席都有归属，有人空闲 | 空闲最久的成员下班，新人接替 |
| 六位成员都在工作或等待确认 | 新成员在工区等座，首位完工者让位。多人等座时按到达顺序补位 |
| 等座者先完工 | 退出等候，短暂休闲后下班，原有六席不变 |

分组切换时，[换班动画](images/Pier06-Shift.mp4)按当前位置安排离场次序，最后一人离开后按最新状态进场。普通任务更新不触发全员换班。三种模式各自保存工位。

## 图层与更新频率

- [场景](../Sources/Pier06/Scene/)以固定的斜俯视角绘制。打包时合成[无字背景](images/Pier06-Background.png)，工位状态改变时只更新文字和灯。走到桌前的人物遮住桌牌，走到桌后时桌牌可见。悬浮框位于最上层。
- 背景和动画各自按当前屏幕的像素密度绘制位图，通过 `updateLayer()` 交给窗口合成器。动画逐帧替换，背景无需跟随动画重画。桌牌、挂钟、墙屏和码头读数只重绘各自的区域。
- [光线](../Sources/Pier06/Lighting/)根据固定时间或日出日落调整窗外、室内照明和水面。挂钟使用 Mac 本地时间。
- 正常显示时，监控每 0.5 秒检查一次，并响应文件事件。人物原地活动时每秒 5 帧，走动、换班、工位随机动作和完工庆祝时提高到每秒 10 帧。低电量模式下保持每秒 5 帧。工位图像缓存上限为 2 MiB。
- [画中画](../Sources/Pier06/App/PictureInPicture.swift)复用工作室窗口和场景。小窗每秒 5 帧，悬停和移出使用单次计时器，展开与缩回由 Core Animation 缩放图层。普通窗口和画中画共用贴边收纳开关。收纳为[侧边木牌](../Sources/Pier06/Scene/Miniature.swift)时停止场景动画并释放绘图缓存，木牌复用现有快照中的状态计数和实时总速度。
- 窗外和码头共用[水面绘制逻辑](../Sources/Pier06/Scene/WaterStrip.swift)，普通窗口和展开时每 0.4 秒更新，小窗每 0.8 秒更新，各自只缓存最近一帧。窗口缩放、屏幕色彩空间或光线变化时重新绘制。海水遮罩只保留当前分辨率。
- [工位动作](../Sources/Pier06/Characters/DeskActions.swift)复用场景时钟和已有活动状态。每个工位只安排下一次小动作。扫读屏幕和短动作期间直接绘制移动中的角色，避免缓存每个位移对应的图像。
- 窗口完全被遮挡时暂停动画并释放绘图缓存，菜单栏仍更新。屏幕休眠或用户会话转到后台时，暂停文件监听、重绘和新的额度查询，约每 30 秒汇总一次本地变动。未读完的记录每隔 250 毫秒补读，单轮最多 16 批。恢复显示时立即重新检查来源。
