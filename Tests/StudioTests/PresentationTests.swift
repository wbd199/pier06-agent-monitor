import AppKit
import Pier06Core
import XCTest

@testable import Pier06

final class PresentationTests: XCTestCase {
    func testEmployeeTooltipsCoverWallAndRearDeskTags() throws {
        let scene = Sample().scene(try Artwork(), width: 624, scenario: "default")
        let left = try XCTUnwrap(scene.seating.seats[0])
        let front = try XCTUnwrap(scene.seating.seats[4])
        let tag = scene.layout.tagBox(1)
        func render(_ draw: () -> Void) -> NSBitmapImageRep {
            bitmap(width: Int(scene.layout.size.width), height: Int(scene.layout.size.height), draw: draw)
        }
        for (target, region) in [(Target.actor(left), scene.layout.wall), (.seat(0), scene.layout.wall),
                                 (.actor(front), tag), (.seat(4), tag)] {
            scene.hover = target
            let tip = render { scene.drawTooltip() }
            let indicators = render { scene.drawMonitor(); scene.drawTags() }
            let result = render { scene.drawAll() }
            let top = try XCTUnwrap(tip.bitmapData)
            let under = try XCTUnwrap(indicators.bitmapData)
            let pixels = try XCTUnwrap(result.bitmapData)
            var overlap = 0, hidden = 0
            for y in Int(region.minY)..<Int(region.maxY) {
                for x in Int(region.minX)..<Int(region.maxX) {
                    let p = y * tip.bytesPerRow + x * 4
                    guard top[p + 3] == 255, under[p + 3] == 255 else { continue }
                    overlap += 1
                    if (0..<3).contains(where: { abs(Int(top[p + $0]) - Int(pixels[p + $0])) > 1 }) {
                        hidden += 1
                    }
                }
            }
            XCTAssertGreaterThan(overlap, 30, "样例应覆盖读数或桌牌")
            XCTAssertEqual(hidden, 0, "\(target) 的浮框被遮挡")
        }
    }

    func testTooltipFollowsWalkerUnderStationaryPointerThenClears() throws {
        let scene = Studio(art: try Artwork())
        var member = Agent(key: "walking", source: .codex, phase: .busy, action: "编辑文件", updated: scene.now)
        scene.update(Snapshot([member]), at: scene.now)
        member.action = "部署"
        scene.update(Snapshot([member]), at: scene.now)
        for _ in 0..<90 {
            scene.advance(0.1)
            if let actor = scene.byID[member.id], actor.spot.x > 700 && actor.spot.y == Stage.frontAisleY { break }
        }
        let actor = try XCTUnwrap(scene.byID[member.id])
        XCTAssertTrue(actor.movement.isWalking)
        let frame = scene.layout.convert(actor.frame)
        let point = CGPoint(x: frame.midX, y: frame.midY)
        scene.pointer = point
        scene.hover = scene.target(point)
        XCTAssertEqual(scene.hover, .actor(member.id))
        XCTAssertTrue(scene.advance(0.1))
        XCTAssertEqual(scene.hover, .actor(member.id))
        XCTAssertNotEqual(scene.hoveredActor?.frame, actor.frame)
        for _ in 0..<8 where scene.hover == .actor(member.id) {
            XCTAssertTrue(scene.advance(0.1))
        }
        XCTAssertEqual(scene.hover, .background)
        XCTAssertNil(scene.hoveredActor)
        XCTAssertFalse(scene.advance(0.1))
    }

    func testConcurrentClientsAllContributeToMonitorTotals() {
        let now = Date()
        var snap = Snapshot([
            Agent(key: "a", source: .claude, phase: .busy, updated: now, began: now.addingTimeInterval(-2)),
            Agent(key: "b", source: .kimi, phase: .busy, updated: now, began: now.addingTimeInterval(-4)),
            Agent(key: "c", source: .codex, phase: .busy, updated: now, began: now)
        ], feeds: [.codex: .ready, .kimi: .ready, .claude: .ready])
        snap.metrics.platforms = [.codex, .kimi, .claude]
        snap.metrics.speeds = [.codex:Rate(30), .kimi:Rate(20), .claude:Rate(10)]
        snap.metrics.daily = [.codex:1, .kimi:2, .claude:4].mapValues { DailyUsage(TokenUsage(output: $0)) }
        XCTAssertEqual(snap.metrics.platforms.map { snap.shownRate($0)?.value }, [30, 20, 10])
        XCTAssertEqual(snap.shownRate()?.value, 60)
        XCTAssertEqual(snap.shownOutput(), 7)
    }

