import XCTest

@testable import Pier06Core

final class RolloutTests: XCTestCase {
    let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 16))!
    private var file: URL!
    private var stream: Rollout!
    private var meter: Meter!
    override func setUpWithError() throws {
        let base = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let path = base.appendingPathComponent("tmp/unit/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        file = path.appendingPathComponent("sample.jsonl")
        stream = Rollout(file, agent: Agent(key: "x", source: .codex, phase: .busy, updated: now))
        meter = Meter()
        meter.advance(now: now)
    }
    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }
    private func line(_ offset: Double, _ type: String, _ payload: String, _ ordinal: Int = 0) -> String {
        let stamp = ISO8601DateFormatter().string(from: now.addingTimeInterval(offset))
        return "{\"type\":\"\(type)\",\"ordinal\":\(ordinal),\"timestamp\":\"\(stamp)\",\"payload\":{\(payload)}}\n"
    }
    private var metrics: Metrics { meter.snapshot(at: now, generating: [:], agents: []) }
    private func append(_ contents: String) throws {
        let out = try FileHandle(forWritingTo: file)
        defer { try? out.close() }
        try out.seekToEnd()
        try out.write(contentsOf: Data(contents.utf8))
    }
    func testPartialLineBudgetAndReplacement() throws {
        let contents =
            line(-4, "session_meta", "\"id\":\"x\"")
            + line(-4, "turn_context", "\"model\":\"gpt-test\"")
            + line(-3, "event_msg", "\"type\":\"task_started\"")
            + line(0, "token_usage_record", "\"response_id\":\"one\",\"usage\":{\"output_tokens\":81}")
        try Data(contents.dropLast(2).utf8).write(to: file)
        repeat { try stream.read(from: 0, meter: meter, budget: 17) } while stream.more
        XCTAssertEqual(metrics.output, 0)
        XCTAssertEqual(stream.generating, now.timeIntervalSince1970 - 3)
        XCTAssertEqual(stream.model, "gpt-test")
        try append("}\n")
        try stream.read(from: 0, meter: meter)
        XCTAssertEqual(metrics.output, 81)
        XCTAssertEqual(metrics.total.value, 27)
        try stream.read(from: 0, meter: meter)
        XCTAssertEqual(metrics.output, 81)
        let new =
            contents + line(0, "token_usage_record", "\"response_id\":\"two\",\"usage\":{\"output_tokens\":2}")
        try Data(new.utf8).write(to: file, options: .atomic)
        try stream.read(from: 0, meter: meter)
        XCTAssertEqual(metrics.output, 83)
        try FileManager.default.removeItem(at: file)
        XCTAssertThrowsError(try stream.read(from: 0, meter: meter))
        XCTAssertFalse(stream.available)
    }
    func testMissingStartRequiresActualOutputAndRespectsIndexedTurns() throws {
        let header = line(-6, "session_meta", #""id":"x","subagent_history_start_ordinal":3"#)
        let inherited = line(-5, "response_item", #""type":"reasoning""#, 2)
        let setup = line(-4, "response_item", #""type":"message","role":"developer""#, 3)
        try Data((header + inherited + setup).utf8).write(to: file)
        var direct = Agent(key: "x", source: .codex, phase: .unknown, updated: .distantPast)
        try stream.read(from: 0, meter: meter)
        stream.reconcile(&direct, at: now)
        XCTAssertEqual(direct.updated, .distantPast)

        try append(line(-2, "response_item", #""type":"function_call""#, 4))
        try stream.read(from: 0, meter: meter)
        var indexed = Agent(key: "x", source: .codex, phase: .waiting, updated: now.addingTimeInterval(-5))
        stream.reconcile(&indexed, at: now)
        XCTAssertEqual(indexed.phase, .waiting)
        stream.reconcile(&direct, at: now)
        XCTAssertEqual(direct.phase, .busy)
        XCTAssertEqual(direct.began, now.addingTimeInterval(-2))

        try append(line(0, "event_msg", #""type":"task_complete","turn_id":"t""#, 5))
        try stream.read(from: 0, meter: meter)
        var ended = Agent(key: "x", source: .codex, phase: .unknown, updated: .distantPast)
        stream.reconcile(&ended, at: now)
        XCTAssertEqual(ended.phase, .done)
    }

    func testSubagentBoundaryAndDuplicateEvents() throws {
        let header = line(-25, "session_meta", "\"id\":\"x\",\"subagent_history_start_ordinal\":3")
        let old = line(
            -20, "token_usage_record", "\"response_id\":\"inherited\",\"usage\":{\"output_tokens\":500}", 2)
        let event = line(0, "token_usage_record", "\"response_id\":\"r\",\"usage\":{\"output_tokens\":45}", 3)
        let legacy = line(
            0, "event_msg",
            "\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"output_tokens\":110}},\"rate_limits\":{\"limit_id\":\"codex\",\"primary\":{\"used_percent\":18,\"window_minutes\":300,\"resets_in_seconds\":3600}}",
            4)
        let contents = header + old + "{invalid\n" + event + event + legacy
        try Data(contents.utf8).write(to: file)
        try stream.read(from: Int64(header.utf8.count), meter: meter)
        XCTAssertEqual(metrics.output, 45)
        XCTAssertEqual(metrics.codexLimits.first?.used, 18)
        XCTAssertEqual(metrics.codexLimits.first?.period, "5h")
        XCTAssertEqual(metrics.codexLimits.first?.reset, now.addingTimeInterval(3600))
    }
    func testModernUsageCountsCacheAndReasoningOnlyOnce() throws {
        let one = line(-1, "token_usage_record",
            #""response_id":"r1","usage":{"input_tokens":1100,"cached_input_tokens":800,"cache_write_input_tokens":40,"output_tokens":99,"reasoning_output_tokens":77,"total_tokens":1199}"#)
        let two = line(0, "token_usage_record",
            #""response_id":"r2","usage":{"input_tokens":150,"cached_input_tokens":0,"output_tokens":25,"reasoning_output_tokens":0}"#)
        try Data((one + one + two).utf8).write(to: file)
        try stream.read(from: 0, meter: meter)
        let day = try XCTUnwrap(metrics.daily[.codex])
        XCTAssertEqual(day.input.value, 1250)
        XCTAssertEqual(day.cacheRead.value, 800)
        XCTAssertFalse(day.cacheRead.partial)
        XCTAssertEqual(day.cacheWrite.value, 40)
        XCTAssertTrue(day.cacheWrite.partial)
        XCTAssertEqual(day.output.value, 124)
        XCTAssertEqual(day.reasoning.value, 77)
        XCTAssertEqual(day.total.value, 1374)
        XCTAssertFalse(day.total.partial)
        XCTAssertEqual(metrics.output, 124)
    }

    func testLegacyDeltaIncludesOnlyNewUsageAndRecoversAfterReset() throws {
        func usage(_ i: Int, _ c: Int, _ o: Int, _ r: Int) -> String {
            #"{"input_tokens":\#(i),"cached_input_tokens":\#(c),"output_tokens":\#(o),"reasoning_output_tokens":\#(r),"total_tokens":\#(i+o)}"#
        }
        func row(_ offset: Double, _ all: String, _ last: String) -> String {
            line(offset, "event_msg",
                 #""type":"token_count","info":{"total_token_usage":\#(all),"last_token_usage":\#(last)}"#)
        }
        let first = row(-5, usage(120, 60, 40, 25), usage(20, 10, 9, 3))
        let next = row(-2, usage(200, 90, 56, 29), usage(80, 30, 16, 4))
        let reset = row(0, usage(30, 5, 8, 2), usage(30, 5, 8, 2))
        try Data((first + next + next + reset).utf8).write(to: file)
        try stream.read(from: 0, meter: meter)
        let day = try XCTUnwrap(metrics.daily[.codex])
        XCTAssertEqual(day.input.value, 130)
        XCTAssertEqual(day.cacheRead.value, 45)
        XCTAssertEqual(day.output.value, 33)
        XCTAssertEqual(day.reasoning.value, 9)
        XCTAssertEqual(day.total.value, 163)
    }

    func testLegacyUsesLastAndThenDifferences() throws {
        func event(_ seconds: Double, _ n: Int, _ last: Int) -> String {
            line(
                seconds, "event_msg",
                "\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"total_tokens\":\(n+20),\"output_tokens\":\(n)},\"last_token_usage\":{\"output_tokens\":\(last)}}"
            )
        }
        let contents = event(-10, 100, 6) + event(-9, 100, 6) + event(-7, 120, 20) + event(-6, 15, 3)
        try Data(contents.utf8).write(to: file)
        try stream.read(from: 0, meter: meter)
        XCTAssertEqual(metrics.output, 29)
    }
    func testOffsetInsideLargeLineAndTurnBoundary() throws {
        let old = line(-60, "token_usage_record", "\"response_id\":\"old\",\"usage\":{\"output_tokens\":500}")
        let input = line(
            -10, "response_item",
            "\"type\":\"function_call_output\",\"output\":\"" + String(repeating: "x", count: 4300) + "\"")
        let event = line(-1, "token_usage_record", "\"response_id\":\"r\",\"usage\":{\"output_tokens\":6}")
        let end = line(0, "event_msg", "\"type\":\"task_complete\"")
        try Data((old + input + event + end).utf8).write(to: file)
        repeat { try stream.read(from: 256, meter: meter, budget: 213) } while stream.more
        XCTAssertEqual(metrics.output, 6)
        XCTAssertNil(stream.generating)
    }

    func testReplayedTokenUsageDoesNotEndNextRequest() throws {
        let usage = "\"response_id\":\"one\",\"usage\":{\"output_tokens\":81}"
        let lines =
            line(-10, "event_msg", "\"type\":\"task_started\"")
            + line(-6, "token_usage_record", usage)
            + line(-3, "event_msg", "\"type\":\"task_started\"")
            + line(-2, "token_usage_record", usage)
        try Data(lines.utf8).write(to: file)
        try stream.read(from: 0, meter: meter)
        XCTAssertEqual(metrics.output, 81)
        XCTAssertEqual(stream.generating, now.timeIntervalSince1970 - 3)
        try append(line(0, "token_usage_record", "\"response_id\":\"two\",\"usage\":{\"output_tokens\":90}"))
        try stream.read(from: 0, meter: meter)
        XCTAssertNil(stream.generating)
        XCTAssertEqual(metrics.output, 171)
        XCTAssertEqual(metrics.total.value, 30)
    }
}
