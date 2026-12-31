import Foundation

extension Date {
    /// Discovery covers the last 24 hours and the entire local day, even after a DST fall-back.
    var sessionHistoryStart: Date {
        min(addingTimeInterval(-86400), Calendar.current.startOfDay(for: self))
    }
}

/// Serial use, owned by Monitor. The UI receives immutable value snapshots only.
public final class Reader {
    public let plan: ConnectionPlan
    let home: URL
    private var other: LocalClients
    let codex: URL
    let gemini: URL
    let keepRecent: Bool
    private var files: [Source: [URL]]
    private var feeds: [Source: Feed] = [:]
    private var stamps: [Source: [DatabaseStamp]] = [:]
    private var catalogue: [Source: [IndexedAgent]] = [:]
    private var lastDiscovery = Date.distantPast
    private var lastDay: Date?
    private var meter = Meter()
    private var streams: [URL: Rollout] = [:]
    private var databases: [URL: AntigravitySession] = [:]
    private var waits: [String: Timing] = [:]
    private var previousPhases: [String: Phase] = [:]
    private var lastChecked: [URL: Date] = [:]
    private var completed: [String: Date] = [:]
    private var serverVisits: [String: (turn: String, last: Date)] = [:]
    var codexOffsets: [String: (day: Date, file: URL, start: Int64)] = [:]
    var openThreads: [String] = []
    let telemetry: Bool
    private let discovery: SessionFiles
    var roots: [String] { telemetry ? (discovery.roots + other.roots).sorted() : [] }
    var fastPaths = Set<String>()
    private(set) var hasPending = false
    var watched: Set<String> {
        var urls = Set(files.values.flatMap { $0 }.map(\.path))
        for value in urls { urls.insert(value + "-wal") }
        return urls.union(fastPaths)
    }

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser, codexHome: URL? = nil,
        keepRecent: Bool = false, telemetry: Bool = true, plan: ConnectionPlan = ConnectionPlan()
    ) {
        self.plan = plan
        self.home = home
        meter.plan = plan
        other = LocalClients(home: home, plan: plan)
        self.keepRecent = keepRecent
        self.telemetry = telemetry
        codex = (codexHome ?? plan.root(.codex, home: home)).standardizedFileURL
        gemini = plan.root(.antigravity, home: home)
        discovery = SessionFiles(codex: codex, gemini: gemini, plan: plan)
        files = [.codex: [codex.appendingPathComponent("state_5.sqlite"),
                          codex.appendingPathComponent("thread_history_1.sqlite")]]
        if !plan.enabled.contains(.codex) { files.removeAll() }
        for source in plan.sources where source.platform == .antigravity {
            files[source] = [gemini.appendingPathComponent(source.store).appendingPathComponent("conversation_summaries.db")]
        }
    }

    private func refresh(_ source: Source, at now: Date, force: Bool) {
        guard let db = files[source] else { return }
        let current = db.map(DatabaseStamp.init)
        if !force && current == stamps[source] && feeds[source] != .unavailable { return }
        do {
            let indexed =
                try source == .codex
                ? readCodex(now, db[0], db[1], rediscover: force) : readAntigravity(source, db[0], now: now)
            catalogue[source] = discovery.supplement(indexed, source: source, state: db[0])
            feeds[source] = .ready
            stamps[source] = current
        } catch {
            let direct = discovery.supplement([], source: source, state: db[0])
            let keys = Set(direct.map { $0.agent.key })
            let old = catalogue[source, default: []].filter { !$0.direct && !keys.contains($0.agent.key) }
            catalogue[source] = old + direct
            feeds[source] = direct.isEmpty ? ((error as? StoreError)?.feed ?? .unavailable) : .direct
            // 单次读取失败时保留在场成员并标记为待核实，避免把读取失败判为任务完成。
            stamps[source] = current
        }
    }

    private struct Timing {
        var turn: String
        var sum: TimeInterval = 0
        var recorded: TimeInterval = 0
        var since: Date?
    }
    private func time(_ agent: inout Agent, at now: Date) {
        var t = waits[agent.id] ?? Timing(turn: agent.turn)
        if t.turn != agent.turn { t = Timing(turn: agent.turn) }
        if agent.phase == .waiting {
            t.since = agent.waitingSince ?? t.since ?? now
        } else if let start = t.since, !agent.uncertain {
            // 优先采用已落盘的等待结束时刻。发现状态变化的时间可能晚于实际恢复时间。
            if agent.waitSeconds > t.recorded {
                t.sum += agent.waitSeconds - t.recorded
            } else {
                t.sum += max(0, (agent.ended ?? now).timeIntervalSince(start))
            }
            t.since = nil
        }
        t.recorded = agent.waitSeconds
        t.sum = max(t.sum, agent.waitSeconds)
        agent.waitSeconds = t.sum
        agent.waitingSince = t.since
        waits[agent.id] = t
    }

    public func snapshot(at now: Date = Date(), changed: Set<String> = [], rediscover: Bool = false) -> Snapshot {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: now)
        let historyStart = now.sessionHistoryStart
        let sweep = rediscover || day != lastDay || abs(now.timeIntervalSince(lastDiscovery)) >= 10
        if day != lastDay {
            // At ordinary midnight keep tailing. If the old boundary is no longer local
            // midnight, rebuilding only the meter would lose records behind the cursors.
            if let previous = lastDay, day < previous || calendar.startOfDay(for: previous) != previous {
                streams.removeAll()
                databases.removeAll()
                other = LocalClients(home: home, plan: plan)
            }
            codexOffsets.removeAll()
            lastDay = day
        }
        if sweep {
            lastDiscovery = now
            if telemetry { discovery.scan(at: now) }
        }
        meter.advance(now: now)
        var agents: [Agent] = []
        var pending = Set<Platform>()
        var incomplete = Set<Platform>()
        var generating: [String: TimeInterval] = [:]
        var valid = Set<URL>()
        fastPaths.removeAll(keepingCapacity: true)
        hasPending = false
        for source in plan.sources where source.platform.storage == .indexed {
            refresh(source, at: now, force: sweep)
            guard let entries = catalogue[source] else { continue }
            for entry in entries {
                var a = entry.agent
                var serverFinished = entry.serverFinished
                let age = now.timeIntervalSince(a.updated)
                if feeds[source] != .ready && !entry.direct {
                    a.uncertain = a.phase.active
                    a.phase = .unknown
                    incomplete.insert(source.platform)
                } else if telemetry, let log = entry.log {
                    valid.insert(log)
                    // 回合索引可能长期停在旧记录，近期有日志写入的会话仍需每秒补查。
                    let lastWrite = streams[log]?.lastEvent ?? databases[log]?.updated ?? 0
                    let hot = a.phase.active || age < 120 || now.timeIntervalSince1970 - lastWrite < 120
                    if hot {
                        fastPaths.insert(log.path)
                        if source != .codex { fastPaths.insert(log.path + "-wal") }
                    }
                    let due =
                        sweep || changed.contains(log.path) || changed.contains(log.path + "-wal")
                        || (hot && now.timeIntervalSince(lastChecked[log] ?? .distantPast) >= 1)
                    if source == .codex {
                        let stream = streams[log] ?? Rollout(log, agent: a)
                        if due || !stream.available || stream.more {
                            do { try stream.read(from: entry.initialOffset, meter: meter) } catch {
                                incomplete.insert(.codex)
                            }
                            streams[log] = stream
                            lastChecked[log] = now
                        }
                        if !stream.available || stream.damaged { incomplete.insert(.codex) }
                        if stream.more {
                            pending.insert(.codex)
                            hasPending = true
                        }
                        if !stream.model.isEmpty { a.model = stream.model }
                        stream.reconcile(&a, at: now)
                        if a.turn != entry.agent.turn { serverFinished = nil }
                        if a.phase.active || now.timeIntervalSince1970 - stream.lastEvent < 120 {
                            fastPaths.insert(log.path)
                        }
                        if stream.lastEvent > a.updated.timeIntervalSince1970
                            && stream.lastEvent <= now.timeIntervalSince1970 + 3 && a.phase.active
                        {
                            a.updated = Date(timeIntervalSince1970: stream.lastEvent)
                        }
                        if let g = stream.generating, !stream.more, stream.available { generating[a.id] = g }
                    } else {
                        var db = databases[log] ?? AntigravitySession(log)
                        if due || databases[log] == nil {
                            do { try db.read(agent: a, now: now, meter: meter) } catch {
                                if entry.direct || a.updated >= day || a.phase.active { incomplete.insert(.antigravity) }
                            }
                            databases[log] = db
                            lastChecked[log] = now
                        }
                        if !db.available {
                            if entry.direct || a.updated >= day || a.phase.active { incomplete.insert(.antigravity) }
                        } else {
                            a = db.applying(to: a, now: now, direct: entry.direct)
                            serverFinished = db.serverFinished
                            if a.phase.active || now.timeIntervalSince(a.updated) < 120 {
                                fastPaths.insert(log.path)
                                fastPaths.insert(log.path + "-wal")
                            }
                            if let g = db.generating { generating[a.id] = g }
                        }
                    }
                } else if telemetry && (a.updated >= day || (a.phase.active && age < 600)) {
                    incomplete.insert(source.platform)
                }
                if entry.monitorOnly || (entry.direct && a.updated == .distantPast) { continue }
                if !keepRecent && a.updated < historyStart && a.phase != .waiting { continue }
                if a.phase == .idle && previousPhases[a.id]?.active == true {
                    completed[a.id] = now
                } else if a.phase.active {
                    completed[a.id] = nil
                }
                if a.phase == .idle, let completion = completed[a.id], now.timeIntervalSince(completion) < 6 {
                    a.phase = .done
                    a.updated = max(a.updated, completion)
                }
                let before = a.phase
                a.phase = before.aged(seconds: now.timeIntervalSince(a.updated))
                if before == .busy && a.phase == .unknown {
                    // 短暂静默时保留工位，长期没有更新的回合才会让位。
                    a.uncertain = now.timeIntervalSince(a.updated) < 3600
                }
                if a.phase == .busy && a.action.isEmpty && generating[a.id] != nil { a.action = "生成回复" }
                updateVisit(&a, finished: serverFinished, now: now)
                time(&a, at: now)
                agents.append(a)
            }
        }
        if sweep {
            streams = streams.filter { valid.contains($0.key) }
            databases = databases.filter { valid.contains($0.key) }
            lastChecked = lastChecked.filter { valid.contains($0.key) }
            let ids = Set(agents.map(\.id))
            waits = waits.filter { ids.contains($0.key) }
            completed = completed.filter { ids.contains($0.key) }
            if !serverVisits.isEmpty { serverVisits = serverVisits.filter { ids.contains($0.key) } }
        }
        if telemetry {
            let batch = other.read(now: now, sweep: sweep, changed: changed, meter: meter)
            feeds.merge(batch.feeds) { _, current in current }
            for var a in batch.agents {
                let age = now.timeIntervalSince(a.updated)
                guard a.updated >= historyStart || a.phase == .waiting || keepRecent else { continue }
                let before = a.phase
                a.phase = a.phase.aged(seconds: age)
                a.uncertain = before == .busy && a.phase == .unknown && age < 3600
                agents.append(a)
            }
            generating.merge(batch.generating, uniquingKeysWith: max)
            incomplete.formUnion(batch.incomplete)
            pending.formUnion(batch.pending)
            fastPaths.formUnion(batch.watched)
            hasPending = hasPending || !batch.pending.isEmpty
        }
        agents.removeAll { !plan.accepts($0.source.platform, $0.model) }
        var snapshot = Snapshot(agents, feeds: feeds)
        previousPhases = Dictionary(uniqueKeysWithValues: snapshot.agents.map { ($0.id, $0.phase) })
        var metrics = meter.snapshot(at: now, generating: generating, agents: snapshot.agents)
        metrics.dayStart = day
        metrics.incomplete = incomplete
        metrics.pending = pending
        if feeds[.codex]?.readable != true { metrics.codexLimits = metrics.codexLimits.map(\.empty) }
        snapshot.metrics = metrics
        return snapshot
    }

    /// 短时操作结束后，允许成员在同一工作回合内走到机柜。新的动作或状态优先。
    private func updateVisit(_ agent: inout Agent, finished: Date?, now: Date) {
        guard agent.phase == .busy, !agent.uncertain else {
            if !serverVisits.isEmpty { serverVisits[agent.id] = nil }
            return
        }
        if agent.workingAtServer {
            serverVisits[agent.id] = (agent.turn, now)
            return
        }
        let previous = serverVisits[agent.id]
        let recent = previous?.turn == agent.turn ? previous?.last : nil
        let last = max(recent ?? .distantPast, finished ?? .distantPast)
        guard last >= (agent.began ?? .distantPast), (0..<ServerActivity.visitDuration).contains(now.timeIntervalSince(last)) else {
            if previous != nil { serverVisits[agent.id] = nil }
            return
        }
        agent.recentServerWork = true
        serverVisits[agent.id] = (agent.turn, last)
    }
}
