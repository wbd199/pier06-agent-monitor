import AppKit
import Pier06Core
import XCTest

@testable import Pier06

final class DeskActionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testDeskWorkPausesAndReadingNeverTaps() {
        func poses(_ action: String, outfit: Int = 0, still: Bool = false) -> [Actor.DeskPose] {
            let member = Agent(key: "sample", source: .app, phase: .busy, action: action, updated: now)
            let movement = Movement(.desk(0), now: 0, agent: member)
            return (0..<150).map { tick in
                Actor(agent: member, movement: movement, outfit: outfit,
                      clock: Double(tick) / 10, still: still, role: .iris).deskPose
            }
        }
        let work = poses("编辑文件")
        XCTAssertTrue(work.contains { $0.tapping && $0.body == 1 })
        XCTAssertTrue(work.contains { !$0.tapping && $0.body == 0 })
        for (action, expected) in [("思考", DeskWork.thinking), ("查看文件", .reading), ("搜索资料", .mouse),
                                   ("整理上下文", .thinking), ("审查代码", .reading), ("执行命令", .waiting),
                                   ("调用工具", .mouse)] {
            let reading = poses(action)
            XCTAssertTrue(reading.allSatisfy { !$0.tapping && [0, 3, 4].contains($0.body) })
            XCTAssertTrue(reading.contains { $0.work == expected })
            XCTAssertTrue(poses(action, outfit: 1).allSatisfy { !$0.tapping && $0.portrait == nil && $0.body == 11 })
        }
        XCTAssertTrue(poses("思考", still: true).allSatisfy { !$0.tapping && $0.body == 4 })
    }

    func testSixDeskGesturesStaySpacedAndCancelOnStateChanges() throws {
        var members = (0..<6).map { Agent(key: "desk-\($0)", source: .codex, phase: .busy, updated: now) }
        var seating = Seating()
        seating.update(members: members, now: now)
        let scene = Choreography()
        scene.plan(seating)
        var previous = [String: DeskGesture]()
        for _ in 0..<1200 {
            scene.advance(by: 0.25, seating: seating)
            let scheduled = scene.visitors.compactMapValues(\.deskGesture)
            XCTAssertEqual(scheduled.count, 6)
            let starts = scheduled.values.map(\.start).sorted()
            for (a, b) in zip(starts, starts.dropFirst()) { XCTAssertGreaterThanOrEqual(b - a, 4.5) }
            for (id, g) in scheduled where previous[id]?.start != g.start {
                XCTAssertTrue((45...90).contains(g.start - (previous[id]?.start ?? 0)))
                XCTAssertTrue((2...4).contains(g.duration))
                XCTAssertNotEqual(previous[id]?.kind, g.kind)
                previous[id] = g
            }
        }
        members[0].phase = .waiting
        members[1].action = "部署"
        seating.update(members: members, now: now)
        scene.plan(seating)
        XCTAssertNil(scene.visitors[members[0].id]?.deskGesture)
        XCTAssertNil(scene.visitors[members[1].id]?.deskGesture)
        scene.reduced = true
        scene.plan(seating)
        XCTAssertTrue(scene.visitors.values.allSatisfy { $0.deskGesture == nil })
    }

    func testDeskGestureFramesMoveAndReturnToWork() throws {
        let art = try Artwork()
        var member = Agent(key: "worker", source: .codex, phase: .busy, action: "编辑文件", updated: now)
        var m = Movement(.desk(0), now: 0, agent: member)
        let desk = Stage.desks[0]
        let area = CGRect(desk.x - 82, desk.y - 143, 164, 160)
        let characters = Role.allCases.flatMap { role in CharacterStyle.allCases.map { (role, $0) } }
        for (role, style) in characters {
            for kind in DeskGesture.Kind.allCases {
                m.deskGesture = DeskGesture(kind: kind, start: 1, duration: 3)
                func worker(_ time: Double, still: Bool = false) -> Actor {
                    Actor(agent: member, movement: m, outfit: 0, clock: time, still: still, role: role, style: style)
                }
                XCTAssertNil(worker(0).activeGesture)
                XCTAssertNil(worker(4).activeGesture)
                XCTAssertNil(worker(2, still: true).activeGesture)
                XCTAssertEqual(worker(2).activeGesture?.kind, kind)
                XCTAssertNil(worker(2).deskPose.work)
                XCTAssertNotEqual(pixels(area) { worker(1.2).draw(art) }, pixels(area) { worker(2).draw(art) })
                if style == .cats {
                    // 完全抬起爪子后还应有揉眼、挠头等动作，直到收爪。
                    XCTAssertNotEqual(pixels(area) { worker(2).draw(art) }, pixels(area) { worker(2.3).draw(art) })
                }
            }
        }
        member.phase = .failed
        let failed = Actor(agent: member, movement: m, outfit: 0, clock: 2, still: false, role: .pearl)
        XCTAssertNil(failed.activeGesture)
        XCTAssertEqual(failed.deskPose.body, 9)
    }

    func testDeskMotionDoesNotCacheEveryPosition() throws {
        let art = try Artwork()
        let cache = DeskImages()
        let member = Agent(key: "reading", source: .codex, phase: .busy, action: "查看文件", updated: now)
        var movement = Movement(.desk(0), now: 0, agent: member)
        let desk = Stage.desks[0]
        let area = CGRect(desk.x - 90, desk.y - 145, 180, 175)
        func render(_ time: Double) {
            let actor = Actor(agent: member, movement: movement, outfit: 0, clock: time, still: false, role: .pearl)
            _ = pixels(area) { actor.draw(art, using: cache) }
        }
        render(0)
        let screenBytes = cache.bytes
        XCTAssertGreaterThan(screenBytes, 0)
        for frame in 1...32 { render(Double(frame) / 10) }
        for kind in DeskGesture.Kind.allCases {
            movement.deskGesture = DeskGesture(kind: kind, start: 4, duration: 3)
            for frame in 40..<70 { render(Double(frame) / 10) }
        }
        XCTAssertEqual(cache.bytes, screenBytes)
    }

    func testFastFramesForGesturesWalkingAndCompletion() throws {
        let scene = Studio(art: try Artwork())
        var member = Agent(key: "typing", source: .codex, phase: .busy, action: "编辑文件", updated: now)
        scene.update(Snapshot([member]), at: now)
        XCTAssertFalse(scene.fastMotion)
        let gesture = try XCTUnwrap(scene.choreography.visitors[member.id]?.deskGesture)
        scene.advance(gesture.start)
        XCTAssertTrue(scene.fastMotion)
        scene.advance(gesture.duration + 0.1)
        XCTAssertFalse(scene.fastMotion)
        member.action = "部署"
        scene.update(Snapshot([member]), at: now)
        XCTAssertTrue(scene.fastMotion)
        member.phase = .done
        scene.update(Snapshot([member]), at: now)
        XCTAssertTrue(scene.fastMotion)
    }
}
