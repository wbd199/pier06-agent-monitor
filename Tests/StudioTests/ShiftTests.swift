import AppKit
import Pier06Core
import XCTest

@testable import Pier06

final class ShiftTests: XCTestCase {
    private func change(_ scene: Studio, _ mode: EmployeeMode, reduced: Bool = false, hidden: Bool = false) {
        var options = scene.options
        options.employeeMode = mode
        options.reduced = reduced
        options.concealed = hidden
        scene.configure(options: options, width: 624, maxSize: CGSize(width: 1600, height: 1200))
    }

    private func finish(_ scene: Studio) {
        for _ in 0..<210 where scene.choreography.changingShift { scene.advance(0.1) }
        XCTAssertFalse(scene.choreography.changingShift)
        XCTAssertEqual(Set(scene.actors.map(\.id)), scene.seating.present)
    }

    func testWholeShiftLeavesBeforeAnyReplacementAppears() throws {
        let scene = Sample().scene(try Artwork(), width: 624, scenario: "default")
        let seats = scene.seating.seats, outfits = scene.seating.wardrobe.outfits
        let old = scene.seating.present, raw = scene.snapshot
        XCTAssertEqual(old.count, 6)
        change(scene, .client)
        XCTAssertEqual(scene.choreography.departing.count, 6)
        XCTAssertEqual(scene.seating.present.count, 2)
        XCTAssertEqual(scene.target(scene.layout.labels[0]), .background)
        var entered = false
        var door = Set<String>()
        for _ in 0..<180 {
            scene.advance(0.1)
            if !scene.choreography.departing.isEmpty {
                XCTAssertFalse(entered)
                XCTAssertTrue(scene.actors.allSatisfy { old.contains($0.id) })
                for actor in scene.actors where actor.spot.x > 1439 { door.insert(actor.id) }
            } else {
                if !entered {
                    XCTAssertTrue(scene.actors.allSatisfy { $0.movement.isWalking && $0.spot.x > Stage.bounds.maxX })
                    XCTAssertEqual(scene.target(scene.layout.labels[0]), .background)
                }
                entered = true
                XCTAssertTrue(old.isDisjoint(with: scene.actors.map(\.id)))
            }
            if !scene.choreography.changingShift { break }
        }
        XCTAssertEqual(door, old)
        XCTAssertTrue(entered)
        XCTAssertFalse(scene.choreography.changingShift)
        XCTAssertEqual(scene.actors.count, 2)
        XCTAssertEqual(scene.target(scene.layout.labels[0]), .seat(0))
        XCTAssertEqual(scene.snapshot, raw)
        XCTAssertEqual(scene.snapshot.shownRate()?.value, 48)
        XCTAssertEqual(scene.snapshot.waiting, 1)
        change(scene, .session)
        finish(scene)
        XCTAssertEqual(scene.seating.seats, seats)
        XCTAssertEqual(scene.seating.wardrobe.outfits, outfits)
    }

    func testShiftWalkUsesTheMiddleAisleAndRealStepsAtBothRefreshRates() throws {
        let art = try Artwork()
        var times = [Double]()
        for dt in [0.1, 0.2] {
            let scene = Sample().scene(art, width: 624, scenario: "default")
            change(scene, .client)
            var elapsed = 0.0
            var chairRise = false, chairReturn = false, crossed = false, curved = false
            var cruise = 0.0
            while scene.choreography.changingShift && elapsed < 18 {
                let before = Dictionary(uniqueKeysWithValues: scene.actors.map { ($0.id, $0.movement) })
                scene.advance(dt)
                elapsed += dt
                for actor in scene.actors {
                    guard let prior = before[actor.id] else { continue }
                    let walk = actor.movement
                    let dx = walk.point.x - prior.point.x, dy = walk.point.y - prior.point.y
                    let distance = hypot(dx, dy)
                    XCTAssertLessThanOrEqual(distance, 175 * dt + 0.001)
                    XCTAssertLessThan(walk.point.y, 620, "从工位去门口无需绕到露台")
                    if walk.place == .exit { XCTAssertGreaterThanOrEqual(dx, -0.001) }
                    if !prior.isWalking && walk.isWalking {
                        XCTAssertLessThan(distance, 50 * dt, "离座第一步应比正常走路慢")
                    }
                    if prior.isWalking && !walk.isWalking {
                        XCTAssertLessThan(distance, 50 * dt, "入座前应收步")
                    }
                    if walk.chairBlend > 0 {
                        if walk.place == .exit { chairRise = true } else { chairReturn = true }
                    }
                    if prior.isWalking && abs(dx) > 2 && abs(dy) > 2 && walk.point.x < 1000 {
                        curved = true
                    }
                    if prior.isWalking && (740...1050).contains(walk.point.x) && abs(dy) < 0.01 && abs(dx) > 5
                        && (480...525).contains(walk.point.y) {
                        crossed = true
                        cruise = max(cruise, distance / dt)
                        XCTAssertEqual(walk.stridePhase - prior.stridePhase, distance, accuracy: 0.01)
                    }
                }
            }
            XCTAssertTrue(chairRise && chairReturn && crossed && curved)
            XCTAssertGreaterThan(cruise, 140)
            XCTAssertTrue((12...17).contains(elapsed))
            XCTAssertFalse(scene.choreography.changingShift)
            times.append(elapsed)
        }
        XCTAssertEqual(times[0], times[1], accuracy: 0.21)
    }

