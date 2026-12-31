// Selective adapters for Agent Speed v1.13.2 transcript rules, MIT. See ThirdParty/AgentSpeed.
import Foundation

typealias Fields = [String: Any]

extension Dictionary where Key == String, Value == Any {
    func text(_ k: String) -> String? {
        guard let s = self[k] as? String, !s.isEmpty else { return nil }
        return String(s.prefix(256))
    }
    func mapAt(_ k: String) -> Fields { self[k] as? Fields ?? [:] }
    func list(_ k: String) -> [Fields] { self[k] as? [Fields] ?? [] }
    func number(_ k: String) -> Double? {
        guard let n = self[k] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }
    func countAt(_ key: String) -> Int { token(key) ?? 0 }
    func token(_ key: String) -> Int? {
        guard let n = number(key), n >= 0, n.rounded(.towardZero) == n else { return nil }
        return Int(Swift.min(Double(TokenCount.ceiling), n))
    }
    func time(_ key: String = "timestamp") -> Double? {
        if let n = number(key), n > 0, n < 253402300800000 { return n >= 1e11 ? n / 1000 : n }
        if let s = text(key), let t = Timestamp.parse(s) { return Double(t) / 1000 }
        return nil
    }
    static func decode(_ data: Data) -> Fields? { (try? JSONSerialization.jsonObject(with: data)) as? Fields }
}

final class ClientSession {
    let url: URL
    var agent: Agent
    var start: Double?
    private var created: Double?
    var geminiWorkspace: String?
    private var precise = false
    // Short-lived metadata only. Several formats revise an earlier response after other calls.
    private struct Reply {
        var usage: TokenUsage
        var start: Double?
        var end: Double
        var model: String
        var final: Bool
        var measured = false
    }
    private var replies = [String: Reply]()
    private var order = [String]()
    private var callOwner: String?
    // WorkBuddy 和 CodeBuddy 可能在文本或工具调用之后才写入同一次请求的用量。
    private var buddyRequestStart: Double?
    private var mirror: String?
    private var turnEnd: Double?
    private var hasSummary = false
    private var marker = ""
    private var openCalls = Set<String>()
    private var emitted = Set<String>()
    private var platform: Platform { agent.source.platform }

    init(url: URL, source: Source, key: String? = nil, workspace: String? = nil, parent: String? = nil) {
        self.url = url
        let folder = url.deletingLastPathComponent()
        let fileID = url.deletingPathExtension().lastPathComponent
        var id = key ?? fileID
        var link = parent
        switch source {
        case .pi:
            if FileStat.lstat(folder.path + ".jsonl")?.isRegularFile == true {
                link = folder.lastPathComponent
                id = folder.lastPathComponent + "/" + fileID
            }
        case .kimi:
            let root = folder.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
            id = root
            if folder.lastPathComponent != "main" { link = root; id += "/" + folder.lastPathComponent }
        case .grok, .deepSeek, .qwen: id = folder.lastPathComponent
        case .geminiCLI:
            if folder.lastPathComponent != "chats" { link = folder.lastPathComponent }
        case .claude, .codeBuddy, .workBuddy:
            if folder.lastPathComponent == "subagents" {
                link = folder.deletingLastPathComponent().lastPathComponent
                id = (link ?? "") + "/" + fileID
            }
        default: break
        }
        agent = Agent(key: id, source: source, workspace: workspace, parent: link, phase: .idle, updated: .distantPast)
    }

    func summary(_ data: Data) {
        guard let obj = Fields.decode(data) else { return }
        hasSummary = true
        let info = obj.mapAt("info")
        project(info.text("cwd") ?? obj.text("cwd") ?? obj.text("workingDirectory") ?? obj.text("working_directory"))
        model(obj.text("current_model_id") ?? obj.text("model") ?? obj.text("model_id") ?? obj.text("modelId"))
        let parent = obj.text("parent_session_id") ?? obj.text("parentSessionId")
        let kind = obj.text("session_kind")
        agent.parent = (kind == "subagent" || kind == "subagent_fork") && parent != agent.key ? parent : nil
    }