    func testTotalPlatformAndMemberSpeedsUsePlainNumbers() {
        var snapshot = Snapshot()
        snapshot.metrics.speeds = [.codex: Rate(32, estimated: true), .antigravity: Rate(16, estimated: true)]
        snapshot.metrics.members["agent"] = Rate(12.6, estimated: true)
        XCTAssertEqual(snapshot.shownRate(), Rate(48, estimated: true))
        XCTAssertEqual(Display.speed(snapshot.shownRate()), "48")
        XCTAssertEqual(Display.speed(snapshot.shownRate(.codex)), "32")
        XCTAssertEqual(Display.speed(snapshot.shownRate(.antigravity)), "16")
        XCTAssertEqual(Display.speed(snapshot.metrics.members["agent"]), "13")
    }

    func testAllPresetsAndMetricCombinationsFit() {
        for w in [480, 624, 768, 960] {
            for failure in [false, true] {
                for mask in 0..<16 {
                    var options = DisplayOptions()
                    options.showTotal = mask & 1 != 0
                    options.showSources = mask & 2 != 0
                    options.showToday = mask & 4 != 0
                    options.showAverage = mask & 8 != 0
                    let layout = Dashboard(width: CGFloat(w), maxSize: CGSize(width: 1500, height: 900), failure: failure)
                    let card = MonitorCard(layout: layout, options: options, count: 2)
                    XCTAssertEqual(card.columns.count, (mask >> 1).nonzeroBitCount)
                    XCTAssertEqual(layout.size.width, CGFloat(w))
                    XCTAssertEqual(layout.dock.midX, layout.room.midX)
                    XCTAssertEqual(layout.status.count, failure ? 5 : 4)
                    let canvas = CGRect(origin: .zero, size: layout.size)
                    XCTAssertEqual(layout.room.width, CGFloat(w))
                    XCTAssertEqual(layout.scale, layout.room.height / 1024, accuracy: 0.00001)
                    XCTAssertTrue(canvas.contains(layout.room))
                    XCTAssertTrue(canvas.contains(layout.dock))
                    XCTAssertTrue(layout.room.contains(layout.wall))
                    XCTAssertEqual(layout.size, layout.room.size)
                    XCTAssertTrue(layout.room.contains(layout.dock))
                    XCTAssertTrue(layout.convert(CGRect(456, 898, 624, 66)).contains(layout.dock))
                    for (_, rect) in layout.status {
                        XCTAssertTrue(canvas.contains(rect))
                        XCTAssertTrue(layout.dock.contains(CGPoint(x: rect.midX, y: rect.midY)))
                        XCTAssertGreaterThanOrEqual(rect.height, 22)
                        XCTAssertGreaterThan(rect.width, 28)
                    }
                    XCTAssertTrue(layout.labels.allSatisfy { layout.room.contains($0) })
                }
            }
        }
    }
    func testLimitedScreenAndCoordinateRoundTrip() {
        let maxSize = CGSize(width: 720, height: 500)
        let layout = Dashboard(width: 960, maxSize: maxSize, failure: false)
        XCTAssertLessThanOrEqual(layout.size.width, maxSize.width)
        XCTAssertLessThanOrEqual(layout.size.height, maxSize.height)
        for p in Stage.desks {
            let r = layout.convert(CGRect(origin: p, size: CGSize(width: 1, height: 1)))
            XCTAssertEqual(layout.location(r.origin).x, p.x, accuracy: 0.001)
            XCTAssertEqual(layout.location(r.origin).y, p.y, accuracy: 0.001)
        }
    }
    func testDurationCompactValuesAndMissingData() {
        XCTAssertEqual(Display.duration(nil), "--")
        XCTAssertEqual(Display.duration(6), "6秒")
        XCTAssertEqual(Display.duration(181), "3分 01秒")
        XCTAssertEqual(Display.duration(7322), "2时 02分")
        XCTAssertEqual(Display.compact(18600), "18.6k")
        XCTAssertEqual(Display.compact(1_254_000), "1.3M")
        XCTAssertEqual(Display.speed(nil), "--")
        XCTAssertEqual(Display.speed(Rate(0)), "0")
        XCTAssertEqual(Display.speed(Rate(32, estimated: true)), Display.speed(Rate(32)))
        XCTAssertEqual(Display.speed(Rate(12000, estimated: true)), "12k")
        XCTAssertEqual(Display.speed(Rate(.nan, estimated: true)), "--")
        XCTAssertEqual(Display.percent(0), "0%")
        XCTAssertEqual(Display.percent(0.03), "<1%")
        XCTAssertEqual(Display.percent(nil), "--")
        XCTAssertEqual(Display.reset(nil, now: Date()), "--")
        var snapshot = Snapshot(feeds: [.codex: .ready, .app: .missing, .cli: .missing])
        XCTAssertNil(snapshot.shownRate(.antigravity))
        XCTAssertEqual(snapshot.shownRate(.codex)?.value, 0)
        XCTAssertEqual(snapshot.shownOutput(), 0)
        snapshot.metrics.pending.insert(.codex)
        XCTAssertNil(snapshot.shownOutput())
        XCTAssertNil(snapshot.shownRate(.codex))
        snapshot.metrics.daily[.codex] = DailyUsage(TokenUsage(output: 23))
        XCTAssertNil(snapshot.shownOutput())
        snapshot.metrics.pending = []
        XCTAssertEqual(snapshot.shownOutput(), 23)
    }
    func testTodayIncludesAllPagesAndDistinguishesMissingAndPartialValues() throws {
        var snapshot = Snapshot(feeds: [.codex: .ready, .app: .ready, .claude: .ready])
        snapshot.metrics.platforms = [.codex, .antigravity, .claude]
        let clients = snapshot.metrics.platforms
        XCTAssertEqual(snapshot.shownUsage()?.total.value, 0)
        XCTAssertNil(snapshot.shownUsage()?.reasoning.value)
        XCTAssertEqual(Array(UsagePage(clients, page: 0).sources), [.codex, .antigravity])
        XCTAssertEqual(Array(UsagePage(clients, page: 1).sources), [.claude])
        XCTAssertEqual(UsagePage(clients, page: 7).index, 1)
        XCTAssertTrue(UsagePage([], page: 0).sources.isEmpty)
        snapshot.metrics.daily = [
            .codex: DailyUsage(TokenUsage(input: 100, cachedInput: 0, output: 30, reasoning: 4)),
            .antigravity: DailyUsage(TokenUsage(input: 200, output: 70)),
            .claude: DailyUsage(TokenUsage(input: 40, cachedInput: 12, output: 60))
        ]
        let day = try XCTUnwrap(snapshot.shownUsage())
        XCTAssertEqual(day.output.value, snapshot.shownOutput())
        XCTAssertEqual(day.total.value, 500)
        XCTAssertFalse(day.total.partial)
        XCTAssertEqual(snapshot.shownUsage(.codex)?.cacheRead.value, 0)
        XCTAssertNil(snapshot.shownUsage(.antigravity)?.cacheRead.value)
        XCTAssertEqual(day.cacheRead.value, 12)
        XCTAssertTrue(day.cacheRead.partial)
        XCTAssertEqual(day.reasoning.value, 4)
        XCTAssertTrue(day.reasoning.partial)
        XCTAssertNil(day.cacheWrite.value)
        snapshot.metrics.pending.insert(.antigravity)
        XCTAssertNil(snapshot.shownUsage())
        XCTAssertNil(snapshot.shownUsage(.antigravity))
        XCTAssertEqual(snapshot.shownUsage(.codex)?.total.value, 130)
    }

