# 客户端与数据

从菜单栏或工作室的右键菜单打开「设置」。所有改动自动保存。

- **[客户端](images/Pier06-Connections.png)** 决定读取哪些会话。默认开启 Codex 和 Antigravity。点文件夹可以指定目录或恢复默认位置。关闭某个客户端后，工作室停止监听该来源，并移除相应的成员和读数。
- **[模型与角色](images/Pier06-Models.png)** 决定展示哪些成员、汇总哪些用量。九个模型系列和「包含未识别的其他模型」默认都开启。模型筛选对所有已启用的客户端生效，账户额度仍按服务商提供的周期显示。

例如，一个 OpenCode 会话从 Claude 切换到了 DeepSeek。如果只勾选 Claude，当前的 DeepSeek 成员会隐藏，之前由 Claude 产生的输出仍计入今天的 Claude 用量。

## 默认目录

手动选择的目录优先，其次是应用进程能读取的环境变量，最后使用下表中的默认目录。`~` 代表当前用户的主目录。路径变量（如 `CODEX_HOME`）可使用绝对路径或以 `~/` 开头的路径。如果变量只在终端中生效，从 Finder 启动时可在「设置 → 客户端」手动选择目录。

| 桌牌 | 客户端 | 默认目录 | 读取范围 |
| --- | --- | --- | --- |
| G | Codex | `~/.codex` | 状态库、回合索引、普通和压缩会话日志 |
| A | Antigravity | `~/.gemini` | 桌面、CLI、IDE 会话库，共用一个开关 |
| C | Claude Code 与 Desktop | `~/.claude/projects` | 本地编程会话与子会话，含 Desktop 写到该目录的记录 |
| D | DeepSeek Harness | `~/.dsh/sessions` | 新旧命名的普通或 Zstandard 压缩会话 |
| ✦ | Gemini CLI | `~/.gemini/tmp` | `chats` 下的 JSONL 和 JSON，默认也查找 `~/.cache/.gemini/tmp` |
| O | OpenCode 2 | `~/.local/share/opencode` | `opencode.db` 的 `session_v2` 和 `session_message` |
| K | Kimi Code CLI | `~/.kimi-code/sessions` | TypeScript v2 的主会话和协作成员 `wire.jsonl` |
| Q | 千问 Go | `~/Library/Application Support/Qianwen/qwen-agent` | 本机项目的 `thread-events.jsonl`，采用服务商报告的输出 |
| Z | ZCode | `~/.zcode/cli/db` | `db.sqlite` 的 `model_usage` 与近期消息 |
| X | Grok Build | `~/.grok/sessions` | 读取 `updates.jsonl`，摘要可用后统计主会话和普通分支，子任务保留状态 |
| M | MiniMax Code | `~/.minimax` | 本地模式的 `v2/sqlite/runtime-state.sqlite`，自动查找 `~/.minimax-<配置>`，包含已结算的顾问调用 |
| P | Pi Coding Agent | `~/.pi/agent/sessions` | 本地会话和协作会话，自动加上 `settings.json` 的 `sessionDir` 和 `PI_CODING_AGENT_SESSION_DIR` |
| B | CodeBuddy Code | `~/.codebuddy/projects` | 本地项目会话与子会话 |
| W | WorkBuddy | `~/.workbuddy/projects` | 本地项目会话与子会话，自动查找国际版 `~/.workbuddy-ai/projects`，跳过 `cloud` 镜像 |

## 读取状态

在「设置 → 客户端」查看每个来源的状态。

| 状态 | 含义与排查方法 |
| --- | --- |
| 可读取 | 已找到可访问的数据。若工位仍为空，检查模型筛选和最近活动时间。点码头前梁上的船锚可展开已下班成员。 |
| 仅会话 | 索引暂时不可用，仍能直接读取会话日志。 |
| 未发现 | 检查目录是否正确，确认客户端已在本机写入会话。仅在云端运行的任务无法显示。 |
| 暂不可读 | 检查目录与文件的访问权限。 |
| 格式有变 | 当前解析器不识别该格式。客户端升级后可能需要更新适配代码。 |
| 未开启或检测中 | 确认已勾选来源，等待首次扫描完成。 |

