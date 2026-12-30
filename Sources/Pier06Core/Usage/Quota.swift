import Foundation

public struct Limit: Identifiable, Equatable, Sendable {
    public let platform: Platform
    public let group: String
    public let period: String
    public let used: Double?
    public let reset: Date?
    public internal(set) var observedAt: Date?
    public internal(set) var carried = false
    public var id: String { platform.rawValue + "/" + group + "/" + period }
    public var label: String { platform.displayName + " " + (platform == .codex ? period : group + " " + period) }

    // 自定义选择只落盘窗口名称。查询未返回或断开时仍为已勾选的项目留位。
    public init?(placeholder id: String) {
        let parts = id.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count >= 3, let platform = Platform(rawValue: String(parts[0])), id.count < 120 else {
            return nil
        }
        let group = parts.dropFirst().dropLast().joined(separator: "/")
        let period = String(parts.last ?? "")
        guard !group.isEmpty, !period.isEmpty else { return nil }
        self.init(platform, group: group, period: period)
    }

    public init(_ platform: Platform, group: String, period: String, used: Double? = nil, reset: Date? = nil) {
        self.platform = platform
        self.group = group
        self.period = period
        self.used = used.flatMap { $0.isFinite && $0 >= 0 ? min(100, $0) : nil }
        self.reset = reset
    }
    public var empty: Limit { Limit(platform, group: group, period: period) }
    public func valid(at date: Date) -> Limit {
        if let reset, date >= reset { return empty }
        if platform == .antigravity, let observedAt, date.timeIntervalSince(observedAt) >= 86400 { return empty }
        return self
    }

    public static let codexDefault = [
        Limit(.codex, group: "Codex", period: "5h"), Limit(.codex, group: "Codex", period: "7d"),
    ]
    public static let antigravityDefault = [
        Limit(.antigravity, group: "Gemini", period: "7d"), Limit(.antigravity, group: "Claude/GPT", period: "7d"),
    ]

    /// 使用 CLI 原生 usage 子命令。只解码额度组，无须访问账号、密钥、登录信息。
    static func antigravityReport(_ data: Data) -> [Limit] {
        AntigravitySummary.cliWindows(data).sorted { a, b in
            let rank: (Limit) -> Int = { $0.group == "Gemini" ? 0 : ($0.group == "Claude/GPT" ? 2 : 1) }
            return (rank(a), a.group, a.period) < (rank(b), b.group, b.period)
        }
    }
}

extension CodexRateLimits {
    func limits(at time: Date) -> [Limit] {
        guard isCodexBucket else { return [] }
        var result: [Limit] = []
        for slot in [primary, secondary].compactMap({ $0 }) {
            guard let used = slot.usedPercent, used >= 0, used.isFinite, let minutes = slot.windowMinutes,
                (1...5_256_000).contains(minutes)
            else { continue }
            let period: String
            switch Int(minutes) {
            case 290...310: period = "5h"
            case 10000...10160: period = "7d"
            case let n where n % 1440 == 0: period = "\(n / 1440)d"
            case let n where n % 60 == 0: period = "\(n / 60)h"
            default: period = "\(Int(minutes))m"
            }
            let absolute = slot.resetsAt ?? slot.resetsInSeconds.map { time.timeIntervalSince1970 + $0 }
            let reset = absolute.flatMap {
                (0...253_402_300_799).contains($0) ? Date(timeIntervalSince1970: $0) : nil
            }
            if !result.contains(where: { $0.period == period }) {
                result.append(Limit(.codex, group: "Codex", period: period, used: used, reset: reset))
            }
        }
        return result
    }
}

public enum QuotaMode: String, CaseIterable, Sendable {
    case all = "全部展示"
    case smart = "智能展示"
    case custom = "自定义"
}

public struct QuotaFocus: Equatable, Sendable {
    public var platform: Platform
    public var group: String
    public init(platform: Platform, group: String) {
        self.platform = platform
        self.group = group
    }
    public init(agent: Agent) {
        platform = agent.source.platform
        if platform != .antigravity {
            group = platform.rawValue
        } else {
            let name = agent.model.lowercased()
            if agent.family == .claude || agent.family == .gpt {
                group = "Claude/GPT"
            } else {
                group = name.contains("argon") ? "Gemini Argon" : "Gemini"
            }
        }
    }
    public static func next(_ snapshot: Snapshot, previous: QuotaFocus?) -> QuotaFocus? {
        if let first = snapshot.workingFirst { return QuotaFocus(agent: first) }
        if let previous, snapshot.metrics.platforms.contains(previous.platform) { return previous }
        return snapshot.agents.filter { !$0.uncertain }.max { $0.updated < $1.updated }.map(QuotaFocus.init)
    }

