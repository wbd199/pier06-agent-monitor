import Foundation

/// 客户端开关和目录决定读取范围，模型筛选决定显示哪些成员、汇总哪些用量。
/// 来源配置参考 Agent Speed 的 enabledSources 和 sourceLocations。
public struct ConnectionPlan: Codable, Equatable, Sendable {
    public var enabled: Set<Platform> = [.codex, .antigravity]
    public var models = Set(ModelFamily.allCases)
    public var includeOther = true
    public var locations: [Platform: String] = [:]
    public var sources: [Source] { Source.allCases.filter { enabled.contains($0.platform) } }
    public var platforms: [Platform] { Platform.allCases.filter(enabled.contains) }

    public init() {}
    public static func load(_ prefs: PreferenceStore) -> Self {
        guard let data = prefs.data(forKey: "connections.v1"),
            let plan = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return plan
    }
    public func save(_ prefs: PreferenceStore) {
        if let data = try? JSONEncoder().encode(self) { prefs.set(data, forKey: "connections.v1") }
    }

    public func accepts(_ platform: Platform, _ model: String) -> Bool {
        guard enabled.contains(platform) else { return false }
        if models.count == ModelFamily.allCases.count && includeOther { return true }
        let family = ModelFamily.identify(model) ?? (model.isEmpty ? platform.defaultFamily : nil)
        return family.map(models.contains) ?? includeOther
    }

    public func root(_ platform: Platform, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        let current = FileManager.default.homeDirectoryForCurrentUser
        let env = home.standardizedFileURL.path == current.standardizedFileURL.path
            ? ProcessInfo.processInfo.environment : [:]
        return root(platform, home: home, environment: env)
    }

    func root(_ platform: Platform, home: URL, environment: [String: String]) -> URL {
        func directory(_ path: String?) -> URL? {
            guard let path else { return nil }
            if path.hasPrefix("~/") {
                return home.appendingPathComponent(String(path.dropFirst(2)), isDirectory: true).standardizedFileURL
            }
            guard path.hasPrefix("/") else { return nil }
            return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        }
        if let custom = directory(locations[platform]) { return custom }
        let spec = platform.details
        let keys = platform == .minimax ? [spec.env, "MAVIS_DATA_DIR"] : [spec.env]
        for key in keys where !key.isEmpty {
            if let base = directory(environment[key]?.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return base.appendingPathComponent(spec.suffix, isDirectory: true).standardizedFileURL
            }
        }
        return home.appendingPathComponent(spec.root, isDirectory: true)
    }

    public func displayPath(_ platform: Platform) -> String {
        (root(platform).path as NSString).abbreviatingWithTildeInPath
    }
}

extension Platform {
    /// The storage layout decides how a client is read, independently of its quota support.
    enum Storage: Equatable {
        case indexed, journal, database(String)
    }

    var storage: Storage {
        switch self {
        case .codex, .antigravity: return .indexed
        case .openCode: return .database("opencode.db")
        case .zcode: return .database("db.sqlite")
        case .minimax: return .database("v2/sqlite/runtime-state.sqlite")
        case .claude, .deepSeek, .geminiCLI, .kimi, .qwen, .grok, .pi, .codeBuddy, .workBuddy:
            return .journal
        }
    }
}
