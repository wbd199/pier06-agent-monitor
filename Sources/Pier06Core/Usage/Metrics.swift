import Foundation

public struct Rate: Equatable, Sendable {
    public var value: Double
    public var estimated: Bool
    public init(_ value: Double = 0, estimated: Bool = false) {
        self.value = value
        self.estimated = estimated
    }
    public static func + (a: Self, b: Self) -> Self {
        Rate(a.value + b.value, estimated: a.estimated || b.estimated)
    }
}

public struct Metrics: Equatable, Sendable {
    public var platforms: [Platform] = [.codex, .antigravity]
    /// An idle day needs a new snapshot even if all counters are still zero.
    public internal(set) var dayStart: Date?
    public var daily: [Platform: DailyUsage] = [:]
    public var today: [Platform: Int] { daily.compactMapValues { $0.output.value } }
    public var speeds: [Platform: Rate] = [:]
    public var members: [String: Rate] = [:]
    public var codexLimits: [Limit] = Limit.codexDefault
    public var antigravityLimits: [Limit] = Limit.antigravityDefault
    public var antigravityStatus: QuotaStatus = .waiting
    public var incomplete: Set<Platform> = []
    public var pending: Set<Platform> = []
    public var limits: [Limit] { codexLimits + antigravityLimits }
    public var total: Rate { speeds.values.reduce(Rate(), +) }
    public var output: Int { daily.values.reduce(0) { $0.saturatingAdd($1.output.value ?? 0) } }
    public init() {}
}

struct Reading: Equatable {
    let key: String
    let member: String
    let platform: Platform
    let model: String
    let usage: TokenUsage
    var output: Int { usage.output }
    let endMs: Int64
    let effectiveStartMs: Int64?

    init(
        key: String, member: String, platform: Platform, model: String, output: Int, start: TimeInterval?,
        end: TimeInterval
    ) {
        self.init(key: key, member: member, platform: platform, model: model,
                  usage: TokenUsage(output: output), start: start, end: end)
    }

    init(
        key: String, member: String, platform: Platform, model: String, usage: TokenUsage, start: TimeInterval?,
        end: TimeInterval
    ) {
        self.key = key
        self.member = member
        self.platform = platform
        self.model = model
        self.usage = usage
        // An invalid end is rejected by the meter's retention cutoff.
        endMs = LiveRate.milliseconds(end) ?? .min
        effectiveStartMs = ResponseTiming.effectiveStart(
            startMs: usage.reported.contains(.output) ? start.flatMap(LiveRate.milliseconds) : nil, endMs: endMs)
    }
}

/// 根据回答与过去 3 秒窗口的重叠时间分摊输出。预估只用于瞬时读数，绝不写入今日输出。
final class Meter {
    var plan = ConnectionPlan()
    private var identifiers = Set<String>()
    private var revisable: [String: (file: URL, reading: Reading)] = [:]
    private var recent: [Reading] = []
    private var day: [Platform: DailyUsage] = [:]
    private var dayStart: Int64 = 0
    private var lowerBound: Int64 = 0
    private var newestLimits: (time: TimeInterval, windows: [Limit])?
    private var referenceOrderDirty = false
    private var lastPrune: Int64 = 0

    func advance(now: Date) {
        guard let time = LiveRate.milliseconds(now.timeIntervalSince1970),
            let start = LiveRate.milliseconds(Calendar.current.startOfDay(for: now).timeIntervalSince1970)
        else { return }
        if start != dayStart {
            dayStart = start
            day.removeAll(keepingCapacity: true)
            identifiers.removeAll(keepingCapacity: true)
            revisable = revisable.filter { $0.value.reading.endMs >= start - LiveRate.fallbackWindowMs }
            for r in recent {
                if identifiers.insert(r.key).inserted, r.endMs >= start { day[r.platform, default: DailyUsage()].add(r.usage) }
            }
        }
        lowerBound = time - LiveRate.fallbackWindowMs
        if time - lastPrune > 5000 {
            recent.removeAll { $0.endMs < lowerBound }
            lastPrune = time
        }
    }

    // 同一会话库的终态可能被回填。原位修正累计与窗口，不接受另一文件的重复副本。
    @discardableResult
    func observe(_ r: Reading, owner: URL? = nil) -> Bool {
        guard !r.usage.reported.isEmpty, r.output >= 0, r.endMs >= min(dayStart, lowerBound),
            r.endMs <= lowerBound + LiveRate.fallbackWindowMs + 60_000
        else { return false }
        let selected = plan.accepts(r.platform, r.model)
        if identifiers.contains(r.key) {
            guard let owner, let prior = revisable[r.key], prior.file == owner, prior.reading != r else { return false }
            if prior.reading.endMs >= dayStart {
                let platform = prior.reading.platform
                day[platform]?.add(prior.reading.usage, sign: -1)
                if day[platform] == DailyUsage() { day[platform] = nil }
            }
            if prior.reading.endMs >= lowerBound - 5000 { recent.removeAll { $0.key == r.key } }
        }
        // A corrected model can move an earlier reading out of the current selection.
        guard selected else {
            if owner != nil {
                identifiers.remove(r.key)
                revisable[r.key] = nil
            }
            return false
        }
        identifiers.insert(r.key)
        if let owner { revisable[r.key] = (owner, r) }
        if r.endMs >= dayStart { day[r.platform, default: DailyUsage()].add(r.usage) }
        if r.endMs >= lowerBound {
            if let last = recent.last, last.endMs >= r.endMs { referenceOrderDirty = true }
            recent.append(r)
        }
        return true
    }

    func updateLimits(_ windows: [Limit], time: TimeInterval) {
        if !windows.isEmpty && time >= (newestLimits?.time ?? 0) { newestLimits = (time, windows) }
    }

    func snapshot(at date: Date, generating: [String: TimeInterval], agents: [Agent]) -> Metrics {
        if referenceOrderDirty {
            // The speed window iterates backwards. Break ties by ascending response key.
            recent.sort { $0.endMs != $1.endMs ? $0.endMs < $1.endMs : $0.key > $1.key }
            referenceOrderDirty = false
        }
        var result = Metrics()
        result.platforms = plan.platforms
        result.daily = day
        if let q = newestLimits {
            result.codexLimits = q.windows.map { $0.valid(at: date) }
        }
        if !plan.enabled.contains(.codex) { result.codexLimits = [] }
        if !plan.enabled.contains(.antigravity) { result.antigravityLimits = [] }
        guard let nowMs = LiveRate.milliseconds(date.timeIntervalSince1970) else { return result }
        LiveRate.measure(nowMs: nowMs, recent: recent, generating: generating, agents: agents) {
            rate, id, platform in
            guard rate.value > 0 && rate.value.isFinite else { return }
            result.members[id] = (result.members[id] ?? Rate()) + rate
            result.speeds[platform] = (result.speeds[platform] ?? Rate()) + rate
        }
        return result
    }
}
