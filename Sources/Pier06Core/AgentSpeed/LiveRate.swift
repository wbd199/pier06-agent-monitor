// From zoefix/agent-speed v1.13.2 (MIT). See ThirdParty/AgentSpeed.
// Engine/ResponseTiming.swift, and the output-only portions of SpeedEngine.swift and LiveRate.swift.
import Foundation

/// Interval rules of METRICS 3.3.
enum ResponseTiming {
    static let maxIntervalMs: Int64 = 15 * 60_000
    static let minDurationMs: Int64 = 500

    /// The widened start (`startMs'`) of a valid interval, or nil when the interval does not count as speed.
    static func effectiveStart(startMs: Int64?, endMs: Int64) -> Int64? {
        guard let startMs, endMs >= startMs else { return nil }
        // A saturated start (METRICS 3.6) can be farther than Int64 spans from the end.
        let (span, overflow) = endMs.subtractingReportingOverflow(startMs)
        guard !overflow, span <= maxIntervalMs, endMs >= Int64.min + minDurationMs else { return nil }
        return min(startMs, endMs - minDurationMs)
    }

    /// Length of the intersection of `[a0, a1]` and `[b0, b1]` in milliseconds.
    @inline(__always)
    static func overlap(_ a0: Int64, _ a1: Int64, _ b0: Int64, _ b1: Int64) -> Int64 {
        max(0, min(a1, b1) - max(a0, b0))
    }
}

/// The two Pier 06 sources emit final counts. Only work still generating needs an estimate.
enum LiveRate {
    static let liveWindowMs: Int64 = 3000
    static let recentWindowMs: Int64 = 10 * 60_000
    static let recentCount = 3
    static let fallbackWindowMs: Int64 = 30 * 60_000
    static let fallbackCount = 10
    static let staleMs: Int64 = 300_000
    static let seconds = Double(liveWindowMs) / 1000

    // Preserve millisecond boundaries through Date's floating-point representation.
    static func milliseconds(_ time: TimeInterval) -> Int64? {
        Int64(exactly: (time * 1000).rounded())
    }

    /// SpeedReferences, METRICS 6.2. The caller supplies responses in ascending end-time order.
    static func estimate(for agent: Agent, recent: [Reading], nowMs: Int64) -> Double? {
        func reference(window: Int64, count: Int, matching: (Reading) -> Bool) -> Double? {
            let cutoff = nowMs - window
            var output = 0.0
            var durationMs: Int64 = 0
            var samples = 0
            for record in recent.reversed() {
                if record.endMs < cutoff { break }
                guard matching(record), let start = record.effectiveStartMs else { continue }
                output += Double(record.output)
                durationMs += record.endMs - start
                samples += 1
                if samples == count { break }
            }
            return samples > 0 ? output / (Double(durationMs) / 1000) : nil
        }
        let id = agent.id
        if let own = reference(window: recentWindowMs, count: recentCount, matching: { $0.member == id }) {
            return own
        }
        if !agent.model.isEmpty,
            let byModel = reference(
                window: fallbackWindowMs, count: fallbackCount, matching: { $0.model == agent.model })
        {
            return byModel
        }
        return reference(window: fallbackWindowMs, count: fallbackCount) { $0.platform == agent.source.platform }
    }

    /// LiveWindow, METRICS 6.3. Invalid intervals still close earlier in-flight estimates.
    static func measure(
        nowMs: Int64, recent: [Reading], generating: [String: TimeInterval], agents: [Agent],
        add: (Rate, String, Platform) -> Void
    ) {
        let windowStart = nowMs - liveWindowMs
        var latestEnds: [String: Int64] = [:]
        for record in recent.reversed() {
            if record.endMs <= windowStart { break }
            if latestEnds[record.member] == nil { latestEnds[record.member] = record.endMs }
            guard let start = record.effectiveStartMs else { continue }
            let overlap = ResponseTiming.overlap(windowStart, nowMs, start, record.endMs)
            guard overlap > 0 else { continue }
            let share = Double(overlap) / Double(record.endMs - start)
            add(Rate(Double(record.output) * share / seconds), record.member, record.platform)
        }
        for agent in agents where agent.phase == .busy {
            let id = agent.id
            guard let began = generating[id], let inFlightStart = milliseconds(began),
                let lastLine = milliseconds(agent.updated.timeIntervalSince1970), nowMs - lastLine <= staleMs
            else { continue }
            let start = max(inFlightStart, latestEnds[id] ?? inFlightStart)
            let overlap = ResponseTiming.overlap(windowStart, nowMs, start, nowMs)
            guard overlap > 0, let speed = estimate(for: agent, recent: recent, nowMs: nowMs) else { continue }
            add(Rate(speed * Double(overlap) / Double(liveWindowMs), estimated: true), id, agent.source.platform)
        }
    }
}
