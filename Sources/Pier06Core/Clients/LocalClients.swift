import Foundation

/// The monitor owns these cursors. Only explicitly enabled roots have a directory index or SQLite reader.
final class LocalClients {
    struct Batch {
        var agents = [Agent]()
        var feeds = [Source: Feed]()
        var generating = [String: TimeInterval]()
        var pending = Set<Platform>()
        var incomplete = Set<Platform>()
        var watched = Set<String>()
    }

    private var folders = [Source: [DirectoryIndex]]()
    private var journals = [Source: [URL: Journal]]()
    private var databases = [Source: [ClientDatabase]]()
    private var checked = Date.distantPast
    private var discovered = false
    private let plan: ConnectionPlan
    private let home: URL

    init(home: URL, plan: ConnectionPlan) {
        self.home = home
        self.plan = plan
    }

    // Re-evaluate settings and profiles only on discovery sweeps, never on animation ticks.
    private func discover() {
        discovered = true
        var used = Set<String>()
        for source in plan.sources where source.platform.storage != .indexed {
            let p = source.platform
            let url = plan.root(p, home: home)
            let custom = plan.locations[p] != nil
            if case .database(let filename) = p.storage {
                var files = [url.appendingPathComponent(filename)]
                if custom {
                    var candidates = [filename]
                    if p == .minimax { candidates += ["sqlite/runtime-state.sqlite", "runtime-state.sqlite"] }
                    if p == .zcode { candidates += ["cli/db/db.sqlite", ".zcode/cli/db/db.sqlite"] }
                    if let file = candidates.map({ url.appendingPathComponent($0) }).first(where: { FileStat($0.path) != nil }) {
                        files = [file]
                    }
                } else if p == .minimax {
                    let names = (try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []
                    for name in names.sorted() where name.hasPrefix(".minimax-") {
                        let profile = String(name.dropFirst(".minimax-".count))
                        guard !profile.contains(".."), !profile.hasSuffix("."),
                              profile.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9._-]{0,63}$"#, options: .regularExpression) != nil
                            else { continue }
                        let file = home.appendingPathComponent(name).appendingPathComponent(filename)
                        if FileStat(file.path) != nil { files.append(file) }
                    }
                }
                let old = databases[source] ?? []
                var seen = Set<String>()
                databases[source] = files.filter { seen.insert($0.resolvingSymlinksInPath().path).inserted }.map { file in
                    old.first { $0.file == file } ?? ClientDatabase(file: file, source: source)
                }
                continue
            }
            var roots = [url]
            if custom {
                let child: String?
                switch p {
                case .kimi, .grok: child = "sessions"
                case .codeBuddy, .workBuddy: child = "projects"
                default: child = nil
                }
                if let child, url.lastPathComponent != child,
                   FileStat.lstat(url.appendingPathComponent(child).path)?.isDirectory == true {
                    roots = [url.appendingPathComponent(child)]
                }
            } else {
                switch p {
                case .geminiCLI:
                    roots.append(url.deletingLastPathComponent().deletingLastPathComponent()
                        .appendingPathComponent(".cache/.gemini/tmp"))
                case .workBuddy: roots.append(home.appendingPathComponent(".workbuddy-ai/projects"))
                case .pi:
                    let config = url.deletingLastPathComponent().appendingPathComponent("settings.json")
                    let setting = readMetadata(config).flatMap(Fields.decode)?["sessionDir"] as? String
                    let env = home.standardizedFileURL.path == FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
                        ? ProcessInfo.processInfo.environment["PI_CODING_AGENT_SESSION_DIR"] : nil
                    for path in [setting, env].compactMap({ $0?.trimmingCharacters(in: .whitespacesAndNewlines) }) {
                        if path.hasPrefix("~/") { roots.append(home.appendingPathComponent(String(path.dropFirst(2)))) }
                        else if path.hasPrefix("/") { roots.append(URL(fileURLWithPath: path, isDirectory: true)) }
                    }
                default: break
                }
            }
            let old = folders[source] ?? []
            folders[source] = roots.compactMap { root in
                let path = root.standardizedFileURL.path
                let namespace = (p == .codeBuddy || p == .workBuddy) ? "buddy" : p.rawValue
                guard used.insert(namespace + "/" + path).inserted else { return nil }
                return old.first { $0.root == path } ?? DirectoryIndex(root: path, names: .local(p))
            }
        }
    }

    var roots: [String] {
        folders.values.flatMap { $0.map(\.root) }.filter { FileStat.lstat($0)?.isDirectory == true }
    }

