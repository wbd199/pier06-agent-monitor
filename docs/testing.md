# 构建与测试

在包含 `Package.swift` 的项目根目录运行以下命令。应用支持 macOS 14 及以上版本。项目使用 Swift 6 语言模式和系统 SQLite。请使用包含 Swift 6.0 或更高版本编译器的 Xcode。首次构建时 Swift Package Manager 会按 [Package.resolved](../Package.resolved) 下载 Sparkle。

## 打包

```sh
./Scripts/package.sh
codesign --verify --deep --strict "build/Pier 06.app"
```

默认产物为 `build/Pier 06.app`，使用本地临时签名。设置 `PIER06_UNIVERSAL=1` 可同时编译 Apple 芯片与 Intel 版本。通用 ZIP、签名和更新清单见[发布更新](releases.md)。`PIER06_SCRATCH` 可指定 Swift 构建目录，默认值为 `tmp/swift-build`。`PIER06_APP` 可指定输出路径。目标已存在时，脚本会核对应用名称与标识 `local.pier06.studio`。安装到「应用程序」的命令见[从源码安装](../README.md#从源码安装)。

## 自动化测试

```sh
swift test --disable-keychain -c release --scratch-path tmp/swift-build
```

[核心测试](../Tests/Pier06CoreTests/)覆盖会话发现、客户端解析、用量、分组和工位分配。[工作室测试](../Tests/StudioTests/)覆盖角色尺寸、换班、场景光线、读数面板、偏好设置和[更新配置](../Tests/StudioTests/UpdateTests.swift)。常规测试使用临时目录和模拟会话，不向更新服务器发送请求。

## 可选的客户端样本回放

下载 [Agent Speed v1.13.2 的测试数据](https://github.com/zoefix/agent-speed/tree/5664ed334afbb8dec4393f4d89ed6b313e2b3f84/spec/fixtures)。将下方路径替换为 `spec/fixtures` 目录的绝对路径。测试按当前系统时区核对每日用量。

```sh
AGENT_SPEED_FIXTURES="/path/to/agent-speed/spec/fixtures" \
  swift test --disable-keychain -c release --scratch-path tmp/swift-build
```

[样本回放测试](../Tests/Pier06CoreTests/AgentSpeedFixtureTests.swift)在临时目录中读取样本副本，通过与应用相同的读取入口核对各来源的当日输入、输出、缓存和上报的推理量，同时检查 Codex 的协作关系和活动状态，以及连续替换 MiniMax 数据库时的状态变化。未设置 `AGENT_SPEED_FIXTURES` 时只跳过这一项。

回放覆盖全部 14 个客户端，共核对 186 条已完成响应。测试以每组样本中最后一条有效记录的本地日期作为「今天」，按响应结束时间统计当天用量。千问的部分样本含有上游估算的推理量，Pier 06 只显示服务商实际报告的数值。详见[客户端适配](architecture.md#客户端适配)。

## 窗口自检

```sh
bin="build/Pier 06.app/Contents/MacOS/Pier06"
mkdir -p tmp/check/light tmp/check/dark
"$bin" --check-window tmp/check/light --light
"$bin" --check-window tmp/check/dark --dark
```

[窗口自检](../Sources/Pier06/Preview/WindowCheck.swift)使用内存中的临时设置和虚构会话，检查菜单栏、窗口层级、浮窗、换班、成员详情、用量和设置页。自检不启动会话读取器。客户端页截图只展示默认的 `~/` 路径，不带入个人设置和环境变量中的目录。

如需检查本机客户端的实际读取状态，可运行 `"build/Pier 06.app/Contents/MacOS/Pier06" --status`。该命令只输出来源和汇总状态，不打印项目名或会话标题，也不会查询 Antigravity 额度。

## 导出场景

```sh
bin="build/Pier 06.app/Contents/MacOS/Pier06"
mkdir -p tmp/preview
"$bin" --preview tmp/preview/island.png 624 0 default 2
"$bin" --preview tmp/preview/shift.png 624 15 shift 2
"$bin" --preview tmp/preview/night-boards.png 480 10 boards-night 1
```

`--preview` 后依次填写 PNG 输出路径、窗口宽度（点）、动画时刻（每格 0.1 秒）、场景名和输出倍率。

| 画面 | 可用场景示例 |
| --- | --- |
| 天色与背景 | `dawn`、`default`、`dusk`、`night`、`background`、`background-night` |
| 团队与换班 | `projects`、`clients`、`shift`、`models`、`crowd`、`empty` |
| 角色互动 | `idle`、`meeting`、`leisure`、`terrace` |
| 猫猫 | `cats` 为默认场景。可在场景名前加 `cats-`，如 `cats-models`、`cats-shift`、`cats-terrace`、`cats-meeting-night` |
| 悬停与读数 | `hover`、`monitor`、`monitor-many`、`monitor-pinned`、`reset`、`reset-all`、`boards` |
| 显示选项 | `privacy`、`quiet`、`still` |

## 性能测量

比较两个版本时，保持窗口宽度、显示器缩放、动画设置、客户端和活跃会话数量一致。等首次扫描完成后，分别测量窗口可见、完全被遮挡和屏幕休眠时的负载。每种状态至少采样 60 秒，记录平均值和峰值。

可以在「活动监视器」中查看 `Pier06` 进程。用 `proc_pid_rusage` 采样时，将用户态和内核态的 CPU 时间增量换算为秒，除以实际采样时长，单核满载记为 100%。物理内存占用使用 `ri_phys_footprint`。主进程数据不包含桌面合成开销。
