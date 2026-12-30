import XCTest

@testable import Pier06Core

final class MetricsTests: XCTestCase {
    private let now = Calendar.current.date(
        from: DateComponents(year: 2026, month: 12, day: 28, hour: 12, minute: 30))!
    func testWindowOverlapsSourcesAndDeduplicates() {
        let meter = Meter()
        let t = now.timeIntervalSince1970
        meter.advance(now: now)
        let event = Reading(key: "a", member: "g", platform: .codex, model: "gpt", output: 60, start: t - 6, end: t)
        meter.observe(event)
        meter.observe(event)
        meter.observe(
            Reading(key: "b", member: "a", platform: .antigravity, model: "gemini", output: 90, start: t - 2, end: t - 1))
        let first = meter.snapshot(at: now, generating: [:], agents: [])
        XCTAssertEqual(first.today, [.codex: 60, .antigravity: 90])
        XCTAssertEqual(first.total.value, 40, accuracy: 0.0001)
        XCTAssertEqual(first.speeds[.codex]?.value, 10)
        XCTAssertEqual(first.members["a"]?.value, 30)
        XCTAssertFalse(first.total.estimated)
        let middle = meter.snapshot(at: now.addingTimeInterval(1.5), generating: [:], agents: [])
        XCTAssertEqual(middle.total.value, 20, accuracy: 0.0001)
        let after = meter.snapshot(at: now.addingTimeInterval(3), generating: [:], agents: [])
        XCTAssertEqual(after.total.value, 0)
        XCTAssertEqual(after.output, 150)
    }
    func testEstimatedInFlightRateNeverIncreasesDailyOutput() {
        let meter = Meter()
        meter.advance(now: now)
        let t = now.timeIntervalSince1970
        var a = Agent(key: "one", source: .codex, phase: .busy, updated: now, model: "gpt")
        meter.observe(
            Reading(
                key: "old", member: a.id, platform: .codex, model: a.model, output: 100, start: t - 10, end: t - 5))
        let rate = meter.snapshot(at: now, generating: [a.id: t - 1.5], agents: [a])
        XCTAssertEqual(rate.total.value, 10)
        XCTAssertTrue(rate.total.estimated)
        XCTAssertEqual(rate.today[.codex], 100)
        a.phase = .waiting
        let wait = meter.snapshot(at: now, generating: [a.id: t - 1.5], agents: [a])
        XCTAssertEqual(wait.total.value, 0)
        XCTAssertEqual(wait.today[.codex], 100)
    }
    func testMidnightRolloverPreservesLiveWindow() {
        let midnight = Calendar.current.startOfDay(for: now)
        let t = midnight.timeIntervalSince1970
        let meter = Meter()
        meter.advance(now: midnight.addingTimeInterval(-0.1))
        meter.observe(
            Reading(key: "prev", member: "a", platform: .antigravity, model: "", output: 15, start: t - 2, end: t - 1))
        meter.advance(now: midnight)
        let before = meter.snapshot(at: midnight, generating: [:], agents: [])
        XCTAssertEqual(before.output, 0)
        XCTAssertEqual(before.total.value, 5)
        let item = Reading(key: "now", member: "b", platform: .codex, model: "", output: 30, start: nil, end: t)
        meter.observe(item)
        meter.observe(item)
        let daily = meter.snapshot(at: midnight, generating: [:], agents: [])
        // 午夜前的有效区间仍在窗口内，午夜后的记录没有起点，只计入今天的累计量。
        XCTAssertEqual(daily.total.value, 5)
        XCTAssertFalse(daily.total.estimated)
        XCTAssertEqual(daily.output, 30)
    }

    func testDailyBreakdownFollowsEndTimeAndReplacesTheEntireRecord() throws {
        let meter = Meter()
        let midnight = Calendar.current.startOfDay(for: now)
        let t = midnight.timeIntervalSince1970
        let file = URL(fileURLWithPath: "/fixture/a.db")
        func sample(_ key: String, _ end: Double, _ usage: TokenUsage) -> Reading {
            Reading(key: key, member: "agent", platform: .antigravity, model: "gemini",
                    usage: usage, start: t - 3, end: end)
        }
        meter.advance(now: midnight.addingTimeInterval(-0.1))
        meter.observe(sample("before", t - 1, TokenUsage(input: 80, output: 120)), owner: file)
        meter.advance(now: midnight)
        XCTAssertTrue(meter.snapshot(at: midnight, generating: [:], agents: []).daily.isEmpty)
        let a = sample("r", t, TokenUsage(input: 230, cachedInput: 80, output: 34, reasoning: 9))
        let b = sample("r", t, TokenUsage(input: 165, cachedInput: 15, output: 34, reasoning: 7))
        XCTAssertTrue(meter.observe(a, owner: file))
        XCTAssertFalse(meter.observe(a, owner: file))
        XCTAssertFalse(meter.observe(b, owner: URL(fileURLWithPath: "/fixture/duplicate.db")))
        XCTAssertTrue(meter.observe(b, owner: file))
        let values = try XCTUnwrap(meter.snapshot(at: midnight, generating: [:], agents: []).daily[.antigravity])
        XCTAssertEqual(values, DailyUsage(b.usage))
        XCTAssertEqual(values.total.value, 199)
    }

