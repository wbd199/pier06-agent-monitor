import Foundation
import Pier06Core

/// 坐标是人物脚下或桌边的锚点。占座与此时在房间里的位置互相独立。
enum Place: Equatable, Hashable {
    case desk(Int)
    case coffee, arcade, reading, treadmill, stretch, lounge, fishing
    case meeting(Int)
    case server(Int)
    case support(Int)
    case roaming(Int)
    case chat(Int)
    case exit

    var point: CGPoint {
        switch self {
        case .desk(let i): return Stage.desks[i]
        case .coffee: return CGPoint(x: 1289, y: 424)
        case .arcade: return CGPoint(x: 337, y: 602)
        case .reading: return CGPoint(x: 291, y: 823)
        case .treadmill: return CGPoint(x: 1346, y: 682)
        case .stretch: return CGPoint(x: 1256, y: 800)
        case .lounge: return CGPoint(x: 659, y: 839)
        case .fishing: return CGPoint(x: 882, y: 846)
        case .meeting(let i):
            let points = [
                CGPoint(x: 192, y: 337), CGPoint(x: 113, y: 456), CGPoint(x: 362, y: 404), CGPoint(x: 252, y: 454),
            ]
            return points[i % points.count]
        case .server(let i): return CGPoint(x: 1091 + CGFloat(i % 2) * 108, y: 381 + CGFloat(i % 2) * 54)
        case .support(let i):
            let spots = [
                CGPoint(x: 1125, y: 556), CGPoint(x: 406, y: 545), CGPoint(x: 919, y: 819),
                CGPoint(x: 626, y: 819), CGPoint(x: 767, y: 819), CGPoint(x: 1407, y: 515),
                CGPoint(x: 354, y: 805), CGPoint(x: 1066, y: 833), CGPoint(x: 1184, y: 826),
                CGPoint(x: 1290, y: 559), CGPoint(x: 1355, y: 812), CGPoint(x: 213, y: 807),
                CGPoint(x: 127, y: 607), CGPoint(x: 1418, y: 668), CGPoint(x: 289, y: 643),
                CGPoint(x: 1297, y: 417), CGPoint(x: 1110, y: 397), CGPoint(x: 500, y: 822),
            ]
            if i < spots.count { return spots[i] }
            // 极繁忙时将额外协作成员错开放到各条通道，始终保留单独的角色和点击入口。
            let n = i - spots.count
            let x = CGFloat(150 + (n % 12) * 111 + ((n / 12) % 2) * 38)
            return CGPoint(x: x, y: CGFloat(470 + ((n / 12) % 3) * 146 + (n % 3) * 12))
        case .roaming(let i):
            let places = [
                CGPoint(x: 1120, y: 695), CGPoint(x: 406, y: 678), CGPoint(x: 696, y: 817),
                CGPoint(x: 1199, y: 435), CGPoint(x: 410, y: 408), CGPoint(x: 1244, y: 685),
            ]
            if i < places.count { return places[i] }
            return Place.support(i - places.count).point
        case .chat(let i): return CGPoint(x: i == 0 ? 1129 : 1254, y: i == 0 ? 555 : 573)
        case .exit: return CGPoint(x: 1439, y: 527)
        }
    }
    var label: String {
        switch self {
        case .desk: return L("place.desk")
        case .coffee: return L("place.coffee")
        case .arcade: return L("place.arcade")
        case .reading: return L("place.reading")
        case .treadmill: return L("place.treadmill")
        case .stretch: return L("place.stretch")
        case .lounge: return L("place.lounge")
        case .fishing: return L("place.fishing")
        case .meeting: return L("place.meeting")
        case .server: return L("place.server")
        case .support: return L("place.support")
        case .roaming: return L("place.roaming")
        case .chat: return L("place.chat")
        case .exit: return L("place.exit")
        }
    }
    var seat: Int? {
        if case .desk(let i) = self { return i }
        return nil
    }
    static let leisure: [Place] = [.coffee, .reading, .fishing, .arcade, .treadmill, .lounge, .stretch]
}

