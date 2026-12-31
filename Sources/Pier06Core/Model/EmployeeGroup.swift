import Foundation

public enum EmployeeMode: String, CaseIterable, Sendable {
    case session, project, client
}

/// 在去重、来源与模型过滤之后合并。分组仅决定在场角色，不改动任务和用量快照。
public struct EmployeeGroup: Sendable {
    public let employee: Agent
    public let sessions: [Agent]
    public let running: Int
    public let waiting: Int
    public let failures: Int

    public static func make(_ snapshot: Snapshot, mode: EmployeeMode) -> [String: EmployeeGroup] {
        guard mode != .session else { return [:] }
        let all = snapshot.agents
        let lookup = mode == .project ? Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) }) : [:]
        var buckets = [String: [Agent]]()
        var labels = [String: String]()
        var projectCounts = [Platform: [String: Int]]()
        for a in all {
            let key: String
            let label: String
            if mode == .client {
                key = "client/" + a.source.platform.rawValue
                label = a.source.brand
            } else {
                // 无工作目录的协作者跟随主会话。Snapshot 已断开父子循环。
                var owner = a
                while owner.workspaceID == nil, let parent = owner.parent, parent != "?",
                      let next = lookup[owner.source.agentID(parent)] {
                    owner = next
                }
                // 同一目录在不同客户端各占一个工位，Antigravity 的多个入口仍共用平台标识。
                if let directory = owner.workspaceID {
                    let identity = owner.source.agentID(String(directory))
                    key = "project/" + String(memberNumber(identity), radix: 16)
                    label = owner.project
                } else if !owner.project.isEmpty {
                    key = "name/" + String(memberNumber(owner.source.agentID(owner.project)), radix: 16)
                    label = owner.project
                } else {
                    key = "unassigned/" + owner.source.platform.rawValue
                    label = "未归属"
                }
                if labels[key] == nil {
                    projectCounts[owner.source.platform, default: [:]][label, default: 0] += 1
                }
            }
            buckets[key, default: []].append(a)
            labels[key] = label
        }
        var result = [String: EmployeeGroup]()
        for (key, members) in buckets {
            var label = labels[key]!
            if key.hasPrefix("project/"), (projectCounts[members[0].source.platform]?[label] ?? 0) > 1 {
                label += " · " + key.suffix(3).uppercased()
            }
            result[key] = EmployeeGroup(id: key, label: label, sessions: members)
        }
        return result
    }

    private init(id: String, label: String, sessions: [Agent]) {
        self.sessions = sessions
        let busy = sessions.filter { $0.phase == .busy }
        let pending = sessions.filter { $0.phase == .waiting }
        running = busy.count
        waiting = pending.count
        failures = sessions.filter { $0.phase == .failed }.count
        func earliest(_ members: [Agent]) -> Agent? {
            members.min { ($0.orderTime, $0.id) < ($1.orderTime, $1.id) }
        }
        // 工作时保持最早开工者的模型。问号和异常独立显示，避免掩盖同组其他会话。
        let latest = sessions.max { $0.updated < $1.updated }!
        var representative = earliest(busy) ?? earliest(pending)
            ?? sessions.first(where: \.uncertain) ?? sessions.first(where: { $0.phase == .failed }) ?? latest
        representative.employeeID = id
        representative.project = label
        representative.parent = nil
        representative.updated = latest.updated
        if let server = busy.first(where: \.workingAtServer) {
            representative.action = server.action
        } else if busy.contains(where: { $0.isChild || $0.action == "协作" }) {
            representative.action = "协作"
        }
        employee = representative
    }

    public var alert: Phase? { waiting > 0 ? .waiting : (failures > 0 ? .failed : nil) }
}