    func testMissingReversedAndTooLongDurationsOnlyCountTowardOutput() {
        let t = now.timeIntervalSince1970
        let meter = Meter()
        meter.advance(now: now)
        for (i, start) in [nil, t + 1, t - 900.001].enumerated() {
            meter.observe(
                Reading(key: "\(i)", member: "m", platform: .codex, model: "", output: 900, start: start, end: t))
        }
        let result = meter.snapshot(at: now, generating: [:], agents: [])
        XCTAssertEqual(result.output, 2700)
        XCTAssertEqual(result.total, Rate())
        XCTAssertTrue(result.members.isEmpty)
        meter.observe(
            Reading(key: "edge", member: "m", platform: .codex, model: "", output: 900, start: t - 900, end: t))
        XCTAssertEqual(meter.snapshot(at: now, generating: [:], agents: []).total.value, 1)
    }

    func testShortResponsesUseHalfASecondForOverlapAndReference() {
        let t = now.timeIntervalSince1970
        let a = Agent(key: "a", source: .codex, phase: .busy, updated: now)
        let meter = Meter()
        meter.advance(now: now)
        meter.observe(
            Reading(key: "a", member: a.id, platform: .codex, model: "", output: 100, start: t - 0.2, end: t))
        let tail = meter.snapshot(at: now.addingTimeInterval(2.6), generating: [:], agents: [])
        XCTAssertEqual(tail.total.value, 80.0 / 3, accuracy: 0.000001)
        let next = meter.snapshot(at: now.addingTimeInterval(5), generating: [a.id: t + 1], agents: [a])
        XCTAssertEqual(next.total, Rate(200, estimated: true))
        XCTAssertEqual(next.output, 100)
    }

    func testMeasuredAndEstimatedIntervalsAreClippedWithoutDoubleCounting() {
        let t = now.timeIntervalSince1970
        let a = Agent(key: "a", source: .app, phase: .busy, updated: now)
        let meter = Meter()
        meter.advance(now: now)
        meter.observe(
            Reading(key: "1", member: "g", platform: .codex, model: "", output: 200, start: t - 3, end: t + 1))
        meter.observe(
            Reading(key: "2", member: a.id, platform: .antigravity, model: "", output: 100, start: t - 3, end: t - 1))
        let result = meter.snapshot(at: now, generating: [a.id: t - 3], agents: [a])
        XCTAssertEqual(result.speeds[.codex], Rate(50))
        XCTAssertEqual(result.speeds[.antigravity], Rate(50, estimated: true))
        XCTAssertEqual(result.total, Rate(100, estimated: true))
        XCTAssertEqual(result.output, 300)
    }

