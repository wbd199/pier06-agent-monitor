import AppKit
import Pier06Core
import XCTest

@testable import Pier06

final class ActivityTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func actor(_ place: Place, _ t: Double, _ source: Source, still: Bool = false) -> Actor {
        let member = Agent(key: "sample", source: source, phase: .idle, updated: now)
        return Actor(
            agent: member, movement: Movement(place, now: 20, agent: member), outfit: 0,
            clock: 20 + t, still: still, role: member.role)
    }

    func testWalkerCoversOnlyTheDeskReadingBehindThem() throws {
        let sample = Sample()
        let owner = sample.snapshot.agents[0]
        let visitor = sample.snapshot.agents[1]
        let scene = Studio(art: try Artwork(), seating: Seating(savedSeats: [owner.id, visitor.id]))
        scene.choreography.initialScene = [visitor.id: .support(22)]
        scene.update(Snapshot([owner, visitor]), at: sample.date)
        XCTAssertEqual(scene.seating.seats[0], owner.id)
        let overlap = scene.layout.tagBox(0).integral
        let walker = try XCTUnwrap(scene.byID[visitor.id])
        XCTAssertTrue(scene.layout.convert(walker.frame).intersects(overlap))
        XCTAssertEqual(scene.target(scene.layout.labels[0]), .actor(visitor.id))
        XCTAssertEqual(scene.target(scene.layout.labels[1]), .seat(1))
        func overlapPixels(behind: Bool) -> Data {
            pixels(overlap) {
                paint(scene.art.background, in: scene.layout.room)
                if behind { scene.drawTags() }
                scene.drawActors()
                if !behind { scene.drawTags() }
            }
        }
        let actual = pixels(overlap) { scene.drawAll() }
        XCTAssertEqual(actual, overlapPixels(behind: true))
        XCTAssertNotEqual(actual, overlapPixels(behind: false))
    }

    func testEquipmentOnlyStartsOnArrivalAndStopsOnInterruption() throws {
        let studio = Studio(art: try Artwork())
        for place in Place.leisure {
            var member = Agent(key: "test", source: .app, phase: .idle, updated: now)
            studio.choreography.reset()
            studio.choreography.initialScene = [member.id: place]
            studio.update(Snapshot([member]), at: now)
            XCTAssertEqual(studio.byID[member.id]?.activity, place)
            let owner = studio.seating.seats
            member.phase = .waiting
            studio.update(Snapshot([member]), at: now)
            XCTAssertNil(studio.byID[member.id]?.activity)
            member.phase = .busy
            studio.update(Snapshot([member]), at: now)
            let returning = try XCTUnwrap(studio.byID[member.id])
            XCTAssertTrue(returning.movement.isWalking)
            XCTAssertNil(returning.activity)
            XCTAssertEqual(studio.seating.seats, owner)

            var movement = Movement(.desk(0), now: 0, agent: member)
            movement.head(to: place, at: 1)
            member.phase = .idle
            func current() -> Actor {
                Actor(
                    agent: member, movement: movement, outfit: 0, clock: 30, still: false, role: member.role)
            }
            XCTAssertNil(current().activity)
            movement.step(29, time: 30, pace: 150)
            XCTAssertEqual(current().activity, place)
            XCTAssertEqual(current().cycle(3.8), 0)
        }
    }

    func testEquipmentAndHandsAnimateIndependentlyOfIdleBreathing() throws {
        let art = try Artwork()
        let characters: [(Source, CharacterStyle)] = [(.app, .girls), (.codex, .girls), (.app, .cats)]
        for (source, style) in characters {
            func render(_ place: Place, _ t: Double, _ area: CGRect, _ still: Bool = false) -> Data {
                var a = actor(place, t, source, still: still)
                a.style = style
                return pixels(area) {
                    a.drawEquipment()
                    a.draw(art)
                }
            }
            let regions: [(Place, CGRect, Double)] = [
                (.arcade, CGRect(230, 496, 36, 30), 0.8), (.arcade, CGRect(275, 534, 44, 24), 0.8),
                (.reading, CGRect(267, 736, 46, 23), 2.9), (.coffee, CGRect(1276, 344, 30, 35), 1.4),
                (.treadmill, CGRect(1396, 551, 18, 14), 0.6),
                (.fishing, CGRect(973, 680, 95, 103), 7.5), (.fishing, CGRect(1114, 930, 37, 48), 6.2),
            ]
            for (place, area, t) in regions {
                XCTAssertNotEqual(render(place, 0, area), render(place, t, area), "\(source) \(style) \(place)")
                XCTAssertEqual(render(place, 0, area, true), render(place, t, area, true), "\(source) \(style) \(place)")
            }
        }
    }

    func testCatsMoveWithinAPoseAndStopWithReducedMotion() throws {
        let art = try Artwork()
        for place in [Place.server(0), .reading, .stretch, .meeting(3)] {
            let area = CGRect(place.point.x - 110, place.point.y - 160, 220, 165)
            func cat(_ time: Double, still: Bool = false) -> Actor {
                var a = actor(place, time, .codex, still: still)
                a.style = .cats
                return a
            }
            // 不画设备，也不等翻页或切换姿势，单看猫自身的动作。
            XCTAssertEqual(cat(0).catOnFloor, cat(0.7).catOnFloor)
            XCTAssertNotEqual(pixels(area) { cat(0).draw(art) }, pixels(area) { cat(0.7).draw(art) }, "\(place)")
            XCTAssertEqual(pixels(area) { cat(0, still: true).draw(art) },
                           pixels(area) { cat(3, still: true).draw(art) }, "\(place)")
        }
    }

    func testChattingCatsTakeTurns() {
        var speakers = Set<Int>()
        for frame in 0..<40 {
            let talking = (0...1).filter { seat in
                var a = actor(.chat(seat), Double(frame) * 0.2, .codex)
                a.style = .cats
                return a.catOnFloor != .chat(0)
            }
            XCTAssertLessThanOrEqual(talking.count, 1)
            speakers.formUnion(talking)
        }
        XCTAssertEqual(speakers, [0, 1])
    }

    func testFishingUsesRightChairForEveryRoleAndStopsForWork() throws {
        let art = try Artwork()
        let gear = CGRect(970, 651, 209, 350)
        let empty = pixels(gear) {}
        for role in Role.allCases {
            var agent = Agent(key: "angler", source: .codex, phase: .idle, updated: now)
            let seated = Movement(.fishing, now: 0, agent: agent)
            func character(_ t: Double) -> Actor {
                Actor(agent: agent, movement: seated, outfit: 0, clock: t, still: false, role: role)
            }
            func render(_ t: Double) -> Data { pixels(gear) { character(t).draw(art) } }
            XCTAssertEqual(character(0).subtitle, "露台钓鱼")
            XCTAssertGreaterThan(character(0).spot.x, Place.lounge.point.x)
            XCTAssertNotEqual(render(0), empty)
            XCTAssertNotEqual(render(0), render(7.5))
            XCTAssertEqual(render(0), render(12))
            for phase in [Phase.waiting, .busy, .unknown] {
                agent.phase = phase
                XCTAssertEqual(render(7.5), empty, "\(role) \(phase)")
            }
        }
        XCTAssertEqual(pixels(gear) { actor(.lounge, 7.5, .codex).draw(art) }, empty)
    }

    func testFishingFloatDipsAndFishClearsWaterWithoutHittingPier() throws {
        let art = try Artwork()
        func render(_ t: Double, _ rect: CGRect) -> Data {
            pixels(rect) { actor(.fishing, t, .app).draw(art) }
        }
        // 刚咬钩时漂身没入水面，提竿后小鱼出现在浮漂原位置上方。
        let water = CGRect(1110, 937, 44, 40), catchArea = CGRect(1094, 887, 48, 44)
        func warmPixels(_ data: Data) -> Int {
            stride(from: 0, to: data.count, by: 4).filter {
                data[$0] > 210 && data[$0 + 1] < 170 && data[$0 + 2] < 105
            }.count
        }
        XCTAssertGreaterThan(warmPixels(render(0, water)), warmPixels(render(6.2, water)))
        XCTAssertGreaterThan(warmPixels(render(7.5, catchArea)), 100)
        XCTAssertEqual(warmPixels(render(0, catchArea)), 0)
        for rect in [CGRect(970, 816, 69, 77), CGRect(1147, 745, 300, 69),
                     CGRect(1071, 918, 33, 25), CGRect(1161, 903, 34, 32), CGRect(1070, 1002, 120, 22)] {
            let empty = pixels(rect) {}
            let fullCycle = pixels(rect) {
                // 覆盖正常帧间的最大摆尾幅度。
                for tick in 0..<240 { actor(.fishing, Double(tick) / 20, .codex).draw(art) }
            }
            XCTAssertEqual(fullCycle, empty, "\(rect)")
        }
    }

    func testBeltMovesAtBothRefreshRatesAndLoops() {
        func belt(_ t: Double) -> Data {
            pixels(CGRect(1281, 639, 117, 45)) { actor(.treadmill, t, .codex).drawEquipment() }
        }
        XCTAssertNotEqual(belt(0), belt(0.1))
        XCTAssertNotEqual(belt(0), belt(0.2))
        XCTAssertEqual(belt(0), belt(0.5))
    }
}