    func stamp(_ time: Double) { agent.updated = max(agent.updated, Date(timeIntervalSince1970: time)) }
    func model(_ value: String?) {
        if let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
           !value.isEmpty, value != "default", value != "<synthetic>" {
            agent.model = String(value.prefix(100))
        }
    }
    private func project(_ path: String?) {
        if let path { agent.setWorkspace(path) }
    }
    func begin(_ t: Double, newTurn: Bool = false, tool: Bool = false) {
        if newTurn || !agent.phase.active {
            agent.began = Date(timeIntervalSince1970: t)
            agent.turn = String(t)
        }
        agent.ended = nil
        agent.phase = .busy
        agent.action = tool ? "调用工具" : "生成回复"
        start = tool ? nil : t
        stamp(t)
    }
    func finish(_ time: Double, _ phase: Phase = .done) {
        start = nil
        precise = false
        agent.phase = phase
        agent.action = ""
        agent.ended = Date(timeIntervalSince1970: time)
        turnEnd = time
        stamp(time)
    }
    func record(_ id: String?, _ usage: TokenUsage, from: Double?, at: Double, meter: Meter,
                revisable: Bool = false, model: String? = nil) {
        guard let id, !id.isEmpty, !usage.reported.isEmpty else { return }
        meter.observe(reading(id, usage, from: from, at: at, model: model), owner: revisable ? url : nil)
    }

    func reading(_ id: String, _ usage: TokenUsage, from: Double?, at: Double, model: String? = nil) -> Reading {
        Reading(key: "local/" + platform.rawValue + "/" + id, member: agent.id, platform: platform,
                model: model ?? agent.model, usage: usage, start: from, end: at)
    }

    func consume(_ data: Data, meter: Meter) {
        if platform == .deepSeek {
            if case .line(let line) = data.withUnsafeBytes({ DshLineExtractor.extract($0) }) {
                for record in line.records { deepSeek(record, meter) }
            }
            return
        }
        if platform == .geminiCLI {
            let result = data.withUnsafeBytes {
                url.pathExtension == "json" ? GeminiLineExtractor.extractDocument($0) : GeminiLineExtractor.extract($0)
            }
            if case .line(let line) = result { gemini(line, meter) }
            return
        }
        if platform == .pi {
            if case .line(let line) = data.withUnsafeBytes({ PiLineExtractor.extract($0) }) {
                pi(line, meter)
            }
            return
        }
        if platform == .codeBuddy || platform == .workBuddy {
            if case .line(let line) = data.withUnsafeBytes({ WorkBuddyLineExtractor.extract($0) }) {
                buddy(line, meter)
            }
            return
        }
        guard let row = Fields.decode(data) else { return }
        switch agent.source {
        case .claude: claude(row, meter)
        case .kimi: kimi(row, meter)
        case .qwen: qwen(row, meter)
        case .grok: grok(row, meter)
        default: break
        }
    }

    private func deepSeek(_ event: DshRecord, _ meter: Meter) {
        switch event {
        case .header(let h):
            guard created == nil else { return }
            created = Double(h.createdMs) / 1000
            agent = Agent(key: h.id ?? agent.key, source: agent.source, workspace: h.cwd,
                          parent: h.isSubagent ? h.parentSession ?? "?" : nil, phase: .idle, updated: .distantPast)
        case .event(let ms, let kind):
            let t = Double(ms) / 1000
            guard t >= (created ?? 0) - 2, t > 0 else { return }
            stamp(t)
            switch kind {
            case .requestHeader(let config): model(config.model)
            case .stepStart: begin(t)
            case .assistantMessage(let message):
                let id = message.id ?? message.seq.map { agent.key + "/" + String($0) }
                if let id, !emitted.insert(id).inserted { return }
                model(message.model)
                if let usage = message.usage { record(id, usage, from: start, at: t, meter: meter) }
                if message.hasToolCall { begin(t, tool: true) } else { finish(t) }
            case .turnEnd: finish(t)
            case .other: break
            }
        }
    }

