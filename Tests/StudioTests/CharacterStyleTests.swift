import AppKit
import Pier06Core
import XCTest

@testable import Pier06

@MainActor final class CharacterStyleTests: XCTestCase {
    func testSettingsReusesSmallModelPreviews() throws {
        let art = try Artwork()
        var bytes = 0
        for family in ModelFamily.allCases {
            let kit = art[family.artwork ?? .studio]
            let image = kit.settingsPreview
            XCTAssertTrue(image === kit.settingsPreview)
            XCTAssertEqual(image.height, Int(CharacterKit.previewHeight * 2))
            bytes += image.bytesPerRow * image.height
        }
        XCTAssertLessThan(bytes, 1024 * 1024)
    }

    func testSwitchKeepsCrewAndAppliesBeforeNextSnapshot() throws {
        let prefs = MemoryPreferences()
        let settings = StudioSettings(prefs)
        let scene = Sample().scene(try Artwork(), width: 624, scenario: "default")
        let seats = scene.seating.seats
        let outfits = scene.seating.wardrobe.outfits
        let positions = scene.byID.mapValues(\.spot)
        let plan = ConnectionPlan.load(prefs)
        XCTAssertEqual(settings.characterStyle, .girls)
        settings.onChange = {
            scene.configure(options: DisplayOptions(prefs), width: 624, maxSize: CGSize(width: 1600, height: 1200))
        }
        for style in [CharacterStyle.cats, .girls] {
            settings.characterStyle = style
            XCTAssertEqual(StudioSettings(prefs).characterStyle, style)
            XCTAssertTrue(scene.actors.allSatisfy { $0.style == style })
            XCTAssertFalse(scene.choreography.changingShift)
            XCTAssertEqual(scene.seating.seats, seats)
            XCTAssertEqual(scene.seating.wardrobe.outfits, outfits)
            XCTAssertEqual(scene.byID.mapValues(\.spot), positions)
            XCTAssertEqual(ConnectionPlan.load(prefs), plan)
        }
    }

    func testCatsWalkOnFourPawsAndSitToChat() {
        let agent = Agent(key: "walker", source: .codex, phase: .idle, updated: Date())
        var actor = Actor(
            agent: agent, movement: Movement(.desk(0), now: 0, agent: agent),
            outfit: 0, clock: 20, still: false, role: .pearl, style: .cats)
        actor.movement.head(to: .chat(0), at: 0)
        actor.movement.step(0.1, time: 0.1, pace: 150)
        XCTAssertEqual(actor.catOnFloor, .stride(1))
        actor.movement.step(20, time: 20, pace: 150)
        guard case .chat = actor.catOnFloor else { return XCTFail("Expected a seated cat") }
        for (place, pose) in [
            (Place.fishing, CatPose.operate), (.meeting(0), .book), (.reading, .book), (.arcade, .operate),
        ] {
            actor.movement.head(to: place, at: 20, immediate: true)
            XCTAssertEqual(actor.catOnFloor, pose)
            XCTAssertEqual(actor.activity, place)
        }
    }

    func testRagdollKeepsDarkPupilsAndEyeColorsWhenTurning() throws {
        let cats = try CatSprites()
        for (pose, index) in [(CatPose.typing(0), 0), (.stride(0), 12), (.sit, 18), (.portrait, 30)] {
            let eyes = try XCTUnwrap(CatBreed.ragdollEyes(index))
            for outfit in [0, 4] {
                for mirrored in [false, true] {
                    let image = cats.image(.iris, outfit: outfit, pose: pose, mirrored: mirrored)
                    let data = try XCTUnwrap(image.dataProvider?.data) as Data
                    let centers = mirrored ? [eyes.right, eyes.left] : [eyes.left, eyes.right]
                    for (side, center) in centers.enumerated() {
                        let pupil = center.1 * image.bytesPerRow + center.0 * 4
                        XCTAssertLessThan(data[pupil], 65, "\(pose)")
                        // 屏幕左侧偏粉，右侧偏金。镜像在小图取出后由场景完成。
                        let rim = pupil + 2 * image.bytesPerRow
                        XCTAssertEqual(data[rim + 2] > data[rim + 1], side == 0, "\(pose)")
                    }
                }
            }
        }
    }

    func testTypingMovesTheVisiblePawWithoutFlippingTheFace() throws {
        let cats = try CatSprites()
        for role in Role.allCases {
            let rest = cats.image(role, outfit: 1, pose: .typing(0))
            let key = cats.image(role, outfit: 1, pose: .typing(2))
            func crop(_ image: CGImage, _ area: CGRect) -> Data {
                pixels(area) { paint(image, in: CGRect(0, 0, 168, 141)) }
            }
            let face = CGRect(0, 0, 168, 84)
            let paw = CGRect(46, 96, 32, 36)
            XCTAssertEqual(crop(rest, face), crop(key, face), "\(role)")
            XCTAssertNotEqual(crop(rest, paw), crop(key, paw), "\(role)")
        }
    }

