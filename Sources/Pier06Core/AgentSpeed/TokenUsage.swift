// From zoefix/agent-speed v1.13.2 (MIT). See ThirdParty/AgentSpeed.
import Foundation

/// Record field presence as well as counts. A missing detail is not proof of zero usage.
struct TokenFields: OptionSet, Hashable, Sendable {
    let rawValue: UInt8
    static let input = Self(rawValue: 1)
    static let read = Self(rawValue: 2)
    static let write = Self(rawValue: 4)
    static let output = Self(rawValue: 8)
    static let reasoning = Self(rawValue: 16)
}

/// Normalized token usage of one response (METRICS 3.2).
public struct TokenUsage: Equatable, Hashable, Sendable {
    var reported: TokenFields = []
    public let input: Int
    public let cachedInput: Int
    public let cacheWriteInput: Int
    /// The part of `cacheWriteInput` written with a 1-hour lifetime (Claude only; METRICS 3.2).
    public let cacheWrite1hInput: Int
    public let output: Int
    public let reasoning: Int

    public var total: Int { input + output }

    public init(
        input: Int? = nil,
        cachedInput: Int? = nil,
        cacheWriteInput: Int? = nil,
        cacheWrite1hInput: Int = 0,
        output: Int? = nil,
        reasoning: Int? = nil
    ) {
        self.input = input ?? 0
        self.cachedInput = cachedInput ?? 0
        self.cacheWriteInput = cacheWriteInput ?? 0
        self.cacheWrite1hInput = cacheWrite1hInput
        self.output = output ?? 0
        self.reasoning = reasoning ?? 0
        if input != nil { reported.insert(.input) }
        if cachedInput != nil { reported.insert(.read) }
        if cacheWriteInput != nil { reported.insert(.write) }
        if output != nil { reported.insert(.output) }
        if reasoning != nil { reported.insert(.reasoning) }
    }

    public static let zero = TokenUsage()

    /// Field-wise maximum, used when merging repeated lines of one Claude message.
    func merged(with other: TokenUsage) -> TokenUsage {
        var result = TokenUsage(
            input: max(input, other.input),
            cachedInput: max(cachedInput, other.cachedInput),
            cacheWriteInput: max(cacheWriteInput, other.cacheWriteInput),
            cacheWrite1hInput: max(cacheWrite1hInput, other.cacheWrite1hInput),
            output: max(output, other.output),
            reasoning: max(reasoning, other.reasoning)
        )
        result.reported = reported.union(other.reported)
        return result
    }
}

extension Int {
    func saturatingAdd(_ other: Int) -> Int {
        let (result, overflow) = addingReportingOverflow(other)
        if overflow { return other > 0 ? .max : .min }
        return result
    }
}

enum TokenCount {
    /// Upper bound for a single token field; keeps every sum far away from `Int.max`.
    static let ceiling: Int64 = 1_000_000_000_000

    /// Missing values are 0, negative values clamp to 0 and absurd values clamp to `ceiling`.
    static func clamp(_ value: Int64?) -> Int {
        guard let value else { return 0 }
        return Int(min(max(value, 0), ceiling))
    }

    static func optional(_ value: Int64?) -> Int? { value.map { clamp($0) } }

    /// A normalized field that adds clamped counts saturates at `ceiling` too (METRICS 3.2).
    static func sum(_ values: Int...) -> Int {
        Int(min(ceiling, values.reduce(Int64(0)) { $0 + Int64($1) }))
    }
}