    // Match Agent Speed's bounded replay window. A second copy updates totals in place,
    // never as a new call or as a second completion of an interrupted turn.
    private func remember(_ id: String, _ response: Reply, meter: Meter) {
        if replies[id] == nil {
            order.append(id)
            if order.count > 2048 {
                for key in order.prefix(1024) { replies[key] = nil }
                order.removeFirst(1024)
            }
        }
        replies[id] = response
        if response.final {
            record(id, response.usage, from: response.start, at: response.end, meter: meter,
                   revisable: true, model: response.model)
        }
    }

    private func claude(_ row: Fields, _ meter: Meter) {
        guard let t = row.time(), let type = row.text("type") else { return }
        project(row.text("cwd"))
        if row["isSidechain"] as? Bool == true && agent.parent == nil { agent.parent = "?" }
        let msg = row.mapAt("message")
        switch type {
        case "api-request": begin(t); precise = true
        case "user":
            let cancelled = (msg["content"] as? String)?.hasPrefix("[Request interrupted by user") == true
                || msg.list("content").contains { ($0["text"] as? String)?.hasPrefix("[Request interrupted by user") == true }
            if cancelled || row["toolEndsTurn"] as? Bool == true { finish(t, cancelled ? .stopped : .done) }
            else if !precise { begin(t) }
        case "system":
            if row.text("subtype") == "api_error" { start = nil }
            if row.text("subtype") == "turn_duration" { finish(t) }
        case "assistant":
            if row["isApiErrorMessage"] as? Bool == true { finish(t, .failed); return }
            if msg.text("model") == "<synthetic>" { return }
            guard let id = msg.text("id") ?? row.text("requestId") ?? row.text("uuid") else { return }
            let reason = msg.text("stop_reason")
            let old = replies[id]
            let tool = reason == "tool_use" || (reason == nil && msg.list("content").contains { $0.text("type") == "tool_use" })
            let u = msg.mapAt("usage")
            let tokens = TokenUsage.separate(
                input: u.token("input_tokens"), read: u.token("cache_read_input_tokens"),
                write: u.token("cache_creation_input_tokens"), output: u.token("output_tokens"),
                reasoning: u.mapAt("output_tokens_details").token("thinking_tokens"))
            var response = old ?? Reply(usage: .zero, start: start, end: t, model: agent.model, final: false)
            response.usage = response.usage.merged(with: tokens)
            response.final = response.final || reason != nil
            response.end = max(response.end, t)
            response.model = msg.text("model") ?? response.model
            remember(id, response, meter: meter)
            if let old, (old.final && reason == nil) || (t <= old.end && (old.final || old.end <= (turnEnd ?? 0)))
                || (start ?? 0) > old.end { return }
            model(response.model)
            precise = false
            if tool { begin(t, tool: true) }
            else if reason == nil || reason == "pause_turn" { if start == nil { begin(t) } }
            else { finish(t) }
        default: return
        }
        stamp(t)
    }

