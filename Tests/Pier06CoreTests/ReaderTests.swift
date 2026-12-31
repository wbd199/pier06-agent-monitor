import SQLite3
import XCTest

@testable import Pier06Core

final class ReaderTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var home: URL!
    private var handles: [OpaquePointer] = []
    private var reader: Reader { Reader(home: home) }

    override func setUpWithError() throws {
        let base = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        home = base.appendingPathComponent("tmp/unit/\(UUID().uuidString)")
        for dir in [".codex", ".gemini/antigravity", ".gemini/antigravity-cli"] {
            try FileManager.default.createDirectory(
                at: home.appendingPathComponent(dir), withIntermediateDirectories: true)
        }
    }

    override func tearDownWithError() throws {
        for handle in handles { sqlite3_close(handle) }
        try FileManager.default.removeItem(at: home)
    }

    func create(_ path: String, _ sql: String, live: Bool = true) throws -> OpaquePointer {
        var handle: OpaquePointer?
        let url = home.appendingPathComponent(path)
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        let db = try XCTUnwrap(handle)
        run(db, "PRAGMA journal_mode=WAL; " + sql)
        if live { handles.append(db) } else { sqlite3_close(db) }
        return db
    }

    func run(_ db: OpaquePointer, _ sql: String) {
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
    }

    func testIndependentFeedsAndWALUpdates() throws {
        XCTAssertEqual(reader.snapshot(at: now).feeds[.codex], .missing)
        _ = try create(
            ".codex/state_5.sqlite",
            """
            CREATE TABLE threads(id, cwd, agent_nickname, agent_role, updated_at INTEGER, thread_source, archived, source);
            CREATE TABLE thread_spawn_edges(parent_thread_id, child_thread_id);
            INSERT INTO threads VALUES ('A','/tmp/工作室',NULL,NULL,1799999990,'user',0,'vscode'),
              ('B','/tmp/工作室','Sora','tester',1799999999,'subagent',0,'subagent'),
              ('C','/tmp',NULL,NULL,1799999998,'user',1,'cli'),
              ('D','/tmp',NULL,NULL,1799999998,'guardian_review',0,'vscode');
            INSERT INTO thread_spawn_edges VALUES('A','B');
            """)
        let db = try create(
            ".codex/thread_history_1.sqlite",
            """
            CREATE TABLE thread_turns(thread_id, turn_id, status, started_at, completed_at, rollout_ordinal);
            INSERT INTO thread_turns VALUES ('A','0','inProgress',1799900000,NULL,0),
              ('A','1','completed',1799999900,1799999990,3), ('B','2','inProgress',1799999998,NULL,6),
              ('C','3','inProgress',1799999998,NULL,1), ('D','4','inProgress',1799999998,NULL,1);
            CREATE TABLE thread_items(thread_id,turn_id,item_type,created_at_ms,completed_at_ms,rollout_ordinal);
            INSERT INTO thread_items VALUES ('B','2','commandExecution',1799999999000,NULL,7);
            """)
        _ = try create(".gemini/antigravity/conversation_summaries.db", "CREATE TABLE incompatible(id);")
        let current = reader.snapshot(at: now)
        XCTAssertEqual(current.feeds[.app], .incompatible)
        XCTAssertEqual(current.feeds[.cli], .missing)
        XCTAssertEqual(current.agents.map(\.phase), [.busy, .done])
        let child = try XCTUnwrap(current.active.first)
        XCTAssertEqual(child.parent, "A")
        XCTAssertEqual(child.name, "Sora")
        XCTAssertEqual(child.action, "执行命令")
        XCTAssertEqual(child.project, "工作室")
        let stale = reader.snapshot(at: now.addingTimeInterval(601))
        XCTAssertEqual(stale.agents.first { $0.key == "B" }?.phase, .unknown)
        XCTAssertTrue(stale.active.isEmpty)
        run(db, "UPDATE thread_turns SET status='waitingOnApproval' WHERE turn_id='2';")
        XCTAssertEqual(reader.snapshot(at: now).waiting, 1)
        run(db, "UPDATE thread_turns SET status='failed', completed_at=1800000000 WHERE turn_id='2';")
        XCTAssertEqual(reader.snapshot(at: now).agents.first { $0.key == "B" }?.phase, .failed)
        run(db, "UPDATE thread_turns SET status='interrupted', completed_at=1800000000 WHERE turn_id='2';")
        let next = reader.snapshot(at: now)
        XCTAssertEqual(next.active.count, 0)
        XCTAssertEqual(next.agents.first { $0.key == "B" }?.phase, .stopped)
        XCTAssertEqual(reader.snapshot(at: now.addingTimeInterval(86401)).agents.count, 0)
    }

    func testAntigravityTransitionsAndClosedDatabase() throws {
        let setup = """
            CREATE TABLE conversation_summaries(conversation_id,status,last_modified_time,workspace_uris,
                agent_name,parent_conversation_id,nesting_depth,not_fully_idle,killed);
            INSERT INTO conversation_summaries VALUES
              ('Y','CASCADE_RUN_STATUS_IDLE',datetime(1799999990,'unixepoch')||'.123456+00:00','["file:///tmp/Pier%2006"]','','',0,0,0);
            """
        let path = ".gemini/antigravity/conversation_summaries.db"
        _ = try create(path, setup, live: false)
        // macOS 的写连接关闭后仍可能保留空 WAL。移除测试库的空侧文件，模拟已回写状态。
        let main = home.appendingPathComponent(path)
        for suffix in ["-wal", "-shm"] {
            let side = URL(fileURLWithPath: main.path + suffix)
            if FileManager.default.fileExists(atPath: side.path) {
                if suffix == "-wal" { XCTAssertEqual(try Data(contentsOf: side).count, 0) }
                try FileManager.default.removeItem(at: side)
            }
        }
        let db = try create(
            ".gemini/antigravity-cli/conversation_summaries.db",
            setup + """
                INSERT INTO conversation_summaries VALUES
                   ('Z','CASCADE_RUN_STATUS_RUNNING',datetime(1799999999,'unixepoch'),'','explorer','Y',1,1,0);
                """)
        let snap = reader.snapshot(at: now)
        XCTAssertEqual(snap.agents.count, 2)
        XCTAssertEqual(snap.agents.last?.project, "Pier 06")
        XCTAssertTrue(snap.active.first?.isChild == true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.appendingPathComponent(path + "-wal").path))
        run(db, "UPDATE conversation_summaries SET status='WAITING_FOR_USER_INPUT' WHERE conversation_id='Z'")
        XCTAssertEqual(reader.snapshot(at: now).waiting, 1)
        run(db, "UPDATE conversation_summaries SET killed=1 WHERE conversation_id='Z'")
        XCTAssertEqual(reader.snapshot(at: now).agents.first?.phase, .stopped)
        XCTAssertEqual(reader.snapshot(at: now.addingTimeInterval(86401)).agents.count, 0)
    }
}

