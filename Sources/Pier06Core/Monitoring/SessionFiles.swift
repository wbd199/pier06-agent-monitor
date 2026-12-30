import Foundation

/// 索引给出标题、待确认等细节。目录补足尚未进入索引的会话，文件时间只用于发现。
final class SessionFiles {
    private var folders: [Source: DirectoryIndex] = [:]
    private var candidates: [Source: [DiscoveredFile]] = [:]
    private var headers: [String: (FileStat, CodexSessionMeta)] = [:]

    init(codex: URL, gemini: URL, plan: ConnectionPlan) {
        if plan.enabled.contains(.codex) {
            folders[.codex] = DirectoryIndex(root: codex.appendingPathComponent("sessions").path, names: .codexSession)
        }
        for source in plan.sources where source.platform == .antigravity {
            let root = gemini.appendingPathComponent(source.store).appendingPathComponent("conversations")
            folders[source] = DirectoryIndex(root: root.path, names: .antigravityDatabase, maxDepth: 0)
        }
    }

    var roots: [String] {
        folders.values.map(\.root).filter { FileStat.lstat($0)?.isDirectory == true }.sorted()
    }

    func scan(at now: Date) {
        // 索引保留历史座位，额外追读只需覆盖当日、跨日生成和最近半小时的速度样本。
        let start = Calendar.current.startOfDay(for: now).addingTimeInterval(-900)
        let cutoff = Int64(min(start, now.addingTimeInterval(-1800)).timeIntervalSince1970) * 1000
        for source in Array(folders.keys) {
            guard let root = folders[source]?.root, FileStat.lstat(root)?.isDirectory == true else {
                candidates[source] = []
                continue
            }
            let paths = folders[source]?.scan() ?? []
            let files: [DiscoveredFile] = paths.compactMap { path in
                let info = source == .codex ? FileStat(path) : FileStat.databaseStat(path)
                guard let stat = info, stat.modifiedMs >= cutoff else { return nil }
                return DiscoveredFile(path: path, stat: stat)
            }
            candidates[source] = TranscriptDiscovery.mostRecent(files, limit: TranscriptDiscovery.maxFiles)
                .sorted { $0.stat.modifiedNs > $1.stat.modifiedNs }
        }
        let current = Set(candidates[.codex, default: []].map(\.path))
        headers = headers.filter { current.contains($0.key) }
    }

    private func header(_ file: DiscoveredFile) -> CodexSessionMeta? {
        if let (stat, meta) = headers[file.path], stat.identity == file.stat.identity,
            stat == file.stat || (file.path.hasSuffix(".jsonl") && file.stat.size > stat.size) { return meta }
        let url = URL(fileURLWithPath: file.path)
        guard let handle = try? Rollout.openLog(url, expected: file.stat.identity) else { return nil }
        defer { try? handle.close() }
        var prefix = Data()
        let capacity = 1 << 20
        if url.pathExtension == "zst" {
            guard let reader = try? CompressedStreamReader() else { return nil }
            while prefix.count < capacity && reader.offset < 4 << 20 {
                let more = try? reader.read(handle.fileDescriptor, size: file.stat.size, budget: 32768) {
                    prefix.append(contentsOf: $0)
                }
                if more != true || prefix.contains(10) { break }
            }
        } else {
            guard let data = try? handle.read(upToCount: capacity) else { return nil }
            prefix = data
        }
        guard let newline = prefix.firstIndex(of: 10) else { return nil }
        return prefix.prefix(upTo: newline).withUnsafeBytes { bytes in
            guard case .line(let line) = CodexLineExtractor.extract(bytes),
                case .sessionMeta(let meta) = line.kind else { return nil }
            headers[file.path] = (file.stat, meta)
            return meta
        }
    }

    func supplement(_ indexed: [IndexedAgent], source: Source, state: URL) -> [IndexedAgent] {
        guard let files = candidates[source], !files.isEmpty else { return indexed }
        var result = indexed
        let paths = Set(indexed.compactMap { $0.log?.path })
        var positions = [String: Int]()
        for (i, entry) in indexed.enumerated() { positions[entry.agent.key] = i }
        var extra = [IndexedAgent]()
        var seen = Set<String>()
        for file in files where !paths.contains(file.path) {
            let url = URL(fileURLWithPath: file.path)
            let agent: Agent
            if source == .codex {
                guard let meta = header(file), !meta.isGuardian, let key = meta.id, !key.isEmpty else { continue }
                let parent = meta.isSubagent ? (meta.parentThreadId ?? "?") : nil
                agent = Agent(key: key, source: source, workspace: meta.cwd,
                              parent: parent, phase: .unknown, updated: .distantPast)
            } else {
                agent = Agent(key: url.deletingPathExtension().lastPathComponent, source: source,
                              phase: .unknown, updated: .distantPast)
            }
            guard seen.insert(agent.key).inserted else { continue }
            if let i = positions[agent.key] {
                // 切换为压缩文件后，旧索引路径可能已不存在，字节偏移也不能复用。
                if result[i].log.flatMap({ FileStat($0.path) }) == nil {
                    result[i].log = url
                    result[i].initialOffset = 0
                }
            } else {
                extra.append(IndexedAgent(agent: agent, log: url, direct: true))
            }
        }
        if source == .codex && !extra.isEmpty, let db = try? ReadStore(state) {
            // 即便没有回合记录，也要沿用状态库中的归档和内部审核标记。
            let columns = db.columns("threads")
            var filters = [String]()
            if columns.contains("archived") { filters.append("archived = 1") }
            if columns.contains("thread_source") { filters.append("thread_source = 'guardian_review'") }
            if columns.contains("source") { filters.append("source LIKE '%\"guardian\"%'") }
            let sql = "SELECT id FROM threads WHERE " + filters.joined(separator: " OR ")
            if !filters.isEmpty, let rows = try? db.query(sql) {
                let hidden = Set(rows.compactMap(\.first))
                extra.removeAll { hidden.contains($0.agent.key) }
            }
        }
        result += extra
        return result
    }
}

extension Source {
    var store: String {
        switch self {
        case .app: return "antigravity"
        case .cli: return "antigravity-cli"
        case .ide: return "antigravity-ide"
        default: preconditionFailure("Not an Antigravity store")
        }
    }
}