    private func gemini(_ line: GeminiLine, _ meter: Meter) {
        func setup(id: String?, child: Bool) {
            if let id, agent.updated == .distantPast {
                agent = Agent(key: id, source: agent.source, parent: agent.parent, phase: .idle, updated: .distantPast)
            }
            if child && agent.parent == nil { agent.parent = "?" }
            if let geminiWorkspace { project(geminiWorkspace) }
            if agent.project.isEmpty {
                let folder = url.deletingLastPathComponent()
                let chats = folder.lastPathComponent == "chats" ? folder : folder.deletingLastPathComponent()
                agent.project = chats.deletingLastPathComponent().lastPathComponent
            }
        }
        func cancel() {
            if agent.updated != .distantPast { finish(agent.updated.timeIntervalSince1970, .stopped) }
            marker = ""
        }
        switch line {
        case .rewind: cancel()
        case .patch(let removed):
            if start != nil && removed.contains(memberNumber(marker)) { cancel() }
        case .metadata(let metadata):
            setup(id: metadata.sessionId, child: metadata.isSubagentKind)
            if let ms = metadata.lastUpdatedMs { stamp(Double(ms) / 1000) }
            if let checkpoint = metadata.checkpoint {
                // Checkpoints replace counts. Their old user messages must not start a new turn.
                for r in checkpoint.responses {
                    geminiUsage(r.id, r.tokens, model: r.model, from: nil, at: Double(r.timestampMs) / 1000, meter)
                }
                if start != nil && !checkpoint.idHashes.contains(memberNumber(marker)) { cancel() }
            }
            if metadata.hasSummary && agent.updated != .distantPast { finish(agent.updated.timeIntervalSince1970) }
        case .header(let header), .document(let header):
            setup(id: header.sessionId, child: header.isSubagentKind)
            if let ms = header.startMs { stamp(Double(ms) / 1000) }
            if let ms = header.lastUpdatedMs { stamp(Double(ms) / 1000) }
            for msg in header.messages ?? [] { geminiMessage(msg, meter) }
        case .message(let msg):
            if agent.project.isEmpty { setup(id: nil, child: false) }
            geminiMessage(msg, meter)
        case .ignored: break
        }
    }

    private func geminiUsage(_ id: String, _ usage: TokenUsage, model name: String?, from: Double?, at t: Double, _ meter: Meter) {
        var r = replies[id] ?? Reply(usage: usage, start: from, end: t, model: "", final: true)
        r.usage = usage
        r.end = max(t, r.end)
        r.model = name ?? r.model
        model(r.model)
        remember(id, r, meter: meter)
    }

    private func geminiMessage(_ msg: GeminiMessage, _ meter: Meter) {
        guard let ms = msg.timestampMs else { return }
        let t = Double(ms) / 1000
        stamp(t)
        if let detail = msg.latestDetailMs { stamp(Double(detail) / 1000) }
        switch msg.kind {
        case .user: marker = msg.id; begin(t, newTurn: true)
        case .error: finish(t, .failed)
        case .cancelled: finish(t, .stopped)
        case .gemini:
            if let tokens = msg.tokens {
                let fresh = replies[msg.id] == nil
                let alreadyRunning = msg.toolCalls.contains { ($0.timestampMs ?? .max) <= ms }
                geminiUsage(msg.id, tokens, model: msg.model, from: alreadyRunning ? nil : start, at: t, meter)
                if fresh {
                    marker = ""
                    if msg.hasVisibleText && !msg.hasFunctionCall { finish(t) } else { begin(t, tool: true) }
                }
            }
            let calls = msg.toolCalls.filter { emitted.insert($0.id).inserted }
            guard !calls.isEmpty else { return }
            if calls.contains(where: \.completesTask) || calls.allSatisfy(\.isCancelled) {
                finish(t)
            } else {
                marker = msg.id
                begin(Double(calls.compactMap(\.timestampMs).max() ?? ms) / 1000)
            }
        case .other: break
        }
    }

