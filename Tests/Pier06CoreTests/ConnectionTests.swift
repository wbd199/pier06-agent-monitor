import Foundation
import SQLite3
import XCTest
@testable import Pier06Core

final class ConnectionTests: XCTestCase {
    var home: URL!
    private let now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(43200)
    private var t: Int { Int(now.timeIntervalSince1970 * 1000) }
    private var iso: String { ISO8601DateFormatter().string(from: now) }

    override func setUpWithError() throws {
        home = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("tmp/unit/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: home)
    }

    @discardableResult private func write(_ path: String, _ body: String) throws -> URL {
        let file = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((body + "\n").utf8).write(to: file)
        return file
    }
    private func database(_ p: Platform, _ sql: String) throws -> URL {
        guard case .database(let filename) = p.storage else { throw StoreError.schema }
        let file = ConnectionPlan().root(p, home: home).appendingPathComponent(filename)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(file.path, &db), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db, "PRAGMA journal_mode=WAL; " + sql, nil, nil, nil), SQLITE_OK)
        XCTAssertEqual(sqlite3_close(db), SQLITE_OK)
        // Apple SQLite may retain empty sidecars after the writer closes. Start with a checkpointed fixture.
        for suffix in ["-wal", "-shm"] {
            let side = URL(fileURLWithPath: file.path + suffix)
            guard FileManager.default.fileExists(atPath: side.path) else { continue }
            if suffix == "-wal" { XCTAssertEqual(try Data(contentsOf: side).count, 0) }
            try FileManager.default.removeItem(at: side)
        }
        return file
    }

    func testDirectoriesFollowTheSelectedHomeAndClientConfiguration() {
        var plan = ConnectionPlan()
        let env = ["CODEX_HOME": "~/Work Data/Codex", "CLAUDE_CONFIG_DIR": home.appendingPathComponent("工具").path,
                   "MINIMAX_DATA_DIR": "relative", "MAVIS_DATA_DIR": "~/.alternate",
                   "DSH_HOME": "relative", "": "/unused"]
        func path(_ platform: Platform) -> String {
            plan.root(platform, home: home, environment: env).path
        }
        XCTAssertEqual(path(.codex), home.appendingPathComponent("Work Data/Codex").path)
        XCTAssertEqual(path(.claude), home.appendingPathComponent("工具/projects").path)
        XCTAssertEqual(path(.minimax), home.appendingPathComponent(".alternate").path)
        XCTAssertEqual(path(.deepSeek), home.appendingPathComponent(".dsh/sessions").path)
        XCTAssertEqual(path(.antigravity), home.appendingPathComponent(".gemini").path)
        plan.locations[.codex] = home.appendingPathComponent("override").path
        XCTAssertEqual(path(.codex), plan.locations[.codex])
    }

    func testAntigravityCLIFollowsAbsolutePathEntriesAndUsesFallback() throws {
        let fm = FileManager.default
        let folder = home.appendingPathComponent("CLI Tools", isDirectory: true)
        let fallback = home.appendingPathComponent("fallback", isDirectory: true)
        let cli = try write("CLI Tools/agy", "")
        let other = try write("fallback/agy", "")
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: other.path)
        try fm.createDirectory(at: home.appendingPathComponent("agy"), withIntermediateDirectories: true)
        let path = ":.:relative:\(home.path):\(folder.path)"
        XCTAssertEqual(AntigravityQuotaReader.executable(searchPath: path, fallback: [fallback]), other)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        XCTAssertEqual(AntigravityQuotaReader.executable(searchPath: path, fallback: [fallback]), cli)
        XCTAssertNil(AntigravityQuotaReader.executable(searchPath: ":.:relative", fallback: []))
    }

    func testDefaultAndPersistedPlanWithCustomFolder() throws {
        let prefs = MemoryPreferences()
        var plan = ConnectionPlan.load(prefs)
        XCTAssertEqual(plan.enabled, [.codex, .antigravity])
        XCTAssertEqual(Set(plan.sources), [.codex, .app, .cli, .ide])
        XCTAssertEqual(plan.models.count, 9)
        XCTAssertEqual(Platform.allCases.count, 14)
        plan.enabled = [.claude]
        plan.models = [.claude]
        plan.includeOther = false
        plan.locations[.claude] = home.appendingPathComponent("custom").path
        plan.save(prefs)
        XCTAssertEqual(ConnectionPlan.load(prefs), plan)
        XCTAssertTrue(plan.accepts(.claude, ""))
        XCTAssertFalse(plan.accepts(.claude, "other-provider"))
        XCTAssertFalse(plan.accepts(.antigravity, "claude"))
        try write(".claude/projects/work/a.jsonl", #"{"type":"user","timestamp":"\#(iso)"}"#)
        try write("custom/work/b.jsonl", #"{"type":"user","timestamp":"\#(iso)"}"#)
        let reader = Reader(home: home, plan: plan)
        let snap = reader.snapshot(at: now)
        XCTAssertEqual(snap.agents.map(\.key), ["b"])
        XCTAssertEqual(snap.workingFirst?.role, .claude)
        XCTAssertEqual(reader.roots, [plan.locations[.claude]!])
        XCTAssertTrue(reader.watched.allSatisfy { $0.contains("/custom/") })
        plan.enabled.removeAll()
        let off = Reader(home: home, plan: plan)
        let empty = off.snapshot(at: now)
        XCTAssertTrue(off.roots.isEmpty && off.watched.isEmpty)
        XCTAssertTrue(empty.metrics.limits.isEmpty && empty.metrics.platforms.isEmpty)
        XCTAssertTrue(empty.agents.isEmpty && empty.feeds.isEmpty)
    }

    func testAntigravityPlanUsesTheFullNameOnDisk() throws {
        var plan = ConnectionPlan()
        plan.enabled = [.antigravity]
        plan.locations[.antigravity] = "/work/agents"
        let data = try JSONEncoder().encode(plan)
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(raw["enabled"] as? [String], ["Antigravity"])
        XCTAssertEqual(raw["locations"] as? [String], ["Antigravity", "/work/agents"])
        let restored = try JSONDecoder().decode(ConnectionPlan.self, from: data)
        XCTAssertEqual(restored, plan)
        XCTAssertEqual(Set(restored.sources), [.app, .cli, .ide])
    }

    func testNineFileAdaptersUsageIdentityAndReplay() throws {
        var plan = ConnectionPlan()
        plan.enabled = [.claude,.deepSeek,.geminiCLI,.kimi,.qwen,.grok,.pi,.codeBuddy,.workBuddy]
        try write(".claude/projects/work/c.jsonl", """
            {"type":"user","timestamp":\(t-2000),"cwd":"/test/project"}
            {"type":"assistant","timestamp":"\(iso)","message":{"model":"claude-sonnet","id":"a","usage":{"input_tokens":80,"cache_read_input_tokens":15,"cache_creation_input_tokens":5,"output_tokens":5}}}
            {"type":"assistant","timestamp":"\(iso)","message":{"model":"claude-sonnet","id":"a","stop_reason":"end_turn","usage":{"output_tokens":18,"output_tokens_details":{"thinking_tokens":9}}}}
            """)
        try write(".dsh/sessions/sea/session.v4.jsonl", """
            {"type":"session","id":"d","createdAt":\(t-3000),"cwd":"/demo"}
            {"type":"step/start","time":\(t-2000),"seq":1}
            {"type":"assistant/message","time":\(t),"seq":2,"data":{"usage":{"inputTokens":80,"cacheReadTokens":15,"cacheWriteTokens":5,"outputTokens":19},"message":{"id":"msg","source":{"model":"deepseek-v4"}}}}
            """)
        let answer = #"{"type":"gemini","id":"g1","content":"done","timestamp":"\#(iso)","model":"gemini-pro","tokens":{"input":95,"tool":5,"cached":15,"output":14,"thoughts":6}}"#
        try write(".gemini/tmp/work/chats/session-123.jsonl", answer + "\n" + answer)
        try write(".kimi-code/sessions/work/k/agents/main/wire.jsonl", """
            {"type":"llm.request","time":\(t-1000),"model":"kimi-k2"}
            {"type":"context.append_message","time":\(t),"message":{"role":"assistant","id":"k1","usage":{"inputOther":80,"inputCacheRead":15,"inputCacheCreation":5,"output":21}}}
            """)
        try write("Library/Application Support/Qianwen/qwen-agent/acct/projects/slug/sessions/q/thread-events.jsonl", """
            {"schemaVersion":2,"type":"turn_started","timestamp":\(t-2000),"turnId":"turn","payload":{"model":"qwen-plus"}}
            {"schemaVersion":2,"type":"canonical_item","timestamp":\(t),"payload":{"item":{"kind":"usage","llmId":"q1","usageSource":"provider","usage":{"input_tokens":80,"cache_read_input_tokens":15,"cache_creation_input_tokens":5,"output_tokens":22,"reasoning_tokens":6}}}}
            {"schemaVersion":2,"type":"turn_completed","timestamp":\(t),"turnId":"turn","payload":{}}
            """)
        try write(".grok/sessions/work/gg/summary.json", #"{"info":{"cwd":"/projects/orbit"},"current_model_id":"grok-build"}"#)
        try write(".grok/sessions/work/gg/updates.jsonl", """
            {"method":"session/update","timestamp":\(t),"params":{"update":{"sessionUpdate":"turn_completed","prompt_id":"x1","usage":{"inputTokens":100,"cachedReadTokens":15,"cacheCreationTokens":5,"outputTokens":23,"reasoningTokens":8}}}}
            """)
        try write(".pi/agent/sessions/work/p.jsonl", """
            {"type":"message","timestamp":\(t),"id":"p1","message":{"role":"assistant","model":"gpt-5","api":"openai","provider":"openai","stopReason":"stop","usage":{"input":80,"cacheRead":15,"cacheWrite":5,"output":24,"reasoning":4}}}
            """)
        for path in [".codebuddy", ".workbuddy"] {
            try write(path + "/projects/work/id.jsonl", """
                {"type":"message","timestamp":\(t),"role":"assistant","providerData":{"model":"GLM-5","messageId":"b1","usage":{"inputTokens":100,"inputTokensDetails":[{"cached_tokens":15}],"outputTokens":25},"rawUsage":{"cache_creation_input_tokens":5,"completion_tokens_details":{"reasoning_tokens":4}}}}
                """)
        }
        let reader = Reader(home: home, plan: plan)
        let snap = reader.snapshot(at: now)
        let expected: [Platform: Int] = [.claude:18,.deepSeek:19,.geminiCLI:20,.kimi:21,.qwen:22,.grok:23,.pi:24,.codeBuddy:25,.workBuddy:25]
        XCTAssertEqual(snap.metrics.today, expected)
        let thinking: [Platform: Int] = [.claude:9, .geminiCLI:6, .qwen:6, .grok:8, .pi:4, .codeBuddy:4, .workBuddy:4]
        for (client, tokens) in expected {
            let usage = try XCTUnwrap(snap.metrics.daily[client])
            XCTAssertEqual(usage.input.value, 100, client.rawValue)
            XCTAssertEqual(usage.cacheRead.value, 15, client.rawValue)
            XCTAssertEqual(usage.cacheWrite.value, client == .geminiCLI ? nil : 5, client.rawValue)
            XCTAssertEqual(usage.reasoning.value, thinking[client], client.rawValue)
            XCTAssertEqual(usage.total.value, 100 + tokens, client.rawValue)
        }
        XCTAssertEqual(reader.snapshot(at: now, rediscover: true).metrics.daily, snap.metrics.daily)
        XCTAssertEqual(snap.agents.count, 9)
        XCTAssertEqual(Set(snap.agents.map(\.role)), [.claude,.deepSeek,.iris,.kimi,.qwen,.grok,.pearl,.glm])
        XCTAssertEqual(snap.agents.first { $0.source == .grok }?.project, "orbit")
        XCTAssertEqual(snap.agents.first { $0.source == .grok }?.model, "grok-build")
        XCTAssertTrue(snap.active.isEmpty)
        XCTAssertTrue(snap.metrics.incomplete.isEmpty)
        XCTAssertEqual(reader.snapshot(at: now, rediscover: true).metrics.today, expected)
        plan.models = [.glm]
        plan.includeOther = false
        let glm = Reader(home: home, plan: plan).snapshot(at: now)
        XCTAssertEqual(Set(glm.agents.map(\.source)), [.codeBuddy,.workBuddy])
        XCTAssertEqual(glm.metrics.today, [.codeBuddy:25,.workBuddy:25])
    }

    func testCorrectedModelRemovesExcludedReadingFromDailyAndLiveTotals() throws {
        let meter = Meter()
        meter.plan = localPlan(.openCode)
        meter.plan.models = [.gpt]
        meter.plan.includeOther = false
        meter.advance(now: now)
        func response(_ model: String) -> Reading {
            Reading(key: "local/OpenCode/test", member: "s", platform: .openCode, model: model, output: 42,
                    start: now.timeIntervalSince1970 - 2, end: now.timeIntervalSince1970)
        }
        let db = home.appendingPathComponent("original.db")
        XCTAssertTrue(meter.observe(response("gpt-5"), owner: db))
        XCTAssertFalse(meter.observe(response("claude-sonnet"), owner: home.appendingPathComponent("copy.db")))
        XCTAssertEqual(meter.snapshot(at: now, generating: [:], agents: []).output, 42)
        XCTAssertGreaterThan(meter.snapshot(at: now, generating: [:], agents: []).total.value, 0)
        XCTAssertFalse(meter.observe(response("claude-sonnet"), owner: db))
        let hidden = meter.snapshot(at: now, generating: [:], agents: [])
        XCTAssertEqual(hidden.output, 0)
        XCTAssertNil(hidden.today[.openCode])
        XCTAssertNil(hidden.daily[.openCode], "A filtered-out call must leave the same ledger as an idle client")
        XCTAssertEqual(hidden.total.value, 0)
        XCTAssertTrue(meter.observe(response("gpt-5"), owner: db))
        XCTAssertEqual(meter.snapshot(at: now, generating: [:], agents: []).output, 42)
    }

    func testColdStartLateOnAFallBackDayIncludesTheFirstHour() throws {
        let original = NSTimeZone.default
        defer { NSTimeZone.default = original }
        NSTimeZone.default = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2025-11-03T07:45:00Z")) // Local 23:45
        let early = Calendar.current.startOfDay(for: now).addingTimeInterval(900)
        let ms = Int(early.timeIntervalSince1970 * 1000)
        _ = try database(.zcode, """
            CREATE TABLE session(id,directory,parent_id);
            CREATE TABLE model_usage(id,session_id,model_id,status,started_at INTEGER,completed_at INTEGER,output_tokens);
            INSERT INTO session VALUES ('s','/demo',NULL);
            INSERT INTO model_usage VALUES ('item','s','glm-5','completed',\(ms-2000),\(ms),20);
            """)
        let snapshot = Reader(home: home, plan: localPlan(.zcode)).snapshot(at: now)
        XCTAssertEqual(snapshot.metrics.output, 20)
    }

    func testZCodeInputAlreadyIncludesTheCache() throws {
        _ = try database(.zcode, """
            CREATE TABLE session(id,directory,parent_id);
            CREATE TABLE model_usage(id,session_id,model_id,status,started_at INTEGER,completed_at INTEGER,
                input_tokens,output_tokens,cache_read_input_tokens,cache_creation_input_tokens,reasoning_tokens);
            INSERT INTO session VALUES ('s','/demo',NULL);
            INSERT INTO model_usage VALUES ('item','s','glm-5','completed',\(t-2000),\(t),100,20,70,10,5);
            """)
        var plan = ConnectionPlan()
        plan.enabled = [.zcode]
        let day = try XCTUnwrap(Reader(home: home, plan: plan).snapshot(at: now).metrics.daily[.zcode])
        XCTAssertEqual(day.total.value, 120)
        XCTAssertEqual(day.cacheRead.value, 70)
        XCTAssertEqual(day.cacheWrite.value, 10)
        XCTAssertEqual(day.reasoning.value, 5)
    }

    func testDatabasesAreReadOnlyAndModelSelectionIsPerResponse() throws {
        let code = try database(.openCode, """
            CREATE TABLE session_v2(id,directory,parent_id,time_created);
            CREATE TABLE session_message(id,session_id,time_updated INTEGER,seq,type TEXT,data);
            INSERT INTO session_v2 VALUES ('s','/tmp/cloud',NULL,\(t-8000));
            INSERT INTO session_message VALUES ('r','s',\(t-3000),1,'assistant',
             '{"time":{"created":\(t-6000),"streamed":\(t-3000)},"model":{"id":"claude-sonnet"},"tokens":{"input":80,"cache":{"read":15,"write":5},"output":30,"reasoning":7}}');
            INSERT INTO session_message VALUES ('r2','s',\(t),2,'assistant',
             '{"time":{"created":\(t-2000),"streamed":\(t)},"model":{"id":"deepseek-chat"},"tokens":{"input":50,"output":10}}');
            """)
        let z = try database(.zcode, """
            CREATE TABLE session(id,directory,parent_id);
            CREATE TABLE model_usage(id,session_id,model_id,status,started_at INTEGER,completed_at INTEGER,output_tokens);
            INSERT INTO session VALUES ('s','/demo',NULL);
            INSERT INTO model_usage VALUES ('item','s','glm-5','completed',\(t-2000),\(t),11);
            """)
        let m = try database(.minimax, """
            CREATE TABLE local_runtime_sessions(session_id,workspace_dir,parent_session_id,extra_data_json);
            CREATE TABLE local_runtime_message_rows(id,session_id,msg_id,turn_id,role,created_at_ms INTEGER,data_json);
            CREATE TABLE local_runtime_token_usage(id,session_id,turn_id,model,ts INTEGER,input_tokens,output_tokens,cache_read_tokens,cache_write_tokens);
            INSERT INTO local_runtime_token_usage VALUES (1,'s','turn','vendor/gpt-5',\(t-4000),1,9,0,0);
            INSERT INTO local_runtime_token_usage VALUES (2,'s','turn','vendor/MiniMax-M3',\(t-1500),0,12,0,0);
            INSERT INTO local_runtime_sessions VALUES ('s','/demo',NULL,'{"effectiveModel":"MiniMax-M3"}');
            INSERT INTO local_runtime_message_rows VALUES (1,'s','m','turn','assistant',\(t),
             '{"usage":{"input_tokens":0,"cache_read":0,"cache_write":0,"output_tokens":12,"request_duration_ms":1500}}');
            """)
        var plan = ConnectionPlan()
        plan.enabled = [.openCode,.zcode,.minimax]
        let all = Reader(home: home, plan: plan).snapshot(at: now)
        XCTAssertEqual(all.metrics.today, [.openCode:47,.zcode:11,.minimax:12])
        XCTAssertEqual(all.metrics.daily[.openCode]?.total.value, 197)
        XCTAssertEqual(all.metrics.daily[.openCode]?.cacheRead.value, 15)
        XCTAssertEqual(all.metrics.daily[.openCode]?.reasoning.value, 7)
        XCTAssertEqual(all.metrics.daily[.minimax]?.input.value, 0)
        XCTAssertEqual(all.metrics.daily[.minimax]?.total.value, 12)
        XCTAssertNil(all.metrics.daily[.zcode]?.input.value)
        XCTAssertTrue(all.metrics.daily[.zcode]?.total.partial == true)
        XCTAssertEqual(Set(all.agents.map(\.role)), [.deepSeek,.glm,.miniMax])
        plan.models = [.claude]
        plan.includeOther = false
        let one = Reader(home: home, plan: plan).snapshot(at: now)
        XCTAssertEqual(one.metrics.today, [.openCode:37])
        XCTAssertEqual(one.metrics.daily[.openCode]?.total.value, 137)
        XCTAssertTrue(one.agents.isEmpty)
        for file in [code,z,m] {
            for suffix in ["-wal","-shm","-journal"] {
                XCTAssertFalse(FileManager.default.fileExists(atPath: file.path + suffix))
            }
        }
    }

    func testModelAliasPrecedenceAndNestedAgent() throws {
        XCTAssertEqual(ModelFamily.identify("claude-proxy/kimi-K2.5"), .kimi)
        XCTAssertEqual(ModelFamily.identify("codex-router/zai/glm-5.3"), .glm)
        XCTAssertEqual(ModelFamily.identify("openai/o3-mini"), .gpt)
        XCTAssertEqual(ModelFamily.identify("moonshot-v1"), .kimi)
        var plan = ConnectionPlan()
        plan.enabled = [.pi, .claude]
        try write(".pi/agent/sessions/test/s.jsonl", #"{"type":"message","id":"u","timestamp":\#(t),"message":{"role":"user"}}"#)
        try write(".pi/agent/sessions/.trash/ignored.jsonl", #"{"type":"message","id":"u","timestamp":\#(t),"message":{"role":"user"}}"#)
        try write(".pi/agent/sessions/test/s/helper.jsonl", #"{"type":"message","id":"u","timestamp":\#(t),"message":{"role":"user"}}"#)
        try write(".claude/projects/work/id.jsonl", """
            {"type":"assistant","timestamp":\(t-100),"message":{"id":"turn","model":"claude-haiku","stop_reason":"end_turn","usage":{"output_tokens":100}}}
            {"type":"assistant","timestamp":\(t),"message":{"id":"turn","model":"claude-haiku","stop_reason":null,"usage":{"output_tokens":1}}}
            """)
        let snap = Reader(home: home, plan: plan).snapshot(at: now)
        XCTAssertEqual(snap.count(.main), 1)
        XCTAssertEqual(snap.count(.collaboration), 1)
        XCTAssertEqual(snap.agents.first(where: { $0.isChild })?.parent, "s")
        XCTAssertEqual(snap.agents.first(where: { $0.source == .claude })?.phase, .done)
        XCTAssertEqual(snap.metrics.output, 100)
    }

    private func localPlan(_ platforms: Platform...) -> ConnectionPlan {
        var plan = ConnectionPlan()
        plan.enabled = Set(platforms)
        return plan
    }

    func testClaudeRevisionAfterOtherMessagesAndInterruptedReplay() throws {
        let file = try write(".claude/projects/demo/s.jsonl", """
            {"type":"assistant","timestamp":\(t-5000),"message":{"id":"a","stop_reason":"end_turn","usage":{"input_tokens":20,"output_tokens":2}}}
            {"type":"assistant","timestamp":\(t-4000),"message":{"id":"b","stop_reason":"end_turn","usage":{"output_tokens":7}}}
            {"type":"assistant","timestamp":\(t-3000),"message":{"id":"a","stop_reason":"end_turn","usage":{"output_tokens":11}}}
            {"type":"assistant","timestamp":\(t-2000),"message":{"id":"p","usage":{"output_tokens":1}}}
            {"type":"user","timestamp":\(t-1000),"message":{"content":"[Request interrupted by user]"}}
            {"type":"assistant","timestamp":\(t-2000),"message":{"id":"p","usage":{"output_tokens":1}}}
            """)
        let copy = try write(".claude/projects/demo/a.jsonl", """
            {"type":"assistant","timestamp":\(t),"message":{"id":"a","stop_reason":"end_turn","usage":{"output_tokens":1000}}}
            """)
        for (url, offset) in [(copy, 0.0), (file, -1.0)] {
            try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(offset)], ofItemAtPath: url.path)
        }
        let snap = Reader(home: home, plan: localPlan(.claude)).snapshot(at: now)
        XCTAssertEqual(snap.metrics.today[.claude], 18)
        XCTAssertEqual(snap.metrics.daily[.claude]?.input.value, 20)
        XCTAssertEqual(snap.agents.first { $0.key == "s" }?.phase, .stopped)
    }

    func testDeepSeekRepeatedAssistantDoesNotEndTheNextRequest() throws {
        let answer = #"{"type":"assistant/message","time":\#(t-2000),"seq":2,"data":{"usage":{"outputTokens":14},"message":{"id":"r"}}}"#
        try write(".dsh/sessions/dir/session.v4.jsonl", """
            {"type":"session","id":"d","createdAt":\(t-5000),"cwd":"/demo"}
            \(answer)
            {"type":"step/start","time":\(t-1000),"seq":3}
            \(answer)
            """)
        let snap = Reader(home: home, plan: localPlan(.deepSeek)).snapshot(at: now)
        XCTAssertEqual(snap.metrics.today[.deepSeek], 14)
        XCTAssertEqual(snap.running, 1)
    }

    func testGeminiCheckpointUpdatesAndRollback() throws {
        let path = ".cache/.gemini/tmp/slug/chats/arbitrary.jsonl"
        try write(".cache/.gemini/tmp/slug/.project_root", "/test/real-workspace")
        let file = try write(path, """
            {"projectHash":"h","sessionId":"sid","startTime":"\(iso)"}
            {"id":"a","timestamp":"\(iso)","type":"gemini","model":"gemini-pro","content":"ok","tokens":{"output":5}}
            {"id":"b","timestamp":"\(iso)","type":"user"}
            {"$set":{"messages":[{"id":"a","timestamp":"\(iso)","type":"gemini","tokens":{"output":9,"thoughts":2}},{"id":"b","type":"user"}]}}
            """)
        let reader = Reader(home: home, plan: localPlan(.geminiCLI))
        let snap = reader.snapshot(at: now)
        XCTAssertEqual(snap.agents.first?.project, "real-workspace")
        XCTAssertEqual(snap.metrics.today[.geminiCLI], 11)
        XCTAssertEqual(snap.running, 1)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("{\"$patch\":{\"removeIds\":[\"b\"]}}\n".utf8))
        let next = reader.snapshot(at: now, changed: [file.path])
        XCTAssertEqual(next.running, 0)
        XCTAssertEqual(next.metrics.today[.geminiCLI], 11)
    }

    func testGeminiSubagentCompletesAtToolResult() throws {
        try write(".gemini/tmp/app/chats/root/sub.jsonl", """
            {"type":"gemini","timestamp":"\(iso)","id":"a","tokens":{"output":8},"toolCalls":[{"id":"c1","name":"complete_task","status":"success"}]}
            """)
        let snap = Reader(home: home, plan: localPlan(.geminiCLI)).snapshot(at: now)
        XCTAssertEqual(snap.agents.first?.parent, "root")
        XCTAssertEqual(snap.agents.first?.phase, .done)
        XCTAssertEqual(snap.metrics.output, 8)
    }

    func testPiSupplementaryCallsAndForkDeduplication() throws {
        try write(".pi/agent/settings.json", #"{"sessionDir":"~/additional"}"#)
        let response = #"{"type":"message","timestamp":\#(t-3000),"id":"r","message":{"role":"assistant","provider":"openai","api":"responses","model":"gpt-5","usage":{"input":3,"output":10},"stopReason":"toolUse","content":[{"type":"toolCall","id":"a"},{"type":"toolCall","id":"b"}]}}"#
        try write(".pi/agent/sessions/a/b/c/s.jsonl", """
            \(response)
            {"type":"message","timestamp":\(t-2500),"id":"tool1","message":{"role":"toolResult","toolCallId":"a","usage":{"input":4,"output":2}}}
            {"type":"compaction","timestamp":\(t-2000),"id":"c","usage":{"output":5}}
            {"type":"branch_summary","timestamp":\(t-1000),"id":"d","usage":{"output":7}}
            {"type":"usage","timestamp":\(t),"id":"e","model":"claude-sonnet","provider":"anthropic","usage":{"output":11}}
            {"type":"message","timestamp":\(t),"id":"bad","message":{"role":"assistant","model":"gpt-5","usage":{"output":999}}}
            """)
        try write("additional/another.jsonl", response + "\n" +
                  #"{"type":"compaction","timestamp":\#(t),"id":"f","usage":{"output":13}}"#)
        var plan = localPlan(.pi)
        let snap = Reader(home: home, plan: plan).snapshot(at: now)
        XCTAssertEqual(snap.metrics.today[.pi], 48)
        XCTAssertEqual(snap.agents.first { $0.key == "s" }?.action, "调用工具")
        XCTAssertEqual(snap.agents.first { $0.key == "s" }?.model, "gpt-5")
        plan.models = [.claude]
        plan.includeOther = false
        XCTAssertEqual(Reader(home: home, plan: plan).snapshot(at: now).metrics.output, 11)
        plan.locations[.pi] = home.appendingPathComponent("additional").path
        XCTAssertEqual(Reader(home: home, plan: plan).snapshot(at: now).metrics.output, 0)
    }

    func testKimiMirroredStepsForeignAgentsAndReasoning() throws {
        let root = ".kimi-code/sessions/key/session/"
        try write(root + "state.json", #"{"work_dir":"/demo/kimi-project"}"#)
        try write(root + "agents/main/wire.jsonl", """
            {"type":"llm.request","agentId":"main","time":\(t-3000),"model":"kimi-k2"}
            {"type":"agent.message.appended","time":\(t-2000),"message":{"message":{"role":"assistant","id":"reply"},"meta":{"usage":{"inputOther":6,"output":9}}}}
            {"type":"context.append_loop_event","time":\(t-1000),"event":{"type":"step.end","usage":{"inputOther":6,"output":12,"raw":{"completion_tokens_details":{"reasoning_tokens":8}}}}}
            {"type":"context.append_message","time":\(t),"agentId":"other","message":{"role":"assistant","id":"wrong","usage":{"output":100}}}
            {"type":"usage.record","time":\(t),"usage":{"output":200}}
            """)
        let snap = Reader(home: home, plan: localPlan(.kimi)).snapshot(at: now)
        XCTAssertEqual(snap.metrics.output, 12)
        XCTAssertEqual(snap.metrics.daily[.kimi]?.reasoning.value, 8)
        XCTAssertEqual(snap.agents.first?.project, "kimi-project")
        XCTAssertEqual(snap.running, 0)
    }

    func testGrokForkUsesItsOwnCallsAndChildIsExcluded() throws {
        for kind in ["fork", "subagent", "subagent_fork"] {
            let root = ".grok/sessions/project/" + kind + "/"
            try write(root + "summary.json", """
                {"current_model_id":"grok-4","parent_session_id":"root","session_kind":"\(kind)"}
                """)
            // The second event corrects the first. No prompt id or event id was supplied.
            let events = [3, 10].map { output in
                #"{"method":"session/update","timestamp":\#(t),"params":{"update":{"sessionUpdate":"turn_completed","usage":{"modelUsage":{"gpt-5":{"input_tokens":20,"cache_read_input_tokens":40,"cache_creation_input_tokens":4,"output_tokens":\#(output),"reasoning_tokens":15}}}}}}"#
            }
            try write(root + "updates.jsonl", events.joined(separator: "\n"))
        }
        let snap = Reader(home: home, plan: localPlan(.grok)).snapshot(at: now)
        XCTAssertEqual(snap.agents.filter(\.isChild).count, 2)
        XCTAssertEqual(snap.agents.first { !$0.isChild }?.model, "grok-4")
        XCTAssertEqual(snap.metrics.today[.grok], 25)
        XCTAssertEqual(snap.metrics.daily[.grok]?.cacheRead.value, 20)
        XCTAssertEqual(snap.metrics.daily[.grok]?.cacheWrite.value, 4)
    }

    func testBuddyParallelResultsCompactionAndCloudExclusion() throws {
        let root = ".workbuddy-ai/projects/"
        let body = """
            {"type":"message","role":"user","timestamp":\(t-5000)}
            {"type":"function_call","timestamp":\(t-4000),"id":"a","callId":"one","providerData":{"messageId":"first","model":"custom:glm-5","usage":{"outputTokens":3}}}
            {"type":"function_call","timestamp":\(t-3500),"id":"b","callId":"two","providerData":{"messageId":"first","usage":{"outputTokens":9}}}
            {"type":"function_call_result","timestamp":\(t-3000),"callId":"one"}
            """
        let file = try write(root + "demo/parent.jsonl", body)
        for dir in ["cloud", ".hidden", "demo/parent/subagents/workflows/test"] {
            try write(root + dir + "/copy.jsonl", body.replacingOccurrences(of: "first", with: dir))
        }
        try write(root + "demo/parent/subagents/helper.jsonl", """
            {"type":"message","role":"assistant","id":"sub","timestamp":\(t),"providerData":{"agent":"compact","usage":{"outputTokens":11}}}
            """)
        let reader = Reader(home: home, plan: localPlan(.workBuddy))
        let pending = reader.snapshot(at: now)
        XCTAssertEqual(pending.agents.count, 2)
        XCTAssertEqual(pending.agents.first { !$0.isChild }?.action, "调用工具")
        XCTAssertEqual(pending.agents.first { $0.isChild }?.action, "生成回复")
        XCTAssertEqual(pending.metrics.output, 20)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        let result = #"{"type":"function_call_result","timestamp":\#(t),"callId":"two"}"#
        try handle.write(contentsOf: Data((result + "\n").utf8))
        let returned = reader.snapshot(at: now, changed: [file.path])
        XCTAssertEqual(returned.agents.first { !$0.isChild }?.action, "生成回复")
        XCTAssertEqual(returned.metrics.output, 20)
    }

    func testBuddyUsageArrivingAfterTextAndToolCallsKeepsRequestStart() throws {
        for (platform, folder) in [(Platform.workBuddy, ".workbuddy"), (.codeBuddy, ".codebuddy")] {
            try write(folder + "/projects/demo/turn.jsonl", """
                {"type":"message","role":"user","timestamp":\(t-6000)}
                {"type":"message","role":"assistant","timestamp":\(t-40),"providerData":{"messageId":"reply"}}
                {"type":"function_call","timestamp":\(t-20),"callId":"one","providerData":{"messageId":"reply"}}
                {"type":"function_call","timestamp":\(t),"callId":"two","providerData":{"messageId":"reply","usage":{"outputTokens":240}}}
                """)
            let reader = Reader(home: home, plan: localPlan(platform))
            let batch = reader.snapshot(at: now)
            XCTAssertEqual(batch.agents.first?.action, "调用工具")
            XCTAssertEqual(batch.metrics.output, 240)
            XCTAssertEqual(batch.metrics.speeds[platform]?.value, 40)
            let next = reader.snapshot(at: now.addingTimeInterval(3), rediscover: true)
            XCTAssertEqual(next.metrics.output, 240)
            XCTAssertNil(next.metrics.speeds[platform])
        }
    }

    func testCodeBuddyOutOfRangeTimingDoesNotDiscardTokens() throws {
        try write(".codebuddy/projects/project/s.jsonl", """
            {"type":"message","timestamp":\(t-1000),"role":"assistant","providerData":{"messageId":"m","isPartialAborted":true,"usage":{"outputTokens":800}}}
            {"type":"message","timestamp":\(t),"role":"assistant","providerData":{"messageId":"m","model":"  ","requestModelId":"glm-5","usage":{"outputTokens":13},"rawUsage":{"model_calls":[{"duration_ms":1e999}]}}}
            """)
        let snap = Reader(home: home, plan: localPlan(.codeBuddy)).snapshot(at: now)
        XCTAssertEqual(snap.metrics.output, 13)
        XCTAssertNil(snap.metrics.daily[.codeBuddy]?.cacheWrite.value)
        XCTAssertNil(snap.metrics.daily[.codeBuddy]?.reasoning.value)
        XCTAssertEqual(snap.agents.first?.model, "glm-5")
        XCTAssertEqual(snap.running, 0)
    }

    func testQwenOnlyLocalSchema2ProviderRowsAndMatchingTools() throws {
        let root = "Library/Application Support/Qianwen/qwen-agent/"
        let file = "projects/app/sessions/s/thread-events.jsonl"
        let row = #"{"schemaVersion":2,"type":"canonical_item","timestamp":"\#(iso)","turnId":"t","payload":{"item":{"kind":"usage","llmId":"r","usageSource":"provider","usage":{"output_tokens":11}}}}"#
        let version3 = row.replacingOccurrences(of: "Version\":2", with: "Version\":3").replacingOccurrences(of: "\"r\"", with: "\"x\"")
        try write(root + "account/" + file, """
            \(version3)
            \(row)
            \(row)
            {"schemaVersion":2,"type":"canonical_item","timestamp":"\(iso)","payload":{"item":{"kind":"tool-call","revision":1,"callId":"stale"}}}
            {"schemaVersion":2,"type":"canonical_item","timestamp":"\(iso)","payload":{"item":{"kind":"tool-output","callId":"stale"}}}
            """)
        try write(root + ".hidden/" + file, row.replacingOccurrences(of: "\"r\"", with: "\"hidden\""))
        try write(root + "other/Projects/app/sessions/s/thread-events.jsonl",
                  row.replacingOccurrences(of: "\"r\"", with: "\"other\""))
        try write(root + "account/projects/other/sessions/other/thread-events.jsonl", """
            {"schemaVersion":2,"type":"canonical_item","timestamp":"bad","payload":{"item":{"finishedAt":"\(iso)","kind":"usage","llmId":"bad","usageSource":"provider","usage":{"output_tokens":100}}}}
            """)
        var plan = localPlan(.qwen)
        for path in [root, root + "account/projects", root + "other/Projects"] {
            plan.locations[.qwen] = home.appendingPathComponent(path).path
            let snap = Reader(home: home, plan: plan).snapshot(at: now)
            XCTAssertEqual(snap.metrics.output, 11)
            XCTAssertEqual(snap.running, 0)
            XCTAssertNil(snap.metrics.daily[.qwen]?.reasoning.value)
        }
    }

    func testMiniMaxAdvisorModelCacheIngressAndProfileOwnership() throws {
        let schema = """
            CREATE TABLE local_runtime_sessions(session_id,workspace_dir,parent_session_id,extra_data_json);
            CREATE TABLE local_runtime_message_rows(id,session_id,msg_id,turn_id,role,created_at_ms INTEGER,data_json);
            CREATE TABLE local_runtime_token_usage(id,session_id,turn_id,model,ts INTEGER,input_tokens,output_tokens,cache_read_tokens,cache_write_tokens);
            CREATE TABLE local_runtime_turn_ingress(session_id,status,completed_at_ms INTEGER);
            INSERT INTO local_runtime_sessions VALUES ('s','/work',NULL,'{"effectiveModel":"minimax/MiniMax-M3"}');
            INSERT INTO local_runtime_message_rows VALUES (1,'s','m','turn','assistant',\(t-3000),
                '{"usage":{"input_tokens":20,"output_tokens":10},"tool_calls":[{"tool_name":"advisor","tool_call_id":"a","tool_call_result_data":"invalid"}]}');
            INSERT INTO local_runtime_message_rows VALUES (2,'s','review','turn','assistant',\(t-2000),
                json_object('kind','advisor_review','tool_calls',json_array(json_object(
                 'tool_name','advisor_review','tool_call_id','a','tool_call_result_data',
                 '{"details":{"modelId":"gpt-5","inputTokens":15,"cacheReadTokens":12,"cacheWriteTokens":25,"outputTokens":8}}'))));
            INSERT INTO local_runtime_turn_ingress VALUES ('s','completed',\(t-1000));
            """
        let file = try database(.minimax, schema)
        let profile = home.appendingPathComponent(".minimax-work/v2/sqlite/runtime-state.sqlite")
        try FileManager.default.createDirectory(at: profile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: file, to: profile)
        _ = try database(.minimax, schema.replacingOccurrences(of: "'m','turn'", with: "'different','turn'"))
        var plan = localPlan(.minimax)
        let snap = Reader(home: home, plan: plan).snapshot(at: now)
        XCTAssertEqual(snap.agents.count, 1)
        XCTAssertEqual(snap.agents.first?.model, "MiniMax-M3")
        XCTAssertEqual(snap.agents.first?.phase, .done)
        XCTAssertEqual(snap.metrics.output, 18)
        XCTAssertEqual(snap.metrics.daily[.minimax]?.input.value, 35)
        XCTAssertEqual(snap.metrics.daily[.minimax]?.cacheWrite.value, 3)
        plan.models = [.gpt]
        plan.includeOther = false
        let filtered = Reader(home: home, plan: plan).snapshot(at: now)
        XCTAssertEqual(filtered.metrics.output, 8)
        XCTAssertTrue(filtered.agents.isEmpty)
        plan.locations[.minimax] = profile.deletingLastPathComponent().path
        XCTAssertEqual(Reader(home: home, plan: plan).snapshot(at: now).metrics.output, 8)
    }

    func testOpenCodeCompactionDoesNotChangeTheActiveModel() throws {
        _ = try database(.openCode, """
            CREATE TABLE session_v2(id,directory,parent_id,time_created);
            CREATE TABLE session_message(id,session_id,time_updated INTEGER,seq,type TEXT,data);
            INSERT INTO session_v2 VALUES ('s','/demo',NULL,\(t-8000));
            INSERT INTO session_message VALUES ('work','s',\(t-1000),1,'assistant',
              '{"time":{"created":\(t-2000)},"model":{"id":"claude-sonnet"}}');
            INSERT INTO session_message VALUES ('compact','s',\(t),2,'compaction',
              '{"model":{"id":"gpt-5"},"tokens":{"input":30,"output":8,"reasoning":3}}');
            """)
        let snap = Reader(home: home, plan: localPlan(.openCode)).snapshot(at: now)
        XCTAssertEqual(snap.metrics.output, 11)
        XCTAssertEqual(snap.agents.first?.model, "claude-sonnet")
        XCTAssertEqual(snap.running, 1)
    }

    func testLiveReconfigurationAndPartialLine() throws {
        var plan = ConnectionPlan()
        plan.enabled = [.claude]
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        let file = try write(".claude/projects/work/c.jsonl", #"{"type":"user","timestamp":\#(stamp)}"#)
        let reader = Reader(home: home, plan: plan)
        XCTAssertEqual(reader.snapshot().running, 1)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        let line = #"{"type":"assistant","timestamp":\#(stamp),"message":{"id":"a","model":"claude-opus","stop_reason":"end_turn","usage":{"output_tokens":25}}}"#
        try handle.write(contentsOf: Data(line.utf8))
        XCTAssertEqual(reader.snapshot(changed: [file.path]).metrics.output, 0)
        try handle.write(contentsOf: Data([10]))
        let ready = expectation(description: "finished reply")
        let hidden = expectation(description: "filtered")
        let off = expectation(description: "disconnected")
        let monitor = Monitor(reader: reader, quotaEnabled: false) { snap in
            if snap.metrics.platforms.isEmpty { off.fulfill() }
            else if snap.agents.isEmpty && snap.metrics.output == 0 { hidden.fulfill() }
            else if snap.running == 0 && snap.metrics.output == 25 { ready.fulfill() }
        }
        defer { monitor.stop() }
        monitor.start()
        monitor.wake()
        wait(for: [ready], timeout: 4)
        plan.models.remove(.claude)
        monitor.configure(plan)
        wait(for: [hidden], timeout: 4)
        plan.enabled.removeAll()
        monitor.configure(plan)
        wait(for: [off], timeout: 4)
    }
}
