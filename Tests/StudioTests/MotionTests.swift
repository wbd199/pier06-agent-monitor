import Pier06Core
import XCTest

@testable import Pier06

final class MotionTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func agent(_ n: Int, _ phase: Phase = .busy, _ parent: String? = nil, action: String = "") -> Agent {
        Agent(
            key: "\(n)", source: .codex, parent: parent, phase: phase, action: action, updated: now,
            began: now.addingTimeInterval(Double(n) - 60))
    }
    func testOwnerMeetingsAndDeploymentsDoNotMoveDesks() {
        let scene = Choreography()
        var seats = Seating()
        var rows = (0..<6).map { agent($0) }
        seats.update(Snapshot(rows))
        scene.plan(seats)
        let before = seats.seats
        XCTAssertTrue(scene.visitors.values.allSatisfy { $0.place.seat != nil })
        rows[0].action = "部署"
        rows.append(agent(7, .busy, "1"))
        seats.update(Snapshot(rows))
        scene.plan(seats)
        XCTAssertEqual(seats.seats, before)
        XCTAssertEqual(scene.visitors[rows[0].id]?.place, .server(0))
        XCTAssertEqual(scene.visitors[rows[1].id]?.place, .meeting(0))
        XCTAssertEqual(scene.visitors[rows[6].id]?.place, .meeting(1))
        XCTAssertTrue(scene.visitors[rows[1].id]?.isWalking == true)
        for _ in 0..<140 { scene.advance(by: 0.1, seating: seats) }
        XCTAssertFalse(scene.visitors[rows[1].id]?.isWalking == true)
        rows[0].action = "执行命令"
        rows[6].phase = .done
        seats.update(Snapshot(rows))
        scene.plan(seats)
        XCTAssertEqual(scene.visitors[rows[0].id]?.place, .desk(0))
        XCTAssertEqual(scene.visitors[rows[1].id]?.place, .desk(1))
        XCTAssertNil(scene.visitors[rows[6].id])
        XCTAssertEqual(before, seats.seats)
    }
    func testOperationsUseTwoRacksAndKeepSeatsUntilWorkChanges() {
        let scene = Choreography()
        var room = Seating()
        var agents = [agent(1, action: "远程连接"), agent(2, action: "管理容器"),
                      agent(3, action: "维护服务"), agent(4, action: "执行命令")]
        room.update(Snapshot(agents))
        let original = room.seats
        scene.plan(room)
        XCTAssertEqual(scene.visitors[agents[0].id]?.place, .server(0))
        XCTAssertEqual(scene.visitors[agents[1].id]?.place, .server(1))
        XCTAssertNotNil(scene.visitors[agents[2].id]?.place.seat)
        XCTAssertNotNil(scene.visitors[agents[3].id]?.place.seat)
        agents[0].action = "编辑文件"
        agents[2].phase = .waiting
        room.update(Snapshot(agents))
        scene.plan(room)
        XCTAssertNotNil(scene.visitors[agents[0].id]?.place.seat)
        XCTAssertNotNil(scene.visitors[agents[2].id]?.place.seat)
        XCTAssertEqual(original, room.seats)
    }
    func testBreaksAndReturnToWork() {
        var seats = Seating()
        let scene = Choreography()
        var rows = (0..<6).map { agent($0, .idle) }
        seats.update(Snapshot(rows))
        scene.plan(seats)
        let original = seats.seats
        var places = Set<Place>()
        for _ in 0..<1550 {
            scene.advance(by: 0.1, seating: seats)
            for movement in scene.visitors.values {
                XCTAssertTrue(Stage.bounds.contains(movement.point))
                if !movement.isWalking { places.insert(movement.place) }
            }
        }
        XCTAssertTrue(places.contains(.chat(0)))
        XCTAssertTrue(places.contains(.chat(1)))
        XCTAssertGreaterThan(places.filter { Place.leisure.contains($0) }.count, 2)
        for i in rows.indices { rows[i].phase = .busy }
        seats.update(Snapshot(rows))
        scene.plan(seats)
        XCTAssertEqual(original, seats.seats)
        XCTAssertTrue(scene.visitors.values.allSatisfy { $0.place.seat != nil })
        for _ in 0..<150 { scene.advance(by: 0.1, seating: seats) }
        XCTAssertTrue(scene.visitors.values.allSatisfy { $0.point == $0.place.point })
    }
    func testQueueAndChildLocationsAreUniqueWhenCrowded() {
        var room = Seating()
        let scene = Choreography()
        let rows = (0..<11).map { agent($0) } + (11..<25).map { agent($0, .busy, "0") }
        room.update(Snapshot(rows), now: now)
        scene.plan(room)
        XCTAssertEqual(room.queue.count, 5)
        XCTAssertEqual(scene.visitors.count, 25)
        XCTAssertEqual(Set(scene.visitors.values.map(\.place)).count, 25)
        let spots = scene.visitors.values.map(\.place.point)
        for (i, p) in spots.enumerated() {
            XCTAssertTrue(Stage.bounds.contains(p))
            for q in spots.dropFirst(i + 1) {
                XCTAssertGreaterThanOrEqual(hypot(p.x - q.x, p.y - q.y), 65)
            }
        }
        let start = scene.visitors[rows[6].id]!.place
        for _ in 0..<152 { scene.advance(by: 0.1, seating: room) }
        XCTAssertNotEqual(scene.visitors[rows[6].id]!.place, start)
    }
    func testReducedMotionIsDeterministicAndChangesStateInstantly() {
        var room = Seating()
        let scene = Choreography()
        scene.reduced = true
        var a = agent(0, .idle)
        room.update(Snapshot([a]))
        scene.plan(room)
        let point = scene.visitors[a.id]?.point
        scene.advance(by: 900, seating: room)
        XCTAssertEqual(scene.visitors[a.id]?.point, point)
        XCTAssertEqual(scene.seconds, 0)
        a.phase = .busy
        room.update(Snapshot([a]))
        scene.plan(room)
        XCTAssertEqual(scene.visitors[a.id]?.point, Place.desk(0).point)
        XCTAssertFalse(scene.visitors[a.id]?.isWalking == true)
    }
    func testWaitingInMeetingStopsAndDoesNotCauseOverlap() {
        var room = Seating()
        let scene = Choreography()
        var rows = [agent(0), agent(1, .busy, "0"), agent(2, .busy, "0")]
        room.update(Snapshot(rows))
        scene.plan(room)
        let point = scene.visitors[rows[0].id]?.point
        rows[0].phase = .waiting
        room.update(Snapshot(rows))
        scene.plan(room)
        XCTAssertEqual(scene.visitors[rows[0].id]?.point, point)
        XCTAssertEqual(Set(scene.visitors.values.map(\.place)).count, 3)
    }
    func testWalkingRouteKeepsFaceClearOfFrontRowLabels() {
        let a = agent(0)
        var m = Movement(.desk(1), now: 0, agent: a)
        m.head(to: .coffee, at: 0)
        for k in 0..<120 {
            m.step(0.1, time: Double(k) / 10, pace: 154)
            if m.point.x > 898 && m.point.x < 1041 {
                // 最高的 GPT 全身 162，抬脚再上移 3。按最小窗口的桌牌下边界留白。
                XCTAssertGreaterThan(m.point.y - 162 - 3, 645)
            }
        }
        XCTAssertEqual(m.point, Place.coffee.point)
    }
    func testLastStepsToServerStayBackFacingAtDifferentFrameRates() {
        let worker = agent(0, action: "部署")
        for interval in [0.05, 0.1, 0.2] {
            var movement = Movement(.coffee, now: 0, agent: worker)
            movement.head(to: .server(0), at: 0)
            var approaching = false
            for frame in 1...100 {
                movement.step(interval, time: Double(frame) * interval, pace: 156)
                if !movement.isWalking { break }
                if movement.point.y < 421 {
                    approaching = true
                    XCTAssertTrue(movement.back)
                }
            }
            XCTAssertTrue(approaching)
            XCTAssertEqual(movement.point, Place.server(0).point)
        }
    }
}