    private func scan(_ source: Source, at now: Date) {
        var found = [DiscoveredFile]()
        guard let count = folders[source]?.count else { return }
        for i in 0..<count {
            guard let root = folders[source]?[i].root, FileStat.lstat(root)?.isDirectory == true else { continue }
            let projects = source == .qwen && (root as NSString).lastPathComponent.lowercased() == "projects"
            for path in folders[source]?[i].scan() ?? [] {
                let parts = path.dropFirst(root.count).split(separator: "/")
                guard Self.valid(parts, source: source, projects: projects),
                      let stat = FileStat(path) else { continue }
                found.append(DiscoveredFile(path: path, stat: stat))
            }
        }
        let oldest = Int64(now.sessionHistoryStart.timeIntervalSince1970 * 1000)
        let latest = TranscriptDiscovery.mostRecent(found).sorted { $0.stat.modifiedNs > $1.stat.modifiedNs }
        var keep = [URL: Journal]()
        for (i, file) in latest.enumerated() where i < 6 || file.stat.modifiedMs >= oldest {
            let url = URL(fileURLWithPath: file.path)
            let entry = journals[source]?[url] ?? Journal(url: url, source: source)
            entry.modifiedNs = file.stat.modifiedNs
            keep[url] = entry
        }
        journals[source] = keep
    }

    private static func valid(_ parts: [Substring], source: Source, projects: Bool) -> Bool {
        guard !parts.isEmpty else { return false }
        switch source {
        case .kimi: return parts.count == 5 && parts[2] == "agents"
        case .grok: return parts.count == 3
        case .qwen:
            if projects { return parts.count == 4 && parts[1] == "sessions" }
            return parts.count == 6 && parts[1] == "projects" && parts[3] == "sessions"
        case .geminiCLI:
            return (parts.count == 3 || parts.count == 4) && parts[1] == "chats"
        case .codeBuddy, .workBuddy:
            return parts[0] != "cloud" && (parts.count == 2 || (parts.count == 4 && parts[2] == "subagents"))
        case .claude, .pi, .deepSeek: return true
        default: return false
        }
    }

    func read(now: Date, sweep: Bool, changed: Set<String>, meter: Meter) -> Batch {
        var batch = Batch()
        let poll = abs(now.timeIntervalSince(checked)) >= 1
        if poll { checked = now }
        let rediscover = sweep || !discovered
        if rediscover { discover() }
        for source in Array(folders.keys) {
            if rediscover { scan(source, at: now) }
            let entries = journals[source] ?? [:]
            let present = folders[source]?.contains { FileStat.lstat($0.root)?.isDirectory == true } == true
            var any = false
            var unreadable = false
            var partial = false
            var remaining = 16 << 20
            for (url, journal) in entries.sorted(by: {
                $0.value.modifiedNs == $1.value.modifiedNs ? $0.key.path < $1.key.path : $0.value.modifiedNs < $1.value.modifiedNs
            }) {
                let hot = journal.session.agent.phase.active || now.timeIntervalSince(journal.session.agent.updated) < 120
                let due = sweep || changed.contains(url.path) || journal.more || (hot && poll)
                    || (source == .grok && changed.contains(url.deletingLastPathComponent().appendingPathComponent("summary.json").path))
                if due {
                    if remaining <= 0 {
                        journal.more = true
                    } else {
                        do {
                            remaining -= try journal.read(meter: meter, budget: min(remaining, 4 << 20))
                        } catch {
                            journal.failed = true
                            journal.more = false
                        }
                    }
                }
                if journal.more { batch.pending.insert(source.platform) }
                if journal.failed { unreadable = true; continue }
                if journal.malformed { partial = true }
                if journal.more { continue }
                let state = journal.session
                let a = state.agent
                guard a.updated != .distantPast && a.updated <= now.addingTimeInterval(5) else { continue }
                any = true
                batch.agents.append(a)
                if let pending = state.start, a.phase == .busy { batch.generating[a.id] = pending }
                if a.phase.active || now.timeIntervalSince(a.updated) < 120 { batch.watched.insert(url.path) }
            }
            if partial || unreadable { batch.incomplete.insert(source.platform) }
            if !present { batch.feeds[source] = .missing }
            else if !any && unreadable { batch.feeds[source] = .unavailable }
            else if !any && partial { batch.feeds[source] = .incompatible }
            else { batch.feeds[source] = .ready }
        }
        for (source, stores) in databases {
            var claimed = Set<String>()
            var status = Feed.missing
            for db in stores {
                let path = db.file.path
                batch.watched.formUnion([path, path + "-wal"])
                if rediscover || poll || changed.contains(path) || changed.contains(path + "-wal") {
                    db.refresh(now: now, meter: meter, excluding: claimed)
                }
                if db.feed == .ready {
                    claimed.formUnion(db.sessionIDs)
                    status = .ready
                } else if db.feed != .missing {
                    batch.incomplete.insert(source.platform)
                    if status == .missing { status = db.feed }
                }
                batch.agents.append(contentsOf: db.agents)
                batch.generating.merge(db.generating, uniquingKeysWith: max)
            }
            batch.feeds[source] = status
        }
        return batch
    }
}