    func testPrivacyHidesAnySearchableProjectAndTitle() {
        let model = Directory()
        let a = Agent(
            key: "abcdefg", source: .codex, project: "项目敏感词", name: "私有名称", phase: .busy,
            updated: Date(), title: "示例标题")
        XCTAssertEqual(model.label(a), "项目敏感词")
        model.concealed = true
        XCTAssertEqual(model.label(a), "DEFG")
        XCTAssertEqual(model.title(a), "会话 #CDEFG")
        XCTAssertFalse(model.title(a).contains(a.title))
    }
    func testWorkingLightAndIdleRingAtEveryDesktopSize() throws {
        let art = try Artwork()
        for width in StudioSettings.widths {
            let scene = Sample("wide").scene(art, width: CGFloat(width), scenario: "wide")
            for scale: CGFloat in [1, 2] {
                let image = bitmap(width: Int(scene.layout.size.width * scale),
                                   height: Int(scene.layout.size.height * scale), scale: scale) {
                    scene.drawTags()
                }
                for phase in [Phase.busy, .idle] {
                    let actor = try XCTUnwrap(scene.actors.first { $0.agent.phase == phase })
                    let seat = try XCTUnwrap(scene.seating.seats.firstIndex(of: actor.agent.id))
                    let tag = scene.layout.tagBox(seat)
                    let x = Int((tag.maxX - scene.layout.tagSize * 0.60) * scale)
                    let y = Int(tag.midY * scale)
                    let middle = try XCTUnwrap(image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                    if phase == .busy {
                        XCTAssertGreaterThan(middle.greenComponent, 0.9)
                        XCTAssertGreaterThan(middle.greenComponent - middle.redComponent, 0.6)
                        XCTAssertGreaterThan(middle.greenComponent - middle.blueComponent, 0.4)
                    } else {
                        // 空心环中间露出桌牌底色，边缘足够亮。
                        XCTAssertLessThan(middle.greenComponent, 0.28)
                        let radius = Int(scene.layout.tagSize * 0.4 * scale)
                        let rim = (x - radius...x + radius).compactMap {
                            image.colorAt(x: $0, y: y)?.usingColorSpace(.sRGB)?.greenComponent
                        }
                        XCTAssertGreaterThan(try XCTUnwrap(rim.max()), 0.42)
                    }
                }
            }
        }
    }

    func testDeskTagsLeaveRoomForFrontRowHair() throws {
        let art = try Artwork()
        for width in StudioSettings.widths {
            for scenario in ["full", "wide"] {
                let scene = Sample(scenario).scene(art, width: CGFloat(width), scenario: scenario)
                for (i, desk) in Stage.desks.enumerated() {
                    let tag = scene.layout.tagBox(i)
                    XCTAssertEqual(scene.target(CGPoint(x: tag.midX, y: tag.midY)), .seat(i))
                    XCTAssertEqual(Place.desk(i).point, desk)
                    if i < 3 {
                        // 以最高的 GPT 坐姿计算，即使前排临时离座也要留出完整空间。
                        let top = Stage.desks[i + 3].y - 141
                        XCTAssertLessThan(tag.maxY, scene.layout.room.minY + top * scene.layout.scale)
                    }
                }
            }
        }
    }

    func testPierSignClearsFishingAreaAndKeepsEachFilterClickable() throws {
        let art = try Artwork()
        for width in StudioSettings.widths {
            let scene = Sample("terrace").scene(art, width: CGFloat(width), scenario: "terrace")
            let original = scene.layout.size
            for name in ["terrace", "error", "empty"] {
                let sample = Sample(name)
                scene.update(sample.snapshot, at: sample.date)
                let layout = scene.layout
                XCTAssertEqual(layout.size, original)
                XCTAssertEqual(layout.status.count, name == "error" ? 5 : 4)
                for (filter, r) in layout.status {
                    for x in [r.minX + 2, r.midX, r.maxX - 2] {
                        XCTAssertEqual(scene.target(CGPoint(x: x, y: r.midY)), .members(filter))
                    }
                }
                let layer = bitmap(width: Int(original.width), height: Int(original.height)) { scene.drawDock() }
                let area = layout.convert(CGRect(1097, 894, 73, 85)).integral
                for y in Int(area.minY)..<Int(area.maxY) {
                    for x in Int(area.minX)..<Int(area.maxX) {
                        XCTAssertEqual(layer.colorAt(x: x, y: y)?.alphaComponent, 0)
                    }
                }
                // 牌面不盖住甲板、救生圈或底下的桩脚。窗口到海面就结束。
                for stageY: CGFloat in [894, 970, 993] {
                    let y = Int(layout.scale * stageY)
                    let covered = (0..<layer.pixelsWide).contains {
                        (layer.colorAt(x: $0, y: y)?.alphaComponent ?? 0) > 0
                    }
                    XCTAssertFalse(covered)
                }
                // 只允许读数与刻字。若读数层重画整块木头，透明区域会消失。
                let dock = layout.dock.integral
                var marks = 0
                for y in Int(dock.minY)..<Int(dock.maxY) {
                    for x in Int(dock.minX)..<Int(dock.maxX) {
                        if (layer.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0 { marks += 1 }
                    }
                }
                XCTAssertGreaterThan(marks, 100)
                XCTAssertLessThan(CGFloat(marks), dock.width * dock.height * 0.7)
            }
        }
    }

    func testWoodSignsFollowLightAndHoverWithoutChangingHitTargets() throws {
        let scene = Sample().scene(try Artwork(), width: 480, scenario: "default")
        var options = scene.options
        options.reduced = true
        scene.configure(options: options, width: 480, maxSize: CGSize(width: 800, height: 600))
        func pixels(_ draw: () -> Void) -> Data {
            let rep = bitmap(width: Int(scene.layout.size.width), height: Int(scene.layout.size.height), draw: draw)
            return Data(bytes: rep.bitmapData!, count: rep.bytesPerRow * rep.pixelsHigh)
        }
        var tags = Set<Data>(), pier = Set<Data>()
        let seat = scene.layout.labels[0]
        let first = try XCTUnwrap(scene.layout.status.first).1
        let badge = CGPoint(x: first.midX, y: first.midY)
        for name in ["dawn", "default", "dusk", "night"] {
            scene.advanceClock(Sample(name).date)
            let plain = pixels(scene.drawTags), status = pixels(scene.drawDock)
            tags.insert(plain)
            pier.insert(status)
            scene.hover = scene.target(seat)
            XCTAssertEqual(scene.hover, .seat(0))
            XCTAssertTrue(pixels(scene.drawTags) != plain)
            scene.hover = scene.target(badge)
            XCTAssertEqual(scene.hover, .members(.all))
            XCTAssertTrue(pixels(scene.drawDock) != status)
            scene.hover = .background
            XCTAssertTrue(pixels(scene.drawDock) == status)
        }
        XCTAssertEqual(tags.count, 4)
        XCTAssertEqual(pier.count, 4)
    }

    func testReferenceAndAtlasDimensions() throws {
        let art = try Artwork()
        XCTAssertEqual(art.background.width, 1536)
        XCTAssertEqual(art.background.height, 1024)
        XCTAssertEqual(art.pearlPortraits.count, 4)
        XCTAssertEqual(art.irisCoffee.width, 116)
        XCTAssertEqual(art.irisCoffee.height, 154)
        XCTAssertEqual(art.screens.count, 6)
        for sheet in [art[.pearl].seated, art[.iris].seated, art[.pearl].moving, art[.iris].moving] {
            XCTAssertEqual(sheet.count, 12)
            XCTAssertTrue(sheet.allSatisfy { $0.width > 208 && $0.height > 260 })
        }
        let sample = Sample()
        let scene = sample.scene(art, width: 624, scenario: "default")
        XCTAssertEqual(scene.layout.room, CGRect(0, 0, 624, 416))
        for (i, point) in scene.layout.labels.enumerated() {
            XCTAssertEqual(scene.target(point), .seat(i))
        }
        XCTAssertEqual(scene.layout.status.count, 4)
        XCTAssertEqual(scene.actors.count, 6)
        XCTAssertEqual(scene.actors.filter { $0.desk != nil }.count, 5)
        XCTAssertEqual(scene.snapshot.shownOutput(), 18600)
        XCTAssertEqual(scene.snapshot.shownRate()?.value, 48)
        let activeID = try XCTUnwrap(scene.seating.seats[0])
        XCTAssertEqual(scene.byID[activeID]?.outfit, 0)
    }

    func testPerDisplayPlacementAfterResolutionChangeAndReconnect() throws {
        let original = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let other = CGRect(x: -1920, y: 24, width: 1920, height: 1000)
        let room = CGRect(x: 796, y: 14, width: 624, height: 416)
        let pinned = StudioPosition(frame: room, visible: original)
        let centered = StudioPosition(frame: CGRect(x: -1272, y: 316, width: 624, height: 416), visible: other)
        let saved = try JSONEncoder().encode(["one": pinned, "two": centered])
        let positions = try JSONDecoder().decode([String: StudioPosition].self, from: saved)
        XCTAssertEqual(positions["one"]?.frame(size: room.size, visible: original), room)
        let moved = try XCTUnwrap(positions["one"]?.frame(size: room.size, visible: other))
        XCTAssertEqual(other.maxX - moved.maxX, 20)
        XCTAssertEqual(moved.minY - other.minY, 14)
        let center = try XCTUnwrap(positions["two"]?.frame(size: room.size, visible: original))
        XCTAssertEqual(center.midX, original.midX)
        XCTAssertEqual(center.midY, original.midY)
        let tiny = CGRect(x: 0, y: 0, width: 631, height: 417)
        XCTAssertTrue(tiny.contains(pinned.frame(size: room.size, visible: tiny)))
    }
}
