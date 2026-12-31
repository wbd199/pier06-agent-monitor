# Pier 06 · 六号码头

[![Release](https://img.shields.io/github/v/release/wbd199/pier06-agent-monitor?color=08766d)](https://github.com/wbd199/pier06-agent-monitor/releases/latest)
[![ZIP downloads](https://img.shields.io/github/downloads/wbd199/pier06-agent-monitor/Pier06-macOS.zip?label=ZIP%20downloads&color=147d92&displayAssetName=false)](https://github.com/wbd199/pier06-agent-monitor/releases)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-35485d)
[![Code license: MIT](https://img.shields.io/badge/code-MIT-b86329)](LICENSE)

Pier 06 is a desktop monitor for AI agents on macOS. Sessions from Codex, Antigravity, Claude Code, and other clients appear as pixel art characters in a seaside studio. See who's writing code, who's meeting, and who needs your approval at a glance.

**[Download for macOS](https://github.com/wbd199/pier06-agent-monitor/releases/latest/download/Pier06-macOS.zip)** · [Installation](#installation) · [Quick start](#quick-start) · [Supported clients](#supported-clients) · [简体中文](README.md)

![Two agents meet at a table while a third works at the server racks](docs/images/Pier06.gif)

[24-second tour](docs/images/Pier06-in-motion.mp4) · [Shift change](docs/images/Pier06-Shift.mp4) · [Nine model families](docs/images/Pier06-Crew.png) · [Desk animations](docs/images/Pier06-DeskActions.png)

## Features

- **Six desks, room for more.** Recently active agents keep their seats while they read, play arcade games, or fish. When all six desks are busy, new agents keep working while they wait. Their tasks and token usage still count.
- **Three ways to group agents.** Each main session gets a character by default. Group by project to bring sessions from different clients together, or show one character per client.
- **Live activity.** See the task count or output speed for one client or all clients in the menu bar. Hover over the wall display to compare live tokens per second, today's average speed, and total output by client.
- **Quotas and reset times.** Hover over the clock to check Codex and Antigravity usage limits. You can pin the [clock and wall display panels](docs/images/Pier06-Boards.png) independently.
- **Day and night.** The sea, sky, and studio lights follow a fixed schedule by default. Choose a city or use your approximate location to follow local sunrise and sunset.

## On a smaller screen

![Hover to expand the miniature studio, move away to shrink it, then drag it to the right edge and hover over the wooden tab to reopen it](docs/images/Pier06-WindowModes.gif)

- **[Picture in Picture](https://github.com/wbd199/pier06-agent-monitor/blob/v1.1.1/docs/usage.md#画中画)**. Right-click the studio and choose **画中画** to shrink it to a [192 × 128 point window](docs/images/Pier06-Picture.png). Hover or click to expand it. The studio stays open while you inspect sessions or usage and shrinks back when you move away.
- **[Edge tab](https://github.com/wbd199/pier06-agent-monitor/blob/v1.1.1/docs/usage.md#贴边收纳)**. Right-click in either mode and enable **贴边收纳**. Release the studio at either edge of the screen to collapse it into a [wooden tab](docs/images/Pier06-EdgeTab.png). Scene animations pause while the tab shows active tasks, pending approvals, errors, and total output speed. Hover again or click to expand it. Drag it away from the edge to restore the window.

## Gallery

| [Dusk](docs/images/Pier06-Dusk.png) | [Night](docs/images/Pier06-Night.png) |
| :---: | :---: |
| ![Sunset over the studio and the sea](docs/images/Pier06-Dusk.png) | ![The studio and pier lit up at night](docs/images/Pier06-Night.png) |

Hover over the wall display at the top left, click **置顶** (Pin), then hover over the clock at the top right. You can now see live output speed, today's output, quota usage, and reset times together.

[![Hovering over the wall display, pinning the output panel, and hovering over the clock to reveal quotas and reset times](docs/images/Pier06-Boards.gif)](docs/images/Pier06-Boards.png)

The demo uses simulated sessions. [Session details](https://github.com/wbd199/pier06-agent-monitor/blob/v1.1.1/docs/images/Pier06-Members.png) · [Roster at night](docs/images/Pier06-Members-Night.png) · [Daily token usage](https://github.com/wbd199/pier06-agent-monitor/blob/v1.1.1/docs/images/Pier06-Today.png) · [Quotas and resets](docs/images/Pier06-Reset.png)

## Installation

Requires **macOS 14 or later** on Apple silicon or Intel.

### Download and update

1. Download `Pier06-macOS.zip` from [GitHub Releases](https://github.com/wbd199/pier06-agent-monitor/releases/latest). The same page includes `SHA256SUMS.txt` for verification.
2. Unzip the archive, drag `Pier 06.app` to Applications, and open it.

**First launch.** Version 1.1.1 uses an ad hoc signature and has not been notarized by Apple. If macOS cannot verify the developer, check that you downloaded the ZIP from the official repository and verify its SHA-256 checksum. If you trust the app, follow [Apple’s instructions](https://support.apple.com/en-us/102445) to select **Open Anyway** in System Settings → Privacy & Security.

Pier 06 checks for updates every six hours by default and asks before downloading. To check manually, right-click the studio and choose **检查更新…** (Check for Updates). Both the download link and the in-app updater follow the latest published release, which may be labeled Alpha or Beta.

### Build from source

Use Xcode with Swift 6.0 or later. Quit any running copy of Pier 06, then run the following from the repository root. The first build downloads Sparkle.

```sh
PIER06_APP="/Applications/Pier 06.app" ./Scripts/package.sh &&
  open -g "/Applications/Pier 06.app"
```

## Quick start

**Language.** Version 1.1.1 uses Simplified Chinese. Builds from the current source follow macOS by default. Choose **Settings → Studio → Language** (设置 → 工作室 → 语言) to switch instantly between English, Simplified or Traditional Chinese, Japanese, Korean, French, German, Spanish, Italian, Brazilian Portuguese and Russian.

**Character style.** In builds from the current source, choose **Settings → Models & Characters → Character Style** to switch between Model Girls and [Cats](docs/artwork.md#猫猫). Each of the nine model families has its own breed. Coat markings distinguish agents using the same model. Switching keeps seats and tasks in place.

1. **Choose clients.** Click the anchor or readout in the menu bar and open **设置 → 客户端** (Settings → Clients). Codex and Antigravity are enabled by default. Filter models under **模型与角色** (Models & Characters).
2. **Start a task** in an enabled client on your Mac. A green light means the agent is working, a yellow question mark means it needs approval, and a red exclamation mark means the task failed. Click a character or desk plaque for details.
3. **Choose a view.** Right-click the studio and open **员工分组** (Group Members) to switch between session, project, and client. Click the anchor on the front of the pier to see the full roster.

To launch Pier 06 when you sign in to your Mac, enable **登录时自动启动** under **设置 → 工作室 → 启动与窗口** (Settings → Studio → Startup & Window). It is off by default.

**Empty desks?** Pier 06 can only display sessions that a client records locally. In **设置 → 客户端**, check the [session directory and read status](docs/clients.md#读取状态), then make sure the model is selected.

## Supported clients

| Verification | Clients |
| --- | --- |
| Tested on a Mac and with offline samples | Codex, Antigravity |
| Tested with offline samples | Claude Code and Claude Desktop, DeepSeek Harness, Gemini CLI, OpenCode 2, Kimi Code CLI, Qwen Go (千问 Go), ZCode, Grok Build, MiniMax Code, Pi Coding Agent, CodeBuddy Code, WorkBuddy |

Pier 06 supports 14 sources. Claude Code and Claude Desktop share one entry. Available metrics vary by client. See [default directories](docs/clients.md#默认目录) and [test coverage](docs/clients.md#支持范围).

## Data and privacy

- **Read-only monitoring.** Pier 06 parses session records on your Mac. Records can contain messages and tool data. Pier 06 keeps no separate copies of raw logs or session titles. It cannot reply, approve actions, or interrupt tasks.
- **Network and location.** Update checks fetch a signed feed from GitHub without sending sessions, project names, or usage data. The Antigravity CLI may contact its service through your signed-in account to retrieve quotas. Only **跟随所在地** (Current Location) requests approximate location access.
- **Screen sharing.** Under **设置 → 工作室** (Settings → Studio), enable **隐藏项目名、成员名和会话标题** to hide project names, member names, and session titles. This also hides local session paths in Settings.

## Documentation

The detailed guides are in Chinese.

[User guide](https://github.com/wbd199/pier06-agent-monitor/blob/v1.1.1/docs/usage.md) · [Clients and data](docs/clients.md) · [Artwork and characters](docs/artwork.md)

[Architecture](docs/architecture.md) · [Building and testing](docs/testing.md) · [Release process](docs/releases.md) · [Release notes](https://github.com/wbd199/pier06-agent-monitor/releases)

## Contributing

Use [Issues](https://github.com/wbd199/pier06-agent-monitor/issues) to report bugs, share client compatibility results, or suggest features. For bugs, include your macOS, Pier 06, and client versions, steps to reproduce, and the expected and actual results. Remove project names and personal paths. Keep raw session logs and credentials private.

In a [pull request](https://github.com/wbd199/pier06-agent-monitor/pulls), describe what changed and how you verified it. Screenshots with simulated sessions help with UI changes. For client integrations, a small sanitized sample helps others reproduce the behavior.

## Credits

Parts of the session parsing, speed measurement, and quota logic come from [Agent Speed v1.13.2](https://github.com/zoefix/agent-speed/tree/v1.13.2/macos/Sources/AgentSpeedCore). See [reuse and licensing details](ThirdParty/AgentSpeed/README.md). Pier 06 uses [Zstandard](ThirdParty/Zstandard/README.md) to decode compressed logs and [Sparkle 2.11.2](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.2) for updates. The app includes all three licenses.

Character references include videos by ZipZipPipe, community designs by JerryZRic, and chibi character sheets by SelinLee. See [artwork credits](docs/artwork.md#作品出处).

## License

Pier 06's own source code, tests, and build scripts use the [MIT License](LICENSE). Third-party code retains its original licenses. The MIT license excludes scenery, character sprites, icons, screenshots, and videos.
