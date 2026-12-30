// From zoefix/agent-speed v1.13.2 (MIT). See ThirdParty/AgentSpeed.
import Foundation

/// Raw Codex usage object (`usage`, `total_token_usage`, `last_token_usage`).
struct CodexRawUsage: Equatable, Sendable {
    var input: Int?
    var cached: Int?
    var cacheWrite: Int?
    var output: Int?
    var reasoning: Int?
    var total = 0

    static let zero = CodexRawUsage()

    var normalized: TokenUsage {
        TokenUsage(input: input, cachedInput: cached, cacheWriteInput: cacheWrite, output: output, reasoning: reasoning)
    }

    /// Field-wise difference and whether any field went negative.
    func delta(since previous: CodexRawUsage) -> (usage: CodexRawUsage, hasNegative: Bool) {
        func subtract(_ current: Int?, _ prior: Int?) -> Int? {
            guard let current, let prior else { return nil }
            return current - prior
        }
        let usage = CodexRawUsage(
            input: subtract(input, previous.input),
            cached: subtract(cached, previous.cached),
            cacheWrite: subtract(cacheWrite, previous.cacheWrite),
            output: subtract(output, previous.output),
            reasoning: subtract(reasoning, previous.reasoning),
            total: total - previous.total
        )
        let hasNegative = (usage.input ?? 0) < 0 || (usage.cached ?? 0) < 0 || (usage.cacheWrite ?? 0) < 0
            || (usage.output ?? 0) < 0 || (usage.reasoning ?? 0) < 0 || usage.total < 0
        return (usage, hasNegative)
    }
}

struct CodexSessionMeta: Equatable, Sendable {
    var id: String?
    var cwd: String?
    var agentPath: String?
    var isSubagent: Bool
    var isGuardian: Bool
    /// The spawning thread (METRICS 6.7).
    var parentThreadId: String?
    /// `payload.model_provider` (METRICS 3.2).
    var modelProvider: String?
    /// `payload.subagent_history_start_ordinal`: lines with a lower `ordinal` are copied history (METRICS 3.5).
    var subagentStartOrdinal: Int64?
}

struct CodexLegacyInfo: Equatable, Sendable {
    var total: CodexRawUsage?
    var last: CodexRawUsage?
}

enum CodexLineKind: Equatable, Sendable {
    case sessionMeta(CodexSessionMeta)
    case turnContext(model: String?, cwd: String?)
    case input
    case output
    case agentMessage(recipient: String?)
    indirect case modernUsage(responseId: String?, threadId: String?, usage: CodexRawUsage)
    /// `event_msg` / `token_count`; `info` is nil when it is null or missing.
    indirect case legacyUsage(threadId: String?, info: CodexLegacyInfo?)
    // Pier 06 also reconciles the indexed turn with explicit rollout boundaries.
    case turnStarted(String?)
    case turnEnded(String?, aborted: Bool)
    case other
}

struct CodexLine: Equatable, Sendable {
    var timestampMs: Int64?
    /// The top-level `ordinal` of a paginated rollout line, when it is an ordinal (METRICS 3.5).
    var ordinal: Int64?
    var kind: CodexLineKind
    /// `payload.rate_limits` of an `event_msg` / `token_count` line, when it is an object (QUOTAS 3).
    var rateLimits: CodexRateLimits?
}

/// Decodes the fields of a Codex envelope line that METRICS 4.2 needs. Conversation text is never captured.
enum CodexLineExtractor {
    private static let envelopeTypes: [StaticString] = [
        "session_meta", "turn_context", "token_usage_record", "event_msg", "response_item",
    ]

    private struct Payload {
        var type: String?
        var role: String?
        var recipient: String?
        var id: String?
        var cwd: String?
        var agentPath: String?
        var threadSource: String?
        var sourceHasSubagent = false
        var sourceIsGuardian = false
        var parentThreadId: String?
        var spawnParentThreadId: String?
        var model: String?
        var modelProvider: String?
        var subagentStartOrdinal: Int64?
        var responseId: String?
        var turnId: String?
        var threadId: String?
        var usage: CodexRawUsage?
        var info: CodexLegacyInfo?
        var rateLimits: CodexRateLimits?
    }

