# Agent Speed

Pier 06 uses selected Swift code from [Agent Speed v1.13.2](https://github.com/zoefix/agent-speed/tree/5664ed334afbb8dec4393f4d89ed6b313e2b3f84/macos/Sources/AgentSpeedCore) under the [MIT license](LICENSE). The application bundles the license as AgentSpeed-LICENSE.txt.

Files in Sources/Pier06Core/AgentSpeed correspond to the upstream files below. Each file includes an attribution header.

- Parsing/JSONScanner, LineExtraction, Timestamp, TokenUsage (omitted unrelated totals), CodexLine (omitted execution mode adapters and their fields, retained turn IDs and distinct start, completion and abort events for Pier 06).
- Quota/CodexRateLimits (scanner only).
- Antigravity/Protobuf, AntigravityRecords, AntigravityBlobs (selected streaming and usage fields only, without the full generation decoder or effort adapter).
- [LiveRate.swift](../../Sources/Pier06Core/AgentSpeed/LiveRate.swift) uses the interval validation and overlap functions from [Engine/ResponseTiming.swift](https://github.com/zoefix/agent-speed/blob/v1.13.2/macos/Sources/AgentSpeedCore/Engine/ResponseTiming.swift#L3-L21), window constants from Engine/SpeedEngine.swift and the output-only calculations from [Engine/LiveRate.swift](https://github.com/zoefix/agent-speed/blob/v1.13.2/macos/Sources/AgentSpeedCore/Engine/LiveRate.swift). The adaptation accepts Pier 06 readings and active agents. Pricing, history, remote hosts and estimates for unfinished usage records are omitted.
- [AntigravitySummary.swift](../../Sources/Pier06Core/AgentSpeed/AntigravitySummary.swift) adapts the CLI fields from [Quota/Vendors/AntigravitySummary.swift](https://github.com/zoefix/agent-speed/blob/v1.13.2/macos/Sources/AgentSpeedCore/Quota/Vendors/AntigravitySummary.swift) and VendorValues.swift to Foundation JSON and Pier 06 limits. It retains support for explicit daily windows, nested values and seconds objects. It has no account, network or storage code.

## File discovery, session tracking and desktop behavior

- [DirectoryIndex](https://github.com/zoefix/agent-speed/blob/v1.13.2/macos/Sources/AgentSpeedCore/IO/DirectoryIndex.swift), DirectoryWatcher, FileStat and only the Codex and Antigravity portions of TranscriptDiscovery. SessionFiles reconciles the results with Pier 06's own indexes.
- [CompressedStreamReader](https://github.com/zoefix/agent-speed/blob/v1.13.2/macos/Sources/AgentSpeedCore/IO/CompressedStreamReader.swift) with bounded incremental passes, and the read-only descriptor checks of FileTailer. The [decoder](../Zstandard/README.md) has its own BSD license.
- Case-insensitive Antigravity UUIDs and the cycle check from [Engine/AgentParents](https://github.com/zoefix/agent-speed/blob/v1.13.2/macos/Sources/AgentSpeedCore/Engine/AgentParents.swift#L179-L194) in Agent.swift.
- The step-to-model and executor rules of AntigravityParser, and the window retention logic of AntigravitySummary.keep. No server locator, login reader, persistent usage cache or runtime dependency was added.
- The per-axis placement calculations of [OrbPositionRecord](https://github.com/zoefix/agent-speed/blob/v1.13.2/macos/Sources/AgentSpeedOrbModel/OrbPositionRecord.swift) and the OrbSnap threshold adapted for a rectangle in StudioPosition.swift. The two sleep and session flags of OrbWindowVisibilityMonitor in StudioView.swift use the existing Desktop observers. These snippets use the same MIT license.

## Local client adapters

- [Parsing/DshLine.swift](https://github.com/zoefix/agent-speed/blob/v1.13.2/macos/Sources/AgentSpeedCore/Parsing/DshLine.swift) supplies the DeepSeek event, usage and header scanner. The execution-mode adapter is omitted.
- [LocalClients](../../Sources/Pier06Core/Clients/LocalClients.swift), [ClientSession](../../Sources/Pier06Core/Clients/ClientSession.swift) and [ClientDatabase](../../Sources/Pier06Core/Clients/ClientDatabase.swift) adapt selected discovery, activity, message identity and output rules from [METRICS sections 2 and 4](https://github.com/zoefix/agent-speed/blob/v1.13.2/spec/METRICS.md). The local directory matching in TranscriptDiscovery is Pier 06-specific. The panel and per-family controls use Pier 06’s own settings.
- Optional tests read upstream fixtures from an external directory. The app and repository do not include those fixtures.

## Daily usage

- The [per-response counts](../../Sources/Pier06Core/AgentSpeed/TokenUsage.swift) use the saturating addition helper from [Parsing/TokenUsage.swift](https://github.com/zoefix/agent-speed/blob/v1.13.2/macos/Sources/AgentSpeedCore/Parsing/TokenUsage.swift). CodexLine, DshLine and AntigravityBlobs preserve field presence for the [daily breakdown](../../Sources/Pier06Core/Usage/DailyUsage.swift).
- Local client adapters apply the source-specific input, cache, output and reasoning rules in sections 3 and 4 of the pinned measurement specification. The table shows reported counts only. Pier 06 does not estimate unreported reasoning from message text.

## Client-specific parsing

- [Gemini/GeminiLine.swift](https://github.com/zoefix/agent-speed/blob/v1.13.2/macos/Sources/AgentSpeedCore/Gemini/GeminiLine.swift) provides message, checkpoint and tool extraction. It uses the existing FNV-1a helper and tracks missing usage fields.
- [Pi/PiLine.swift](https://github.com/zoefix/agent-speed/blob/v1.13.2/macos/Sources/AgentSpeedCore/Pi/PiLine.swift) includes the tool ID scan from Omp/OmpLine.swift. Execution mode tracking is omitted.
- [WorkBuddy/WorkBuddyLine.swift](https://github.com/zoefix/agent-speed/blob/v1.13.2/macos/Sources/AgentSpeedCore/WorkBuddy/WorkBuddyLine.swift) and WorkBuddyUsage.swift supply extraction and usage normalization for WorkBuddy and CodeBuddy Code. Adaptations preserve missing fields and the function_call_output event.
- [MinimaxCode/MinimaxMessage.swift](https://github.com/zoefix/agent-speed/blob/v1.13.2/macos/Sources/AgentSpeedCore/MinimaxCode/MinimaxMessage.swift) and MinimaxAdvisor.swift supply the message and consultation decoder in one local file. Tool arguments, action digests and provider pricing are omitted.
- ClientSession adapts phase changes and response corrections from the corresponding parsers. ClientDatabase and LocalClients implement local storage access. [Optional replay tests](../../Tests/Pier06CoreTests/AgentSpeedFixtureTests.swift) read an external copy of the pinned fixtures.

The upstream macOS package only exports executables. Pier06Core compiles the selected sources directly. You can build and run Pier 06 without installing Agent Speed. Pier 06 handles collection, deduplication, daily totals, window management and rendering.

For an upstream update, compare only the functions above against the pinned commit. Recheck the final-output cases in `spec/fixtures/engine-cases.json`, the Codex and Antigravity CLI sections of `spec/fixtures/quota-cases.json` and the [local regression tests](../../Tests/Pier06CoreTests/MetricsTests.swift). Keep the attribution headers and bundled license in sync with the selected version.

See the upstream [metrics specification](https://github.com/zoefix/agent-speed/blob/v1.13.2/spec/METRICS.md) and [quota specification](https://github.com/zoefix/agent-speed/blob/v1.13.2/spec/QUOTAS.md) for format details.
