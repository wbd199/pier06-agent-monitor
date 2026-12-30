import Foundation
import SQLite3

/// Antigravity 把输出统计放在每个会话的 steps.metadata 内。只取当前行的元数据，
/// 不查询 step_payload、权限内容或工作区文件。仅对当前工具识别动作类别。
struct AntigravitySession {
    let file: URL
    private var stamp: DatabaseStamp?
    private var lastRead = Date.distantPast
    private var high: Int64 = -1
    private var last: AntigravityStepRow?
    private var serverTask: ServerActivity?
    private(set) var serverFinished: Date?
    private var open: Set<Int64> = []
    private var trajectory: AntigravityTrajectory?
    private var stepModels: [Int64: String] = [:]
    private var executors: [Int64: AntigravityExecutor] = [:]
    private var lastGenerated: Int64 = -1
    private var executorModel: String?
    private var generatedModel: String?
    private var started: TimeInterval?
    private(set) var updated: TimeInterval = 0
    private var terminated = false
    private(set) var available = false

    init(_ file: URL) { self.file = file }

    var generating: TimeInterval? {
        guard !terminated, let last, case .line(let info) = last.metadata else { return nil }
        let time: Int64?
        if last.stepType == AntigravityStep.plannerResponse {
            time = AntigravityStep.isOpen(last.status) ? info.createdMs : nil
        } else if last.stepType == AntigravityStep.userInput {
            time = AntigravityStep.failedStatuses.contains(last.status) ? nil : info.createdMs
        } else {
            time = last.status == AntigravityStep.done ? info.completedMs ?? info.createdMs : nil
        }
        return time.map { Double($0) / 1000 }
    }

    var action: String {
        guard let step = last, AntigravityStep.isOpen(step.status) else { return "" }
        if let serverTask { return serverTask.rawValue }
        switch step.stepType {
        case 8: return "查看文件"
        case 14, 15: return "生成回复"
        case 21, 112: return "执行命令"
        case 127: return "协作"
        default: return "调用工具"
        }
    }

    func applying(to agent: Agent, now: Date, direct: Bool = false) -> Agent {
        var a = agent
        if a.workspaceID == nil, let path = trajectory?.cwdPath { a.setWorkspace(path) }
        if a.project.isEmpty { a.project = trajectory?.project ?? "" }
        if a.parent == nil && trajectory?.isSubagent == true {
            a.parent = trajectory?.parentConversationId.map(Agent.conversationID) ?? "?"
        }
        if let model = generatedModel ?? executorModel { a.model = model }
        if let started, a.began == nil || started >= (a.began?.timeIntervalSince1970 ?? 0) - 3 {
            a.began = Date(timeIntervalSince1970: started)
        }
        guard updated > 0, let last else { return a }
        let time = Date(timeIntervalSince1970: updated)
        guard time <= now.addingTimeInterval(5) else { return a }
        if time > a.updated {
            a.updated = time
            if !a.phase.active { a.ended = time }
        }
        if direct {
            if let started { a.turn = String(Int64(started)) }
            let active = !terminated && (AntigravityStep.isOpen(last.status) || generating != nil)
            switch last.status {
            case 7: a.phase = .failed
            case 6, 12: a.phase = .stopped
            default: a.phase = active ? .busy : .idle
            }
            a.ended = active ? nil : time
        } else if time > agent.updated, a.phase != .waiting {
            if terminated && a.phase == .busy {
                a.phase = .idle
                a.ended = time
            } else if !terminated && AntigravityStep.isOpen(last.status)
                && (a.phase == .idle || a.phase == .unknown) {
                a.phase = .busy
                a.ended = nil
            }
        }
        if a.phase == .busy { a.action = action }
        return a
    }

