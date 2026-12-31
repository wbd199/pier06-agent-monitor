// Adapted to Pier 06's read-only SQLite snapshots from Agent Speed v1.13.2, METRICS 4.5, 4.10 and 4.24.
import Foundation
import SQLite3

final class ClientDatabase {
    let file: URL
    let source: Source
    private var seen: DatabaseStamp?
    private var readings = [Reading]()
    private var excluded = Set<String>()
    private(set) var sessionIDs = Set<String>()
    private var day = Date.distantPast
    private var sessions = [String: ClientSession]()
    private(set) var feed = Feed.missing
    private(set) var agents = [Agent]()
    private(set) var generating = [String: Double]()

    init(file: URL, source: Source) {
        self.file = file
        self.source = source
    }

    func refresh(now: Date, meter: Meter, excluding: Set<String> = []) {
        let stamp = DatabaseStamp(file)
        let start = Calendar.current.startOfDay(for: now)
        guard stamp != seen || day != start || feed == .unavailable || excluded != excluding else { return }
        excluded = excluding
        sessionIDs.removeAll()
        defer { readings = []; sessions = [:] }
        day = start
        seen = stamp
        sessions.removeAll(keepingCapacity: true)
        agents.removeAll(keepingCapacity: true)
        generating.removeAll(keepingCapacity: true)
        guard stamp.main != nil else { feed = .missing; return }
        let since = String(Int64(now.sessionHistoryStart.timeIntervalSince1970 * 1000))
        do {
            let db = try ReadStore(file)
            switch source {
            case .openCode: try openCode(db, since)
            case .zcode: try zcode(db, since)
            case .minimax: try miniMax(db, since)
            default: throw StoreError.schema
            }
            try db.checkSnapshot()
            // Don't commit a partial transaction when the schema or the file changes underneath us.
            for reading in readings { meter.observe(reading, owner: file) }
            feed = .ready
            for state in sessions.values {
                let a = state.agent
                guard a.updated != .distantPast, a.updated <= now.addingTimeInterval(5) else { continue }
                agents.append(a)
                if a.phase == .busy, let t = state.start { generating[a.id] = t }
            }
        } catch {
            sessionIDs.removeAll()
            feed = (error as? StoreError)?.feed ?? .unavailable
        }
    }

    private func session(_ key: String, _ cwd: String, _ parent: String) -> ClientSession {
        if let prior = sessions[key] { return prior }
        let next = ClientSession(url: file, source: source, key: key, workspace: cwd,
                                 parent: parent.isEmpty ? nil : parent)
        sessions[key] = next
        return next
    }

    private func seconds(_ value: String) -> Double? {
        guard let ms = Double(value), ms.isFinite, ms > 0, ms < 253402300800000 else { return nil }
        return ms / 1000
    }

    private func token(_ field: String) -> Int? { TokenCount.optional(Int64(field)) }

    private func openCode(_ db: ReadStore, _ since: String) throws {
        let sql = """
            SELECT s.id,s.directory,s.parent_id,s.time_created,m.id,m.time_updated,
                   m.type, json_extract(m.data,'$.time.created'),
                   json_extract(m.data,'$.time.streamed'), json_extract(m.data,'$.time.completed'),
                   json_extract(m.data,'$.model.id'), json_extract(m.data,'$.finish'),
                   json_extract(m.data,'$.tokens.output'), json_extract(m.data,'$.tokens.reasoning'),
                   json_extract(m.data,'$.tokens.input'), json_extract(m.data,'$.tokens.cache.read'),
                   json_extract(m.data,'$.tokens.cache.write')
            FROM session_v2 s JOIN session_message m ON s.id=m.session_id
            WHERE m.time_updated>=CAST(? AS INTEGER) AND json_valid(m.data)
            ORDER BY s.id,m.seq
            """
        for row in try db.query(sql, [since]) {
            guard let t = seconds(row[5]) else { continue }
            let state = session(row[0], row[1], row[2])
            let begin = seconds(row[7])
            state.stamp(t)
            if row[6] == "assistant", let born = seconds(row[3]), let begin, begin < born - 2 { continue }
            switch row[6] {
            case "idle": state.finish(t)
            case "assistant", "compaction":
                let compact = row[6] == "compaction"
                if !compact { state.model(row[10]) }
                guard let end = compact ? (seconds(row[9]) ?? t) : seconds(row[8]) else {
                    state.begin(begin ?? t); continue
                }
                let output = token(row[12]), reasoning = token(row[13])
                let tokens = TokenUsage.separate(
                    input: token(row[14]), read: token(row[15]), write: token(row[16]),
                    output: output == nil && reasoning == nil ? nil : TokenCount.sum(output ?? 0, reasoning ?? 0),
                    reasoning: reasoning)
                readings.append(state.reading(row[4], tokens, from: begin, at: end,
                                              model: compact ? row[10] : nil))
                if !compact {
                    if row[11] == "tool-calls" { state.begin(t, tool: true) }
                    else { state.finish(t) }
                }
            default: break
            }
        }
    }

