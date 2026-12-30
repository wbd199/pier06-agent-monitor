// Adapted from zoefix/agent-speed v1.13.2 (MIT). See ThirdParty/AgentSpeed.
import Foundation

/// The usage and advisor calls of one MiniMax Code message row (METRICS 4.24).
struct MinimaxMessage: Equatable, Sendable {
    /// What a row is, with its `role` column (METRICS 4.24 *Message rows*).
    enum Kind: Equatable, Sendable {
        case user
        /// A finished model step: an assistant row with a `usage` object.
        case step
        /// The snapshot of a step whose `run_code` tool is running: replaced in place later.
        case pending
        /// A settled proactive advisor review between steps.
        case review
        case other
    }

    /// `input_tokens`, `output_tokens`, `cache_read` and `cache_write` as token values (absent → 0).
    struct Counts: Hashable, Sendable {
        var input = 0
        var output = 0
        var cacheRead = 0
        var cacheWrite = 0
    }

    /// Borrowed only while parsing the row: kind, usage and tool name can all follow the result.
    private struct AdvisorResult {
        var kind: Kind
        var id: String
        var scanner: JSONScanner
    }

    private var explicitKind: Kind?
    var hasUsage = false
    var counts = Counts()
    /// `usage.request_duration_ms` when its truncated value is above 0.
    var requestMs: Int64?
    /// `tool_calls` is a non-empty array.
    var hasToolCalls = false
    var advisors: [MinimaxAdvisor] = []

    func kind(role: String?) -> Kind {
        if let explicitKind { return role == "assistant" ? explicitKind : .other }
        if role == "user" { return .user }
        if role == "assistant" { return hasUsage ? .step : .pending }
        return .other
    }

    /// Nil when the text is not a JSON object (a malformed row).
    static func parse(_ bytes: UnsafeRawBufferPointer, role: String? = "assistant",
                      parseAdvisor: (UnsafeRawBufferPointer, String) -> MinimaxAdvisor? = MinimaxAdvisor.parse) -> MinimaxMessage? {
        var scanner = JSONScanner(bytes)
        var message = MinimaxMessage()
        var results: [AdvisorResult] = []
        do {
            try scanner.beginObject()
            while let key = try scanner.nextMember() {
                if scanner.key(key, is: "kind") {
                    message.explicitKind = try scanner.readStringMatch(["advisor_review"]).map { $0 == 0 ? .review : .other }
                } else if scanner.key(key, is: "usage") {
                    try readUsage(&scanner, into: &message)
                } else if scanner.key(key, is: "tool_calls") {
                    try readToolCalls(&scanner, into: &message, results: &results)
                } else {
                    try scanner.skipValue()
                }
            }
            try scanner.finish()
            let kind = message.kind(role: role)
            for var result in results where result.kind == kind {
                if let advisor = try result.scanner.withStringBytes(maxBytes: MinimaxAdvisor.maxResultBytes, {
                    parseAdvisor($0, result.id)
                }) {
                    message.advisors.append(advisor)
                }
            }
        } catch {
            return nil
        }
        return message
    }

    private static func readUsage(_ scanner: inout JSONScanner, into message: inout MinimaxMessage) throws(JSONScanError) {
        message.hasUsage = scanner.nextIsObject
        message.counts = Counts()
        message.requestMs = nil
        guard message.hasUsage else {
            try scanner.skipValue()
            return
        }
        try scanner.beginObject()
        while let key = try scanner.nextMember() {
            if scanner.key(key, is: "input_tokens") {
                message.counts.input = TokenCount.clamp(try scanner.readNumber()?.truncated)
            } else if scanner.key(key, is: "output_tokens") {
                message.counts.output = TokenCount.clamp(try scanner.readNumber()?.truncated)
            } else if scanner.key(key, is: "cache_read") {
                message.counts.cacheRead = TokenCount.clamp(try scanner.readNumber()?.truncated)
            } else if scanner.key(key, is: "cache_write") {
                message.counts.cacheWrite = TokenCount.clamp(try scanner.readNumber()?.truncated)
            } else if scanner.key(key, is: "request_duration_ms") {
                message.requestMs = finite(try scanner.readNumber()).flatMap { $0 > 0 ? $0 : nil }
            } else {
                try scanner.skipValue()
            }
        }
    }