    mutating func read(agent: Agent, now: Date, meter: Meter) throws {
        guard abs(now.timeIntervalSince(lastRead)) >= 0.48 else { return }
        let next = DatabaseStamp(file)
        guard next.main != nil else {
            available = false
            return
        }
        guard stamp != next || !available else { return }
        if next.main?.identity != stamp?.main?.identity || (next.main?.size ?? 0) < (stamp?.main?.size ?? 0) {
            self = AntigravitySession(file)
        }
        lastRead = now
        available = false
        let db = try ReadStore(file)
        if trajectory == nil {
            try? db.scan("SELECT data FROM trajectory_metadata_blob WHERE length(data)<=1048576 LIMIT 1") { stmt in
                if case .line(let meta) = ReadStore.blob(stmt, 0, AntigravityBlobs.trajectory) {
                    trajectory = meta
                }
            }
        }
        let lastExecutor = executors.keys.max() ?? -1
        try? db.scan("SELECT idx,data FROM executor_metadata WHERE length(data)<=1048576 AND idx >= \(lastExecutor) ORDER BY idx") {
            stmt in
            if case .line(let executor) = ReadStore.blob(stmt, 1, AntigravityBlobs.executor) {
                executors[sqlite3_column_int64(stmt, 0)] = executor
                executorModel = executor.model
            }
        }
        let query = "SELECT idx,rowid FROM gen_metadata WHERE idx > \(lastGenerated) ORDER BY idx,rowid"
        for row in (try? db.query(query)) ?? [] {
            guard let idx = Int64(row[0]), let rowID = Int64(row[1]) else { continue }
            if let generation = db.generation(row: rowID), let model = generation.model {
                generatedModel = model
                for step in generation.stepIndices {
                    if let n = Int64(exactly: step), stepModels[n] == nil { stepModels[n] = model }
                }
                lastGenerated = idx
            }
        }
        var updatedRows: [AntigravityStepRow] = []
        var latestTask: ServerActivity?
        var latestIndex: Int64 = -1
        let recent = Int64((now.timeIntervalSince1970 - ServerActivity.visitDuration) * 1000)
        func decode(_ stmt: OpaquePointer) {
            let idx = sqlite3_column_int64(stmt, 0), type = sqlite3_column_int64(stmt, 1)
            let status = sqlite3_column_int64(stmt, 2)
            let metadata = ReadStore.blob(stmt, 3, AntigravityBlobs.stepMetadata)
            updatedRows.append(AntigravityStepRow(idx: idx, stepType: type, status: status, metadata: metadata))
            guard idx >= high, case .line(let meta) = metadata,
                  AntigravityStep.isOpen(status) || (meta.completedMs ?? 0) >= recent else { return }
            latestIndex = idx
            latestTask = ReadStore.blob(stmt, 3) { ServerActivity.antigravity(type, metadata: $0) } ?? nil
        }
        let sql = "SELECT idx,step_type,status,CASE WHEN length(metadata)<=1048576 THEN metadata END FROM steps"
        // 有的版本会先写入终态，稍后再回填用量。只在文件改变时重查最后三步及其他未结束的步骤。
        let tail = max(-1, high - 3)
        let earlier = open.filter { $0 <= tail }
        if !earlier.isEmpty {
            let indices = earlier.map { String($0) }.joined(separator: ",")
            try db.scan(sql + " WHERE idx IN (\(indices)) ORDER BY idx", visit: decode)
        }
        try db.scan(sql + " WHERE idx > CAST(? AS INTEGER) ORDER BY idx", [String(tail)], visit: decode)
        try db.checkSnapshot()
        for step in updatedRows {
            high = max(high, step.idx)
            if AntigravityStep.isOpen(step.status) { open.insert(step.idx) } else { open.remove(step.idx) }
            guard case .line(let meta) = step.metadata else { continue }
            if let creation = trajectory?.createdMs, let created = meta.createdMs, created < creation - 2000 { continue }
            if step.idx >= (last?.idx ?? -1) {
                last = step
                serverTask = step.idx == latestIndex ? latestTask : nil
                serverFinished = serverTask != nil && step.status == AntigravityStep.done
                    ? meta.completedMs.map { Date(timeIntervalSince1970: Double($0) / 1000) } : nil
            }
            if let stamp = meta.timestamps.max() { updated = max(updated, Double(stamp) / 1000) }
            if step.stepType == AntigravityStep.userInput, let created = meta.createdMs {
                started = max(started ?? 0, Double(created) / 1000)
            }
            guard step.stepType == AntigravityStep.plannerResponse, !AntigravityStep.isOpen(step.status),
                let usage = meta.usage, usage.hasTokens,
                let end = meta.finishedGeneratingMs ?? meta.lastCompletedChunkMs ?? meta.completedMs
                    ?? meta.timestamps.max()
            else { continue }
            let key = usage.key ?? "\(agent.key)/\(step.idx)"
            // 没有结束信号时保留用量，不将创建时间当作结束时间参与测速。
            let measured = meta.finishedGeneratingMs ?? meta.lastCompletedChunkMs ?? meta.completedMs
            let start = measured == nil || AntigravityStep.failedStatuses.contains(step.status) ? nil : meta.createdMs
            let model = stepModels[step.idx] ?? executor(covering: step.idx)?.model ?? generatedModel ?? agent.model
            meter.observe(
                Reading(
                    key: "A/" + key, member: agent.id, platform: .antigravity, model: model,
                    usage: usage.tokens, start: start.map { Double($0) / 1000 }, end: Double(end) / 1000), owner: file)
        }
        terminated = executors.values.contains { $0.terminationReason != 0 && $0.lastStepIdx >= high }
        stamp = next
        available = true
    }

    // Agent Speed AntigravityParser.executor(coveringStep:)，优先覆盖这一步且结束最早的执行记录。
    private func executor(covering step: Int64) -> AntigravityExecutor? {
        executors.filter { $0.value.lastStepIdx >= step }.min {
            ($0.value.lastStepIdx, $0.key) < ($1.value.lastStepIdx, $1.key)
        }?.value
    }
}