    private func zcode(_ db: ReadStore, _ since: String) throws {
        // Earlier schemas may have only the output column. Never synthesize missing counts.
        let columns = Set(try db.query("PRAGMA table_info(model_usage)").map { $0[1] })
        let fields = ["input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens", "reasoning_tokens"]
            .map { columns.contains($0) ? "u." + $0 : "NULL" }.joined(separator: ",")
        let calls = """
            SELECT s.id,s.directory,s.parent_id,u.id,u.model_id,u.status,u.started_at,u.completed_at,u.output_tokens,\(fields)
            FROM session s JOIN model_usage u ON s.id=u.session_id
            WHERE coalesce(u.completed_at,u.started_at)>=CAST(? AS INTEGER) OR u.status='running'
            ORDER BY u.started_at,u.id
            """
        for row in try db.query(calls, [since]) {
            let state = session(row[0], row[1], row[2])
            state.model(row[4])
            let start = seconds(row[6])
            if let start { state.begin(start) }
            if row[5] != "running", let end = seconds(row[7]) {
                let usage = TokenUsage(input: token(row[9]), cachedInput: token(row[10]), cacheWriteInput: token(row[11]),
                                       output: token(row[8]), reasoning: token(row[12]))
                readings.append(state.reading(row[3], usage, from: start, at: end))
                state.finish(end, ["failed","error"].contains(row[5]) ? .failed : .done)
            }
        }
        let latest = """
            SELECT s.id,s.directory,s.parent_id,m.time_created,m.time_updated,
                   json_extract(m.data,'$.role'),json_extract(m.data,'$.time.completed'),
                   json_type(m.data,'$.error'),m.id
            FROM session s JOIN message m ON m.id=(SELECT id FROM message WHERE session_id=s.id
                                              ORDER BY time_created DESC,id DESC LIMIT 1)
            WHERE m.time_updated>=CAST(? AS INTEGER) AND json_valid(m.data)
            """
        for row in (try? db.query(latest, [since])) ?? [] {
            guard let t = seconds(row[4]) else { continue }
            let state = session(row[0], row[1], row[2])
            guard state.agent.updated.timeIntervalSince1970 < t else { continue }
            let tool = try? db.query("""
                SELECT 1 FROM part WHERE message_id=? AND json_valid(data) AND json_extract(data,'$.type')='tool'
                AND json_extract(data,'$.state.status') IN ('pending','running') LIMIT 1
                """, [row[8]])
            if tool?.isEmpty == false { state.begin(t, tool: true) }
            else if !row[7].isEmpty && row[7] != "null" { state.finish(t, .failed) }
            else if row[5] == "user" || row[6].isEmpty { state.begin(seconds(row[3]) ?? t) }
            else { state.finish(t) }
        }
    }