// 微型夹具只含时间、动作名、模型和计数。二进制字段按真实的 protobuf 编号编码。
extension ReaderTests {
    private func integer(_ input: Int) -> [UInt8] {
        var n = input
        var bytes: [UInt8] = []
        repeat {
            let low = n & 0x7f
            n >>= 7
            bytes.append(UInt8(low | (n > 0 ? 0x80 : 0)))
        } while n > 0
        return bytes
    }
    private func field(_ number: Int, _ data: [UInt8]) -> [UInt8] {
        integer(number * 8 + 2) + integer(data.count) + data
    }
    private func scalar(_ number: Int, _ value: Int) -> [UInt8] { integer(number * 8) + integer(value) }
    private func hex(_ data: [UInt8]) -> String { data.map { String(format: "%02x", $0) }.joined() }

    func testAntigravityLiveStepFinishesOnceAndCarriesModel() throws {
        let root = ".gemini/antigravity/"
        let db = try create(
            root + "conversation_summaries.db",
            """
            CREATE TABLE conversation_summaries(conversation_id,status,last_modified_time,workspace_uris,agent_name,
                parent_conversation_id,nesting_depth,not_fully_idle,killed,title,last_user_input_time);
            INSERT INTO conversation_summaries VALUES
                ('abc','CASCADE_RUN_STATUS_RUNNING',datetime(1799999997,'unixepoch'),'["file:///tmp/Sketch"]','','',0,1,0,
                 '准备设计',datetime(1799999970,'unixepoch'));
            """)
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent(root + "conversations"), withIntermediateDirectories: true)
        let model = field(1, field(19, Array("gemini-test".utf8)))
        let start = field(1, scalar(1, 1_799_999_997))
        let user = field(1, scalar(1, 1_799_999_970))
        let log = try create(
            root + "conversations/abc.db",
            """
            CREATE TABLE steps(idx INTEGER PRIMARY KEY,step_type INTEGER,status INTEGER,metadata BLOB);
            INSERT INTO steps VALUES(0,14,3,X'\(hex(user))'),(1,15,8,X'\(hex(start))');
            CREATE TABLE gen_metadata(idx INTEGER,data BLOB);
            INSERT INTO gen_metadata VALUES(0,X'\(hex(model))');
            """)
        let r = reader
        let first = r.snapshot(at: now)
        let a = try XCTUnwrap(first.active.first)
        XCTAssertEqual(a.model, "gemini-test")
        XCTAssertEqual(a.title, "准备设计")
        XCTAssertEqual(a.action, "生成回复")
        XCTAssertEqual(a.project, "Sketch")
        XCTAssertEqual(a.durations(at: now).working, 30)
        XCTAssertEqual(first.metrics.output, 0)
        let usage = field(9, scalar(3, 120) + field(11, Array("r1".utf8)))
        let end = start + field(7, scalar(1, 1_800_000_001)) + usage
        run(log, "UPDATE steps SET status=3,metadata=X'\(hex(end))' WHERE idx=1;")
        run(
            db,
            "UPDATE conversation_summaries SET status='CASCADE_RUN_STATUS_IDLE',not_fully_idle=0,last_modified_time=datetime(1800000001,'unixepoch')"
        )
        let next = r.snapshot(at: now.addingTimeInterval(1))
        XCTAssertEqual(next.metrics.output, 120)
        XCTAssertEqual(next.agents.first?.phase, .done)
        XCTAssertEqual(next.metrics.speeds[.antigravity]?.value, 30)
        XCTAssertEqual(next.metrics.members[a.id]?.value, 30)
        XCTAssertEqual(r.snapshot(at: now.addingTimeInterval(8), rediscover: true).agents.first?.phase, .idle)
        XCTAssertEqual(r.snapshot(at: now.addingTimeInterval(11), rediscover: true).metrics.output, 120)
        // 模拟已完成的步骤晚到用量，重复扫描最近几步也只计一次。
        run(log, "INSERT INTO steps VALUES(2,15,3,X'\(hex(start))');")
        XCTAssertEqual(r.snapshot(at: now.addingTimeInterval(12), rediscover: true).metrics.output, 120)
        let late =
            start + field(7, scalar(1, 1_800_000_012)) + field(9, scalar(3, 10) + field(11, Array("r2".utf8)))
        run(log, "UPDATE steps SET metadata=X'\(hex(late))' WHERE idx=2;")
        XCTAssertEqual(r.snapshot(at: now.addingTimeInterval(13), rediscover: true).metrics.output, 130)
    }
    func testLiveTurnOvertakesStaleInterruptedIndexAndGetsASeat() throws {
        let file = home.appendingPathComponent(".codex/active.jsonl")
        func event(_ offset: Double, _ type: String, _ id: String) -> String {
            let stamp = ISO8601DateFormatter().string(from: now.addingTimeInterval(offset))
            return """
                {"timestamp":"\(stamp)","type":"event_msg","payload":{"type":"\(type)","turn_id":"\(id)"}}

                """
        }
        func append(_ line: String) throws {
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(line.utf8))
        }
        let log = event(-800, "task_started", "previous") + event(-720, "task_complete", "previous")
            + event(-400, "task_started", "live") + event(-2, "item_completed", "live")
        try Data(log.utf8).write(to: file)
        _ = try create(".codex/state_5.sqlite", """
            CREATE TABLE threads(id,cwd,agent_nickname,agent_role,updated_at INTEGER,thread_source,archived,source,rollout_path);
            CREATE TABLE thread_spawn_edges(parent_thread_id,child_thread_id);
            INSERT INTO threads VALUES('x','/example/Workspace',NULL,NULL,1799999998,'user',0,'vscode','\(file.path)');
            """)
        let db = try create(".codex/thread_history_1.sqlite", """
            CREATE TABLE thread_turns(thread_id,turn_id,status,started_at INTEGER,completed_at INTEGER,rollout_ordinal,rollout_byte_offset);
            CREATE TABLE thread_items(thread_id,turn_id,item_type,created_at_ms,completed_at_ms,rollout_ordinal);
            INSERT INTO thread_turns VALUES('x','old','interrupted',1790000000,1790000001,90,0);
            """)
        let monitor = Reader(home: home, keepRecent: true)
        let snap = monitor.snapshot(at: now)
        let live = try XCTUnwrap(snap.active.first)
        XCTAssertEqual(live.project, "Workspace")
        XCTAssertEqual(live.turn, "live")
        XCTAssertEqual(live.began, now.addingTimeInterval(-400))
        XCTAssertNil(live.ended)
        XCTAssertEqual(live.updated, now.addingTimeInterval(-2))
        XCTAssertTrue(monitor.watched.contains(file.path))
        var seats = Seating()
        seats.update(snap, now: now)
        XCTAssertTrue(seats.present.contains(live.id))
        try append(event(1, "task_complete", "live"))
        let end = monitor.snapshot(at: now.addingTimeInterval(2))
        XCTAssertEqual(end.agents.first?.phase, .done)
        XCTAssertEqual(end.agents.first?.ended, now.addingTimeInterval(1))
        try append(event(3, "task_started", "again") + event(4, "turn_aborted", "again"))
        XCTAssertEqual(monitor.snapshot(at: now.addingTimeInterval(5)).agents.first?.phase, .stopped)
        run(db, "INSERT INTO thread_turns VALUES('x','next','waitingOnApproval',1800000005,NULL,91,0)")
        XCTAssertEqual(monitor.snapshot(at: now.addingTimeInterval(6)).waiting, 1)
        try append(event(5, "task_started", "next"))
        XCTAssertEqual(monitor.snapshot(at: now.addingTimeInterval(7)).waiting, 1)
    }

    func testOnlyLatestCodexToolDrivesServerVisitAndExpiresWithoutDatabaseWrites() throws {
        _ = try create(".codex/state_5.sqlite", """
            CREATE TABLE threads(id,cwd,agent_nickname,agent_role,updated_at INTEGER,thread_source,archived,source,title);
            CREATE TABLE thread_spawn_edges(parent_thread_id,child_thread_id);
            INSERT INTO threads VALUES('x','/tmp/Sample','','',1800000000,'user',0,'vscode','ssh docker deploy');
            """)
        let db = try create(".codex/thread_history_1.sqlite", """
            CREATE TABLE thread_turns(thread_id,turn_id,status,started_at INTEGER,completed_at INTEGER,rollout_ordinal);
            CREATE TABLE thread_items(thread_id,turn_id,item_type,created_at_ms,completed_at_ms,rollout_ordinal,item_json);
            INSERT INTO thread_turns VALUES('x','one','running',1799999980,NULL,1);
            INSERT INTO thread_items VALUES ('x','one','commandExecution',1800000000000,NULL,1,
                '{"commandActions":[{"command":"/usr/bin/ssh example.invalid"}]}');
            """)
        let r = reader
        func current(_ seconds: TimeInterval) throws -> Agent {
            try XCTUnwrap(r.snapshot(at: now.addingTimeInterval(seconds)).agents.first)
        }
        let first = try current(0)
        XCTAssertEqual(first.action, "远程连接")
        XCTAssertTrue(first.workingAtServer)
        XCTAssertNotEqual(first.action, ServerActivity.deployment.rawValue)
        run(db, "UPDATE thread_items SET completed_at_ms=1800000001000")
        let recent = try current(2)
        XCTAssertTrue(recent.recentServerWork)
        XCTAssertEqual(recent.displayAction, "执行命令")
        XCTAssertFalse(try current(16).recentServerWork)
        run(db, """
            INSERT INTO thread_items VALUES('x','one','commandExecution',1800000017000,NULL,2,
            '{"command":"echo docker","aggregatedOutput":"ssh example.invalid"}');
            """)
        XCTAssertFalse(try current(17).workingAtServer)
        run(db, """
            INSERT INTO thread_items VALUES('x','one','commandExecution',1800000018000,1800000018100,3,
            '{"command":"docker build ."}');
            """)
        XCTAssertTrue(try current(19).recentServerWork)
        run(db, "INSERT INTO thread_turns VALUES('x','two','running',1800000020,NULL,2)")
        XCTAssertFalse(try current(20).recentServerWork)
    }

    func testAntigravityGenericMetadataOnlyClassifiesExecutable() throws {
        func activity(_ name: String, _ command: String) -> ServerActivity? {
            let fields = field(2, Array(name.utf8)) + field(3, Array("{\"CommandLine\":\"\(command)\"}".utf8))
            return field(4, fields).withUnsafeBytes { ServerActivity.antigravity(132, metadata: $0) }
        }
        XCTAssertEqual(activity("run_command", "docker compose up"), .container)
        XCTAssertEqual(activity("run_command", "systemctl restart demo"), .service)
        XCTAssertEqual(activity("run_command", "scp example.txt example.invalid:/tmp"), .transfer)
        XCTAssertEqual(activity("run_command", "curl https://example.invalid"), .network)
        XCTAssertEqual(activity("deploy_site", ""), .deployment)
        for command in ["echo ssh", "rg docker", "swift build", "cat /tmp/deploy", "ssh-helper", "git status"] {
            XCTAssertNil(activity("run_command", command))
        }
        XCTAssertNil(activity("read_file", "ssh example.invalid"))
        XCTAssertNil(activity("run_command", ""))
        XCTAssertEqual([UInt8]().withUnsafeBytes { ServerActivity.antigravity(110, metadata: $0) }, .service)
        XCTAssertEqual([UInt8]().withUnsafeBytes { ServerActivity.antigravity(111, metadata: $0) }, .deployment)
    }

    func testAntigravityServerActivityFollowsCurrentStepAndRespectsWaiting() throws {
        let name = "steps-activity.db"
        let call = field(2, Array("run_command".utf8)) + field(3, Array("{\"CommandLine\":\"kubectl get pods\"}".utf8))
        let metadata = field(1, scalar(1, 1_800_000_000)) + field(4, call)
        let handle = try create(name, """
            CREATE TABLE steps(idx INTEGER PRIMARY KEY,step_type INTEGER,status INTEGER,metadata BLOB);
            INSERT INTO steps VALUES(0,132,2,X'\(hex(metadata))');
            """)
        var db = AntigravitySession(home.appendingPathComponent(name))
        var agent = Agent(key: "sample", source: .app, phase: .busy, updated: now)
        let meter = Meter()
        meter.advance(now: now)
        try db.read(agent: agent, now: now, meter: meter)
        let busy = db.applying(to: agent, now: now)
        XCTAssertEqual(busy.action, "管理容器")
        XCTAssertTrue(busy.workingAtServer)
        agent.phase = .waiting
        XCTAssertFalse(db.applying(to: agent, now: now).workingAtServer)
        let end = metadata + field(8, scalar(1, 1_800_000_001))
        run(handle, "UPDATE steps SET status=3, metadata=X'\(hex(end))'")
        try db.read(agent: agent, now: now.addingTimeInterval(2), meter: meter)
        XCTAssertEqual(db.serverFinished, now.addingTimeInterval(1))
        XCTAssertTrue(db.action.isEmpty)
    }

    func testCodexRolloutADayBoundaryAndWaiting() throws {
        let stamp = ISO8601DateFormatter().string(from: now)
        let file = home.appendingPathComponent(".codex/sample.jsonl")
        let oldLine =
            "{\"timestamp\":\"\(stamp)\",\"type\":\"token_usage_record\",\"payload\":{\"response_id\":\"earlier\",\"usage\":{\"output_tokens\":100}}}\n"
        let event =
            "{\"timestamp\":\"\(stamp)\",\"type\":\"token_usage_record\",\"payload\":{\"response_id\":\"test\",\"usage\":{\"output_tokens\":22}}}\n"
        try Data((oldLine + event).utf8).write(to: file)
        _ = try create(
            ".codex/state_5.sqlite",
            """
            CREATE TABLE threads(id,cwd,agent_nickname,agent_role,updated_at INTEGER,thread_source,archived,source,title,name,model,rollout_path);
            CREATE TABLE thread_spawn_edges(parent_thread_id,child_thread_id);
            INSERT INTO threads VALUES('x','/tmp/Studio',NULL,NULL,1800000000,'user',0,'vscode','自动标题',' 手动  标题 ','gpt-5','\(file.path)');
            """)
        let db = try create(
            ".codex/thread_history_1.sqlite",
            """
            CREATE TABLE thread_turns(thread_id,turn_id,status,started_at INTEGER,completed_at INTEGER,rollout_ordinal,rollout_byte_offset);
            CREATE TABLE thread_items(thread_id,turn_id,item_type,created_at_ms,completed_at_ms,rollout_ordinal,item_json);
            INSERT INTO thread_turns VALUES('x','t1','inProgress',1799999900,NULL,3,\(oldLine.utf8.count));
            INSERT INTO thread_items VALUES ('x','t1','requestUserInput',1799999910000,1799999920000,1,NULL),
                ('x','t1','approvalRequest',1799999995000,NULL,2,NULL);
            """)
        let r = reader
        let first = r.snapshot(at: now)
        let a = try XCTUnwrap(first.agents.first)
        XCTAssertEqual(first.waiting, 1)
        XCTAssertEqual(first.metrics.output, 22)
        XCTAssertEqual(a.title, "手动 标题")
        XCTAssertEqual(a.model, "gpt-5")
        XCTAssertEqual(a.durations(at: now).working, 85)
        XCTAssertEqual(a.durations(at: now).waiting, 15)
        run(
            db,
            """
            UPDATE thread_items SET completed_at_ms=1800000003000 WHERE rollout_ordinal=2;
            INSERT INTO thread_items VALUES('x','t1','mcpToolCall',1800000003000,NULL,3,'{"tool":"deploy_project"}')
            """)
        let later = now.addingTimeInterval(5)
        let next = r.snapshot(at: later, rediscover: true)
        let b = try XCTUnwrap(next.agents.first)
        XCTAssertEqual(b.phase, .busy)
        XCTAssertTrue(b.workingAtServer)
        XCTAssertEqual(b.action, ServerActivity.deployment.rawValue)
        XCTAssertEqual(b.durations(at: later).waiting, 18)
        XCTAssertEqual(b.durations(at: later).working, 87)
        XCTAssertEqual(next.metrics.output, 22)
        run(db, "UPDATE thread_turns SET completed_at=1800000007,status='completed';")
        let last = try XCTUnwrap(r.snapshot(at: now.addingTimeInterval(12)).agents.first)
        XCTAssertEqual(last.durations(at: later).working, 89)
        XCTAssertEqual(last.phase, .done)
    }
    func testLaunchAsleepCoalescesUpdatesThenResumesLiveMonitoring() throws {
        let db = try create(".gemini/antigravity/conversation_summaries.db", """
            CREATE TABLE conversation_summaries(conversation_id,status,last_modified_time,workspace_uris,
              agent_name,parent_conversation_id,nesting_depth,not_fully_idle,killed);
            INSERT INTO conversation_summaries VALUES('sleep','RUNNING',datetime('now'),'','','',0,0,0);
            """)
        let initial = expectation(description: "熄屏启动也读取一次")
        let asleep = expectation(description: "熄屏期间不逐条推送")
        asleep.isInverted = true
        let wake = expectation(description: "恢复显示后直接读到待确认")
        let live = expectation(description: "恢复实时推送")
        var resumed = false
        var last: Phase?
        let monitor = Monitor(reader: reader, quotaEnabled: false) { snapshot in
            guard let phase = snapshot.agents.first?.phase, phase != last else { return }
            last = phase
            switch phase {
            case .busy: initial.fulfill()
            case .waiting: (resumed ? wake : asleep).fulfill()
            case .done: live.fulfill()
            default: break
            }
        }
        monitor.start(displayActive: false)
        defer { monitor.stop() }
        wait(for: [initial], timeout: 3)
        run(db, "UPDATE conversation_summaries SET status='WAITING_FOR_USER_INPUT'")
        wait(for: [asleep], timeout: 0.8)
        resumed = true
        monitor.setDisplayActive(true)
        wait(for: [wake], timeout: 3)
        run(db, "UPDATE conversation_summaries SET status='IDLE'")
        wait(for: [live], timeout: 3)
    }

    func testSleepingMonitorFinishesLargeRecordWithoutWaitingForNextPoll() throws {
        let date = Date()
        let file = try writeSession("sleep.jsonl", id: "sleep", date: date)
        let stamp = ISO8601DateFormatter().string(from: date)
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("""
            {"timestamp":"\(stamp)","type":"token_usage_record","payload":{"ignored":"
            """.utf8))
        try handle.write(contentsOf: Data(repeating: 120, count: 9 << 20))
        try handle.write(contentsOf: Data("""
            ","response_id":"split","usage":{"output_tokens":12}}}

            """.utf8))
        try handle.close()

        let initial = expectation(description: "首批仍有未读数据")
        let caughtUp = expectation(description: "补完单行并合并输出")
        let monitor = Monitor(reader: reader, quotaEnabled: false) { snapshot in
            if snapshot.metrics.pending.contains(.codex) {
                initial.fulfill()
            } else if snapshot.metrics.output == 30 {
                caughtUp.fulfill()
            }
        }
        monitor.start(displayActive: false)
        defer { monitor.stop() }
        wait(for: [initial, caughtUp], timeout: 4, enforceOrder: true)
    }

    func testHistoryStatementsReuseClearsBindingsAndEndsTransaction() throws {
        let db = try create(".codex/test.sqlite", "CREATE TABLE history(id); INSERT INTO history VALUES(1);")
        let path = home.appendingPathComponent(".codex/test.sqlite")
        let query = "SELECT ?, coalesce(?, 'unset') FROM history"
        do {
            let store = try ReadStore(path, reuseQueries: true)
            XCTAssertEqual(try store.query(query, ["one", "old"]), [["one", "old"]])
            run(db, "INSERT INTO history VALUES(2)")
            XCTAssertEqual(try store.query(query, ["two"]), [["two", "unset"]])
            XCTAssertThrowsError(try store.query("DELETE FROM history"))
        }
        XCTAssertEqual(try ReadStore(path).query("SELECT id FROM history ORDER BY id"), [["1"], ["2"]])
    }

    func testMonitorDeliversActiveWaitingAndCompletionWithoutManualRefresh() throws {
        let db = try create(
            ".gemini/antigravity/conversation_summaries.db",
            """
            CREATE TABLE conversation_summaries(conversation_id,status,last_modified_time,workspace_uris,
              agent_name,parent_conversation_id,nesting_depth,not_fully_idle,killed);
            INSERT INTO conversation_summaries VALUES('abc','RUNNING',datetime('now'),'','','',0,0,0);
            """)
        let began = expectation(description: "读到正在工作")
        let waiting = expectation(description: "读到待确认")
        let ended = expectation(description: "读到结束")
        var received: [Phase] = []
        let source = Monitor(reader: Reader(home: home), quotaEnabled: false) { next in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(next.metrics.antigravityStatus, .waiting)
            if let phase = next.agents.first?.phase, !received.contains(phase) {
                received.append(phase)
                switch phase {
                case .busy: began.fulfill()
                case .waiting: waiting.fulfill()
                case .done: ended.fulfill()
                default: break
                }
            }
        }
        source.start()
        defer { source.stop() }
        wait(for: [began], timeout: 3)
        run(
            db,
            "UPDATE conversation_summaries SET status='WAITING_FOR_USER_INPUT', last_modified_time=datetime('now')")
        wait(for: [waiting], timeout: 3)
        run(db, "UPDATE conversation_summaries SET status='IDLE', last_modified_time=datetime('now')")
        wait(for: [ended], timeout: 3)
        XCTAssertEqual(received, [.busy, .waiting, .done])
    }

    func testBrokenSourcePreservesIdentityAndRecoverableState() throws {
        let path = ".gemini/antigravity/conversation_summaries.db"
        let db = try create(
            path,
            """
            CREATE TABLE conversation_summaries(conversation_id,status,last_modified_time,workspace_uris,
              agent_name,parent_conversation_id,nesting_depth,not_fully_idle,killed);
            INSERT INTO conversation_summaries VALUES('abc','RUNNING',datetime(1799999995,'unixepoch'),'','','',0,0,0);
            """)
        let r = reader
        let before = r.snapshot(at: now)
        XCTAssertEqual(before.running, 1)
        run(db, "ALTER TABLE conversation_summaries RENAME TO incompatible;")
        let lost = r.snapshot(at: now.addingTimeInterval(1), rediscover: true)
        XCTAssertEqual(lost.feeds[.app], .incompatible)
        XCTAssertEqual(lost.agents.first?.phase, .unknown)
        XCTAssertTrue(lost.agents.first?.holdsSeat == true)
        XCTAssertEqual(lost.agents.first?.id, before.active.first?.id)
        run(db, "ALTER TABLE incompatible RENAME TO conversation_summaries;")
        XCTAssertEqual(r.snapshot(at: now.addingTimeInterval(2), rediscover: true).running, 1)
    }
    func testOldWaitingApprovalSurvivesAgeAndRecencyLimit() throws {
        let rows = (1...18).map { i in "('t\(i)','/tmp/demo',NULL,NULL,\(1_799_800_000+i),'user',0,'cli')" }.joined(
            separator: ",")
        _ = try create(
            ".codex/state_5.sqlite",
            """
            CREATE TABLE threads(id,cwd,agent_nickname,agent_role,updated_at INTEGER,thread_source,archived,source);
            CREATE TABLE thread_spawn_edges(parent_thread_id,child_thread_id);
            INSERT INTO threads VALUES \(rows);
            """)
        let db = try create(
            ".codex/thread_history_1.sqlite",
            """
            CREATE TABLE thread_turns(thread_id,turn_id,status,started_at INTEGER,completed_at INTEGER,rollout_ordinal);
            CREATE TABLE thread_items(thread_id,turn_id,item_type,created_at_ms,completed_at_ms,rollout_ordinal);
            INSERT INTO thread_turns VALUES('t1','q','waitingOnApproval',1799799900,NULL,3),
                ('t2','stale','inProgress',1799799900,NULL,1);
            """)
        let r = Reader(home: home, keepRecent: true)
        let old = r.snapshot(at: now)
        XCTAssertEqual(old.waiting, 1)
        XCTAssertEqual(old.active.first?.key, "t1")
        XCTAssertFalse(old.agents.contains { $0.key == "t2" })
        run(db, "UPDATE thread_turns SET status='completed',completed_at=1800000000 WHERE thread_id='t1'")
        let justDone = r.snapshot(at: now.addingTimeInterval(3), rediscover: true)
        XCTAssertEqual(justDone.waiting, 0)
    }
    func testClosedSessionsCanFillDesksAfterAWeekend() throws {
        let rows = (0..<15).map { i in
            "('old\(i)','IDLE',datetime(\(1_799_700_000-i),'unixepoch'),'','','',0,0,0)"
        }.joined(separator: ",")
        _ = try create(
            ".gemini/antigravity/conversation_summaries.db",
            """
            CREATE TABLE conversation_summaries(conversation_id,status,last_modified_time,workspace_uris,
              agent_name,parent_conversation_id,nesting_depth,not_fully_idle,killed);
            INSERT INTO conversation_summaries VALUES \(rows);
            """)
        let r = Reader(home: home, keepRecent: true)
        let result = r.snapshot(at: now)
        XCTAssertEqual(result.agents.count, 6)
        XCTAssertTrue(result.metrics.incomplete.isEmpty)
        XCTAssertTrue(result.agents.allSatisfy { $0.phase == .idle })
        XCTAssertTrue(reader.snapshot(at: now).agents.isEmpty)
    }
    func testRefusesMutationAndMissingSharedFile() throws {
        let path = home.appendingPathComponent(".codex/test.sqlite")
        _ = try create(".codex/test.sqlite", "CREATE TABLE info(id); INSERT INTO info VALUES(2);")
        let store = try ReadStore(path)
        XCTAssertThrowsError(try store.query("DELETE FROM info"))
        XCTAssertEqual(try store.query("SELECT * FROM info"), [["2"]])
        let broken = home.appendingPathComponent(".codex/no_shared.sqlite")
        try Data().write(to: broken)
        try Data().write(to: URL(fileURLWithPath: broken.path + "-wal"))
        XCTAssertThrowsError(try ReadStore(broken))
        XCTAssertFalse(FileManager.default.fileExists(atPath: broken.path + "-shm"))
    }

    private func writeSession(_ name: String, id: String, date: Date, origin: String = "user") throws -> URL {
        let url = home.appendingPathComponent(".codex/sessions/2027/01/15/" + name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: date)
        let lines = """
            {"timestamp":"\(stamp)","type":"session_meta","payload":{"id":"\(id)","cwd":"/example/Workspace","thread_source":"\(origin)"}}
            {"timestamp":"\(stamp)","type":"event_msg","payload":{"type":"task_started","turn_id":"work"}}
            {"timestamp":"\(stamp)","type":"token_usage_record","payload":{"response_id":"\(id)-resp","usage":{"output_tokens":18}}}

            """
        let data = url.pathExtension == "zst" ? rawFrames(lines) : Data(lines.utf8)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        return url
    }

    // Independent literal Zstandard frames, intentionally split across line boundaries.
    private func rawFrames(_ value: String) -> Data {
        var result = Data()
        var bytes = ArraySlice(value.utf8)
        while !bytes.isEmpty {
            let count = min(bytes.count, 90)
            let block = (count << 3) | 1
            result += [0x28, 0xB5, 0x2F, 0xFD, 0x20, UInt8(count), UInt8(block & 255), UInt8(block >> 8), 0]
            result += bytes.prefix(count)
            bytes = bytes.dropFirst(count)
        }
        return result
    }

    func testSessionBeforeIndexesThenApprovalWithoutDoubleCountingOrSeatChange() throws {
        let log = try writeSession("rollout.jsonl", id: "x", date: now)
        let r = reader
        let first = r.snapshot(at: now)
        XCTAssertEqual(first.feeds[.codex], .direct)
        XCTAssertEqual(first.running, 1)
        XCTAssertEqual(first.active.first?.project, "Workspace")
        XCTAssertEqual(first.metrics.output, 18)
        var seats = Seating()
        seats.update(first, now: now)
        let original = seats.seats
        _ = try create(".codex/state_5.sqlite", """
            CREATE TABLE threads(id,cwd,agent_nickname,agent_role,updated_at INTEGER,thread_source,archived,source,rollout_path);
            CREATE TABLE thread_spawn_edges(parent_thread_id,child_thread_id);
            INSERT INTO threads VALUES('x','/example/Workspace',NULL,NULL,1800000001,'user',0,'vscode','\(log.path)');
            """)
        let turns = try create(".codex/thread_history_1.sqlite", """
            CREATE TABLE thread_turns(thread_id,turn_id,status,started_at INTEGER,completed_at INTEGER,rollout_ordinal);
            CREATE TABLE thread_items(thread_id,turn_id,item_type,created_at_ms,completed_at_ms,rollout_ordinal);
            """)
        let next = r.snapshot(at: now.addingTimeInterval(1))
        XCTAssertEqual(next.running, 1)
        XCTAssertEqual(next.feeds[.codex], .ready)
        run(turns, "INSERT INTO thread_turns VALUES('x','work','waitingOnApproval',1800000000,NULL,1)")
        let restored = r.snapshot(at: now.addingTimeInterval(2))
        XCTAssertEqual(restored.waiting, 1)
        XCTAssertEqual(restored.agents.count, 1)
        XCTAssertEqual(restored.metrics.output, 18)
        seats.update(restored, now: now.addingTimeInterval(2))
        XCTAssertEqual(seats.seats, original)
    }

    func testChangingTimeZoneRebuildsTodayFromUnchangedLogs() throws {
        let original = NSTimeZone.default
        defer { NSTimeZone.default = original }
        NSTimeZone.default = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        // At 08:00 UTC, move local midnight past only the earlier response.
        _ = try writeSession("early.jsonl", id: "early", date: now.addingTimeInterval(-7 * 3600))
        _ = try writeSession("late.jsonl", id: "late", date: now.addingTimeInterval(-4 * 3600))
        let r = reader
        XCTAssertEqual(r.snapshot(at: now).metrics.output, 36)
        NSTimeZone.default = try XCTUnwrap(TimeZone(secondsFromGMT: -2 * 3600))
        XCTAssertEqual(r.snapshot(at: now).metrics.output, 18)
        NSTimeZone.default = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        XCTAssertEqual(r.snapshot(at: now).metrics.output, 36)
    }

    func testMidnightRefreshesAnIdleSnapshot() {
        let r = reader
        let midnight = Calendar.current.startOfDay(for: now)
        let before = r.snapshot(at: midnight.addingTimeInterval(-1))
        let after = r.snapshot(at: midnight)
        XCTAssertTrue(before != after)
        XCTAssertTrue(after == r.snapshot(at: midnight.addingTimeInterval(1)))
    }

    func testArchivedCodexUsageSurvivesRemovalOfTurnHistory() throws {
        let log = try writeSession("completed.jsonl", id: "closed", date: now)
        let archive = home.appendingPathComponent(".codex/archived_sessions/completed.jsonl")
        try FileManager.default.createDirectory(at: archive.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: log, to: archive)
        _ = try create(".codex/state_5.sqlite", """
            CREATE TABLE threads(id,cwd,agent_nickname,agent_role,updated_at INTEGER,thread_source,archived,source,rollout_path);
            CREATE TABLE thread_spawn_edges(parent_thread_id,child_thread_id);
            INSERT INTO threads VALUES('closed','/demo',NULL,NULL,1800000000,'user',1,'vscode','\(archive.path)');
            """)
        let history = try create(".codex/thread_history_1.sqlite", """
            CREATE TABLE thread_turns(thread_id,turn_id,status,started_at INTEGER,completed_at INTEGER,rollout_ordinal);
            """)
        let r = reader
        let first = r.snapshot(at: now)
        XCTAssertTrue(first.agents.isEmpty)
        XCTAssertEqual(first.metrics.output, 18)
        run(history, "INSERT INTO thread_turns VALUES('closed','work','completed',1799999999,1800000000,1)")
        let next = r.snapshot(at: now.addingTimeInterval(1))
        XCTAssertTrue(next.agents.isEmpty)
        XCTAssertEqual(next.metrics.output, 18)
    }

    func testDiscoverySkipsInternalArchivedSymlinkAndColdLogs() throws {
        let good = try writeSession("new.jsonl.zst", id: "g", date: now)
        _ = try writeSession("internal.jsonl", id: "i", date: now, origin: "guardian_review")
        _ = try writeSession("archive.jsonl", id: "a", date: now)
        _ = try writeSession("old.jsonl", id: "o", date: now.addingTimeInterval(-90000))
        let link = try writeSession("out.jsonl", id: "l", date: now)
        let outside = home.appendingPathComponent("other.jsonl")
        try FileManager.default.moveItem(at: link, to: outside)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        _ = try create(".codex/state_5.sqlite", """
            CREATE TABLE threads(id,thread_source,archived,source);
            INSERT INTO threads VALUES('a','user',1,'vscode');
            """)
        let r = reader
        let first = r.snapshot(at: now)
        XCTAssertEqual(first.active.map(\.key), ["g"])
        XCTAssertEqual(first.metrics.output, 18)
        XCTAssertTrue(r.watched.contains(good.path))
        XCTAssertEqual(r.snapshot(at: now, rediscover: true).metrics.output, 18)
        try FileManager.default.removeItem(at: good)
        XCTAssertTrue(r.snapshot(at: now, rediscover: true).agents.isEmpty)
    }

    func testLargeUsageLineSpansChunksWithoutDroppingOrRepeatingOutput() throws {
        let file = home.appendingPathComponent("large-usage.jsonl")
        let stamp = ISO8601DateFormatter().string(from: now)
        let filler = String(repeating: "x", count: (3 << 20) + 113)
        let records = """
            {"timestamp":"\(stamp)","type":"token_usage_record","payload":{"ignored":"\(filler)","response_id":"big","usage":{"output_tokens":73}}}
            {"timestamp":"\(stamp)","type":"token_usage_record","payload":{"response_id":"small","usage":{"output_tokens":5}}}

            """
        try Data(records.utf8).write(to: file)
        let meter = Meter()
        meter.advance(now: now)
        let stream = Rollout(file, agent: Agent(key: "x", source: .codex, phase: .idle, updated: now))
        for _ in 0..<28 { try stream.read(from: 0, meter: meter, budget: 128 << 10) }
        XCTAssertFalse(stream.more)
        XCTAssertEqual(meter.snapshot(at: now, generating: [:], agents: []).output, 78)
    }
    func testDeepSeekResumesAtFrameBoundaryWithPartialJSONLine() throws {
        let file = home.appendingPathComponent(".dsh/sessions/demo/session.v4.jsonl.zstd")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let header = #"{"type":"session","id":"demo","createdAt":1799999999000,"cwd":"/demo"}"#
        let a = #"{"type":"assistant/message","time":1800000000000,"seq":1,"data":{"usage":{"outputTokens":19},"message":{"id":"a"}}}"#
        let b = #"{"type":"assistant/message","time":1800000001000,"seq":2,"data":{"usage":{"outputTokens":7},"message":{"id":"b"}}}"#
        try rawFrames(header + "\n" + a + "\n" + b.prefix(50)).write(to: file)
        var plan = ConnectionPlan()
        plan.enabled = [.deepSeek]
        let r = Reader(home: home, plan: plan)
        XCTAssertEqual(r.snapshot(at: now).metrics.output, 19)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: rawFrames(b.dropFirst(50) + "\n"))
        let next = r.snapshot(at: now.addingTimeInterval(1), changed: [file.path])
        XCTAssertEqual(next.metrics.output, 26)
        XCTAssertTrue(next.metrics.incomplete.isEmpty)
        XCTAssertEqual(r.snapshot(at: now.addingTimeInterval(2), rediscover: true).metrics.output, 26)
    }

    func testCompressedStreamSpansLargeFrameAndStopsAtCorruption() throws {
        let url = home.appendingPathComponent("large.jsonl.zst")
        // One 65 MiB frame of RLE blocks followed by a separate frame with a response.
        let blocks = 520
        let length = blocks * 131072
        var data = Data([0x28, 0xB5, 0x2F, 0xFD, 0xA0, 0, 0, UInt8((length >> 16) & 255), UInt8(length >> 24)])
        for i in 0..<blocks { data += [i == blocks - 1 ? 3 : 2, 0, 0x10, 65] as [UInt8] }
        let stamp = ISO8601DateFormatter().string(from: now)
        let record = """

            {"timestamp":"\(stamp)","type":"token_usage_record","payload":{"response_id":"one","usage":{"output_tokens":37}}}

            """
        data += rawFrames(record)
        try data.write(to: url)
        let meter = Meter()
        meter.advance(now: now)
        let r = Rollout(url, agent: Agent(key: "x", source: .codex, phase: .idle, updated: now))
        var passes = 0
        repeat {
            try r.read(from: 0, meter: meter)
            passes += 1
        } while r.more && passes < 20
        XCTAssertFalse(r.more)
        XCTAssertGreaterThan(passes, 8)
        XCTAssertFalse(r.damaged)
        XCTAssertEqual(meter.snapshot(at: now, generating: [:], agents: []).output, 37)
        try (rawFrames(record) + Data(repeating: 0, count: 12) + rawFrames(record)).write(to: url)
        try r.read(from: 0, meter: meter)
        XCTAssertTrue(r.damaged)
        XCTAssertFalse(r.more)
        XCTAssertEqual(meter.snapshot(at: now, generating: [:], agents: []).output, 37)
        try rawFrames(record).write(to: url)
        repeat { try r.read(from: 0, meter: meter, budget: 7) } while r.more
        XCTAssertFalse(r.damaged)
        XCTAssertEqual(meter.snapshot(at: now, generating: [:], agents: []).output, 37)
    }

    func testNewFileWakesMonitorWithoutIndexOrManualRefresh() throws {
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".codex/sessions"),
                                                withIntermediateDirectories: true)
        let ready = expectation(description: "Initial state")
        let live = expectation(description: "New transcript")
        let monitor = Monitor(reader: reader, quotaEnabled: false) { state in
            if state.feeds[.codex] == .missing { ready.fulfill() }
            if state.active.first?.project == "Workspace" { live.fulfill() }
        }
        monitor.start()
        defer { monitor.stop() }
        wait(for: [ready], timeout: 3)
        // 让启动时的首次目录补查结束，确保这次写入确实能触发目录通知。
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.25))
        _ = try writeSession("added.jsonl", id: "added", date: Date())
        wait(for: [live], timeout: 4)
    }

    func testAntigravitySplitWhenTotalMissingAndExplicitZero() throws {
        let split = field(9, scalar(2, 450) + scalar(5, 0) + scalar(9, 31) + scalar(10, 29))
        let event = split.withUnsafeBytes { AntigravityBlobs.stepMetadata($0) }
        guard case .line(let metadata) = event else { return XCTFail("invalid step") }
        let counts = DailyUsage(try XCTUnwrap(metadata.usage).tokens)
        XCTAssertEqual(counts.total.value, 510)
        XCTAssertEqual(counts.cacheRead.value, 0)
        XCTAssertNil(counts.cacheWrite.value)
        XCTAssertEqual(counts.output.value, 60)
        XCTAssertEqual(counts.reasoning.value, 31)
    }

    func testAntigravityIDEWithoutSummaryAndLateCorrectionOfSameResponse() throws {
        let root = ".gemini/antigravity-ide/conversations/"
        try FileManager.default.createDirectory(at: home.appendingPathComponent(root), withIntermediateDirectories: true)
        let path = root + "aaaaaaaa-1111-2222-3333-444444444444.db"
        let initial = field(1, scalar(1, 1_800_000_000))
        let db = try create(path, """
            CREATE TABLE steps(idx INTEGER PRIMARY KEY,step_type INTEGER,status INTEGER,metadata BLOB);
            INSERT INTO steps VALUES(1,15,8,X'\(hex(initial))');
            """)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: home.appendingPathComponent(path).path)
        let r = reader
        let first = r.snapshot(at: now)
        XCTAssertEqual(first.active.first?.source, .ide)
        XCTAssertEqual(first.feeds[.ide], .direct)
        let partial = initial + field(9, scalar(3, 80) + field(11, Array("same".utf8)))
        run(db, "UPDATE steps SET status=3, metadata=X'\(hex(partial))'")
        let next = r.snapshot(at: now.addingTimeInterval(1), rediscover: true)
        XCTAssertEqual(next.metrics.output, 80)
        XCTAssertNil(next.metrics.speeds[.antigravity])
        XCTAssertEqual(next.agents.first?.phase, .done)
        XCTAssertNil(next.metrics.daily[.antigravity]?.input.value)
        XCTAssertTrue(next.metrics.daily[.antigravity]?.total.partial == true)
        let totals = scalar(2, 200) + scalar(5, 100) + scalar(3, 120)
        let split = scalar(9, 55) + scalar(10, 65)
        let final = initial + field(7, scalar(1, 1_800_000_003)) + field(9, totals + split + field(11, Array("same".utf8)))
        run(db, "UPDATE steps SET metadata=X'\(hex(final))'")
        let fixed = r.snapshot(at: now.addingTimeInterval(3), rediscover: true)
        XCTAssertEqual(fixed.metrics.speeds[.antigravity]?.value, 40)
        XCTAssertEqual(fixed.metrics.output, 120)
        let day = try XCTUnwrap(fixed.metrics.daily[.antigravity])
        XCTAssertEqual(day.input.value, 300)
        XCTAssertEqual(day.cacheRead.value, 100)
        XCTAssertNil(day.cacheWrite.value)
        XCTAssertEqual(day.reasoning.value, 55)
        XCTAssertEqual(day.total.value, 420)
        XCTAssertFalse(day.total.partial)
        XCTAssertFalse(day.reasoning.partial)
        XCTAssertEqual(r.snapshot(at: now.addingTimeInterval(4), rediscover: true).metrics.output, 120)
    }

    func testExplicitStartWithoutTurnIDAndMetadataOnlyFile() throws {
        let url = try writeSession("simple.jsonl", id: "older", date: now)
        let lines = try String(contentsOf: url, encoding: .utf8)
        let head = String(lines.prefix(while: { $0 != "\n" })) + "\n"
        try head.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: url.path)
        let r = reader
        XCTAssertTrue(r.snapshot(at: now).agents.isEmpty)
        let partial = lines.replacingOccurrences(of: ",\"turn_id\":\"work\"", with: "")
        try partial.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: url.path)
        let active = r.snapshot(at: now, rediscover: true)
        XCTAssertEqual(active.running, 1)
        XCTAssertEqual(active.active.first?.began, now)
    }
}