    func testCrowdedDoorStaysSpacedOnBothShifts() throws {
        let scene = Sample("crowd").scene(try Artwork(), width: 624, scenario: "crowd")
        XCTAssertGreaterThan(scene.actors.count, 6)
        for mode in [EmployeeMode.client, .session] {
            change(scene, mode)
            var pairs = 0
            for _ in 0..<300 where scene.choreography.changingShift {
                scene.advance(0.1)
                let door = scene.actors.filter { (1190...1470).contains($0.spot.x) && abs($0.spot.y - 527) < 40 }
                    .sorted { $0.spot.x < $1.spot.x }
                for (first, second) in zip(door, door.dropFirst()) {
                    pairs += 1
                    XCTAssertGreaterThan(second.spot.x - first.spot.x, 110)
                }
            }
            XCTAssertGreaterThan(pairs, 0)
            XCTAssertFalse(scene.choreography.changingShift)
        }
    }

    func testTaskChangeAtTheDoorContinuesFromTheSameFootstep() throws {
        let scene = Studio(art: try Artwork())
        var worker = Agent(key: "one", source: .codex, phase: .busy, action: "编辑文件", updated: scene.now)
        scene.update(Snapshot([worker]), at: scene.now)
        change(scene, .client)
        for _ in 0..<100 where !scene.choreography.departing.isEmpty { scene.advance(0.1) }
        scene.advance(0.9)
        let before = try XCTUnwrap(scene.actors.first)
        XCTAssertTrue(scene.choreography.passingDoor(before))
        worker.action = "部署"
        scene.update(Snapshot([worker]), at: scene.now)
        let after = try XCTUnwrap(scene.actors.first)
        XCTAssertEqual(after.spot, before.spot)
        XCTAssertEqual(after.movement.stridePhase, before.movement.stridePhase)
        XCTAssertTrue(scene.choreography.passingDoor(after))
        scene.advance(0.1)
        let next = try XCTUnwrap(scene.actors.first)
        XCTAssertLessThan(next.spot.x, after.spot.x)
        XCTAssertLessThanOrEqual(after.spot.x - next.spot.x, 17.51)
        finish(scene)
        XCTAssertEqual(scene.actors.first?.spot, Place.server(0).point)
    }

    func testLatestChoiceAndSnapshotWinDuringExitAndEntry() throws {
        let scene = Sample().scene(try Artwork(), width: 624, scenario: "default")
        change(scene, .client)
        scene.advance(0.4)
        let leaving = scene.actors.map(\.spot)
        change(scene, .project)
        XCTAssertEqual(scene.actors.map(\.spot), leaving)
        let new = Agent(key: "extra", source: .claude, project: "Test", phase: .busy, updated: scene.now)
        scene.update(Snapshot(scene.snapshot.agents + [new]), at: scene.now)
        XCTAssertEqual(scene.snapshot.running, 4)
        for _ in 0..<110 where !scene.choreography.departing.isEmpty { scene.advance(0.1) }
        XCTAssertTrue(scene.choreography.changingShift)
        XCTAssertTrue(scene.actors.contains { $0.agent.project == "Test" })
        scene.advance(0.9)
        change(scene, .client)
        finish(scene)
        XCTAssertEqual(scene.actors.count, 3)
        XCTAssertEqual(Set(scene.actors.map(\.agent.source.platform)), [.codex, .antigravity, .claude])
    }

    func testReducedMotionAndSameModeDoNotReplayShift() throws {
        let scene = Sample().scene(try Artwork(), width: 624, scenario: "default")
        change(scene, .client)
        scene.advance(0.3)
        change(scene, .client, reduced: true)
        XCTAssertFalse(scene.choreography.changingShift)
        XCTAssertEqual(scene.actors.count, 2)
        change(scene, .project, reduced: true)
        XCTAssertFalse(scene.choreography.changingShift)
        XCTAssertEqual(scene.groups.count, 7)
        change(scene, .project)
        XCTAssertFalse(scene.choreography.changingShift)
        XCTAssertEqual(scene.actors.count, 6)
        change(scene, .session)
        scene.update(Snapshot(), at: scene.now)
        finish(scene)
        XCTAssertTrue(scene.actors.isEmpty)
    }

    func testDrillDownPreservesCountsPrivacyAndRates() throws {
        let scene = Sample().scene(try Artwork(), width: 624, scenario: "default")
        let directory = Directory()
        change(scene, .project, reduced: true)
        directory.update(scene)
        XCTAssertEqual(directory.rows.count, 7)
        let project = try XCTUnwrap(directory.rows.first { $0.project == "星图" })
        directory.select(project.id)
        XCTAssertEqual(directory.count(.all), 2)
        XCTAssertEqual(directory.group?.rate(in: scene.snapshot, mode: .project)?.value, 32)
        XCTAssertEqual(directory.rows.count, 2)
        change(scene, .project, reduced: true, hidden: true)
        directory.update(scene)
        XCTAssertFalse(directory.label(project).contains("星图"))
        directory.query = "星图"
        XCTAssertTrue(directory.rows.isEmpty)
        change(scene, .client, reduced: true)
        directory.update(scene)
        XCTAssertNil(directory.groupID)
        XCTAssertEqual(directory.rows.count, 2)
        let codex = try XCTUnwrap(directory.rows.first { $0.source.platform == .codex })
        directory.select(codex.id)
        XCTAssertEqual(directory.rows.count, 5)
        XCTAssertEqual(directory.count(.main), 2)
        XCTAssertEqual(directory.count(.waiting), 1)
        directory.filter = .waiting
        XCTAssertEqual(directory.rows.count, 1)
        directory.select()
        XCTAssertEqual(directory.count(.main), 3)
        XCTAssertEqual(directory.rows.count, 2)
    }
}