    private func miniMax(_ db: ReadStore, _ since: String) throws {
        func modelID(_ raw: String) -> String {
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let slash = value.firstIndex(of: "/"), slash != value.startIndex, slash != value.index(before: value.endIndex)
                else { return value }
            return String(value[value.index(after: slash)...])
        }
        // The same session may be present in a second profile. Give its first database ownership.
        let info = try db.query("""
            SELECT session_id,workspace_dir,parent_session_id,
                CASE WHEN json_valid(extra_data_json) THEN json_extract(extra_data_json,'$.effectiveModel') END
            FROM local_runtime_sessions
            """)
        var roots = [String: [String]]()
        for row in info where !excluded.contains(row[0]) { roots[row[0]] = row }
        func resolve(_ id: String) -> ClientSession? {
            if let existing = sessions[id] { return existing }
            guard let row = roots[id] else { return nil }
            let agent = session(id, row[1], row[2])
            agent.model(modelID(row[3]))
            return agent
        }

        // A turn may use multiple models. Match on all counts in write order, not just the turn id.
        struct Call: Hashable {
            let session: String
            let turn: String
            let counts: MinimaxMessage.Counts
        }
        var first = [[String]: String]()
        var calls = [Call: ArraySlice<(model: String, time: Double)>]()
        let tokens = try db.query("""
            SELECT session_id,turn_id,model,ts,input_tokens,output_tokens,cache_read_tokens,cache_write_tokens
            FROM local_runtime_token_usage WHERE ts>=CAST(? AS INTEGER) ORDER BY id
            """, [since])
        for row in tokens where roots[row[0]] != nil {
            guard let time = seconds(row[3]) else { continue }
            let counts = MinimaxMessage.Counts(input: token(row[4]) ?? 0, output: token(row[5]) ?? 0,
                                               cacheRead: token(row[6]) ?? 0, cacheWrite: token(row[7]) ?? 0)
            let call = Call(session: row[0], turn: row[1], counts: counts)
            let model = modelID(row[2])
            if first[[row[0], row[1]]] == nil { first[[row[0], row[1]]] = model }
            calls[call, default: []].append((model, time))
        }
        // The native index begins with session_id. Find the original row once per message
        // instead of running a correlated lookup across every earlier row for every step.
        let sql = """
            WITH owner AS (SELECT msg_id,min(id) AS original FROM local_runtime_message_rows GROUP BY msg_id)
            SELECT m.session_id,m.msg_id,m.turn_id,m.role,m.created_at_ms,m.data_json,m.id<>owner.original
            FROM local_runtime_message_rows m LEFT JOIN owner ON owner.msg_id=m.msg_id
            WHERE m.created_at_ms>=CAST(? AS INTEGER) ORDER BY m.id
            """
        var lastPhase = [String: Double]()
        try db.scan(sql, [since]) { stmt in
            func text(_ i: Int32) -> String { sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? "" }
            let id = text(0), msg = text(1), turn = text(2), role = text(3)
            guard let state = resolve(id), let time = seconds(text(4)) else { return }
            state.stamp(time)
            guard sqlite3_column_int(stmt, 6) == 0, !msg.isEmpty, let ptr = sqlite3_column_text(stmt, 5) else { return }
            // Scan borrowed bytes in place. No message text or tool arguments are retained.
            let count = Int(sqlite3_column_bytes(stmt, 5))
            guard count <= 32 << 20 else { return }
            let bytes = UnsafeRawBufferPointer(start: ptr, count: count)
            guard let message = MinimaxMessage.parse(bytes, role: role) else { return }
            switch message.kind(role: role) {
            case .user:
                guard time >= (lastPhase[id] ?? 0) else { return }
                lastPhase[id] = time
                state.model(first[[id, turn]])
                state.begin(time, newTurn: true)
                return
            case .step:
                let c = message.counts
                let call = Call(session: id, turn: turn, counts: c)
                let match = turn.isEmpty ? nil : calls[call]?.popFirst()
                let usage = TokenUsage.separate(input: c.input, read: c.cacheRead, write: c.cacheWrite, output: c.output)
                if usage.total > 0 {
                    let model = match?.model ?? ""
                    let selected = model.isEmpty ? first[[id, turn]] : model
                    let duration = Double(message.requestMs ?? 0) / 1000
                    let start = match?.time
                    let end = message.hasToolCalls && duration > 0 ? start.map { $0 + duration } ?? time : time
                    let from = duration > 0 ? end - duration : (!message.hasToolCalls && (start ?? .infinity) <= time ? start : nil)
                    readings.append(state.reading(msg, usage, from: from, at: end, model: selected))
                    if time >= (lastPhase[id] ?? 0) { state.model(selected) }
                }
                if time >= (lastPhase[id] ?? 0) {
                    lastPhase[id] = time
                    if message.hasToolCalls { state.begin(time) } else { state.finish(time) }
                }
            case .review: break
            case .pending, .other: return
            }
            for advisor in message.advisors {
                let from = advisor.durationMs.map { time - Double($0) / 1000 }
                readings.append(state.reading(msg + "#" + advisor.id, advisor.usage, from: from,
                                              at: time, model: advisor.model ?? ""))
            }
        }
        // A pending assistant row is updated in place. Unmatched token rows indicate tool work,
        // but don't contribute to the daily total until a settled step arrives.
        var pending = [String: (model: String, time: Double)]()
        for (call, values) in calls {
            if let last = values.last, last.time > (pending[call.session]?.time ?? 0) { pending[call.session] = last }
        }
        for (id, last) in pending {
            guard let s = resolve(id), last.time >= (lastPhase[id] ?? 0) else { continue }
            lastPhase[id] = last.time
            s.model(last.model)
            s.begin(last.time, tool: true)
        }
        let columns = db.columns("local_runtime_turn_ingress")
        if columns.contains("completed_at_ms") || columns.contains("updated_at_ms") {
            let done = columns.contains("completed_at_ms") ? "completed_at_ms" : "updated_at_ms"
            for row in try db.query("""
                SELECT session_id,status,\(done) FROM local_runtime_turn_ingress
                WHERE \(done)>=CAST(? AS INTEGER) AND status IN ('completed','failed','aborted') ORDER BY \(done)
                """, [since]) {
                guard let s = sessions[row[0]], let t = seconds(row[2]), t >= (lastPhase[row[0]] ?? 0) else { continue }
                s.finish(t, row[1] == "failed" ? .failed : (row[1] == "aborted" ? .stopped : .done))
            }
        }
        sessionIDs = Set(roots.keys)
    }
}