    func testEstimatePrefersRecentAgentThenModelThenSourceAndExpires() {
        let t = now.timeIntervalSince1970
        let meter = Meter()
        meter.advance(now: now)
        var a = Agent(key: "active", source: .app, phase: .busy, updated: now, model: "shared")
        let flight = [a.id: t - 3]
        func rate() -> Rate {
            meter.snapshot(at: now, generating: flight, agents: [a]).total
        }
        func put(_ id: String, _ model: String, _ age: Int, _ tokens: Int) {
            let end = t - Double(age)
            meter.observe(
                Reading(
                    key: "\(age)", member: id, platform: .antigravity, model: model, output: tokens, start: end - 1,
                    end: end))
        }
        put("old", "shared", 1801, 100)
        XCTAssertEqual(rate(), Rate())
        put("other", "other", 5, 20)
        XCTAssertEqual(rate(), Rate(20, estimated: true))
        put(a.id, "shared", 601, 30)
        put("model", "shared", 600, 50)
        XCTAssertEqual(rate(), Rate(40, estimated: true))
        for age in [12, 10, 11, 13] { put(a.id, "shared", age, age) }
        XCTAssertEqual(rate(), Rate(11, estimated: true))
        a.updated = now.addingTimeInterval(-301)
        XCTAssertEqual(rate(), Rate())
    }
    func testNewestValidQuotaAndExpiry() {
        let meter = Meter()
        let t = now.timeIntervalSince1970
        let reset = now.addingTimeInterval(10)
        let current = Limit(.codex, group: "Codex", period: "7d", used: 68, reset: reset)
        let old = Limit(.codex, group: "Codex", period: "7d", used: 31, reset: reset)
        meter.advance(now: now)
        meter.updateLimits([current], time: t)
        meter.updateLimits([old], time: t - 1)
        XCTAssertEqual(meter.snapshot(at: now, generating: [:], agents: []).codexLimits, [current])
        XCTAssertEqual(meter.snapshot(at: reset, generating: [:], agents: []).codexLimits, [current.empty])
        XCTAssertNil(Limit(.antigravity, group: "Gemini", period: "5h", used: .infinity).used)
    }
    func testSmartFollowsEarliestWorkerThenLastFocus() {
        let a = Agent(
            key: "third", source: .app, phase: .busy, updated: now, model: "GPT-5",
            began: now.addingTimeInterval(-150))
        var b = Agent(key: "first", source: .codex, phase: .busy, updated: now, began: now.addingTimeInterval(-200))
        let c = Agent(
            key: "wait", source: .app, phase: .waiting, updated: now, model: "Gemini",
            began: now.addingTimeInterval(-600))
        let first = QuotaFocus.next(Snapshot([a, c, b]), previous: nil)
        XCTAssertEqual(first?.platform, .codex)
        b.phase = .done
        let next = QuotaFocus.next(Snapshot([a, c, b]), previous: first)
        XCTAssertEqual(next?.platform, .antigravity)
        XCTAssertEqual(next?.group, "Claude/GPT")
        XCTAssertEqual(QuotaFocus.next(Snapshot([b, c]), previous: next), next)
        let windows = Limit.codexDefault + Limit.antigravityDefault
        XCTAssertEqual(QuotaFocus.visible(windows, mode: .smart, focus: first, custom: []), Limit.codexDefault)
        XCTAssertEqual(QuotaFocus.visible(windows, mode: .smart, focus: next, custom: []), [windows[3]])
        XCTAssertEqual(QuotaFocus.visible(windows, mode: .all, focus: next, custom: []), windows)
        XCTAssertEqual(
            QuotaFocus.visible(windows, mode: .custom, focus: first, custom: [windows[1].id, windows[2].id]),
            [windows[1], windows[2]])
        XCTAssertTrue(QuotaFocus.visible(windows, mode: .custom, focus: next, custom: []).isEmpty)
    }
    func testCustomChoiceKeepsItsPlaceWhileAwaitingData() {
        let desired = Limit(.antigravity, group: "Claude/GPT", period: "5h", used: 47, reset: now)
        let selection = Set([desired.id])
        let placeholders = QuotaFocus.visible(Limit.antigravityDefault, mode: .custom, focus: nil, custom: selection)
        XCTAssertEqual(placeholders, [desired.empty])
        let loaded = QuotaFocus.visible([desired], mode: .custom, focus: nil, custom: selection)
        XCTAssertEqual(loaded, [desired])
        XCTAssertNil(Limit(placeholder: "malformed"))
    }
    func testNativeUsageReport() {
        let usage = """
            {"status":"SUCCESS","num_turns":0,"command":{"name":"usage","data":{"groups":[
                {"displayName":"Gemini","buckets":[
                    {"bucketId":"5h","remainingFraction":0.65,"resetTime":"2026-12-30T01:02:03.000Z"},
                    {"bucketId":"weekly","remaining":{"value":1}},
                    {"bucketId":"daily","remainingFraction":0.5,"disabled":true}]},
                {"displayName":"third party","buckets":[
                    {"bucketId":"weekly","remainingFraction":0,"resetTime":{"seconds":1900000000}},
                    {"bucketId":"session","remainingFraction":1.5}]}]}}}
            """
        let result = Limit.antigravityReport(Data(usage.utf8))
        XCTAssertEqual(result.count, 3)
        guard result.count == 3 else { return }
        XCTAssertEqual(result[0].used!, 35, accuracy: 0.00001)
        XCTAssertEqual(result[0].period, "5h")
        XCTAssertEqual(result[0].reset, ISO8601DateFormatter().date(from: "2026-12-30T01:02:03Z"))
        XCTAssertEqual(result[1].used, 0)
        XCTAssertNil(result[1].reset)
        XCTAssertEqual(result[2].group, "Claude/GPT")
        XCTAssertEqual(result[2].used, 100)
        XCTAssertEqual(result[2].reset, Date(timeIntervalSince1970: 1_900_000_000))
        for text in [
            usage.replacingOccurrences(of: "SUCCESS", with: "FAILED"),
            usage.replacingOccurrences(of: "usage", with: "prompt"),
            usage.replacingOccurrences(of: "\"num_turns\":0", with: "\"num_turns\":1"), "invalid",
        ] {
            XCTAssertTrue(Limit.antigravityReport(Data(text.utf8)).isEmpty)
        }
    }
    func testCodexPeriodBasedOnActualWindow() {
        let primary = CodexRateLimits.Slot(usedPercent: 0, windowMinutes: 10080, resetsAt: nil, resetsInSeconds: 20)
        let windows = CodexRateLimits(primary: primary).limits(at: now)
        XCTAssertEqual(windows.count, 1)
        XCTAssertEqual(windows.first?.period, "7d")
        XCTAssertEqual(windows.first?.reset, now.addingTimeInterval(20))
        XCTAssertTrue(CodexRateLimits(isCodexBucket: false, primary: primary).limits(at: now).isEmpty)
    }

