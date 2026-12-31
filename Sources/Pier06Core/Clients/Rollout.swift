import Foundation

/// 不在主线程扫描日志。只保留位置、用量、生成区间和最近的回合边界。
final class Rollout {
    private struct Turn {
        let id: String
        let began: Date
        var ended: Date?
        var aborted = false
    }
    private var turn: Turn?
    private var identity: FileIdentity?
    private var compressed: CompressedStreamReader?
    private var compressedStamp: FileStat?
    private(set) var damaged = false
    private var offset: Int64 = 0
    private static let maximumLine = 32 << 20
    private static let smallLine = 64 << 10
    private var fragment = Data()
    private var skipping = false
    private var created: Int64?
    private var boundary: Int64?
    private var agentPath = "/root"
    private var modern = false
    private var legacy: CodexRawUsage?
    private var pendingStart: TimeInterval?
    private var streaming = false
    private var hasUsage = false
    private(set) var lastEvent: TimeInterval = 0
    private(set) var generating: TimeInterval?
    private(set) var model: String
    private(set) var more = false
    private(set) var available = false
    let member: String
    let url: URL

    init(_ url: URL, agent: Agent) {
        self.url = url
        member = agent.id
        model = agent.model
    }

    // 同一回合优先沿用索引中的等待、工具和错误信息。不同回合只接受更晚的明确开始事件。
    // 分块追读时不发布中途扫到的历史回合。
    func reconcile(_ a: inout Agent, at now: Date) {
        guard available, !more, let turn, turn.began <= now.addingTimeInterval(3) else { return }
        // 缺少回合 ID 的开始事件或实际输出只用于没有索引的日志。
        if turn.id.isEmpty && a.updated != .distantPast { return }
        if turn.id != a.turn || turn.id.isEmpty {
            guard turn.began > (a.ended ?? a.began ?? a.updated) else { return }
            a.turn = turn.id.isEmpty ? "start/\(turn.began.timeIntervalSince1970)" : turn.id
            a.began = turn.began
            a.ended = nil
            a.updated = turn.began
            a.waitingSince = nil
            a.waitSeconds = 0
            a.phase = .busy
            a.action = ""
        }
        if let end = turn.ended, end <= now.addingTimeInterval(3), a.phase.active {
            a.phase = turn.aborted ? .stopped : .done
            a.action = ""
            a.ended = end
            a.updated = end
            a.waitingSince = nil
        }
    }

    private func session(_ meta: CodexSessionMeta, _ line: CodexLine) {
        if created == nil {
            created = line.timestampMs
            boundary = meta.subagentStartOrdinal
            agentPath = meta.agentPath ?? "/root"
        }
    }

    private func consume(_ line: CodexLine, _ meter: Meter) {
        if case .sessionMeta(let meta) = line.kind {
            session(meta, line)
            return
        }
        guard let ms = line.timestampMs else { return }
        if let boundary, let ordinal = line.ordinal, ordinal < boundary { return }
        if let created, ms < created - 2_000 { return }
        let time = Double(ms) / 1000
        lastEvent = max(time, lastEvent)
        if let limits = line.rateLimits {
            meter.updateLimits(limits.limits(at: Date(timeIntervalSince1970: time)), time: time)
        }
        func finish() {
            pendingStart = time
            generating = nil
            streaming = false
        }
        func record(_ key: String, _ tokens: TokenUsage) {
            let accepted = meter.observe(
                Reading(
                    key: key, member: member, platform: .codex, model: model,
                    usage: tokens, start: pendingStart, end: time))
            // 重播上一次的用量不能结束正在进行的新请求。文件轮换时仍须处理首条旧记录。
            if accepted || !hasUsage { finish() }
            hasUsage = true
        }
        switch line.kind {
        case .input, .turnStarted:
            if case .turnStarted(let id) = line.kind {
                turn = Turn(id: id ?? "", began: Date(timeIntervalSince1970: time))
            }
            if !streaming {
                pendingStart = time
                generating = time
            }
        case .agentMessage(let recipient):
            if recipient == agentPath && !streaming { pendingStart = time }
        case .output:
            // 部分协作和工具会话没有 task_started。只认本会话的模型输出，
            // 不能用继承的上下文、系统指令或用量重播推断开工。
            if turn == nil || time > (turn?.ended?.timeIntervalSince1970 ?? .infinity) {
                turn = Turn(id: "", began: Date(timeIntervalSince1970: time))
            }
            streaming = true
            generating = pendingStart ?? time
        case .turnContext(let model, _):
            if let model { self.model = model }
        case .modernUsage(let responseId, let threadId, let usage):
            modern = true
            let fallback = "\(threadId ?? member)/\(ms)"
            record("G/" + (responseId ?? fallback), usage.normalized)
        case .legacyUsage(let threadId, let info):
            if modern {
                if streaming { finish() }
                return
            }
            guard let info, let total = info.total else { return }
            var amount = info.last ?? total
            if let previous = legacy {
                let change = total.delta(since: previous)
                guard change.usage.total != 0 else { return }
                amount = change.hasNegative ? (info.last ?? .zero) : change.usage
            }
            legacy = total
            record("L/\(threadId ?? member)/\(total.total)", amount.normalized)
        case .turnEnded(let id, let aborted):
            if let current = turn, (id == nil || current.id.isEmpty || id == current.id), time >= current.began.timeIntervalSince1970 {
                turn?.ended = Date(timeIntervalSince1970: time)
                turn?.aborted = aborted
            }
            pendingStart = nil
            generating = nil
            streaming = false
        default: break
        }
    }

