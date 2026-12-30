import Foundation

extension TokenUsage {
    /// Some clients log the uncached prompt separately from both cache counters.
    static func separate(input: Int?, read: Int?, write: Int?, output: Int?, reasoning: Int? = nil) -> Self {
        TokenUsage(input: input.map { TokenCount.sum($0, read ?? 0, write ?? 0) },
                   cachedInput: read, cacheWriteInput: write, output: output, reasoning: reasoning)
    }
}

/// A sum and its coverage. Removal also reverses coverage when a provider corrects a record.
public struct TokenSum: Equatable, Sendable {
    private var sum = 0
    private var known = 0
    private var missing = 0
    public var value: Int? { known > 0 ? sum : nil }
    public var partial: Bool { known > 0 && missing > 0 }

    public init() {}
    mutating func add(_ count: Int, reported: Bool, sign: Int) {
        if reported {
            sum = sum.saturatingAdd(sign * count)
            known += sign
        } else {
            missing += sign
        }
    }

    public static func + (a: Self, b: Self) -> Self {
        var result = a
        result.sum = a.sum.saturatingAdd(b.sum)
        result.known += b.known
        result.missing += b.missing
        return result
    }
}

/// Input already contains cache traffic. Reasoning is part of output.
public struct DailyUsage: Equatable, Sendable {
    public private(set) var input = TokenSum()
    public private(set) var cacheRead = TokenSum()
    public private(set) var cacheWrite = TokenSum()
    public private(set) var output = TokenSum()
    public private(set) var reasoning = TokenSum()
    public var total: TokenSum { input + output }

    public init() {}
    public init(_ usage: TokenUsage) { add(usage) }

    mutating func add(_ usage: TokenUsage, sign: Int = 1) {
        let fields = usage.reported
        input.add(usage.input, reported: fields.contains(.input), sign: sign)
        cacheRead.add(usage.cachedInput, reported: fields.contains(.read), sign: sign)
        cacheWrite.add(usage.cacheWriteInput, reported: fields.contains(.write), sign: sign)
        output.add(usage.output, reported: fields.contains(.output), sign: sign)
        reasoning.add(usage.reasoning, reported: fields.contains(.reasoning), sign: sign)
    }

    public static func + (a: Self, b: Self) -> Self {
        var result = DailyUsage()
        result.input = a.input + b.input
        result.cacheRead = a.cacheRead + b.cacheRead
        result.cacheWrite = a.cacheWrite + b.cacheWrite
        result.output = a.output + b.output
        result.reasoning = a.reasoning + b.reasoning
        return result
    }
}
