import Foundation

public enum Platform: String, CaseIterable, Codable, Sendable {
    case codex = "Codex"
    case antigravity = "Antigravity"
    case claude = "Claude"
    case deepSeek = "DeepSeek"
    case geminiCLI = "Gemini CLI"
    case openCode = "OpenCode"
    case kimi = "Kimi"
    case qwen = "千问"
    case zcode = "ZCode"
    case grok = "Grok"
    case minimax = "MiniMax"
    case pi = "Pi"
    case codeBuddy = "CodeBuddy"
    case workBuddy = "WorkBuddy"
    var details: (badge: String, label: String, fallback: ModelFamily?, root: String, env: String, suffix: String) {
        switch self {
        case .codex: return ("G", "Codex", .gpt, ".codex", "CODEX_HOME", "")
        case .antigravity: return ("A", rawValue, .gemini, ".gemini", "", "")
        case .claude: return ("C", "Claude Code 与 Desktop", .claude, ".claude/projects", "CLAUDE_CONFIG_DIR", "projects")
        case .deepSeek: return ("D", "DeepSeek Harness", .deepSeek, ".dsh/sessions", "DSH_HOME", "sessions")
        case .geminiCLI: return ("✦", "Gemini CLI", .gemini, ".gemini/tmp", "GEMINI_CLI_HOME", ".gemini/tmp")
        case .openCode: return ("O", "OpenCode", nil, ".local/share/opencode", "XDG_DATA_HOME", "opencode")
        case .kimi: return ("K", "Kimi Code CLI", .kimi, ".kimi-code/sessions", "KIMI_CODE_HOME", "sessions")
        case .qwen: return ("Q", "千问 Go", .qwen, "Library/Application Support/Qianwen/qwen-agent", "", "")
        case .zcode: return ("Z", "ZCode", .glm, ".zcode/cli/db", "ZCODE_DATA_BASE_DIR", ".zcode/cli/db")
        case .grok: return ("X", "Grok Build", .grok, ".grok/sessions", "GROK_HOME", "sessions")
        case .minimax: return ("M", "MiniMax Code", .miniMax, ".minimax", "MINIMAX_DATA_DIR", "")
        case .pi: return ("P", "Pi Coding Agent", nil, ".pi/agent/sessions", "PI_CODING_AGENT_DIR", "sessions")
        case .codeBuddy: return ("B", "CodeBuddy Code", nil, ".codebuddy/projects", "CODEBUDDY_CONFIG_DIR", "projects")
        case .workBuddy: return ("W", "WorkBuddy", nil, ".workbuddy/projects", "", "")
        }
    }
    public var badge: String { details.badge }
    public var label: String { details.label }
    public var defaultDirectory: String { "~/" + details.root }
    /// 工作室和持久化标识共用平台名。客户端设置页使用更详细的 label。
    public var displayName: String { rawValue }
    public var supportsQuotas: Bool { self == .codex || self == .antigravity }
    public var defaultFamily: ModelFamily? { details.fallback }
    public var defaultRole: Role { defaultFamily?.artwork ?? .studio }
}

public enum Source: String, CaseIterable, Sendable {
    case codex = "Codex"
    case app = "Antigravity · 桌面"
    case cli = "Antigravity · CLI"
    case ide = "Antigravity · IDE"
    case claude = "Claude"
    case deepSeek = "DeepSeek"
    case geminiCLI = "Gemini CLI"
    case openCode = "OpenCode"
    case kimi = "Kimi"
    case qwen = "千问"
    case zcode = "ZCode"
    case grok = "Grok"
    case minimax = "MiniMax"
    case pi = "Pi"
    case codeBuddy = "CodeBuddy"
    case workBuddy = "WorkBuddy"
    public var platform: Platform {
        switch self {
        case .app, .cli, .ide: return .antigravity
        default: return Platform(rawValue: rawValue)!
        }
    }
    public var brand: String { platform.displayName }
    public func agentID(_ key: String) -> String { platform.rawValue + "/" + key }
}

public enum Phase: String, Sendable {
    case busy = "工作中"
    case waiting = "待确认"
    case done = "已完成"
    case failed = "出错"
    case stopped = "已中断"
    case idle = "空闲"
    case unknown = "待核实"

    public var active: Bool { self == .busy || self == .waiting }
    var priority: Int {
        switch self {
        case .waiting: return 0
        case .busy: return 1
        case .failed: return 2
        case .done: return 3
        case .stopped: return 4
        case .idle: return 5
        case .unknown: return 6
        }
    }

    func aged(seconds: TimeInterval) -> Phase {
        switch self {
        case .busy where seconds > 600: return .unknown
        case .done where seconds > 90: return .idle
        case .failed, .stopped: return seconds > 1800 ? .idle : self
        default: return self
        }
    }
}

public enum Feed: String, Sendable {
    public var readable: Bool { self == .ready || self == .direct }
    case ready = "可读取"
    case direct = "仅会话"
    case missing = "未发现"
    case unavailable = "暂不可读"
    case incompatible = "格式有变"
}