    private func kimi(_ row: Fields, _ meter: Meter) {
        let wire = url.deletingLastPathComponent().lastPathComponent
        guard (row.text("agentId") ?? wire) == wire, let type = row.text("type") else { return }
        project(row.mapAt("environmentDisclosure").text("cwd") ?? row.text("cwd") ?? row.text("workDir") ?? row.text("work_dir"))
        model(row.text("model"))
        guard let t = row.time("time") ?? row.time("created_at") else { return }
        stamp(t)
        let event = row.mapAt("event")
        let name = event.text("type") ?? row.text("event")
        switch type {
        case "llm.request": mirror = nil; begin(t); precise = true
        case "turn.prompt": mirror = nil; begin(t, newTurn: true)
        case "turn.ended", "prompt.completed": finish(t)
        case "turn.cancel", "prompt.aborted": finish(t, .stopped)
        case "context.append_loop_event" where name == "step.begin":
            if start == nil { begin(t) }
        case "context.append_loop_event" where name == "tool.call": begin(t, tool: true)
        case "context.append_message", "agent.message.appended", "human.agent.message.appended", "context.append_loop_event":
            let step = type == "context.append_loop_event"
            if step && name != "step.end" { return }
            let outer = row.mapAt("message")
            let msg = step ? event : (outer["message"] as? Fields ?? outer)
            let meta = outer["meta"] as? Fields ?? row.mapAt("meta")
            model(meta.mapAt("model").text("model"))
            guard step || msg.text("role") == "assistant", msg["partial"] as? Bool != true,
                  let usage = msg["usage"] as? Fields ?? meta["usage"] as? Fields else { return }
            let key = step ? (msg.text("messageId") ?? mirror)
                : (msg.text("providerMessageId") ?? msg.text("id") ?? meta.text("messageId") ?? msg.text("messageId"))
            let id = key ?? "\(agent.key):\(wire):\(Int64((t * 1000).rounded()))"
            mirror = id
            let timing = step ? msg : (msg["llmTiming"] as? Fields ?? meta["llmTiming"] as? Fields ?? row.mapAt("llmTiming"))
            var from = start
            if from == nil, let first = timing.token("llmFirstTokenLatencyMs"), let stream = timing.token("llmStreamDurationMs"),
               first + stream <= ResponseTiming.maxIntervalMs {
                from = t - Double(first + stream) / 1000
            }
            let raw = usage.mapAt("raw")
            let reasoning = raw.countAt("reasoning_tokens") > 0 ? raw.token("reasoning_tokens")
                : raw.mapAt("completion_tokens_details").token("reasoning_tokens") ?? raw.token("reasoning_tokens")
            let tokens = TokenUsage.separate(
                input: usage.token("inputOther"), read: usage.token("inputCacheRead"),
                write: usage.token("inputCacheCreation"), output: usage.token("output"),
                reasoning: reasoning.map { min($0, usage.countAt("output")) })
            let old = replies[id]
            if old?.usage == tokens && old?.model == agent.model { return }
            remember(id, Reply(usage: tokens, start: old?.start ?? from, end: old?.end ?? t,
                               model: agent.model, final: true), meter: meter)
            if old != nil { return }
            precise = false
            if msg.text("finishReason") == "tool_calls" || !msg.list("toolCalls").isEmpty { begin(t, tool: true) }
            else { finish(t) }
        default: break
        }
    }

    private func qwen(_ row: Fields, _ meter: Meter) {
        guard row.number("schemaVersion") == 2, let timestamp = row.time(),
              let payload = row["payload"] as? Fields else { return }
        let item = payload.mapAt("item")
        let t = item.time("finishedAt") ?? payload.time("finishedAt") ?? payload.time("createdAt") ?? timestamp
        let turn = row.text("turnId") ?? item.text("turnId")
        switch row.text("type") {
        case "session_meta":
            project(payload.mapAt("session").text("cwd"))
            model(payload.mapAt("session").text("model"))
        case "turn_started":
            model(payload.text("model")); marker = turn ?? ""
            openCalls.removeAll(); begin(t, newTurn: true)
        case "turn_completed":
            if marker.isEmpty || turn == marker { finish(t); openCalls.removeAll(); marker = "" }
        case "canonical_item":
            switch item.text("kind") {
            case "usage" where item.text("usageSource") == "provider":
                guard let u = item["usage"] as? Fields, let id = item.text("llmId") ?? item.text("reqId"),
                      emitted.insert(id).inserted else { return }
                model(item.text("model"))
                let reasoning = [u, u.mapAt("output_tokens_details"), u.mapAt("completion_tokens_details")]
                    .lazy.compactMap { $0.token("reasoning_tokens") ?? $0.token("thinking_tokens") }.first
                let tokens = TokenUsage.separate(
                    input: u.token("input_tokens"), read: u.token("cache_read_input_tokens"),
                    write: u.token("cache_creation_input_tokens"), output: u.token("output_tokens"),
                    reasoning: reasoning.map { min($0, u.countAt("output_tokens")) })
                if tokens.total > 0 {
                    record(id, tokens, from: marker == (turn ?? "") ? start : nil, at: t, meter: meter)
                }
                marker = turn ?? ""
                if openCalls.isEmpty && item.text("stopReason") != "tool_use" { finish(t) }
                else { begin(t, tool: true) }
            case "tool-call":
                if item.countAt("revision") == 0, let id = item.text("callId") { openCalls.insert(id) }
            case "tool-output":
                guard let id = item.text("callId"), openCalls.remove(id) != nil, openCalls.isEmpty else { return }
                marker = turn ?? ""
                begin(t)
            default: stamp(t)
            }
        default: break
        }
    }