    static func extract(_ bytes: UnsafeRawBufferPointer) -> LineExtraction<CodexLine> {
        var scanner = JSONScanner(bytes)
        if scanner.isBlank { return .blank }
        do {
            var timestamp: Int64?
            var ordinal: Int64?
            var envelope: Int?
            var payload: Payload?
            try scanner.beginObject()
            while let key = try scanner.nextMember() {
                if scanner.key(key, is: "timestamp") {
                    timestamp = try scanner.readTimestamp()
                } else if scanner.key(key, is: "ordinal") {
                    ordinal = try scanner.readOrdinal()
                } else if scanner.key(key, is: "type") {
                    envelope = try scanner.readStringMatch(envelopeTypes)
                } else if scanner.key(key, is: "payload") {
                    payload = try scanPayload(&scanner)
                } else {
                    try scanner.skipValue()
                }
            }
            try scanner.finish()
            var line = CodexLine(timestampMs: timestamp, ordinal: ordinal, kind: classify(envelope: envelope, payload: payload))
            if envelope == 3, payload?.type == "token_count" { line.rateLimits = payload?.rateLimits }
            return .line(line)
        } catch {
            return .malformed
        }
    }

    private static func classify(envelope: Int?, payload: Payload?) -> CodexLineKind {
        switch envelope {
        case 0:
            let payload = payload ?? Payload()
            return .sessionMeta(CodexSessionMeta(
                id: payload.id,
                cwd: payload.cwd,
                agentPath: payload.agentPath,
                isSubagent: payload.threadSource == "subagent" || payload.sourceHasSubagent,
                isGuardian: payload.threadSource == "guardian_review" || payload.sourceIsGuardian,
                parentThreadId: payload.parentThreadId ?? payload.spawnParentThreadId,
                modelProvider: payload.modelProvider,
                subagentStartOrdinal: payload.subagentStartOrdinal
            ))
        case 1:
            return .turnContext(model: payload?.model, cwd: payload?.cwd)
        case 2:
            guard let payload else { return .modernUsage(responseId: nil, threadId: nil, usage: .zero) }
            return .modernUsage(responseId: payload.responseId, threadId: payload.threadId, usage: payload.usage ?? .zero)
        case 3:
            guard let payload, let type = payload.type else { return .other }
            switch type {
            case "token_count":
                return .legacyUsage(threadId: payload.threadId, info: payload.info)
            case "task_started":
                return .turnStarted(payload.turnId)
            case "user_message":
                return .input
            case "task_complete", "turn_aborted":
                return .turnEnded(payload.turnId, aborted: type == "turn_aborted")
            default:
                return .other
            }
        case 4:
            guard let payload, let type = payload.type else { return .other }
            if type.hasSuffix("_output") { return .input }
            switch type {
            case "message":
                switch payload.role {
                case "user", "developer", "system": return .input
                case "assistant": return .output
                default: return .other
                }
            case "agent_message":
                return .agentMessage(recipient: payload.recipient)
            case "reasoning":
                return .output
            default:
                return type.hasSuffix("_call") ? .output : .other
            }
        default:
            return .other
        }
    }

    private static func scanPayload(_ scanner: inout JSONScanner) throws(JSONScanError) -> Payload? {
        guard try scanner.beginObjectIfPresent() else { return nil }
        var payload = Payload()
        while let key = try scanner.nextMember() {
            if scanner.key(key, is: "type") {
                payload.type = try scanner.readString()
            } else if scanner.key(key, is: "role") {
                payload.role = try scanner.readString()
            } else if scanner.key(key, is: "recipient") {
                payload.recipient = try scanner.readString()
            } else if scanner.key(key, is: "id") {
                payload.id = try scanner.readNonEmptyString()
            } else if scanner.key(key, is: "cwd") {
                payload.cwd = try scanner.readNonEmptyString()
            } else if scanner.key(key, is: "agent_path") {
                payload.agentPath = try scanner.readNonEmptyString()
            } else if scanner.key(key, is: "thread_source") {
                payload.threadSource = try scanner.readString()
            } else if scanner.key(key, is: "parent_thread_id") {
                payload.parentThreadId = try scanner.readNonEmptyString()
            } else if scanner.key(key, is: "source") {
                (payload.sourceHasSubagent, payload.spawnParentThreadId, payload.sourceIsGuardian) = try scanSource(&scanner)
            } else if scanner.key(key, is: "model") {
                payload.model = try scanner.readNonEmptyString()
            } else if scanner.key(key, is: "model_provider") {
                payload.modelProvider = try scanner.readNonEmptyString()
            } else if scanner.key(key, is: "subagent_history_start_ordinal") {
                payload.subagentStartOrdinal = try scanner.readOrdinal()
            } else if scanner.key(key, is: "response_id") {
                payload.responseId = try scanner.readNonEmptyString()
            } else if scanner.key(key, is: "turn_id") {
                payload.turnId = try scanner.readNonEmptyString()
            } else if scanner.key(key, is: "thread_id") {
                payload.threadId = try scanner.readNonEmptyString()
            } else if scanner.key(key, is: "usage") {
                payload.usage = try scanUsage(&scanner)
            } else if scanner.key(key, is: "info") {
                payload.info = try scanInfo(&scanner)
            } else if scanner.key(key, is: "rate_limits") {
                payload.rateLimits = try CodexRateLimits.scan(&scanner)
            } else {
                try scanner.skipValue()
            }
        }
        return payload
    }