struct Movement {
    var place: Place
    var point: CGPoint
    var route: [CGPoint] = []
    var back = false
    private(set) var facingFront = false
    var facingLeft = false
    var arrived: Double
    var nextBreak: Double
    var trips = 0
    var phaseBegan: Double
    var deskGesture: DeskGesture?
    var stridePhase: CGFloat = 0
    var strideFrame: Int { Int(stridePhase / 15) % 4 }
    private(set) var shiftSeat: Int?
    var chairBlend: CGFloat {
        guard isWalking, let shiftSeat else { return 0 }
        let seat = Stage.desks[shiftSeat]
        return max(0, 1 - hypot(point.x - seat.x, point.y - seat.y) / 26)
    }
    var isWalking: Bool { !route.isEmpty }
    var routeLength: CGFloat {
        var length: CGFloat = 0, previous = point
        for step in route {
            length += hypot(step.x - previous.x, step.y - previous.y)
            previous = step
        }
        return length
    }

    init(_ place: Place, now: Double, agent: Agent) {
        self.place = place
        point = place.point
        arrived = now
        nextBreak = now + 11 + Double(memberNumber(agent.id) % 37)
        phaseBegan = now
    }

    mutating func head(to destination: Place, at time: Double, immediate: Bool = false) {
        deskGesture = nil
        shiftSeat = nil
        if immediate {
            place = destination
            point = destination.point
            route = []
            arrived = time
            return
        }
        guard destination != place else { return }
        let old = place
        place = destination
        route = []
        let target = destination.point
        // 角色走两列工位之间的通道，再从外侧拐去各自的目的地。
        if let i = old.seat, abs(point.x - old.point.x) < 48 && abs(point.y - old.point.y) < 45 {
            let gap: CGFloat
            switch i % 3 {
            case 0: gap = 443
            case 2: gap = 1096
            default: gap = target.x < 768 ? 664 : 868
            }
            route.append(CGPoint(x: gap, y: point.y))
        }
        let begin = route.last ?? point
        // 四条纵向过道连通桌组和露台。先退出茶水间、跑步机或会议区再横穿。
        func portal(_ place: Place, _ position: CGPoint, fromLeft: Bool) -> CGPoint {
            switch place {
            case .desk(let i):
                let x: CGFloat = i % 3 == 1 ? (fromLeft ? 664 : 868) : (i % 3 == 0 ? 430 : 1103)
                return CGPoint(x: x, y: position.y)
            case .coffee: return CGPoint(x: 1120, y: 469)
            case .server: return CGPoint(x: 1111, y: 421)
            case .reading: return CGPoint(x: 403, y: 760)
            case .arcade: return CGPoint(x: 410, y: 607)
            case .treadmill, .stretch: return CGPoint(x: 1117, y: 642)
            case .meeting: return CGPoint(x: 415, y: 437)
            case .exit: return CGPoint(x: 1119, y: 515)
            case .lounge, .fishing: return CGPoint(x: 767, y: Stage.frontAisleY)
            default:
                if position.x < 380 { return CGPoint(x: 407, y: position.y) }
                if position.x > 1160 { return CGPoint(x: 1115, y: position.y) }
                return position
            }
        }
        func step(_ p: CGPoint) {
            let last = route.last ?? point
            if hypot(last.x - p.x, last.y - p.y) > 2 { route.append(p) }
        }
        let from: CGPoint
        if !route.isEmpty || hypot(begin.x - old.point.x, begin.y - old.point.y) > 50 {
            from = begin
        } else {
            from = portal(old, begin, fromLeft: target.x < 768)
        }
        let to = portal(destination, target, fromLeft: from.x < 768)
        if case .meeting(let i) = old, i == 1 { step(CGPoint(x: 226, y: 440)) }
        step(from)
        if max(from.x, to.x) > 462 && min(from.x, to.x) < 1050 && abs(from.x - to.x) > 44 {
            // 给原画身高、抬脚和前排桌牌留足空间，再沿横向过道移动。
            step(CGPoint(x: from.x < 465 ? 414 : from.x, y: Stage.frontAisleY))
            step(CGPoint(x: to.x < 465 ? 414 : to.x, y: Stage.frontAisleY))
        }
        step(to)
        if case .meeting(let i) = destination, i == 1 { step(CGPoint(x: 226, y: 440)) }
        step(target)
        if route.isEmpty {
            point = target
            arrived = time
        }
    }

