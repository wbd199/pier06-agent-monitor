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

    private func pixels(_ area: CGRect, draw: () -> Void) -> Data {
        let frame = bitmap(width: Int(area.width), height: Int(area.height)) {
            NSGraphicsContext.pen.translateBy(x: -area.minX, y: -area.minY)
            draw()
        }
        return Data(bytes: frame.bitmapData!, count: frame.bytesPerRow * frame.pixelsHigh)
    }

    func testWoodFloorSeamsSurviveDesktopScaling() throws {
        let art = try Artwork()
        for width in [480, 624, 768, 960] {
            for scale in [1, 2] {
                let factor = CGFloat(width * scale) / Stage.bounds.width
                let resize = CGAffineTransform(scaleX: factor, y: factor)
                // 机房前的空地跨过多块木板。取每行均值，避免把单个木节误计为板缝。
                let aisle = CGRect(1080, 435, 150, 210).applying(resize).integral
                let data = pixels(aisle) { paint(art.background, in: Stage.bounds.applying(resize)) }
                let w = Int(aisle.width)
                var previous = 255, seams = 0
                for row in 0..<Int(aisle.height) {
                    var sum = 0
                    for x in 0..<w { sum += Int(data[4 * (row * w + x) + 1]) }
                    let green = sum / w
                    if green - previous >= 15 { seams += 1 }
                    previous = green
                }
                XCTAssertGreaterThanOrEqual(seams, 5, "\(width) pt at \(scale)x")
            }
        }
    }

    func testWoodFloorStaysBehindFurnitureAndRugs() throws {
        let art = try Artwork()
        for rect in [CGRect(223, 338, 80, 27), CGRect(220, 411, 75, 15),
                     CGRect(197, 480, 65, 94), CGRect(107, 727, 102, 62), CGRect(704, 731, 130, 35),
                     CGRect(1174, 755, 144, 45), CGRect(1210, 335, 16, 44), CGRect(996, 864, 26, 20)] {
            let original = pixels(rect) { paint(art.original, in: Stage.bounds) }
            XCTAssertEqual(pixels(rect) { paint(art.background, in: Stage.bounds) }, original, "\(rect)")
        }
        // 比较两排桌腿各自平移前后的区域，防止铺板纹理盖住桌腿。
        for (leg, offset) in [(CGRect(496, 435, 10, 26), Stage.rearOffset),
                              (CGRect(495, 599, 10, 25), Stage.frontOffset)] {
            let original = pixels(leg) { paint(art.original, in: Stage.bounds) }
            let placed = pixels(leg.offsetBy(dx: 0, dy: offset)) { paint(art.background, in: Stage.bounds) }
            XCTAssertEqual(placed, original, "\(leg)")
        }
        let deck = CGRect(721, 875, 206, 17)
        XCTAssertNotEqual(pixels(deck) { paint(art.background, in: Stage.bounds) },
                          pixels(deck) { paint(art.original, in: Stage.bounds) })
    }

    func testJoineryIsInBackgroundBeforeAnyEmployeeOrReadout() throws {
        let art = try Artwork()
        let timber = try Artwork.image("Joinery", width: 1536, height: 1024)
        let empty = Sample("empty").scene(art, width: 768, scenario: "empty")
        XCTAssertEqual(Stage.aprons.count, Seating.capacity)
        for (i, face) in Stage.aprons.enumerated() {
            let panel = Texture(timber, CGRect(face.minX, face.minY, face.width, 35))
            let blank = pixels(face) { paint(art.background, in: Stage.bounds) }
            XCTAssertEqual(blank, pixels(face) { paint(panel.image, in: face) })
            XCTAssertEqual(blank, pixels(face) { art.foreground[i].draw() })
            let area = empty.layout.tagBox(i).integral
            XCTAssertEqual(pixels(area) { empty.drawTags() }, pixels(area) {})
            XCTAssertEqual(empty.target(empty.layout.labels[i]), .background)
        }
        let beam = Stage.pierSign
        let front = Texture(timber, CGRect(455, 895, 625, 47))
        XCTAssertEqual(pixels(beam) { paint(art.background, in: Stage.bounds) },
                       pixels(beam) { paint(front.image, in: CGRect(455, 895, 625, 60)) })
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
        for source in [Source.app, .codex] {
            func render(_ place: Place, _ t: Double, _ area: CGRect, _ still: Bool = false) -> Data {
                let a = actor(place, t, source, still: still)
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
                XCTAssertNotEqual(render(place, 0, area), render(place, t, area), "\(source) \(place)")
                XCTAssertEqual(render(place, 0, area, true), render(place, t, area, true))
            }
        }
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

    func testWavesMoveAcrossTheWindowAndRepeatAtBothFrameRates() {
        let sea = WindowSea()
        for area in [CGRect(477, 177, 76, 51), CGRect(689, 181, 42, 46), CGRect(731, 177, 42, 51),
                     CGRect(790, 196, 32, 10), CGRect(950, 177, 76, 51)] {
            func waves(_ t: Double) -> Data { pixels(area) { sea.draw(at: t) } }
            let start = waves(0)
            XCTAssertNotEqual(start, waves(0.1), "\(area)")
            XCTAssertNotEqual(start, waves(0.2), "\(area)")
            XCTAssertEqual(start, waves(WindowSea.period))
        }
    }

    func testWindowWavesLeaveTheSceneryAndRoomUntouched() {
        let sea = WindowSea()
        let area = CGRect(460, 110, 580, 145)
        let protected = [
            CGRect(460, 110, 580, 66), CGRect(460, 230, 580, 25), // 天空、窗台
            CGRect(510, 176, 9, 54), CGRect(554, 176, 17, 54), CGRect(475, 194, 79, 6), // 窗棂
            CGRect(483, 225, 7, 3), CGRect(585, 175, 71, 55), // 左窗绿叶、花盆
            CGRect(657, 207, 29, 23), CGRect(884, 212, 48, 18), // 玻璃瓶、右侧绿叶
            CGRect(792, 165, 28, 31), CGRect(821, 166, 110, 20), // 帆船、灯塔、海岸
        ]
        let empty = pixels(area) {}
        for t in 0..<24 {
            let masked = pixels(area) {
                NSGraphicsContext.pen.clip(to: protected)
                sea.draw(at: Double(t) * 0.5)
            }
            XCTAssertEqual(masked, empty, "frame \(t)")
        }
    }

    func testPierWaterMovesAroundRocksAndPilingsAndRepeatsWithTheWindow() throws {
        let pier = try Artwork().pierWater
        for area in [CGRect(71, 960, 159, 34), CGRect(279, 945, 160, 41), CGRect(738, 978, 61, 19),
                     CGRect(927, 957, 92, 31), CGRect(1335, 974, 112, 19)] {
            func waves(_ t: Double) -> Data { pixels(area) { pier.draw(at: t) } }
            let start = waves(0)
            XCTAssertNotEqual(start, waves(0.1), "\(area)")
            XCTAssertNotEqual(start, waves(0.2), "\(area)")
            XCTAssertEqual(start, waves(WindowSea.period))
        }
    }

    func testPierWaterAvoidsDeckRocksAndTransparentEdges() throws {
        let pier = try Artwork().pierWater
        let area = CGRect(0, 892, 1536, 132)
        let protected = [
            CGRect(460, 898, 615, 27), CGRect(469, 931, 30, 42), CGRect(752, 931, 31, 42),
            CGRect(100, 918, 60, 31), CGRect(160, 950, 36, 21), CGRect(1213, 949, 36, 16),
            CGRect(1398, 917, 48, 30), CGRect(0, 962, 35, 62), CGRect(1508, 962, 28, 62),
            CGRect(0, 1008, 1536, 16),
        ]
        let empty = pixels(area) {}
        for composite in [false, true] {
            let allFrames = pixels(area) {
                NSGraphicsContext.pen.clip(to: protected)
                for t in 0..<24 { pier.draw(at: Double(t) * 0.5, composite: composite) }
            }
            XCTAssertEqual(allFrames, empty)
        }
    }

    func testCompositedWaterPreservesPositionsAndTransparentEdges() throws {
        let studio = Studio(art: try Artwork())
        for width: CGFloat in [480, 624, 960] {
            studio.configure(options: DisplayOptions(), width: width, maxSize: CGSize(width: 2400, height: 1800))
            for scale: CGFloat in [1, 2] {
                func render(_ composite: Bool) -> NSBitmapImageRep {
                    bitmap(width: Int(studio.layout.size.width * scale),
                           height: Int(studio.layout.size.height * scale), scale: scale) {
                        studio.drawActors(compositeWater: composite)
                    }
                }
                let original = render(false), layered = render(true)
                for region in [studio.windowSea.bounds, PierWater.bounds] {
                    let box = studio.layout.convert(region).inset(-2)
                    var visible = 0, different = 0, outside = 0
                    for y in max(0, Int(box.minY * scale))..<min(original.pixelsHigh, Int(ceil(box.maxY * scale))) {
                        let a = original.bitmapData! + y * original.bytesPerRow
                        let b = layered.bitmapData! + y * layered.bytesPerRow
                        for x in max(0, Int(box.minX * scale))..<min(original.pixelsWide, Int(ceil(box.maxX * scale))) {
                            let alpha = 4 * x + 3
                            if a[alpha] > 0 { visible += 1 }
                            if a[alpha] == 0 && b[alpha] > 4 { outside += 1 }
                            if abs(Int(a[alpha]) - Int(b[alpha])) > 4 { different += 1 }
                        }
                    }
                    XCTAssertGreaterThan(visible, 80)
                    XCTAssertLessThanOrEqual(different, visible / 100)
                    XCTAssertEqual(outside, 0)
                }
                studio.advance(0.3)
            }
        }
    }

    func testSeaUsesTheSceneClockAndRestoresStillArtWithReducedMotion() throws {
        let studio = Studio(art: try Artwork())
        for width: CGFloat in [480, 624, 960] {
            var options = DisplayOptions()
            func apply() {
                studio.configure(options: options, width: width, maxSize: CGSize(width: 2000, height: 2000))
            }
            apply()
            for region in [CGRect(466, 154, 565, 84), CGRect(0, 894, 1536, 130)] {
                let area = studio.layout.convert(region).integral
                let background = pixels(area) { paint(studio.art.background, in: studio.layout.room) }
                // 木梁在背景内，刻字在读数层。分别验证静止水层和最终合成。
                let still = pixels(area) {
                    paint(studio.art.background, in: studio.layout.room)
                    studio.drawDock()
                }
                func render() -> Data { pixels(area) { studio.drawAll() } }
                let first = render()
                studio.advance(0.5)
                XCTAssertNotEqual(first, render())
                options.reduced = true
                apply()
                XCTAssertEqual(still, render())
                studio.advance(1)
                XCTAssertEqual(still, render())
                XCTAssertEqual(background, pixels(area) {
                    paint(studio.art.background, in: studio.layout.room)
                    studio.drawActors()
                })
                options.reduced = false
                apply()
                XCTAssertNotEqual(still, render())
            }
        }
    }
}