会话缺少模型名时，应用优先使用客户端默认系列。如果没有默认系列，或客户端报告了无法识别的模型名，则由「包含未识别的其他模型」控制是否显示。角色选择见[模型与造型](artwork.md#模型与造型)。

工作中的会话连续 10 分钟没有更新会标记为待核实。长时间静默的命令也可能触发这一状态。客户端没有写入明确的等待、协作或部署事件时，工作室可能无法识别相关动作。

## 速度与用量

| 指标 | 计算方式 |
| --- | --- |
| 实时速度 | 最近 3 秒内的平均输出，单位为 tok/s。已完成的响应按与窗口重叠的时长分摊，时长不足半秒的按半秒计算。缺少起点、结束早于开始或时长超过 15 分钟的记录只计入累计量。 |
| 生成中速度 | 依次参考该成员、同一模型和同一客户端的近期记录估算。客户端批量写入可能造成延迟。估算值不会计入今日用量。 |
| 今日输出 | 按响应结束时间归入 Mac 的本地日期。仅统计所选客户端和模型，去除重复回放和可识别的继承记录。Claude 分段回复在收到结束标记后计入。已归档的会话也可能贡献今日输出。 |
| 今日平均 | 今日输出除以从本地零点至今实际经过的秒数，包含空闲时段。 |
| [用量明细](images/Pier06-Today.png) | 总量为输入与输出之和。缓存读写已包含在输入中，推理已包含在输出中。未报告的字段保留为空，不从正文估算。 |

与 [Agent Speed 1.13.2 的统计规则](https://github.com/zoefix/agent-speed/blob/v1.13.2/spec/METRICS.md#63-live-rate)相比，六号码头会估算正在生成的速度，但不会另外为未结算的回复补算速度。Agent Speed 的今日平均按已测响应的总时长计算，六号码头按当天已过时间计算。

同一会话使用顾问或摘要模型时，各次调用按实际模型计量，工位仍显示主模型。码头成员按所选方式分组，墙屏的总量始终覆盖所有符合筛选条件的会话。

## 额度与重置

- **Codex** 使用客户端写入会话记录的额度周期。
- **Antigravity** 启用此来源后，当 Antigravity 应用正在运行、有活跃会话、挂钟正在显示它的额度，或打开设置中的额度页时，Pier 06 会调用本机命令 `agy usage --json`。两次查询至少间隔 5 分钟，失败后等 15 分钟重试。应用先按进程 `PATH` 中的绝对路径查找命令，再尝试 `~/.local/bin`、`/opt/homebrew/bin` 和 `/usr/local/bin`。CLI 可能通过已登录的账户访问服务端。更换会话目录不会改变 CLI 的登录账户。
- 其他客户端可以显示速度和用量。智能模式选中不提供额度的来源时，挂钟会收起对应读数。

重置时间按 Mac 本地时间显示。Antigravity 查询成功但某组额度缺失时，沿用该组上次的读数并标星。到重置时间、距上次读数满 24 小时、查询失败或退出应用时，沿用值失效。没有可用读数或重置时间时显示 `--`。

## 本机数据与隐私

会话信息在本机处理。读取范围包括项目目录末级名称、索引里的会话标题、角色关系、动作类型、模型、时间和用量。解析器在内存中处理会话行，可能接触同一行内的正文和工具数据。应用不保存原始日志或标题，不直接读取账号密钥。窗口按显示器记住位置，靠边时保留边距，居中时保留相对位置。应用偏好记录已选来源、指定的目录、模型筛选、窗口及显示设置、额度组选择和用本地散列键关联的工位与装扮。

机房动作依据 Codex 当前回合的最新事件和 Antigravity 步骤元数据判断。应用匹配工具名或命令开头的程序名，只保留动作类型和短期时间记录。嵌在脚本内部、间接调用或尚未写入日志的操作可能无法识别。

共享屏幕前，可在「设置 → 工作室」打开「隐藏项目名、成员名和会话标题」。场景定位权限和位置缓存见[场景光线](usage.md#场景光线)。

## 支持范围

全部 14 个客户端均使用 [Agent Speed 1.13.2 的测试数据](https://github.com/zoefix/agent-speed/tree/v1.13.2/spec/fixtures)做过[离线回放](testing.md#可选的客户端样本回放)。其中 Codex 和 Antigravity 还在 macOS 上验证了本机会话读取。日志格式、目录权限或客户端升级仍可能影响实机接入。上游也说明 [WorkBuddy](https://github.com/zoefix/agent-speed/blob/v1.13.2/spec/METRICS.md#L1282-L1286) 和 [CodeBuddy Code](https://github.com/zoefix/agent-speed/blob/v1.13.2/spec/METRICS.md#L2377-L2385) 的验证主要依据程序代码和样本。

[接入实现](architecture.md#客户端适配)列出了各格式的解析和去重规则。[测试说明](testing.md#可选的客户端样本回放)提供离线回放命令。