    // 换班共用两排桌子之间的横道。先从室内位置规划到门外，进门时反向走同一条路。
    fileprivate mutating func prepareShift(entering: Bool, seed: UInt64, resumingAt current: CGPoint? = nil) {
        let door = Place.exit.point
        let end = current ?? CGPoint(x: Stage.bounds.maxX + 8, y: door.y)
        let aisleY = CGFloat(488 + (seed >> 12) % 32)
        shiftSeat = isWalking ? nil : place.seat
        if current == nil && !isWalking { stridePhase = seed.isMultiple(of: 2) ? 15 : 45 }
        var path = [point]
        func via(_ x: CGFloat, _ y: CGFloat) {
            let last = path.last!
            if hypot(last.x - x, last.y - y) > 2 { path.append(CGPoint(x: x, y: y)) }
        }
        if let seat = Stage.desks.firstIndex(where: { abs(point.x - $0.x) < 88 && abs(point.y - $0.y) < 42 }) {
            let gap: CGFloat = [664, 868, 1096][seat % 3]
            via(gap, point.y)
            via(gap, aisleY)
        } else if point.x < 415 {
            if point.y > 700 { via(403, 760) }
            if point.y < 460 { via(415, 437) }
            via(415, aisleY)
        } else if point.y > 635 {
            if point.x < 1096 { via(1119, Stage.frontAisleY) }
            if point.x > 1190 { via(1119, 642) }
            via(1119, aisleY)
        } else if point.x < 1119 {
            via(point.x, aisleY)
        }
        if point.x < 1119 && end.x > 1198 { via(1198, aisleY) }
        if point.x < door.x && end.x > door.x { via(door.x, door.y) }
        via(end.x, end.y)
        guard path.count > 1 else { route = []; return }
        if entering {
            path.reverse()
            point = end
        } else {
            place = .exit
        }
        facingLeft = entering
        back = false
        facingFront = false
        route = []
        // 每个转角只在规划时算一次二次贝塞尔曲线，短路段不超过一半。
        for i in 1..<(path.count - 1) {
            let corner = path[i]
            func tangent(toward p: CGPoint) -> CGPoint {
                let dx = p.x - corner.x, dy = p.y - corner.y
                let fraction = min(0.45, 40 / hypot(dx, dy))
                return CGPoint(x: corner.x + dx * fraction, y: corner.y + dy * fraction)
            }
            let a = tangent(toward: path[i - 1]), b = tangent(toward: path[i + 1])
            for j in 0...4 {
                let t = CGFloat(j) / 4, u = 1 - t
                route.append(CGPoint(x: u * u * a.x + 2 * u * t * corner.x + t * t * b.x,
                                     y: u * u * a.y + 2 * u * t * corner.y + t * t * b.y))
            }
        }
        route.append(path.last!)
    }

    mutating func step(_ dt: Double, time: Double, pace: CGFloat) {
        guard isWalking else { return }
        var distance: CGFloat = CGFloat(dt) * pace
        while distance > 0 && !route.isEmpty {
            let goal = route[0]
            let dx = goal.x - point.x
            let dy = goal.y - point.y
            if abs(dx) > 1 { facingLeft = dx < 0 }
            // 到机柜最后一段的纵横距离恰为 2:1，舍入误差不应让背面和侧面交替闪动。
            back = dy < 0 && -dy + 0.001 >= abs(dx) * 2
            facingFront = dy > 0 && dy + 0.001 >= abs(dx) * 2
            let length = hypot(dx, dy)
            stridePhase += min(distance, length)
            if length <= distance + 1e-7 {
                point = goal
                route.removeFirst()
                distance -= length
                if route.isEmpty {
                    arrived = time
                    back = false
                }
            } else {
                point.x += distance * dx / length
                point.y += distance * dy / length
                break
            }
        }
    }
}

/// 用实际走过的时间计算位移。离座缓起，落座前收步，穿过门口时保持匀速。
private struct ShiftWalk {
    let pace: CGFloat
    let start: Double
    let duration: Double
    private let ramp: Double

    // 每个人保持自己的步速和出门间隔。协作者特别多时，限制门外排队的总时长。
    static func gap(after id: String, count: Int) -> Double {
        min(0.82 + Double((memberNumber(id) >> 4) % 29) / 100, 13 / Double(count))
    }

    init(id: String, length: CGFloat, earliest: Double, clearAt: Double = 0) {
        pace = CGFloat(163 + memberNumber(id) % 13)
        let cruise = Double(length / pace)
        ramp = min(0.46, cruise)
        duration = cruise + ramp / 2
        start = max(earliest, clearAt - duration)
    }

    func advance(_ movement: inout Movement, by delta: Double, time: Double) {
        let t = time - start
        guard t > 0 else { return }
        // 对速度曲线积分，10 fps 和低电量模式的 5 fps 沿用相同的步距与到达时间。
        func eased(_ s: Double) -> Double {
            s < ramp ? s * s / (2 * ramp) : s - ramp / 2
        }
        let from = max(0, t - delta)
        let to = min(duration, t)
        let dt = movement.place == .exit
            ? eased(to) - eased(from)
            : eased(duration - from) - eased(duration - to)
        movement.step(dt, time: time, pace: pace)
    }
}

