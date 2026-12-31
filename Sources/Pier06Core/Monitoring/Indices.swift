import Foundation
import SQLite3

struct IndexedAgent {
    var agent: Agent
    var monitorOnly = false
    var log: URL?
    var initialOffset: Int64 = 0
    var direct = false
    var serverFinished: Date?
}

extension Reader {
    private static func clean(_ value: String, limit: Int = 128) -> String {
        String(value.prefix(limit)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    private static func date(_ seconds: String) -> Date? {
        guard let time = Double(seconds), time > 0, time < 253_402_300_799 else { return nil }
        return Date(timeIntervalSince1970: time)
    }

    func readCodex(_ now: Date, _ stateFile: URL, _ historyFile: URL, rediscover: Bool) throws -> [IndexedAgent] {
        let state = try ReadStore(stateFile)
        let history = try ReadStore(historyFile, reuseQueries: true)
        let columns = state.columns("threads")
        let times = history.columns("thread_turns")
        let items = history.columns("thread_items")
        let hasJSON = items.contains("item_json")
        func field(_ key: String) -> String { columns.contains(key) ? "t." + key : "NULL" }
        let sql = """
            SELECT t.id, t.cwd, t.agent_nickname, t.agent_role, t.updated_at, e.parent_thread_id,
                   t.thread_source, \(field("title")), \(field("model")), \(field("rollout_path")),
                   t.archived, \(field("name")), \(field("updated_at_ms"))
            FROM threads t LEFT JOIN thread_spawn_edges e ON e.child_thread_id = t.id
            WHERE coalesce(t.source,'') NOT LIKE '%"guardian"%' AND coalesce(t.thread_source,'') <> 'guardian_review'
            """
        let cutoff = Int(now.sessionHistoryStart.timeIntervalSince1970)
        let day = Calendar.current.startOfDay(for: now)
        let start = Int(day.timeIntervalSince1970)
        var rows = try state.query(
            sql + " AND t.updated_at >= CAST(? AS INTEGER) ORDER BY t.updated_at DESC", [String(cutoff)])
        if keepRecent {
            rows += try state.query(
                sql + """
                     AND t.updated_at < CAST(? AS INTEGER) AND +t.archived = 0 AND e.parent_thread_id IS NULL
                     AND coalesce(t.thread_source,'') <> 'subagent' ORDER BY t.updated_at DESC LIMIT 12
                    """, [String(cutoff)])
        }
        // 已等待确认的会话不能仅因跨过 24 小时就退场。只在发现周期刷新未结束的回合列表。
        let recentIDs = Set(rows.map { $0[0] })
        if rediscover {
            openThreads = try history.query(
                """
                SELECT DISTINCT thread_id FROM thread_turns
                WHERE completed_at IS NULL AND status IN
                ('waitingOnApproval','waitingOnUserInput','waitingForApproval','waitingForUserInput','inProgress','running','started')
                """
            ).compactMap(\.first)
        }
        let missing = openThreads.filter { !recentIDs.contains($0) }
        for offset in stride(from: 0, to: missing.count, by: 250) {
            let ids = Array(missing.dropFirst(offset).prefix(250))
            let slots = Array(repeating: "?", count: ids.count).joined(separator: ",")
            rows += try state.query(sql + " AND t.archived = 0 AND t.id IN (\(slots))", ids)
        }
        var result: [IndexedAgent] = []
        var found = Set<String>()
        var seeded = 0
        for thread in rows {
            let id = thread[0]
            guard !id.isEmpty && found.insert(id).inserted else { continue }
            let stamp = Double(thread[12]).map { $0 / 1000 } ?? Double(thread[4]) ?? 0
            let archived = thread[10] == "1"
            let requiresStats = stamp >= Double(start) || (!archived && seeded < 3)
            guard !archived || requiresStats else { continue }
            // 归档后回合索引可能已清空。统计只依赖状态库指向的日志，无需恢复角色。
            let turn = archived ? nil : try history.query(
                """
                SELECT turn_id, status, started_at, completed_at FROM thread_turns
                WHERE thread_id = ? ORDER BY rollout_ordinal DESC LIMIT 1
                """, [id]
            ).first
            guard archived || turn != nil else { continue }
            let turnID = turn?[0] ?? ""
            let began = turn.flatMap { Self.date($0[2]) }
            let end = turn.flatMap { Self.date($0[3]) }
            var phase = turn.map { Self.codexPhase($0[1]) } ?? .idle
            var action = ""
            var updated = end ?? began ?? Date(timeIntervalSince1970: stamp)
            var waited = 0.0
            var waitingSince: Date?
            var serverFinished: Date?
            if phase.active {
                let activity =
                    hasJSON
                    ? """
                    CASE WHEN item_type IN ('dynamicToolCall','mcpToolCall','commandExecution')
                        AND (completed_at_ms IS NULL OR completed_at_ms >= CAST(? AS INTEGER))
                        AND length(item_json)<131072 AND json_valid(item_json) THEN
                        CASE WHEN item_type = 'commandExecution' THEN
                            coalesce(json_extract(item_json,'$.commandActions[0].command'),json_extract(item_json,'$.command'))
                        ELSE lower(substr(json_extract(item_json,'$.tool'),1,100)) END
                    END
                    """ : "NULL"
                let cutoff = Int64((now.timeIntervalSince1970 - ServerActivity.visitDuration) * 1000)
                let params = (hasJSON ? [String(cutoff)] : []) + [id, turnID]
                try history.scan(
                    """
                    SELECT item_type,created_at_ms,completed_at_ms,\(activity) FROM thread_items
                    WHERE thread_id=? AND turn_id=? ORDER BY rollout_ordinal DESC LIMIT 1
                    """, params
                ) { row in
                    let type = sqlite3_column_text(row, 0).map { String(cString: $0) } ?? ""
                    let finished = sqlite3_column_double(row, 2)
                    let open = sqlite3_column_type(row, 2) == SQLITE_NULL
                    let event = max(sqlite3_column_double(row, 1), finished) / 1000
                    updated = max(updated, Date(timeIntervalSince1970: event))
                    action = Self.actionLabel(type)
                    let tool = type == "commandExecution" ? "" : sqlite3_column_text(row, 3).map { String(cString: $0) } ?? ""
                    if open
                        && ([
                            "requestUserInput", "approvalRequest", "commandExecutionApproval", "fileChangeApproval",
                        ].contains(type)
                            || ["request_user_input", "request_approval"].contains(tool))
                    {
                        phase = .waiting
                        if event > 0 { waitingSince = Date(timeIntervalSince1970: event) }
                    } else if phase == .busy {
                        let task = type == "commandExecution"
                            ? ReadStore.blob(row, 3, ServerActivity.executable) ?? nil : ServerActivity.tool(tool)
                        if let task {
                            if open { action = task.rawValue }
                            else { serverFinished = Date(timeIntervalSince1970: finished / 1000) }
                        }
                    }
                }
                updated = max(updated, Date(timeIntervalSince1970: stamp))
            }
            guard recentIDs.contains(id) || phase == .waiting else { continue }
            if !archived && (phase.active || (began ?? updated) >= day) {
                // 完成过的授权请求，其等待时间可以从当前回合的事件重新计算。
                let wait = try? history.query(
                    """
                    SELECT sum(max(0, completed_at_ms-created_at_ms)) FROM thread_items
                    WHERE thread_id=? AND turn_id=? AND item_type IN
                    ('requestUserInput','approvalRequest','commandExecutionApproval','fileChangeApproval')
                    AND completed_at_ms IS NOT NULL
                    """, [id, turnID]
                ).first?.first
                waited = (wait.flatMap(Double.init) ?? 0) / 1000
            }
            let isSubagent = thread[6] == "subagent" || !thread[5].isEmpty
            let name = thread[2].isEmpty && isSubagent ? thread[3] : thread[2]
            let a = Agent(
                key: id, source: .codex, workspace: thread[1], name: Self.clean(name),
                parent: isSubagent && thread[5].isEmpty ? "?" : (thread[5].isEmpty ? nil : thread[5]),
                phase: phase, action: action, updated: updated, model: Self.clean(thread[8], limit: 80),
                title: Self.clean(thread[11].isEmpty ? thread[7] : thread[11]), began: began, ended: end,
                waitSeconds: waited, waitingSince: waitingSince, turn: turnID)
            var entry = IndexedAgent(agent: a, monitorOnly: archived)
            entry.serverFinished = serverFinished
            if (requiresStats || phase.active) && !thread[9].isEmpty {
                let file = URL(fileURLWithPath: thread[9]).standardizedFileURL
                let root = codex.standardizedFileURL.path + "/"
                guard file.path.hasPrefix(root), TranscriptNames.codexSession.matches(file.lastPathComponent),
                    file.resolvingSymlinksInPath().path.hasPrefix(codex.resolvingSymlinksInPath().path + "/")
                else {
                    result.append(entry)
                    continue
                }
                entry.log = file
                if let previous = codexOffsets[id], previous.day == day, previous.file == file {
                    entry.initialOffset = previous.start
                } else {
                    // 避免冷启动扫描几 GB 的历史图片。索引的起点包括跨过本地午夜的那一轮。
                    var offset: Int64 = 0
                    if file.pathExtension == "jsonl" && times.contains("rollout_byte_offset") {
                        if stamp >= Double(start) || (FileStat(file.path)?.modifiedMs ?? 0) >= Int64(start) * 1000 {
                            let first = try? history.query(
                                """
                                SELECT rollout_byte_offset FROM thread_turns
                                WHERE thread_id=? AND (started_at>=CAST(? AS INTEGER) OR completed_at>=CAST(? AS INTEGER)
                                OR (completed_at IS NULL AND status IN ('inProgress','running')))
                                ORDER BY rollout_ordinal LIMIT 1
                                """, [id, String(start), String(start)]
                            ).first?.first
                            offset = first.flatMap(Int64.init) ?? 0
                        } else {
                            offset = max(0, (FileStat(file.path)?.size ?? 0) - (1 << 20))
                        }
                    }
                    entry.initialOffset = max(0, offset)
                    codexOffsets[id] = (day, file, entry.initialOffset)
                }
                seeded += 1
            }
            result.append(entry)
        }
        try state.checkSnapshot()
        try history.checkSnapshot()
        return result
    }

    func readAntigravity(_ source: Source, _ url: URL, now: Date) throws -> [IndexedAgent] {
        let db = try ReadStore(url)
        let columns = db.columns("conversation_summaries")
        let title = columns.contains("title") ? "title" : "NULL"
        let began = columns.contains("last_user_input_time") ? "strftime('%s',last_user_input_time)" : "NULL"
        let rows = try db.query(
            """
            SELECT conversation_id,status,strftime('%s',last_modified_time),workspace_uris,agent_name,
                   parent_conversation_id,nesting_depth,not_fully_idle,killed,\(title),\(began)
            FROM conversation_summaries
            ORDER BY last_modified_time DESC
            """)
        try db.checkSnapshot()
        let cutoff = now.sessionHistoryStart
        var retained = 0
        return rows.compactMap { row in
            guard let date = Self.date(row[2]), !row[0].isEmpty else { return nil }
            let phase = Self.antigravityPhase(row[1], unfinished: row[7] == "1", killed: row[8] == "1")
            let uris = try? JSONDecoder().decode([String].self, from: Data(row[3].utf8))
            let child = !row[5].isEmpty || (Int(row[6]) ?? 0) > 0
            if date < cutoff && phase != .waiting {
                guard keepRecent && !child && retained < 6 else { return nil }
            }
            if !child { retained += 1 }
            let start = Self.date(row[10])
            let a = Agent(
                key: row[0], source: source, workspace: uris?.first, name: Self.clean(row[4]),
                parent: child ? (row[5].isEmpty ? "?" : row[5]) : nil, phase: phase,
                updated: date, title: Self.clean(row[9]), began: start, ended: phase.active ? nil : date,
                turn: row[10])
            var entry = IndexedAgent(agent: a)
            if !row[0].contains("/") && !row[0].contains("\\") {
                entry.log = url.deletingLastPathComponent().appendingPathComponent("conversations/\(row[0]).db")
            }
            return entry
        }
    }

    static func codexPhase(_ status: String) -> Phase {
        switch status {
        case "inProgress", "running", "started": return .busy
        case "waitingOnApproval", "waitingOnUserInput", "waitingForApproval", "waitingForUserInput": return .waiting
        case "completed": return .done
        case "failed": return .failed
        case "interrupted", "cancelled", "canceled": return .stopped
        default: return .unknown
        }
    }

    static func antigravityPhase(_ status: String, unfinished: Bool, killed: Bool) -> Phase {
        if killed { return .stopped }
        switch status.uppercased().replacingOccurrences(of: "CASCADE_RUN_STATUS_", with: "") {
        case "RUNNING", "WORKING", "IN_PROGRESS": return .busy
        case "WAITING_FOR_USER", "WAITING_FOR_USER_INPUT", "WAITING_FOR_APPROVAL",
            "NEEDS_INPUT", "WAITING_FOR_USER_CONFIRMATION", "BLOCKED":
            return .waiting
        case "IDLE": return unfinished ? .unknown : .idle
        case "COMPLETED", "DONE": return .done
        case "ERROR", "FAILED": return .failed
        case "CANCELLED", "CANCELED", "INTERRUPTED": return .stopped
        default: return .unknown
        }
    }

    static func actionLabel(_ type: String) -> String {
        switch type {
        case "commandExecution": return "执行命令"
        case "fileChange": return "编辑文件"
        case "webSearch": return "搜索资料"
        case "mcpToolCall", "dynamicToolCall": return "调用工具"
        case "imageView": return "查看图片"
        case "imageGeneration": return "生成图片"
        case "collabAgentToolCall", "subAgentActivity": return "协作"
        case "agentMessage": return "回复消息"
        case "sleep": return "等待定时唤醒"
        case "contextCompaction": return "整理上下文"
        case "reasoning": return "思考"
        default: return ""
        }
    }
}