    private func grok(_ row: Fields, _ meter: Meter) {
        guard let method = row.text("method"), ["session/update", "_x.ai/session/update"].contains(method) else { return }
        let params = row.mapAt("params")
        let meta = params.mapAt("_meta")
        let update = params.mapAt("update")
        guard let t = meta.time("agentTimestampMs") ?? row.time() else { return }
        model(update.text("model") ?? update.text("model_id"))
        switch update.text("sessionUpdate") {
        case "user_message_chunk", "agent_message_chunk", "agent_thought_chunk", "response_started":
            if start == nil { begin(t) } else { stamp(t) }
        case "tool_call", "tool_call_update":
            begin(t, tool: !["completed", "failed"].contains(update.text("status") ?? ""))
        case "turn_cancelled": finish(t, .stopped)
        case "turn_failed": finish(t, .failed)
        case "turn_completed":
            defer { finish(t) }
            guard hasSummary, agent.parent == nil else { return }
            let id = update.text("prompt_id") ?? meta.text("eventId") ?? "\(agent.key):\(Int64((t * 1000).rounded()))"
            let usage = update.mapAt("usage")
            let models = usage.mapAt("modelUsage")
            let names = models.isEmpty ? [agent.model] : Array(models.keys.sorted().prefix(256))
            for name in names {
                if !models.isEmpty && !(models[name] is Fields) { continue }
                let b = models[name] as? Fields ?? usage["totals"] as? Fields ?? usage
                let duration = b.number("apiDurationMs") ?? b.number("api_duration_ms") ?? 0
                let reported = b.token("outputTokens") ?? b.token("output_tokens")
                let reasoning = b.token("reasoningTokens") ?? b.token("reasoning_tokens")
                let extra = (reasoning ?? 0) > (reported ?? 0) ? (reasoning ?? 0) : 0
                let input = b.token("inputTokens") ?? b.token("input_tokens")
                let read = b.token("cachedReadTokens") ?? b.token("cache_read_input_tokens") ?? b.token("cached_read_tokens")
                let write = b.token("cacheCreationTokens") ?? b.token("cache_creation_input_tokens") ?? b.token("cache_creation_tokens")
                let tokens = TokenUsage(
                    input: input, cachedInput: read.map { min($0, input ?? 0) },
                    cacheWriteInput: write.map { min($0, input ?? 0) },
                    output: reported == nil && extra == 0 ? nil : TokenCount.sum(reported ?? 0, extra),
                    reasoning: reasoning)
                let from = duration > 0 && duration <= Double(ResponseTiming.maxIntervalMs) ? t - duration / 1000 : nil
                record(id + "/" + name, tokens, from: from, at: t, meter: meter, revisable: true, model: name)
            }
        default: break
        }
    }

