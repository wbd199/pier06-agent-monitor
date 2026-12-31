import Foundation

/// 工位和装扮用稳定的本地键关联，偏好中不保存原始标题、路径或会话 ID。
public func memberNumber(_ value: String) -> UInt64 {
    value.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
}

public struct Wardrobe: Sendable {
    public static let variants = 24
    public private(set) var outfits: [String: Int] = [:]
    public private(set) var remembered: [String: Int]
    private var roles: [String: Role] = [:]

    public init(remembered: [String: Int] = [:]) {
        self.remembered = remembered.filter { (0..<Self.variants).contains($0.value) }
    }
    private func memoryKey(_ agent: Agent) -> String {
        agent.role.rawValue + String(memberNumber(agent.id), radix: 16)
    }

    public mutating func arrange(_ cast: [Agent]) {
        var assigned: [String: Int] = [:]
        for role in Role.allCases {
            let group = cast.filter { $0.role == role }
            guard let first = group.first else { continue }
            let primary =
                group.first { roles[$0.id] == role && outfits[$0.id] == 0 }
                ?? group.first { remembered[memoryKey($0)] == 0 } ?? first
            assigned[primary.id] = 0
            var taken = Set([0])
            let others = group.filter { $0.id != primary.id }
            for a in others where roles[a.id] == role {
                guard let old = outfits[a.id], old > 0, taken.insert(old).inserted else { continue }
                assigned[a.id] = old
            }
            for a in others where assigned[a.id] == nil {
                if let previous = remembered[memoryKey(a)], previous > 0, taken.insert(previous).inserted {
                    assigned[a.id] = previous
                }
            }
            for a in others where assigned[a.id] == nil {
                let number =
                    (1..<Self.variants).first { !taken.contains($0) }
                    ?? (1 + Int(memberNumber(a.id) % UInt64(Self.variants - 1)))
                assigned[a.id] = number
                taken.insert(number)
            }
        }
        outfits = assigned
        roles = Dictionary(uniqueKeysWithValues: cast.map { ($0.id, $0.role) })
        if remembered.count > 2048 { remembered = [:] }
        for a in cast { remembered[memoryKey(a)] = assigned[a.id] }
    }
}

/// 主会话持有工位，离座或等待确认时仍保留归属。
public struct Seating: Sendable {
    public static let capacity = 6
    public private(set) var seats: [String?] = Array(repeating: nil, count: capacity)
    public private(set) var queue: [String] = []
    public private(set) var departures: [String: Date] = [:]
    public private(set) var cast: [Agent] = []
    public private(set) var wardrobe: Wardrobe
    private var initial: [String]
    private var seen: [String: Agent] = [:]
    private var leftQueue: Set<String> = []
    private var hasLoaded = false

    public var present: Set<String> { Set(cast.map(\.id)) }
    public var savedSeats: [String] { seats.map { $0.map { String(memberNumber($0), radix: 16) } ?? "" } }
    public init(remembered: [String: Int] = [:], savedSeats: [String] = []) {
        wardrobe = Wardrobe(remembered: remembered)
        initial = savedSeats
    }

    public mutating func update(_ snapshot: Snapshot, now: Date = Date()) {
        update(members: snapshot.agents, now: now)
    }

    public mutating func update(members all: [Agent], now: Date) {
        let mains = all.filter { !$0.isChild }
        // A late parent ID can move a queued or departing member into the child cast.
        let agents = Dictionary(uniqueKeysWithValues: mains.map { ($0.id, $0) })
        let working = mains.filter(\.holdsSeat).sorted { ($0.orderTime, $0.id) < ($1.orderTime, $1.id) }
        let inactive = mains.filter { !$0.holdsSeat }.sorted {
            if $0.updated != $1.updated { return $0.updated > $1.updated }
            return $0.id < $1.id
        }
        let starting = !hasLoaded
        if !all.isEmpty { hasLoaded = true }
        if starting && initial.count == Self.capacity {
            let eligible = Set((working + inactive).prefix(Self.capacity).map(\.id))
            for a in mains where eligible.contains(a.id) {
                if let index = initial.firstIndex(of: String(memberNumber(a.id), radix: 16)) { seats[index] = a.id }
            }
        }
        for i in seats.indices {
            if let id = seats[i], agents[id] == nil { seats[i] = nil }
        }
        departures = departures.filter { $0.value > now && agents[$0.key]?.holdsSeat == false }
        leftQueue = leftQueue.filter { id in
            guard let a = agents[id], !a.holdsSeat else { return false }
            return a.turn == seen[id]?.turn && a.began == seen[id]?.began
        }
        for id in queue where agents[id]?.holdsSeat == false {
            departures[id] = now.addingTimeInterval(6)
            leftQueue.insert(id)
        }
        queue.removeAll { agents[$0]?.holdsSeat != true || seats.contains($0) }
        for a in working where !seats.contains(a.id) && !queue.contains(a.id) { queue.append(a.id) }

        func freeSeat(_ current: [String?]) -> Int? {
            if let i = current.firstIndex(of: nil) { return i }
            // 让位顺序取决于空闲开始时间，休闲动作不影响排序。
            return current.indices.filter { index in
                guard let id = current[index] else { return true }
                return agents[id]?.holdsSeat == false
            }.min { lhs, rhs in
                let a = current[lhs].flatMap { agents[$0]?.updated } ?? .distantPast
                let b = current[rhs].flatMap { agents[$0]?.updated } ?? .distantPast
                return a == b ? lhs < rhs : a < b
            }
        }
        while !queue.isEmpty, let i = freeSeat(seats) {
            seats[i] = queue.removeFirst()
        }
        // 启动时补齐最近六位。两次快照间完成的短回合也视为一次新开工。
        for a in inactive where !seats.contains(a.id) && !leftQueue.contains(a.id) {
            if let empty = seats.firstIndex(of: nil) {
                seats[empty] = a.id
                continue
            }
            let previous = seen[a.id]
            let isNewTurn = previous == nil || a.turn != previous?.turn || a.began != previous?.began
            guard isNewTurn, let i = freeSeat(seats), let other = seats[i].flatMap({ agents[$0] }),
                a.updated > other.updated
            else { continue }
            seats[i] = a.id
        }
        let occupied = seats.compactMap { $0 }.compactMap { agents[$0] }
        let extra = (queue + departures.keys.sorted()).compactMap { agents[$0] }
        let children = all.filter {
            $0.isChild && ($0.holdsSeat || ($0.phase == .failed && now.timeIntervalSince($0.updated) < 10))
        }
        cast = occupied + extra + children
        wardrobe.arrange(cast)
        seen = agents
    }
}