    func read(from start: Int64, meter: Meter, budget: Int = 8 << 20) throws {
        guard let stamp = FileStat(url.path) else {
            available = false
            more = false
            throw StoreError.absent
        }
        let isPacked = url.pathExtension == "zst"
        let changed = isPacked ? stamp != compressedStamp : identity != stamp.identity || offset > stamp.size
        if !changed && !more && offset == stamp.size && available {
            more = false
            return
        }
        available = false
        more = false
        let handle = try Self.openLog(url, expected: stamp.identity)
        defer { try? handle.close() }
        if changed {
            compressed = isPacked ? try CompressedStreamReader() : nil
            compressedStamp = isPacked ? stamp : nil
            damaged = false
            offset = 0
            fragment.removeAll()
            modern = false
            hasUsage = false
            legacy = nil
            streaming = false
            created = nil
            boundary = nil
            turn = nil
            generating = nil
            pendingStart = nil
            lastEvent = 0
            skipping = false
            // 回合索引允许从今天第一个回合开始。仍读首行，避免把子会话继承的上下文计入输出。
            if compressed == nil, identity == nil, start > 0, start <= stamp.size {
                if let head = try handle.read(upToCount: 1 << 20), let newline = head.firstIndex(of: 10) {
                    head.prefix(upTo: newline).withUnsafeBytes { bytes in
                        if case .line(let line) = CodexLineExtractor.extract(bytes),
                            case .sessionMeta(let meta) = line.kind
                        {
                            session(meta, line)
                        }
                    }
                }
                try handle.seek(toOffset: UInt64(start - 1))
                skipping = try handle.read(upToCount: 1)?.first != 10
                offset = start
            }
            identity = stamp.identity
        }
        if let reader = compressed {
            more = try reader.read(handle.fileDescriptor, size: stamp.size, budget: budget) { self.scan($0, meter) }
            damaged = reader.damaged
            offset = more ? reader.offset : stamp.size
            if !more { compressed = nil }
        } else {
            let end = offset + min(Int64(budget), stamp.size - offset)
            let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: min(1 << 20, budget), alignment: 16)
            defer { buffer.deallocate() }
            while offset < end {
                let n = Int(min(end - offset, Int64(buffer.count)))
                let count = Darwin.pread(handle.fileDescriptor, buffer.baseAddress, n, off_t(offset))
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw StoreError.access }
                scan(UnsafeRawBufferPointer(rebasing: buffer[0..<count]), meter)
                offset += Int64(count)
            }
            more = offset < stamp.size
        }
        available = true
    }

    // FileTailer 的打开方式。拒绝扫描后被替换的文件、链接和管道。
    static func openLog(_ url: URL, expected: FileIdentity) throws -> FileHandle {
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw StoreError.access }
        guard let stat = FileStat.fstat(fd), stat.isRegularFile, stat.identity == expected else {
            close(fd)
            throw StoreError.access
        }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    private func scan(_ bytes: UnsafeRawBufferPointer, _ meter: Meter) {
        guard let base = bytes.baseAddress else { return }
        var position = 0
        while position < bytes.count {
            let head = base.advanced(by: position)
            let newline = memchr(head, 10, bytes.count - position)
            let length = newline.map { head.distance(to: UnsafeRawPointer($0)) } ?? bytes.count - position
            let segment = UnsafeRawBufferPointer(start: head, count: length)
            let total = fragment.count + length
            if total > Self.maximumLine {
                skipping = true
                fragment.removeAll()
            }
            if !skipping {
                if newline != nil && fragment.isEmpty {
                    parse(segment, meter)
                } else {
                    // 仅大行首次跨过阈值时预留容量，避免每次拼接都复制大段内容。
                    // 不预填字节，实际长度仍由 append 决定。读完即释放大缓冲区。
                    if fragment.count < Self.smallLine && total >= Self.smallLine {
                        fragment.reserveCapacity(Self.maximumLine)
                    }
                    fragment.append(contentsOf: segment)
                    if newline != nil {
                        fragment.withUnsafeBytes { chunk in self.parse(chunk, meter) }
                        fragment.removeAll(keepingCapacity: fragment.count < Self.smallLine)
                    }
                }
            }
            if newline != nil { skipping = false }
            position += length + 1
        }
    }

    private func parse(_ bytes: UnsafeRawBufferPointer, _ meter: Meter) {
        // 超长的 response_item 可能带图片。扫描器跳过正文、命令及工具输出。
        if case .line(let line) = CodexLineExtractor.extract(bytes) { consume(line, meter) }
    }
}