/// 同一来源可运行多个模型，角色随实际使用的模型变化。
public enum ModelFamily: String, CaseIterable, Codable, Sendable {
    case gpt = "GPT"
    case gemini = "Gemini"
    case claude = "Claude"
    case deepSeek = "DeepSeek"
    case kimi = "Kimi"
    case qwen = "Qwen"
    case glm = "GLM"
    case grok = "Grok"
    case miniMax = "MiniMax"

    public static func identify(_ model: String) -> Self? {
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty else { return nil }
        // A backend name such as openai-compatible/ or anthropic/ can host a different model.
        if let slash = name.lastIndex(of: "/"), let explicit = identify(String(name[name.index(after: slash)...])) {
            return explicit
        }
        if name.contains("claude") || ["opus", "sonnet", "haiku"].contains(where: name.contains) { return .claude }
        if name.contains("deepseek") || name.contains("deep-seek") { return .deepSeek }
        if name.contains("zhipu") || name.contains("智谱") { return .glm }
        if name.contains("minimax") || name.contains("mini-max") { return .miniMax }
        if name.contains("千问") || name.contains("qianwen") { return .qwen }
        if name.contains("gemini") { return .gemini }
        if name.contains("codex") || name == "chatgpt"
            || ["o1", "o3", "o4"].contains(where: { name == $0 || name.hasPrefix($0 + "-") }) { return .gpt }
        if name.contains("moonshot") { return .kimi }
        return allCases.first { name.contains($0.rawValue.lowercased()) }
    }

    public var artwork: Role? {
        switch self {
        case .gpt: return .pearl
        case .gemini: return .iris
        case .claude: return .claude
        case .deepSeek: return .deepSeek
        case .kimi: return .kimi
        case .qwen: return .qwen
        case .glm: return .glm
        case .grok: return .grok
        case .miniMax: return .miniMax
        }
    }
}

public enum Role: String, Sendable, CaseIterable {
    case pearl, iris, claude, deepSeek, kimi, qwen, glm, grok, miniMax, studio

    public init(model: String, platform: Platform) {
        self = ModelFamily.identify(model)?.artwork ?? platform.defaultRole
    }
}

public struct Agent: Equatable, Sendable, Identifiable {
    public let key: String
    public let source: Source
    public internal(set) var project: String
    public private(set) var workspaceID: UInt64?
    public let name: String
    public internal(set) var parent: String?
    public var phase: Phase
    public var action: String
    public var updated: Date
    public var model: String
    // 保留标题来源。切换界面语言时只重新生成占位名称，不改用户标题。
    fileprivate enum SessionTitle: Equatable, Sendable {
        case provided(String)
        case collaboration(parent: String, index: Int)
        case unnamed
    }
    fileprivate var sessionTitle: SessionTitle
    public var title: String {
        get { formattedTitle(session: "会话", collaboration: "协作") }
        set { sessionTitle = .provided(newValue) }
    }
    public func formattedTitle(session: String, collaboration: String) -> String {
        switch sessionTitle {
        case .provided(let value): return value
        case .collaboration(let parent, let index):
            return parent + " · " + collaboration + " " + String(format: "%02d", index)
        case .unnamed: return session + " #" + shortID
        }
    }
    public var began: Date?
    public var ended: Date?
    public var waitSeconds: TimeInterval
    public var waitingSince: Date?
    public var uncertain: Bool
    public var turn: String
    // 仅舞台上的合并角色使用独立身份，原会话 ID 仍用于计量与详情。
    public internal(set) var employeeID: String?
    public var id: String { employeeID ?? source.agentID(key) }
    public var shortID: String { String((employeeID ?? key).suffix(5)).uppercased() }
    public var isChild: Bool { parent != nil }
    public var holdsSeat: Bool { phase.active || uncertain }
    public var label: String { project.isEmpty ? source.brand + " " + shortID : project }
    public var family: ModelFamily? { ModelFamily.identify(model) }
    public var role: Role { family?.artwork ?? source.platform.defaultRole }
    public var displayAction: String {
        if phase == .waiting { return "等你确认" }
        if phase == .idle { return "休息" }
        if phase == .busy { return action.isEmpty ? phase.rawValue : action }
        return phase.rawValue
    }
    public var privateLabel: String { source.brand + " · " + shortID }
    public var workingAtServer: Bool { phase == .busy && !uncertain && ServerActivity(rawValue: action) != nil }
    public internal(set) var recentServerWork = false
    public var orderTime: Date { began ?? updated }

    public init(
        key: String, source: Source, project: String = "", workspace: String? = nil, name: String = "", parent: String? = nil,
        phase: Phase, action: String = "", updated: Date, model: String = "", title: String = "",
        began: Date? = nil, ended: Date? = nil, waitSeconds: TimeInterval = 0, waitingSince: Date? = nil,
        uncertain: Bool = false, turn: String = ""
    ) {
        self.key = source.platform == .antigravity ? Self.conversationID(key) : key
        self.source = source
        self.project = project
        self.name = name
        self.parent = source.platform == .antigravity ? parent.map(Self.conversationID) : parent
        self.phase = phase
        self.action = action
        self.updated = updated
        self.model = model
        self.sessionTitle = .provided(title)
        self.began = began
        self.ended = ended
        self.waitSeconds = waitSeconds
        self.waitingSince = waitingSince
        self.uncertain = uncertain
        self.turn = turn
        if let workspace { setWorkspace(workspace) }
    }

