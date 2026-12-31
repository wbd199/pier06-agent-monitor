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
            for pose in [CatPose.typing(0), .stride(0), .away] {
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
            .approach, .away, .sit, .rack, .book, .mug, .explain, .operate, .stretch,
        ]
        for step in 0..<4 {
            poses += [.chat(step), .stride(step), .run(step)]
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
