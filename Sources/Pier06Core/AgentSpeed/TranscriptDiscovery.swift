// From zoefix/agent-speed v1.13.2 (MIT). See ThirdParty/AgentSpeed.
// IO/TranscriptDiscovery.swift, limited to the formats Pier 06 reads.
import Foundation

enum TranscriptNames: Equatable, Sendable {
    case codexSession
    case antigravityDatabase
    case local(Platform)

    func matches(_ name: String) -> Bool {
        switch self {
        case .codexSession: return name.hasSuffix(".jsonl") || name.hasSuffix(".jsonl.zst")
        case .antigravityDatabase: return Self.isConversationDatabase(name)
        case .local(let p):
            switch p {
            case .deepSeek:
                return name == "session.jsonl.zstd" || name == "session.jsonl"
                    || name.range(of: #"^session\.v[0-9]+\.jsonl(\.zstd)?$"#, options: .regularExpression) != nil
            case .kimi: return name == "wire.jsonl"
            case .grok: return name == "updates.jsonl"
            case .qwen: return name == "thread-events.jsonl"
            case .geminiCLI: return name.hasSuffix(".jsonl") || name.hasSuffix(".json")
            default: return !name.hasPrefix(".") && name.hasSuffix(".jsonl")
            }
        }
    }

    func acceptsFiles(inDirectoryAtDepth depth: Int) -> Bool {
        self != .antigravityDatabase || depth == 0
    }

    func descends(into name: String, fromDepth depth: Int) -> Bool {
        if self == .antigravityDatabase { return false }
        guard case .local(let platform) = self else { return true }
        if name.hasPrefix(".") { return false }
        switch platform {
        case .codeBuddy, .workBuddy:
            return (depth == 0 && name != "cloud") || depth == 1 || (depth == 2 && name == "subagents")
        case .geminiCLI: return depth == 0 || (depth == 1 && name == "chats") || depth == 2
        case .kimi: return depth < 4 && (depth != 2 || name == "agents")
        case .qwen: return depth < 5 && (depth != 1 || name == "projects" || name == "sessions")
        case .grok: return depth < 2
        default: return true
        }
    }

    /// 8-4-4-4-12 hexadecimal digits (any case) followed by `.db`.
    static func isConversationDatabase(_ name: String) -> Bool {
        let bytes = Array(name.utf8)
        guard bytes.count == 39, bytes.suffix(3).elementsEqual(".db".utf8) else { return false }
        for (index, byte) in bytes.prefix(36).enumerated() {
            if index == 8 || index == 13 || index == 18 || index == 23 {
                guard byte == UInt8(ascii: "-") else { return false }
            } else {
                let isHex = (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
                    || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains(byte)
                    || (UInt8(ascii: "A")...UInt8(ascii: "F")).contains(byte)
                guard isHex else { return false }
            }
        }
        return true
    }
}

struct DiscoveredFile {
    let path: String
    let stat: FileStat
}

enum TranscriptDiscovery {
    static let maxDepth = 6
    static let maxFiles = 20_000

    /// Removes trailing slashes so agent ids are stable.
    static func normalizedRoot(_ path: String) -> String {
        var root = path
        while root.count > 1, root.hasSuffix("/") { root.removeLast() }
        return root
    }

    /// Keeps the `limit` most recently modified files.
    static func mostRecent(_ files: [DiscoveredFile], limit: Int = maxFiles) -> [DiscoveredFile] {
        guard files.count > limit else { return files }
        return Array(files.sorted { lhs, rhs in
            lhs.stat.modifiedNs != rhs.stat.modifiedNs ? lhs.stat.modifiedNs > rhs.stat.modifiedNs : lhs.path < rhs.path
        }.prefix(limit))
    }
}