    // 索引中的 file URI 和日志中的绝对路径指向同一目录。只做词法规范化，不扫描磁盘。
    mutating func setWorkspace(_ path: String) {
        guard !path.isEmpty else { return }
        // A remote workspace written by a Windows client still has a project basename on macOS.
        if path.range(of: #"^(?:[A-Za-z]:\\|\\\\)"#, options: .regularExpression) != nil {
            let normalized = path.replacingOccurrences(of: "\\", with: "/")
            project = normalized.split(separator: "/").last.map(String.init) ?? path
            workspaceID = memberNumber(normalized.precomposedStringWithCanonicalMapping)
            return
        }
        let url: URL?
        if path.contains("://") || path.hasPrefix("file:") {
            url = URL(string: path)
        } else {
            url = URL(fileURLWithPath: path, isDirectory: true)
        }
        guard let url else { return }
        let normalized = url.standardized
        project = normalized.lastPathComponent
        let identity = normalized.isFileURL ? normalized.path : normalized.absoluteString
        workspaceID = memberNumber(identity.precomposedStringWithCanonicalMapping)
    }

    static func conversationID(_ key: String) -> String {
        UUID(uuidString: key) == nil ? key : key.lowercased()
    }

    public func durations(at now: Date) -> (working: TimeInterval?, waiting: TimeInterval?) {
        let end = ended ?? (phase.active ? now : updated)
        let wait = max(0, waitSeconds) + (waitingSince.map { max(0, end.timeIntervalSince($0)) } ?? 0)
        guard let began, began <= end else { return (nil, wait > 0 ? wait : nil) }
        let span = end.timeIntervalSince(began)
        return (max(0, span - wait), wait > 0 ? min(wait, span) : nil)
    }
}

public enum MemberFilter: String, CaseIterable, Sendable {
    case all = "全部"
    case main = "主任务"
    case collaboration = "协作中"
    case waiting = "待确认"
    case failure = "异常"
    public func includes(_ a: Agent) -> Bool {
        switch self {
        case .all: return true
        case .main: return a.phase == .busy && !a.isChild
        case .collaboration: return a.phase == .busy && a.isChild
        case .waiting: return a.phase == .waiting
        case .failure: return a.phase == .failed
        }
    }
}

public struct Snapshot: Equatable, Sendable {
    public var agents: [Agent]
    public var feeds: [Source: Feed]
    public var metrics: Metrics
    public var active: [Agent] { agents.filter { $0.phase.active } }
    public var waiting: Int { count(.waiting) }
    public var running: Int { count(.main) + count(.collaboration) }
    public func count(_ filter: MemberFilter) -> Int { agents.filter(filter.includes).count }
    public var workingFirst: Agent? {
        agents.filter { $0.phase == .busy }.min {
            ($0.orderTime, $0.id) < ($1.orderTime, $1.id)
        }
    }

    public init(_ entries: [Agent] = [], feeds: [Source: Feed] = [:], metrics: Metrics = Metrics()) {
        // 同一 Antigravity 会话在不同入口只占一席。同一时刻优先显示明确的待确认。
        var unique = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, next in
            if first.updated == next.updated, next.phase == .waiting { return next }
            return first.updated >= next.updated ? first : next
        })
        // Agent Speed v1.13.2 Engine/AgentParents.breakCycles (MIT). See ThirdParty/AgentSpeed.
        let children = unique.values.filter { $0.parent != nil && $0.parent != "?" }.map(\.id)
        for id in children.sorted(by: { $0.utf16.lexicographicallyPrecedes($1.utf16) }) {
            var seen = Set<String>()
            var current = id
            while let agent = unique[current], let parent = agent.parent, parent != "?" {
                guard seen.insert(current).inserted else {
                    unique[id]?.parent = nil
                    break
                }
                current = agent.source.agentID(parent)
            }
        }
        var childTitles: [String: Agent.SessionTitle] = [:]
        var sequence: [String: Int] = [:]
        for a in unique.values.filter({ $0.isChild && $0.title.isEmpty }).sorted(by: { $0.key < $1.key }) {
            guard let parent = a.parent, let title = unique[a.source.agentID(parent)]?.title, !title.isEmpty
            else { continue }
            let key = a.source.agentID(parent)
            sequence[key, default: 0] += 1
            childTitles[a.id] = .collaboration(parent: title, index: sequence[key]!)
        }
        agents = unique.values.map { a in
            var a = a
            if a.title.isEmpty { a.sessionTitle = childTitles[a.id] ?? .unnamed }
            return a
        }.sorted { a, b in
            if a.phase.priority != b.phase.priority { return a.phase.priority < b.phase.priority }
            if a.updated != b.updated { return a.updated > b.updated }
            return a.id < b.id
        }
        self.feeds = feeds
        self.metrics = metrics
    }
}
