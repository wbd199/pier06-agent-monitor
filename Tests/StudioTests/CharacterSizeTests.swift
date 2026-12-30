import AppKit
import Pier06Core
import XCTest

@testable import Pier06

final class CharacterSizeTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    // 只量不透明的角色，排除脚下的半透明投影和透明图边。抬脚可以上下平移，不能改变身高。
    private func visibleHeight(_ actor: Actor, _ art: Artwork) throws -> Int {
        let image = bitmap(width: 200, height: 200) {
            NSGraphicsContext.pen.translateBy(x: 100 - actor.spot.x, y: 184 - actor.spot.y)
            actor.draw(art)
        }
        let pixels = try XCTUnwrap(image.bitmapData)
        let alpha = image.bitmapFormat.contains(.alphaFirst) ? 0 : 3
        let rows = (0..<image.pixelsHigh).filter { y in
            let row = pixels + y * image.bytesPerRow
            return (0..<image.pixelsWide).contains { row[4 * $0 + alpha] >= 128 }
        }
        return try XCTUnwrap(rows.last) - XCTUnwrap(rows.first) + 1
    }

    func testDeskCachePreservesSubpixelPositionsAndBoundsMemory() throws {
        let art = try Artwork()
        let scene = Sample().scene(art, width: 960, scenario: "default")
        let images = DeskImages()
        for width: CGFloat in [480, 624, 768, 960] {
            for scale: CGFloat in [1, 2] {
                scene.advance(0.1)
                func frame(_ cache: DeskImages?) -> Data {
                    let image = bitmap(width: Int(width * scale), height: Int(width * scale / 1.5),
                                       scale: width * scale / Stage.bounds.width) {
                        for actor in scene.actors where actor.desk != nil { actor.draw(art, using: cache) }
                    }
                    return Data(bytes: image.bitmapData!, count: image.bytesPerRow * image.pixelsHigh)
                }
                let reference = frame(nil)
                XCTAssertEqual(frame(images), reference)
                XCTAssertEqual(frame(images), reference)
                XCTAssertGreaterThan(images.bytes, 0)
                XCTAssertLessThanOrEqual(images.bytes, 2 * 1024 * 1024)
            }
        }
    }

    func testPearlAccessoriesRemainVisibleAtDesktopSize() throws {
        let art = try Artwork()
        let states: [(Phase, Place)] = [
            (.busy, .desk(0)), (.waiting, .desk(0)), (.idle, .desk(0)),
            (.busy, .exit), (.idle, .coffee), (.busy, .server(0)),
        ]
        let scale = 624 / Stage.bounds.width
        for (phase, place) in states {
            let member = Agent(key: "pearl", source: .codex, phase: phase, action: "编辑文件", updated: now)
            var m = Movement(place, now: 0, agent: member)
            if place == .exit { m.head(to: .desk(0), at: 0) }
            let frames = (0..<Wardrobe.variants).map { outfit in
                let a = Actor(agent: member, movement: m, outfit: outfit, clock: 0.7, still: false, role: .pearl)
                return bitmap(width: 82, height: 54) {
                    let ctx = NSGraphicsContext.pen
                    ctx.translateBy(x: 41, y: 72)
                    ctx.scaleBy(x: scale, y: scale)
                    ctx.translateBy(x: -a.spot.x, y: -a.spot.y)
                    a.draw(art)
                }
            }
            // 同一员工、同一帧。仅比较头部区域，防止小尺寸只剩相同的白发或只在衣领换色。
            for i in frames.indices {
                let a = try XCTUnwrap(frames[i].bitmapData)
                for j in frames.indices where j < i {
                    let b = try XCTUnwrap(frames[j].bitmapData)
                    var changed = 0
                    for y in 0..<frames[i].pixelsHigh {
                        for x in 0..<frames[i].pixelsWide {
                            let p = y * frames[i].bytesPerRow + x * 4
                            let red = abs(Int(a[p]) - Int(b[p]))
                            let green = abs(Int(a[p+1]) - Int(b[p+1]))
                            let blue = abs(Int(a[p+2]) - Int(b[p+2]))
                            if red + green + blue >= 48 { changed += 1 }
                        }
                    }
                    XCTAssertGreaterThanOrEqual(changed, 8, "装扮 \(i) 和 \(j) · \(place) · \(phase)")
                }
            }
        }
    }

    func testPearlKeepsSilverCurlInEveryPose() throws {
        let art = try Artwork()
        let poses = art.originals.prefix(4)
        XCTAssertEqual(poses.map { Int($0.rect.width) }, [173, 173, 174, 145])
        XCTAssertEqual(poses.map { Int($0.rect.height) }, [144, 144, 147, 125])
        let sprites = art[.pearl].seated + art[.pearl].moving + poses.map(\.image)
        XCTAssertEqual(sprites.count, 28)
        for (index, image) in sprites.enumerated() {
            // 正面取两角之间，侧面取刘海上方，避开流苏和眼罩金边。
            let center: Int
            switch index {
            case 6, 7, 10, 27: center = 41
            case 12...15, 22: center = 83
            case 20, 21: center = 55
            default: center = 50
            }
            let w = image.width, h = image.height
            let frame = bitmap(width: w, height: h) { paint(image, in: CGRect(x: 0, y: 0, width: w, height: h)) }
            let data = try XCTUnwrap(frame.bitmapData)
            var gold = 0, silver = 0
            for y in 0..<(h / 6) {
                for x in (w * (center - 8) / 100)..<(w * (center + 8) / 100) {
                    let p = data + y * frame.bytesPerRow + x * 4
                    guard p[3] > 168 else { continue }
                    if Int(p[0]) > Int(p[2]) + 32, Int(p[1]) > Int(p[2]) + 18 { gold += 1 }
                    if y < h * 8 / 100, p[0] > 140, p[1] > 140, p[2] >= p[1] { silver += 1 }
                }
            }
            XCTAssertLessThan(gold, w * h / 1000, "Gold above Pearl's head in pose \(index)")
            XCTAssertGreaterThan(silver, w * h / 1000, "Missing silver curl in Pearl pose \(index)")
        }
    }

    func testPearlProfileCurlSweepsBackFromTheForehead() throws {
        let art = try Artwork()
        for pose in [0, 1, 2, 3, 10] {
            // 原图朝右，发束从前额向左回弯。只取龙角前方，比较弧顶和靠发根处的横向位置。
            let image = art[.pearl].moving[pose]
            let w = image.width, h = image.height
            let frame = bitmap(width: w, height: h) { paint(image, in: CGRect(x: 0, y: 0, width: w, height: h)) }
            let data = try XCTUnwrap(frame.bitmapData)
            func center(at y: Int) throws -> Int {
                let row = data + y * frame.bytesPerRow
                let visible = (w * 71 / 100..<w).filter { row[4 * $0 + 3] >= 128 }
                let first = try XCTUnwrap(visible.first, "Missing curl in profile \(pose)")
                let last = try XCTUnwrap(visible.last)
                return (first + last) / 2
            }
            let crest = try center(at: h * 3 / 100)
            let stem = try center(at: h * 9 / 100)
            XCTAssertGreaterThan(stem, w * 84 / 100, "Curl too far back in profile \(pose)")
            XCTAssertGreaterThan(stem - crest, w / 20, "Curl direction in profile \(pose)")
        }
    }

    func testEveryRoleUsesTwoIndependentTransparentSheets() throws {
        let art = try Artwork()
        var names = Set<String>()
        for role in Role.allCases {
            let layout = SpriteLayout.layout(for: role)
            XCTAssertTrue(names.insert(layout.name).inserted)
            let kit = art[role]
            XCTAssertTrue(kit === art[role])
            for (poses, bounds) in [(kit.seated, layout.desk), (kit.moving, layout.walk)] {
                XCTAssertEqual(poses.count, 12)
                for (i, image) in poses.enumerated() {
                    let tag = "\(role) \(i)"
                    let cell = CGRect(x: 362 * (i % 4), y: 362 * (i / 4), width: 362, height: 362)
                    XCTAssertTrue(cell.contains(bounds[i]), tag)
                    XCTAssertGreaterThan(image.width, 160, tag)
                    XCTAssertGreaterThan(image.height, 240, tag)
                    XCTAssertTrue([.first, .last, .premultipliedFirst, .premultipliedLast].contains(image.alphaInfo), tag)
                    let w = image.width, h = image.height
                    let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                                       bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                    let alpha = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
                    var visible = 0
                    for y in 0..<h {
                        for x in 0..<w where alpha[4 * (y * w + x) + 3] >= 128 { visible += 1 }
                    }
                    XCTAssertGreaterThan(visible, w * h / 4, tag)
                    XCTAssertLessThan(visible, w * h * 9 / 10, tag)
                }
            }
        }
    }

    func testAllModelCardsMatchTheCharactersAtAndAwayFromDesks() throws {
        let scene = Sample("models").scene(try Artwork(), width: 624, scenario: "models")
        XCTAssertEqual(scene.actors.count, ModelFamily.allCases.count)
        XCTAssertEqual(scene.actors.filter { $0.desk != nil }.count, 6)
        XCTAssertEqual(scene.seating.queue.count, 3)
        XCTAssertEqual(Set(scene.actors.map(\.role)), Set(Role.allCases).subtracting([.studio]))
        for actor in scene.actors {
            let family = try XCTUnwrap(actor.agent.family)
            XCTAssertEqual(actor.role, family.artwork)
            XCTAssertEqual(actor.outfit, 0)
            if family != .gpt && family != .gemini {
                XCTAssertEqual(SpriteLayout.layout(for: actor.role).name, family.rawValue)
            }
        }
    }

    func testWalkToServerKeepsVisibleHeightThroughBothDeploymentPoses() throws {
        let art = try Artwork()
        for source in [Source.app, .codex, .claude, .deepSeek, .kimi, .qwen, .zcode, .grok, .minimax, .openCode] {
            var worker = Agent(key: "demo", source: source, phase: .idle, updated: now)
            let studio = Studio(art: art)
            studio.choreography.initialScene = [worker.id: .coffee]
            studio.update(Snapshot([worker]), at: now)
            let start = try XCTUnwrap(studio.byID[worker.id])
            let reference = try visibleHeight(start, art)
            worker.phase = .busy
            worker.action = "部署"
            studio.update(Snapshot([worker]), at: now)
            let first = try XCTUnwrap(studio.byID[worker.id])
            XCTAssertTrue(first.movement.isWalking)
            var heights = [reference]
            for _ in 0..<120 {
                studio.advance(0.1)
                let actor = try XCTUnwrap(studio.byID[worker.id])
                heights.append(try visibleHeight(actor, art))
            }
            let end = try XCTUnwrap(studio.byID[worker.id])
            XCTAssertFalse(end.movement.isWalking)
            XCTAssertEqual(end.spot, Place.server(0).point)
            XCTAssertEqual(first.frame.height, end.frame.height)
            XCTAssertEqual(start.frame.height, end.frame.height)
            XCTAssertLessThanOrEqual(try XCTUnwrap(heights.max()) - XCTUnwrap(heights.min()), 3, "\(source)")
        }
    }

    func testOtherMembersJoiningAndLeavingDoNotResizeServerWorker() throws {
        let studio = Studio(art: try Artwork())
        let members = (0..<25).map {
            Agent(key: "member-\($0)", source: .app, phase: .busy, action: $0 == 0 ? "部署" : "", updated: now)
        }
        for count in [1, 10, 11, 25, 10, 1] {
            studio.update(Snapshot(Array(members.prefix(count))), at: now)
            let worker = try XCTUnwrap(studio.byID[members[0].id])
            XCTAssertEqual(worker.spot, Place.server(0).point)
            XCTAssertEqual(worker.frame.height, 154)
        }
    }

    func testStandingHeightDoesNotDependOnActivityOrLocation() throws {
        let art = try Artwork()
        let places: [Place] = Place.leisure + [.chat(0), .meeting(1), .roaming(0), .support(0), .server(1)]
        for family in ModelFamily.allCases {
            let worker = Agent(key: "demo", source: .openCode, phase: .busy, updated: now, model: family.rawValue)
            for place in places {
                let studio = Studio(art: art)
                studio.choreography.initialScene = [worker.id: place]
                studio.update(Snapshot([worker]), at: now)
                let actor = try XCTUnwrap(studio.byID[worker.id])
                XCTAssertEqual(actor.frame.height, family == .gpt ? 162 : 154, "\(family) \(place)")
                XCTAssertEqual(actor.frame.maxY, place.point.y)
            }
        }
    }
}