    func testVerticalCatStepsFollowDistanceAtBothRefreshRates() {
        let agent = Agent(key: "walker", source: .codex, phase: .idle, updated: Date())
        for direction: CGFloat in [-1, 1] {
            for framesPerTick in [1, 2] {
                var actor = Actor(
                    agent: agent, movement: Movement(.desk(0), now: 0, agent: agent),
                    outfit: 0, clock: 0, still: false, role: .pearl, style: .cats)
                actor.movement.route = [CGPoint(x: actor.spot.x, y: actor.spot.y + 200 * direction)]
                let dt = Double(framesPerTick) / 10
                for i in 1...4 {
                    actor.movement.step(dt, time: Double(i) * dt, pace: 150)
                    let step = i * framesPerTick % 4
                    XCTAssertEqual(actor.catOnFloor, direction < 0 ? .away(step) : .approach(step))
                }
            }
        }
    }

    func testVerticalSpritesAlternateThePlantedPaw() throws {
        let cats = try CatSprites()
        for role in Role.allCases {
            for step in 0..<4 {
                for pose in [CatPose.approach(step), .away(step)] {
                    let image = cats.image(role, outfit: 0, pose: pose)
                    let data = try XCTUnwrap(image.dataProvider?.data) as Data
                    // 只比较爪底，跳过两只前爪重叠的中线。
                    func sole(_ columns: Range<Int>) -> Int? {
                        (0..<image.height).last { y in
                            columns.contains { x in data[y * image.bytesPerRow + x * 4 + 3] >= 128 }
                        }
                    }
                    let left = try XCTUnwrap(sole(40..<62))
                    let right = try XCTUnwrap(sole(80..<102))
                    XCTAssertGreaterThan(step < 2 ? left - right : right - left, 3, "\(role) \(pose)")
                }
            }
        }
    }

    func testCatsUseModelColorsAndDistinctMarkingsAtSmallSize() throws {
        let cats = try CatSprites()
        let coats = Role.allCases.map { CatCoat($0) }
        let breeds = Role.allCases.filter { $0 != .studio }.map { CatCoat($0).breed }
        XCTAssertEqual(Set(breeds).count, breeds.count)
        for breed in CatBreed.allCases {
            let colors = coats.filter { $0.breed == breed }.map(\.fur)
            XCTAssertEqual(Set(colors).count, colors.count)
        }
        for role in Role.allCases {
            for pose in [CatPose.typing(0), .stride(0), .away(0)] {
                var heads = Set<Data>()
                for outfit in 0..<Wardrobe.variants {
                    let image = cats.image(role, outfit: outfit, pose: pose)
                    // 取最小常规窗口中头部所在的区域，避免只靠尾巴和背部区分成员。
                    let scale = (pose == .typing(0) ? 164 / pose.size.width : 2.75) * 480 / Stage.bounds.width
                    let center = pose.size.width / 2 + (pose == .stride(0) ? 13 : 0)
                    let head = pixels(CGRect(center * scale - 15, 0, 30, 24)) {
                        paint(image, in: CGRect(0, 0, pose.size.width * scale, pose.size.height * scale))
                    }
                    XCTAssertTrue(heads.insert(head).inserted, "\(role) \(pose) \(outfit)")
                }
            }
        }
    }

    func testEarAndTailTipsFitEachPose() throws {
        let cats = try CatSprites()
        var poses: [CatPose] = [
            .portrait, .typing(0), .typing(1), .typing(2), .blink, .mouse, .scan, .ponder, .pause,
            .drink, .rub, .scratch, .yawn, .cheer, .worry, .question, .sleep(side: true), .sleep(side: false),
            .sit, .chat(0), .chat(1), .chat(2), .rack, .book, .mug, .explain, .operate, .stretch,
        ]
        for step in 0..<4 {
            poses += [.stride(step), .run(step), .approach(step), .away(step)]
        }
        for role in Role.allCases where role != .studio {
            for pose in poses {
                let image = cats.image(role, outfit: 0, pose: pose)
                let frame = bitmap(width: image.width, height: image.height) {
                    paint(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                }
                let bytes = try XCTUnwrap(frame.bitmapData)
                let alpha = frame.bitmapFormat.contains(.alphaFirst) ? 0 : 3
                func solid(_ x: Int, _ y: Int) -> Bool {
                    bytes[y * frame.bytesPerRow + x * 4 + alpha] >= 128
                }
                let horizontal = (0..<image.width).contains { solid($0, 0) || solid($0, image.height - 1) }
                let vertical = (0..<image.height).contains { solid(0, $0) || solid(image.width - 1, $0) }
                XCTAssertFalse(horizontal || vertical, "\(role) \(pose)")
            }
        }
    }
}