    private static func readToolCalls(_ scanner: inout JSONScanner, into message: inout MinimaxMessage,
                                      results: inout [AdvisorResult]) throws(JSONScanError) {
        message.hasToolCalls = false
        results = []
        guard try scanner.beginArrayIfPresent() else {
            try scanner.skipValue()
            return
        }
        while try scanner.nextElement() {
            message.hasToolCalls = true
            guard scanner.nextIsObject else {
                try scanner.skipValue()
                continue
            }
            try readToolCall(&scanner, results: &results)
        }
    }

    private static func readToolCall(_ scanner: inout JSONScanner,
                                     results: inout [AdvisorResult]) throws(JSONScanError) {
        var id: String?
        var name: String?
        var result: JSONScanner?
        try scanner.beginObject()
        while let key = try scanner.nextMember() {
            if scanner.key(key, is: "tool_call_id") {
                id = try fullString(&scanner)
            } else if scanner.key(key, is: "tool_name") {
                name = try fullString(&scanner)
            } else if scanner.key(key, is: "tool_call_result_data") {
                result = scanner.nextIsString ? scanner : nil
                try scanner.skipValue()
            } else {
                try scanner.skipValue()
            }
        }
        guard let id, !id.isEmpty, let name else { return }
        if let result, name == "advisor" || name == "advisor_review" {
            results.append(AdvisorResult(kind: name == "advisor" ? .step : .review, id: id, scanner: result))
        }
    }

    /// A string value of any length, decoded; nil (consumed) for any other value.
    static func fullString(_ scanner: inout JSONScanner) throws(JSONScanError) -> String? {
        guard scanner.nextIsString else {
            try scanner.skipValue()
            return nil
        }
        return try scanner.withStoredText { String(decoding: $0, as: UTF8.self) }
    }

    static func finite(_ number: JSONNumber?) -> Int64? {
        guard let number, number.isFinite else { return nil }
        return number.truncated
    }
}


/// Only the usage, model and duration of a settled consultation (METRICS 4.24 *Advisor calls*).
struct MinimaxAdvisor: Equatable, Sendable {
    static let maxResultBytes = 1 << 20

    let id: String
    var model: String?
    var durationMs: Int64?
    var usage = TokenUsage()

    /// A malformed result loses only this consultation, not the step or its actions.
    static func parse(_ bytes: UnsafeRawBufferPointer, id: String) -> MinimaxAdvisor? {
        var scanner = JSONScanner(bytes)
        var advisor: MinimaxAdvisor?
        do {
            try scanner.beginObject()
            while let key = try scanner.nextMember() {
                if scanner.key(key, is: "details") {
                    advisor = try details(&scanner, id: id)
                } else {
                    try scanner.skipValue()
                }
            }
            try scanner.finish()
        } catch {
            return nil
        }
        return advisor
    }

    private static func details(_ scanner: inout JSONScanner, id: String) throws(JSONScanError) -> MinimaxAdvisor? {
        guard scanner.nextIsObject else {
            try scanner.skipValue()
            return nil
        }
        var advisor = MinimaxAdvisor(id: id)
        var input: Int?, read: Int?, write: Int?, output: Int?
        try scanner.beginObject()
        while let key = try scanner.nextMember() {
            if scanner.key(key, is: "modelId") {
                advisor.model = try scanner.readString()?.trimmingCharacters(in: .whitespacesAndNewlines)
            } else if scanner.key(key, is: "durationMs") {
                advisor.durationMs = MinimaxMessage.finite(try scanner.readNumber()).flatMap { $0 > 0 ? $0 : nil }
            } else if scanner.key(key, is: "inputTokens") {
                input = TokenCount.clamp(try scanner.readNumber()?.truncated)
            } else if scanner.key(key, is: "cacheReadTokens") {
                read = TokenCount.clamp(try scanner.readNumber()?.truncated)
            } else if scanner.key(key, is: "cacheWriteTokens") {
                write = TokenCount.clamp(try scanner.readNumber()?.truncated)
            } else if scanner.key(key, is: "outputTokens") {
                output = TokenCount.clamp(try scanner.readNumber()?.truncated)
            } else {
                try scanner.skipValue()
            }
        }
        // The advisor's input already includes both caches.
        let cached = read.map { min($0, input ?? 0) }
        advisor.usage = TokenUsage(input: input, cachedInput: cached,
            cacheWriteInput: write.map { min($0, (input ?? 0) - (cached ?? 0)) }, output: output)
        return advisor.usage.total > 0 ? advisor : nil
    }
}