final class Choreography {
    private(set) var visitors: [String: Movement] = [:]
    private(set) var seconds: Double = 0
    // 老员工只保留临时行走姿态。新一班等出口清空后，使用当时最新的工位安排。
    private(set) var departing: [Actor] = []
    private var exits: [String: (walk: ShiftWalk, movement: Movement)] = [:]
    private var arrivals: [String: ShiftWalk] = [:]
    var arrivingCount: Int { arrivals.count }
    func isArriving(_ id: String) -> Bool { arrivals[id] != nil }
    var changingShift: Bool { !departing.isEmpty || !arrivals.isEmpty }
    func passingDoor(_ actor: Actor) -> Bool {
        actor.movement.isWalking && actor.spot.x > 1320
            && (actor.movement.place == .exit || arrivals[actor.id] != nil)
    }
    private var previous: [String: Phase] = [:]
    private var nextPlan: Double = 0
    private var nextChat: Double = 65
    private var chatEnd: Double = 0
    private var chat: [String] = []
    var reduced = false
    var initialScene: [String: Place] = [:]

    func reset() {
        visitors.removeAll()
        previous.removeAll()
        arrivals.removeAll()
        exits.removeAll()
        departing.removeAll()
        chat = []
        nextChat = seconds + 65
        nextPlan = 0
    }

    func changeShift(from actors: [Actor], to seating: Seating) {
        // 离场途中连点只改最终去向，避免让已经走到门口的人折返。
        if !reduced && !departing.isEmpty { return }
        let wasEntering = !arrivals.isEmpty
        reset()
        if !reduced {
            departing = actors.filter { $0.spot.x < 1470 && $0.frame.intersects(Stage.bounds) }
            var routes = [(id: String, movement: Movement, length: CGFloat)]()
            for actor in departing {
                var m = actor.movement
                m.prepareShift(entering: false, seed: actor.salt)
                routes.append((actor.id, m, m.routeLength))
            }
            // 按路程安排出发时间，先让靠近出口的人通过，避免几位员工叠在门口。
            var available = seconds
            let ordered = routes.sorted { $0.length == $1.length ? $0.id < $1.id : $0.length < $1.length }
            for (i, route) in ordered.enumerated() {
                let earliest = seconds + Double(min(i, 6)) * 0.21
                let walk = ShiftWalk(id: route.id, length: route.length, earliest: earliest, clearAt: available)
                exits[route.id] = (walk, route.movement)
                available = walk.start + walk.duration + ShiftWalk.gap(after: route.id, count: ordered.count)
            }
        }
        if departing.isEmpty {
            plan(seating)
            if !reduced && wasEntering { enter() }
        }
    }

    private func enter() {
        // 走得最远的员工先入场，避免后到的员工从先到的桌牌前穿过。
        var lengths = [(id: String, length: CGFloat)]()
        for id in visitors.keys {
            guard var movement = visitors[id] else { continue }
            movement.prepareShift(entering: true, seed: memberNumber(id))
            lengths.append((id, movement.routeLength))
            visitors[id] = movement
        }
        let ordered = lengths.sorted { $0.length == $1.length ? $0.id < $1.id : $0.length > $1.length }
        var next = seconds
        for route in ordered {
            arrivals[route.id] = ShiftWalk(id: route.id, length: route.length, earliest: next)
            next += ShiftWalk.gap(after: route.id, count: ordered.count)
        }
    }

    func advance(by delta: Double, seating: Seating) {
        if reduced { return }
        seconds += delta
        if !departing.isEmpty {
            for i in departing.indices {
                let id = departing[i].id
                guard let exit = exits[id], seconds > exit.walk.start else { continue }
                if departing[i].movement.place != .exit {
                    departing[i].movement = exit.movement
                }
                exit.walk.advance(&departing[i].movement, by: delta, time: seconds)
                if !departing[i].movement.isWalking { exits[id] = nil }
            }
            departing.removeAll { exits[$0.id] == nil }
            if departing.isEmpty {
                plan(seating)
                enter()
            }
            return
        }
        if seconds >= nextPlan || !seating.departures.isEmpty {
            plan(seating)
        }
        for id in visitors.keys {
            if let walk = arrivals[id], var m = visitors[id] {
                walk.advance(&m, by: delta, time: seconds)
                visitors[id] = m
                if !m.isWalking { arrivals[id] = nil }
                continue
            }
            let speed: CGFloat = 142 + CGFloat(memberNumber(id) % 34)
            visitors[id]?.step(delta, time: seconds, pace: speed)
        }
    }