    func testMixedCLIGroupsAndBucketsKeepValidWindows() throws {
        let json = """
            {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[
              {"displayName":"Gemini 4 Argon","name":"ignored","buckets":[
                {"id":"argon-5h","remainingFraction":0.5,"remaining_fraction":0.9,"reset_time":1794800000},
                false,{"bucketId":"weekly","id":"5h","remainingFraction":{"case":"remainingFraction","value":0.8}},
                {"id":"5h","remaining_fraction":1}]},
              "invalid group", {"name":"Gemini","buckets":[{"id":"weekly","remainingFraction":true}]}],
              "buckets":[{"id":"3p-weekly","remaining_fraction":1,"reset_time":1794800000123},
                         {"id":"other-weekly","remaining_fraction":1}]}}}
            """
        let result = Limit.antigravityReport(Data(json.utf8))
        XCTAssertEqual(result.map(\.period), ["5h", "7d", "7d"])
        XCTAssertEqual(result.map(\.group), ["Gemini Argon", "Gemini Argon", "Claude/GPT"])
        let session = try XCTUnwrap(result.first)
        XCTAssertEqual(session.used, 50)
        XCTAssertEqual(session.reset, Date(timeIntervalSince1970: 1_794_800_000))
        XCTAssertEqual(try XCTUnwrap(result.dropFirst().first?.used), 20, accuracy: 0.00001)
        XCTAssertEqual(result.last?.reset, Date(timeIntervalSince1970: 1_794_800_000.123))
    }

    func testPartialQuotaOnlyRetainsOriginalObservationUntilExpiration() throws {
        let session = Limit(.antigravity, group: "Gemini", period: "5h", used: 40, reset: now.addingTimeInterval(600))
        let weekly = Limit(.antigravity, group: "Gemini", period: "7d", used: 20)
        let other = Limit(.antigravity, group: "Claude/GPT", period: "7d", used: 15)
        let first = AntigravitySummary.keep([], [session, weekly, other], at: now)
        let partial = AntigravitySummary.keep(first, [other], at: now.addingTimeInterval(300))
        XCTAssertEqual(partial.map(\.id), first.map(\.id))
        XCTAssertEqual(partial.map(\.carried), [true, true, false])
        XCTAssertEqual(partial[0].observedAt, now)
        XCTAssertNil(partial[0].valid(at: now.addingTimeInterval(600)).used)
        let later = AntigravitySummary.keep(partial, [other], at: now.addingTimeInterval(600))
        XCTAssertEqual(later.map(\.id), [weekly.id, other.id])
        XCTAssertEqual(later[0].observedAt, now)
        let expired = AntigravitySummary.keep(later, [other], at: now.addingTimeInterval(86400))
        XCTAssertEqual(expired.map(\.id), [other.id])
        XCTAssertTrue(AntigravitySummary.keep(first, [], at: now).allSatisfy { $0.used == nil })
        XCTAssertFalse(AntigravitySummary.keep(later, [weekly], at: now.addingTimeInterval(800))[0].carried)
    }

    func testAntigravityCorrectionOnlyFromSameFileAndDoesNotLeaveSpeedBehind() {
        let m = Meter()
        let t = now.timeIntervalSince1970
        m.advance(now: now)
        let original = URL(fileURLWithPath: "/app.db")
        let copy = URL(fileURLWithPath: "/cli.db")
        func sample(_ value: Int) -> Reading {
            Reading(key: "A/id", member: "a", platform: .antigravity, model: "Gemini", output: value, start: t - 3, end: t)
        }
        XCTAssertTrue(m.observe(sample(30), owner: original))
        XCTAssertFalse(m.observe(sample(90), owner: copy))
        XCTAssertTrue(m.observe(sample(60), owner: original))
        XCTAssertFalse(m.observe(sample(60), owner: original))
        let measured = m.snapshot(at: now, generating: [:], agents: [])
        XCTAssertEqual(measured.total.value, 20)
        XCTAssertEqual(measured.output, 60)
    }
}