    public static func visible(_ list: [Limit], mode: QuotaMode, focus: QuotaFocus?, custom: Set<String>) -> [Limit]
    {
        switch mode {
        case .all: return list
        case .smart:
            guard let focus else { return list }
            guard focus.platform.supportsQuotas, list.contains(where: { $0.platform == focus.platform }) else { return [] }
            let same = list.filter { $0.platform == focus.platform && $0.group == focus.group }
            if same.isEmpty { return [Limit(focus.platform, group: focus.group, period: "")] }
            return same
        case .custom:
            let visible = list.filter { custom.contains($0.id) }
            let missing = custom.subtracting(visible.map(\.id)).sorted().compactMap(Limit.init(placeholder:))
            return visible + missing
        }
    }
}

public enum QuotaStatus: String, Equatable, Sendable {
    case waiting = "等待数据"
    case reading = "查询中"
    case available = "已读取"
    case missing = "未找到 Antigravity CLI"
    case failed = "暂不可用"
}

/// Called on a separate serial queue. A silent, bounded, read-only usage report, never print mode.
public enum AntigravityQuotaReader {
    /// Antigravity CLI installs a command named `agy`.
    private static let executableName = "agy"

    public static func executable(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        executable(searchPath: ProcessInfo.processInfo.environment["PATH"] ?? "", fallback: [
            home.appendingPathComponent(".local/bin"),
            URL(fileURLWithPath: "/opt/homebrew/bin"), URL(fileURLWithPath: "/usr/local/bin"),
        ])
    }

    static func executable(searchPath: String, fallback: [URL]) -> URL? {
        // Finder may supply a minimal PATH. Never resolve a command relative to the working directory.
        let directories = searchPath.split(separator: ":").filter { $0.hasPrefix("/") }
            .map { URL(fileURLWithPath: String($0), isDirectory: true) }
        for directory in directories + fallback {
            let url = directory.appendingPathComponent(executableName)
            if FileStat.stat(url.path)?.isRegularFile == true,
               FileManager.default.isExecutableFile(atPath: url.path) { return url }
        }
        return nil
    }

    public static func read() -> ([Limit], QuotaStatus) {
        guard let url = executable() else { return ([], .missing) }
        // 旧版 Antigravity CLI 没有独立 usage 命令。只在帮助中明确列出后调用。
        guard let help = run(url, ["--help"], timeout: 4),
            String(decoding: help, as: UTF8.self).split(separator: "\n").contains(where: {
                $0.split(whereSeparator: \.isWhitespace).first == "usage"
            }),
            let report = run(url, ["usage", "--json"], timeout: 35)
        else { return ([], .failed) }
        let limits = Limit.antigravityReport(report)
        return (limits, limits.isEmpty ? .failed : .available)
    }

    private static func run(_ url: URL, _ arguments: [String], timeout: Double) -> Data? {
        let task = Process()
        task.executableURL = url
        task.arguments = arguments
        task.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        task.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = arguments[0] == "--help" ? pipe : FileHandle.nullDevice
        var env = ProcessInfo.processInfo.environment
        env["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
        env["BROWSER"] = "/usr/bin/false"
        task.environment = env
        do { try task.run() } catch { return nil }
        let stop = DispatchWorkItem { if task.isRunning { task.terminate() } }
        let hardStop = DispatchWorkItem { if task.isRunning { kill(task.processIdentifier, SIGKILL) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout + 2, execute: hardStop)
        defer {
            stop.cancel()
            hardStop.cancel()
            try? pipe.fileHandleForReading.close()
        }
        var data = Data()
        while let chunk = try? pipe.fileHandleForReading.read(upToCount: 32768), !chunk.isEmpty {
            if data.count + chunk.count > 1_048_576 {
                if task.isRunning { kill(task.processIdentifier, SIGKILL) }
                return nil
            }
            data.append(chunk)
        }
        task.waitUntilExit()
        return task.terminationStatus == 0 ? data : nil
    }
}