private func readMetadata(_ file: URL) -> Data? {
    guard let stat = FileStat(file.path), stat.size > 0, stat.size <= 1 << 20,
          let handle = try? Rollout.openLog(file, expected: stat.identity) else { return nil }
    defer { try? handle.close() }
    return try? handle.read(upToCount: Int(stat.size))
}

/// Tail only the allowed journal names. A partial line stays private until a newline arrives.
private final class Journal {
    let url: URL
    let source: Source
    var session: ClientSession
    var modifiedNs: Int64 = 0
    var more = true
    var failed = false
    var malformed = false
    private var offset: Int64 = 0
    private var last: FileStat?
    private var summary: FileStat?
    private var stream: CompressedStreamReader?
    private var fragment = Data()
    private var skipping = false

    init(url: URL, source: Source) {
        self.url = url
        self.source = source
        session = ClientSession(url: url, source: source)
    }

    func read(meter: Meter, budget: Int) throws -> Int {
        guard let stat = FileStat(url.path) else { more = false; throw StoreError.absent }
        let meta = url.deletingLastPathComponent().appendingPathComponent("summary.json")
        let metadata = source == .grok ? FileStat(meta.path) : nil
        if !more && !failed && stat == last && metadata == summary { return 0 }
        let handle = try Rollout.openLog(url, expected: stat.identity)
        defer { try? handle.close() }
        let packed = url.pathExtension == "zstd"
        let snapshot = url.pathExtension == "json"
        if last?.identity != stat.identity || stat.size < (last?.size ?? 0) || metadata != summary
            || (stat != last && (stat.size == last?.size || snapshot || malformed)) {
            offset = 0
            malformed = false
            skipping = false
            fragment.removeAll()
            session = ClientSession(url: url, source: source)
            stream = nil
            let folder = url.deletingLastPathComponent()
            if source == .kimi {
                let root = folder.deletingLastPathComponent().deletingLastPathComponent()
                if let info = readMetadata(root.appendingPathComponent("state.json")).flatMap(Fields.decode),
                   let path = info.text("workDir") ?? info.text("cwd") ?? info.text("work_dir") {
                    session.agent.setWorkspace(path)
                }
            } else if source == .geminiCLI {
                let chats = folder.lastPathComponent == "chats" ? folder : folder.deletingLastPathComponent()
                if let data = readMetadata(chats.deletingLastPathComponent().appendingPathComponent(".project_root")),
                   let path = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !path.isEmpty, path.utf8.count <= 4096 {
                    session.geminiWorkspace = path
                }
            }
            if let metadata, metadata.size <= 1 << 20, let f = try? Rollout.openLog(meta, expected: metadata.identity) {
                defer { try? f.close() }
                if let data = try? f.read(upToCount: 1 << 20) { session.summary(data) }
            }
        }
        last = stat
        summary = metadata
        failed = false
        var cost = 0
        if packed {
            // DeepSeek appends independent frames. Keep the JSONL fragment across
            // appends, but retain the decoder window only while draining a frame.
            let decoder = try stream ?? CompressedStreamReader(frameOffset: offset)
            more = try decoder.read(handle.fileDescriptor, size: stat.size, budget: budget) {
                cost += $0.count
                self.lines($0, meter: meter)
            }
            cost = max(cost, Int(decoder.offset - offset))
            offset = decoder.offset
            stream = more ? decoder : nil
            if decoder.damaged { malformed = true }
        } else if snapshot {
            guard stat.size <= 64 << 20 else { more = false; malformed = true; return 0 }
            if let data = try handle.read(upToCount: Int(stat.size)), !data.isEmpty {
                session.consume(data, meter: meter)
            }
            cost = Int(stat.size)
            more = false
        } else {
            try handle.seek(toOffset: UInt64(offset))
            let count = Int(min(stat.size - offset, Int64(budget)))
            if count > 0 {
                guard let bytes = try handle.read(upToCount: count), !bytes.isEmpty else { throw StoreError.access }
                bytes.withUnsafeBytes { lines($0, meter: meter) }
                cost = bytes.count
                offset += Int64(cost)
            }
            more = offset < stat.size
        }
        return cost
    }

    private func lines(_ bytes: UnsafeRawBufferPointer, meter: Meter) {
        var pos = 0
        guard let base = bytes.baseAddress else { return }
        while pos < bytes.count {
            let head = base.advanced(by: pos)
            let n = memchr(head, 10, bytes.count - pos).map { head.distance(to: UnsafeRawPointer($0)) } ?? bytes.count - pos
            if fragment.count + n > 16 << 20 { skipping = true; malformed = true; fragment.removeAll() }
            if !skipping { fragment.append(contentsOf: UnsafeRawBufferPointer(start: head, count: n)) }
            pos += n
            if pos < bytes.count {
                if !skipping && !fragment.isEmpty { session.consume(fragment, meter: meter) }
                fragment.removeAll(keepingCapacity: fragment.count < 65536)
                skipping = false
                pos += 1
            }
        }
    }
}
