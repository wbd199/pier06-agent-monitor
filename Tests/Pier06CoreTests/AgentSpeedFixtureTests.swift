import Foundation
import XCTest
@testable import Pier06Core

/// Optional replay against a local Agent Speed v1.13.2 checkout. See docs/testing.md.
/// The normal tests don't need the checkout or any installed third-party client.
final class AgentSpeedFixtureTests: XCTestCase {
    func testClientUsageAndMiniMaxTransitions() throws {
        guard let path = ProcessInfo.processInfo.environment["AGENT_SPEED_FIXTURES"], path.hasPrefix("/") else {
            throw XCTSkip("Set AGENT_SPEED_FIXTURES to the absolute path of Agent Speed's spec/fixtures")
        }
        let fixtures = URL(fileURLWithPath: path, isDirectory: true)
        let fm = FileManager.default
        let home = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("tmp/unit/\(UUID().uuidString)")
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: home) }

        func expected(_ name: String) throws -> Fields {
            let data = try Data(contentsOf: fixtures.appendingPathComponent(name + "-expected.json"))
            return try XCTUnwrap(Fields.decode(data))
        }
        func copy(_ name: String, as destination: String? = nil) throws -> URL {
            let dest = home.appendingPathComponent(destination ?? name)
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: fixtures.appendingPathComponent(name), to: dest)
            return dest
        }
        func agents(_ values: Fields) -> [Fields] { values.values.compactMap { $0 as? Fields } }
        let parser = try expected("parser")
        let harness = try expected("harness")
        let minimax = try expected("minimax")
        var covered = Set<Platform>()
        var responseCount = 0
        var plan = ConnectionPlan()
        var reader: Reader?
        func check(_ platform: Platform, _ folder: URL?, _ records: [Fields], reuse: Bool = false,
                   phases: Fields? = nil, file: StaticString = #filePath, line: UInt = #line) throws {
            XCTAssertFalse(records.isEmpty, file: file, line: line)
            if !reuse {
                plan.enabled = [platform]
                plan.locations = folder.map { [platform: $0.path] } ?? [:]
                reader = Reader(home: home, keepRecent: true, plan: plan)
            }
            // Discard the two deliberately non-calendar dates in WorkBuddy and unfinished Claude rows.
            func valid(_ t: Double) -> Bool { (1_700_000_000_000...1_900_000_000_000).contains(t) }
            let rows = records.flatMap { $0.list("responses") }
                .filter { $0["final"] as? Bool != false && valid($0.number("endMs") ?? 0) }
            let times = rows.compactMap { $0.number("endMs") } + records.compactMap { $0.number("lastLineMs") }
            let now = Date(timeIntervalSince1970: try XCTUnwrap(times.filter(valid).max()) / 1000)
            let batch = try XCTUnwrap(reader).snapshot(at: now, rediscover: true)
            XCTAssertTrue(batch.feeds.values.contains(where: \.readable), platform.rawValue, file: file, line: line)
            XCTAssertTrue(batch.metrics.pending.isEmpty, file: file, line: line)
            let daily = batch.metrics.daily[platform] ?? DailyUsage()
            let today = rows.filter {
                Calendar.current.isDate(Date(timeIntervalSince1970: ($0.number("endMs") ?? 0) / 1000), inSameDayAs: now)
            }
            let fields = ["input", "cachedInput", "cacheWriteInput", "output", "reasoning"]
            let totals = [daily.input, daily.cacheRead, daily.cacheWrite, daily.output, daily.reasoning]
            for (key, actual) in zip(fields, totals) {
                let sum = today.reduce(0) { total, row in
                    if key == "reasoning" && row["estimatedReasoning"] as? Bool == true { return total }
                    return total + row.countAt(key)
                }
                XCTAssertEqual(actual.value ?? 0, sum, "\(platform.rawValue) \(key)", file: file, line: line)
            }
            if platform == .codex {
                XCTAssertEqual(batch.agents.count, records.count, file: file, line: line)
                XCTAssertEqual(batch.agents.filter(\.isChild).count, records.filter { $0["isSubagent"] as? Bool == true }.count)
                XCTAssertEqual(batch.agents.filter(\.phase.active).count, records.filter { $0.text("phase") != "idle" }.count)
            }
            if let phases {
                XCTAssertEqual(batch.agents.count, phases.count, file: file, line: line)
                for (key, value) in phases {
                    let id = key.split(separator: "#").last.map(String.init)
                    let agent = try XCTUnwrap(batch.agents.first { $0.key == id })
                    let phase = agent.phase.active ? (agent.action == "调用工具" ? "tools" : "generating") : "idle"
                    XCTAssertEqual(phase, (value as? Fields)?.text("phase"), key, file: file, line: line)
                }
            }
            covered.insert(platform)
            // The fixture set is fixed, but the subset falling on the local calendar day can vary.
            responseCount += rows.count
        }

        let folders: [(Platform, String)] = [
            (.codex, "codex"),
            (.claude, "claude/projects"), (.deepSeek, "dsh/sessions"), (.geminiCLI, "gemini/tmp"),
            (.pi, "pi/agent/sessions"), (.pi, "pi/custom-sessions"), (.codeBuddy, "codebuddy/projects"),
            (.workBuddy, "workbuddy/.workbuddy/projects"), (.workBuddy, "workbuddy/.workbuddy-ai/projects")
        ]
        for (platform, path) in folders {
            let folder = try copy(path)
            let files = parser.mapAt("files").filter { $0.key.hasPrefix(path + "/") }
            for key in files.keys {
                let local = home.appendingPathComponent(key).resolvingSymlinksInPath()
                guard local.path.hasPrefix(folder.resolvingSymlinksInPath().path + "/"),
                      let time = parser.mapAt("mtimes").number(key) else { continue }
                try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: time / 1000)], ofItemAtPath: local.path)
            }
            try check(platform, folder, agents(files))
        }
        try check(.antigravity, copy("antigravity"), agents(parser.mapAt("antigravity").mapAt("databases")))
        try check(.openCode, copy("opencode"), agents(parser.mapAt("opencode").mapAt("agents")))
        try check(.kimi, copy("kimi/sessions"), harness.mapAt("kimi").list("files"))
        try check(.grok, copy("grok/sessions"), harness.mapAt("grok").list("files"))
        try check(.zcode, copy("zcode/cli/db"), harness.mapAt("zcode").list("sessions"))
        try check(.zcode, copy("zcode-old/cli/db"), harness.mapAt("zcodeWithoutVariant").list("sessions"))
        try check(.qwen, copy("qianwen/qwen-agent"), agents(try expected("qianwen").mapAt("files")))

        let scenarios = minimax.mapAt("scenarios")
        let root = try copy("minimax/home/.minimax", as: ".minimax")
        let profile = try copy("minimax/home/.minimax-work", as: ".minimax-work")
        try check(.minimax, nil, agents(scenarios.mapAt("history").mapAt("agents")))
        try fm.removeItem(at: root)
        try fm.removeItem(at: profile)
        _ = try copy("minimax/advisor", as: ".minimax")
        _ = try copy("minimax/advisor-copy", as: ".minimax-work")
        try check(.minimax, nil, agents(scenarios.mapAt("advisor").mapAt("agents")))

        let steps = minimax.mapAt("live").list("steps")
        XCTAssertEqual(steps.count, 5)
        for (i, step) in steps.enumerated() {
            let db = "live/v2/sqlite/runtime-state.sqlite"
            if i > 0 { try fm.removeItem(at: home.appendingPathComponent(db)) }
            _ = try copy("minimax/live-states/state-\(i + 1).sqlite", as: db)
            try check(.minimax, home.appendingPathComponent("live"), agents(step), reuse: i > 0, phases: step)
        }
        XCTAssertEqual(covered, Set(Platform.allCases))
        XCTAssertEqual(responseCount, 186)
    }
}