    private func pi(_ line: PiLine, _ meter: Meter) {
        if case .header(let ms, let cwd) = line, created == nil {
            project(cwd)
            created = ms.map { Double($0) / 1000 } ?? 0
            return
        }
        guard case .entry(let id, let ms, let event) = line else { return }
        let t = Double(ms) / 1000
        guard t >= (created ?? 0) - 2 else { return }
        stamp(t)
        func side(_ usage: PiUsage?, model: String = "") {
            guard let usage, usage.hasUsage else { return }
            record("\(id):\(ms)", usage.tokens, from: nil, at: t, meter: meter, model: model)
        }
        switch event {
        case .input:
            openCalls.removeAll()
            begin(t, newTurn: true)
        case .usageEntry(let model, _, let usage): side(usage, model: model)
        case .summary(let usage): side(usage)
        case .toolResult(let call, let usage):
            side(usage)
            if let call { openCalls.remove(call) }
            if agent.phase == .busy && start == nil && openCalls.isEmpty { begin(t) }
        case .assistant(let msg):
            let key = "\(id):\(msg.startedMs ?? ms)"
            var end = ms
            if let from = msg.startedMs, let duration = msg.durationMs, duration <= Int64.max - from {
                end = from + duration
            }
            if msg.usage.hasUsage {
                model(msg.model)
                let from = msg.stop.isFailure ? nil : msg.startedMs.map { Double($0) / 1000 }
                record(key, msg.usage.tokens, from: from, at: Double(end) / 1000, meter: meter)
            }
            openCalls = msg.stop.runsTools ? msg.toolCallIds : []
            if !openCalls.isEmpty { begin(t, tool: true) }
            else if msg.stop == .error { finish(t, .failed) }
            else { finish(t, msg.stop == .aborted ? .stopped : .done) }
        case .other: break
        }
    }

    private func buddy(_ line: WorkBuddyLine, _ meter: Meter) {
        guard let ms = line.timestampMs else { return }
        guard ms > 0, ms < 253402300800000 else { return }
        let t = Double(ms) / 1000
        stamp(t)
        project(line.cwd)
        switch line.item {
        case .userMessage:
            guard !line.skipRun else { return }
            openCalls.removeAll()
            buddyRequestStart = t
            begin(t, newTurn: true)
        case .functionCallResult:
            if let call = line.callId { openCalls.remove(call) }
            if !line.skipRun { buddyRequestStart = t }
            guard openCalls.isEmpty else { return }
            if line.skipRun {
                buddyRequestStart = nil
                finish(t, .stopped)
            } else { begin(t) }
        case .assistantMessage where line.skipRun:
            if line.isIncomplete || line.hasError {
                buddyRequestStart = nil
                openCalls.removeAll()
                finish(t, line.hasError ? .failed : .stopped)
            }
        case .assistantMessage, .functionCall, .reasoning, .modelUsage:
            guard !line.isPartialAborted,
                  let key = line.call.messageId ?? line.id.map({ "line/" + $0 }) else { return }
            if let tokens = line.call.tokens, tokens.total > 0 {
                let previous = replies[key]
                var r = previous ?? Reply(usage: .zero, start: buddyRequestStart, end: t, model: "", final: true)
                if previous == nil { buddyRequestStart = nil }
                r.usage = r.usage.merged(with: tokens)
                r.end = max(t, r.end)
                r.model = line.call.model ?? r.model
                if let attempt = line.call.attempt, !r.measured {
                    r.measured = true
                    r.start = Double(attempt.start(endingAt: ms)) / 1000
                }
                remember(key, r, meter: meter)
                model(r.model)
            }
            if callOwner != key { openCalls.removeAll(); callOwner = key }
            if line.item == .functionCall {
                if let call = line.callId { openCalls.insert(call) }
                begin(t, tool: true)
            } else if line.item == .modelUsage {
                buddyRequestStart = nil
                openCalls.removeAll()
                finish(t)
            } else if line.item == .assistantMessage && openCalls.isEmpty {
                if line.isCompaction {
                    buddyRequestStart = t
                    begin(t)
                } else { finish(t) }
            }
        case .other: break
        }
    }
}