    /// `collaboration_mode.settings.reasoning_effort` when it is a string.
    /// `payload.source`: whether it names a sub-agent, and `subagent.thread_spawn.parent_thread_id`.
    private static func scanSource(_ scanner: inout JSONScanner) throws(JSONScanError) -> (Bool, String?, Bool) {
        guard try scanner.beginObjectIfPresent() else { return (false, nil, false) }
        var found = false
        var parent: String?
        var guardian = false
        while let key = try scanner.nextMember() {
            if scanner.key(key, is: "subagent") {
                found = try !scanner.readNull()
                parent = found ? try scanSpawnParent(&scanner, guardian: &guardian) : nil
            } else {
                try scanner.skipValue()
            }
        }
        return (found, parent, guardian)
    }

    private static func scanSpawnParent(_ scanner: inout JSONScanner, guardian: inout Bool) throws(JSONScanError) -> String? {
        if scanner.nextIsString {
            guardian = try scanner.readString() == "guardian"
            return nil
        }
        guard try scanner.beginObjectIfPresent() else { return nil }
        var parent: String?
        while let key = try scanner.nextMember() {
            if scanner.key(key, is: "other"), scanner.nextIsString {
                guardian = try scanner.readString() == "guardian"
                continue
            }
            guard scanner.key(key, is: "thread_spawn") else {
                try scanner.skipValue()
                continue
            }
            parent = nil
            guard try scanner.beginObjectIfPresent() else { continue }
            while let inner = try scanner.nextMember() {
                if scanner.key(inner, is: "parent_thread_id") {
                    parent = try scanner.readNonEmptyString()
                } else {
                    try scanner.skipValue()
                }
            }
        }
        return parent
    }

    private static func scanInfo(_ scanner: inout JSONScanner) throws(JSONScanError) -> CodexLegacyInfo? {
        guard try scanner.beginObjectIfPresent() else { return nil }
        var info = CodexLegacyInfo()
        while let key = try scanner.nextMember() {
            if scanner.key(key, is: "total_token_usage") {
                info.total = try scanUsage(&scanner)
            } else if scanner.key(key, is: "last_token_usage") {
                info.last = try scanUsage(&scanner)
            } else {
                try scanner.skipValue()
            }
        }
        return info
    }

    static func scanUsage(_ scanner: inout JSONScanner) throws(JSONScanError) -> CodexRawUsage? {
        guard try scanner.beginObjectIfPresent() else { return nil }
        var usage = CodexRawUsage()
        while let key = try scanner.nextMember() {
            if scanner.key(key, is: "input_tokens") {
                usage.input = TokenCount.optional(try scanner.readInteger())
            } else if scanner.key(key, is: "cached_input_tokens") {
                usage.cached = TokenCount.optional(try scanner.readInteger())
            } else if scanner.key(key, is: "cache_write_input_tokens") {
                usage.cacheWrite = TokenCount.optional(try scanner.readInteger())
            } else if scanner.key(key, is: "output_tokens") {
                usage.output = TokenCount.optional(try scanner.readInteger())
            } else if scanner.key(key, is: "reasoning_output_tokens") {
                usage.reasoning = TokenCount.optional(try scanner.readInteger())
            } else if scanner.key(key, is: "total_tokens") {
                usage.total = TokenCount.clamp(try scanner.readInteger())
            } else {
                try scanner.skipValue()
            }
        }
        return usage
    }
}