    func plan(_ seating: Seating) {
        if reduced && changingShift { reset() }
        guard departing.isEmpty else { return }
        nextPlan = seconds + 0.8
        let live = seating.present
        if !arrivals.isEmpty { arrivals = arrivals.filter { live.contains($0.key) } }
        visitors = visitors.filter { live.contains($0.key) }
        let members = seating.cast
        let seatIndices = Dictionary(
            uniqueKeysWithValues: seating.seats.enumerated().compactMap { i, id in id.map { ($0, i) } })
        let children = members.filter { $0.isChild && $0.phase.active }
        let parents = Set(children.compactMap { child in child.parent.map(child.source.agentID) })
        let chatting = members.filter { $0.phase == .idle && seatIndices[$0.id] != nil }
        if chatEnd <= seconds || !Set(chat).isSubset(of: Set(chatting.map(\.id))) {
            chat.removeAll()
        }
        if !reduced, chat.count == 0, seconds >= nextChat, chatting.count >= 2, seating.queue.isEmpty {
            let offset = Int(seconds / 15) % chatting.count
            chat = [chatting[offset].id, chatting[(offset + 1) % chatting.count].id]
            chatEnd = seconds + 19
            nextChat = seconds + 128
        }

        var destinations = [String: Place]()
        var others = 0
        var occupied = Set<Place>()
        func free(_ place: Place) -> Bool {
            let p = place.point
            return !occupied.contains { other in
                let q = other.point
                return abs(p.x - q.x) < 108 && abs(p.y - q.y) < 116
            }
        }
        func support() -> Place {
            while !free(.support(others)) && others < 50 { others += 1 }
            defer { others += 1 }
            return .support(others)
        }
        func join(_ previous: Place?) -> Place {
            if case .meeting(let i) = previous, free(.meeting(i)) { return .meeting(i) }
            if let place = (0..<4).map(Place.meeting).first(where: free) { return place }
            if case .support(let i) = previous, free(.support(i)) { return .support(i) }
            return support()
        }
        let workers = members.filter { $0.holdsSeat || $0.isChild }.sorted { a, b in
            func rank(_ member: Agent) -> Int {
                if member.phase == .waiting || member.uncertain { return 0 }
                if member.workingAtServer { return 1 }
                if !member.isChild && parents.contains(member.id) { return 2 }
                if member.isChild { return 3 }
                if seatIndices[member.id] != nil { return 4 }
                return 5
            }
            return (rank(a), a.began ?? .distantPast, a.id) < (rank(b), b.began ?? .distantPast, b.id)
        }
        for a in workers {
            let id = a.id
            let target: Place
            if a.phase == .waiting || a.uncertain {
                if let previous = visitors[id], !previous.isWalking, free(previous.place) {
                    target = previous.place
                } else if let i = seatIndices[id] {
                    target = .desk(i)
                } else {
                    target = support()
                }
            } else if a.workingAtServer, let server = (0..<2).map(Place.server).first(where: free) {
                target = server
            } else if a.isChild || parents.contains(id) || a.action == "协作" {
                target = join(visitors[id]?.place)
            } else if a.recentServerWork, let server = (0..<2).map(Place.server).first(where: free) {
                target = server
            } else if let i = seatIndices[id] {
                target = .desk(i)
            } else if !arrivals.isEmpty, let previous = visitors[id]?.place,
                      case .roaming = previous, free(previous) {
                // 换班中途不轮换等座位置，避免刚进门就因定时轮转而折返。
                target = previous
            } else {
                let index = seating.queue.firstIndex(of: id) ?? 0
                let rotation = (index + Int(seconds / 13)) % 6
                target = (0..<6).map { Place.roaming((rotation + $0) % 6) }.first(where: free) ?? support()
            }
            destinations[id] = target
            occupied.insert(target)
        }
        let initial = visitors.isEmpty
        var leisureMoves = 0
        var away = 0
        for a in members where a.phase == .idle {
            if let p = visitors[a.id], p.place.seat == nil && Place.leisure.contains(p.place) {
                occupied.insert(p.place)
                away += 1
            }
            if visitors[a.id]?.isWalking == true { leisureMoves += 1 }
        }
        let allowedAway = min(3, max(1, (chatting.count + 1) / 2))
        for (i, a) in members.enumerated() {
            let id = a.id
            let seed = memberNumber(id)
            let preferred = Int(seed % UInt64(Place.leisure.count))
            let movement = visitors[id]
            let home: Place = seatIndices[id].map { Place.desk($0) } ?? .support(i)
            var target = destinations[id] ?? home
            if seating.departures[id] != nil {
                if let m = movement, Place.leisure.contains(m.place) {
                    target = m.place
                } else {
                    let point = movement?.point ?? Place.exit.point
                    func distance(_ p: Place) -> CGFloat { hypot(p.point.x - point.x, p.point.y - point.y) }
                    target =
                        Place.leisure.filter { !occupied.contains($0) }.min { distance($0) < distance($1) }
                        ?? .lounge
                }
                occupied.insert(target)
            } else if let partner = chat.firstIndex(of: id) {
                target = .chat(partner)
            } else if a.phase == .idle, seatIndices[id] != nil {
                if let m = movement, Place.leisure.contains(m.place) {
                    if seconds < m.nextBreak || m.isWalking || leisureMoves > 0 {
                        target = m.place
                    } else {
                        leisureMoves += 1
                    }
                } else if initial && away < allowedAway
                    && ((seed % 4 == 0) || i == 3 || (i == members.count - 1 && away == 0))
                {
                    target = nextZone(preferred, occupied)
                    occupied.insert(target)
                    away += 1
                } else if let m = movement, seconds >= m.nextBreak, !m.isWalking,
                    away < allowedAway && leisureMoves == 0
                {
                    let offset = m.trips % 3 == 0 ? m.trips / 3 : 0
                    target = nextZone((preferred + offset) % Place.leisure.count, occupied)
                    occupied.insert(target)
                    away += 1
                    leisureMoves += 1
                }
            }
            if initial, let override = initialScene[id] { target = override }
            if var m = movement {
                if target != m.place {
                    if let walk = arrivals[id], m.point.x >= 1198 || (488...527).contains(m.point.y) {
                        // 仍在门口或中央过道时换任务，保留脚下位置、步相和未到的入场时间。
                        let current = m.point
                        m.head(to: target, at: seconds, immediate: true)
                        m.prepareShift(entering: true, seed: seed, resumingAt: current)
                        arrivals[id] = ShiftWalk(id: id, length: m.routeLength, earliest: max(seconds, walk.start))
                    } else {
                        arrivals[id] = nil
                        m.head(to: target, at: seconds, immediate: reduced)
                    }
                    m.trips += 1
                    m.nextBreak = seconds + 22 + Double((seed &+ UInt64(m.trips * 13)) % 37)
                } else if reduced && m.isWalking {
                    m.head(to: target, at: seconds, immediate: true)
                }
                if previous[id] != a.phase { m.phaseBegan = seconds }
                visitors[id] = m
            } else {
                var m = Movement(target, now: seconds, agent: a)
                if !initial && !reduced && (a.isChild || a.phase == .busy) {
                    if case .meeting = target {
                        // 临时协作者可从会议区左侧入场，不必从另一边穿过整间屋。
                        m.point = CGPoint(x: 98, y: 426)
                        m.route = [CGPoint(x: 172, y: 417), target.point]
                    } else {
                        m = Movement(.exit, now: seconds, agent: a)
                        m.head(to: target, at: seconds)
                    }
                }
                visitors[id] = m
            }
        }
        previous = Dictionary(uniqueKeysWithValues: members.map { ($0.id, $0.phase) })
        for id in seating.seats.compactMap({ $0 }) {
            guard let movement = visitors[id] else { continue }
            guard !reduced, previous[id] == .busy, !movement.isWalking, movement.place.seat != nil else {
                if movement.deskGesture != nil { visitors[id]?.deskGesture = nil }
                continue
            }
            if let current = movement.deskGesture, current.end > seconds { continue }
            let reserved = seating.seats.compactMap { $0.flatMap { visitors[$0]?.deskGesture?.start } }
            visitors[id]?.deskGesture = DeskGesture.next(after: movement.deskGesture, now: seconds, reserved: reserved)
        }
    }
    private func nextZone(_ preference: Int, _ taken: Set<Place>) -> Place {
        for i in 0..<Place.leisure.count {
            let zone = Place.leisure[(preference + i) % Place.leisure.count]
            if !taken.contains(zone) { return zone }
        }
        return .coffee
    }
}
