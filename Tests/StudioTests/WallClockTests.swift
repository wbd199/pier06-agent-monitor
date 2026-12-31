import AppKit
import Pier06Core
import XCTest

@testable import Pier06

final class WallClockTests: XCTestCase {
    func testClockToPinHasNoDeadZoneAndHiddenCardDoesNotTakeClicks() throws {
        let scene = Sample("all").scene(try Artwork(), width: 624, scenario: "all")
        for monitorPinned in [false, true] {
            for size in StudioSettings.widths {
                for mode in QuotaMode.allCases {
                    var options = scene.options
                    options.monitorPinned = monitorPinned
                    options.mode = mode
                    options.reduced = true
                    scene.configure(options: options, width: CGFloat(size), maxSize: CGSize(width: 1550, height: 990))
                    let card = scene.resetCard
                    XCTAssertTrue(card.above)
                    XCTAssertLessThan(card.box.maxY, card.clock.minY)
                    XCTAssertEqual(card.box.midX, card.clock.midX, accuracy: 0.5)
                    XCTAssertFalse(card.box.intersects(scene.layout.wall))
                    XCTAssertFalse(card.box.intersects(card.clock))
                    XCTAssertTrue(card.box.contains(card.pin))
                    let center = CGPoint(x: card.clock.midX, y: card.clock.midY)
                    let button = CGPoint(x: card.pin.midX, y: card.pin.midY)
                    XCTAssertFalse(scene.showsResets)
                    XCTAssertNotEqual(scene.target(button), .resetPin)
                    for end in [button, CGPoint(x: card.pin.maxX - 2, y: card.pin.minY + 2),
                                CGPoint(x: card.box.minX + 8, y: card.box.maxY - 5)] {
                        for step in 0...100 {
                            let f = CGFloat(step) / 100
                            let p = CGPoint(x: center.x + (end.x - center.x) * f, y: center.y + (end.y - center.y) * f)
                            scene.hover = scene.target(p)
                            XCTAssertTrue(scene.showsResets)
                        }
                        XCTAssertEqual(scene.hover, card.pin.contains(end) ? .resetPin : .resetCard)
                        scene.hover = scene.target(scene.layout.labels[0])
                        XCTAssertFalse(scene.showsResets)
                    }
                }
            }
        }
    }

    @MainActor func testResetPinSurvivesSnapshotsAndDoesNotFollowWindowLevel() throws {
        let settings = StudioSettings(MemoryPreferences())
        settings.flag(.pinned).wrappedValue = true
        var options = DisplayOptions(settings.prefs)
        XCTAssertFalse(options.resetPinned)
        settings.flag(.pinned).wrappedValue = false
        settings.prefs.set(true, forKey: "resetPinned")
        options = DisplayOptions(settings.prefs)
        XCTAssertFalse(settings.flag(.pinned).wrappedValue)
        let sample = Sample()
        let scene = Studio(art: try Artwork())
        for monitorPinned in [false, true] {
            options.monitorPinned = monitorPinned
            scene.configure(options: options, width: 624, maxSize: CGSize(width: 1300, height: 900))
            scene.update(sample.snapshot, at: sample.date)
            let button = scene.resetCard.pin
            XCTAssertTrue(scene.showsResets)
            XCTAssertEqual(scene.target(CGPoint(x: button.midX, y: button.midY)), .resetPin)
            scene.hover = scene.target(scene.layout.labels[1])
            XCTAssertNotNil(scene.hoveredActor)
            XCTAssertTrue(scene.showsResets)
            scene.hover = .background
        }
        scene.toggleResetPin()
        XCTAssertFalse(scene.showsResets)
    }

    func testCardClampsToScreenAndKeepsTheClockReachable() throws {
        let scene = Sample("all").scene(try Artwork(), width: 624, scenario: "all")
        let initial = scene.layout.size
        let rightEdge = CGRect(-780, -300, 1420, 900)
        scene.placeBoards(in: rightEdge)
        XCTAssertTrue(scene.resetCard.above)
        XCTAssertTrue(rightEdge.contains(scene.resetCard.frame))
        XCTAssertLessThan(scene.resetCard.box.midX, scene.resetCard.clock.midX)
        XCTAssertGreaterThan(scene.resetCard.box.maxX, scene.resetCard.clock.maxX)
        let topEdge = rightEdge.offsetBy(dx: 0, dy: 300)
        scene.placeBoards(in: topEdge)
        XCTAssertFalse(scene.resetCard.above)
        XCTAssertTrue(topEdge.contains(scene.resetCard.frame))
        XCTAssertGreaterThan(scene.resetCard.box.minY, scene.resetCard.clock.maxY)
        XCTAssertEqual(scene.layout.size, initial)
    }

    func testQuotaCountsDoNotResizeTheStudio() throws {
        let scene = Studio(art: try Artwork())
        for monitorPinned in [false, true] {
            var options = DisplayOptions()
            options.mode = .all
            options.monitorPinned = monitorPinned
            scene.configure(options: options, width: 624, maxSize: CGSize(width: 1300, height: 900))
            let closed = scene.previewBounds
            let canvas = scene.layout.size
            var data = Snapshot()
            for count in [0, 1, 2, 6, 8] {
                data.metrics.codexLimits = []
                data.metrics.antigravityLimits = (0..<count).map { Limit(.antigravity, group: String($0), period: "7d") }
                scene.update(data)
                XCTAssertEqual(scene.visibleLimits.count, count)
                XCTAssertEqual(scene.previewBounds, closed)
                scene.hover = .clock
                XCTAssertTrue(scene.previewBounds.contains(scene.resetCard.frame))
                XCTAssertEqual(scene.layout.size, canvas)
                scene.hover = .background
            }
        }
    }

    func testOnlyClockCardShowsUsageAndResetTimeEvenWithMonitorPinned() throws {
        let scene = Studio(art: try Artwork())
        var snapshot = Sample().snapshot
        let now = Sample().date
        func labels() -> Data {
            let rect = scene.previewBounds
            let rep = bitmap(width: Int(rect.width), height: Int(rect.height)) {
                NSGraphicsContext.pen.translateBy(x: -rect.minX, y: -rect.minY)
                scene.drawLabels()
            }
            return Data(bytes: rep.bitmapData!, count: rep.bytesPerRow * rep.pixelsHigh)
        }
        for monitorPinned in [false, true] {
            var options = DisplayOptions()
            options.mode = .all
            options.monitorPinned = monitorPinned
            scene.configure(options: options, width: 624, maxSize: CGSize(width: 1300, height: 900))
            func changeReset(_ interval: TimeInterval, used: Double = 24) {
                snapshot.metrics.codexLimits[0] = Limit(.codex, group: "Codex", period: "5h", used: used,
                                                      reset: now.addingTimeInterval(interval))
                scene.update(snapshot, at: now)
            }
            changeReset(900)
            let outside = labels()
            scene.hover = .clock
            let first = labels()
            XCTAssertTrue(first != outside)
            changeReset(3600)
            let second = labels()
            XCTAssertTrue(second != first)
            changeReset(3600, used: 89)
            XCTAssertTrue(labels() != second)
            scene.hover = .background
            XCTAssertTrue(labels() == outside)
        }
    }

    func testPinnedResetExpiresOnTimeEvenWithNoNewSnapshot() throws {
        let scene = Studio(art: try Artwork())
        var options = DisplayOptions()
        options.resetPinned = true
        options.reduced = true
        scene.configure(options: options, width: 480, maxSize: CGSize(width: 1200, height: 900))
        var sample = Snapshot()
        let now = Sample().date
        let reset = now.addingTimeInterval(60)
        let limit = Limit(.codex, group: "Codex", period: "5h", used: 87, reset: reset)
        sample.metrics.platforms = [.codex]
        sample.metrics.codexLimits = [limit]
        scene.update(sample, at: now)
        func card() -> Data {
            let rect = scene.resetCard.box.integral
            let image = bitmap(width: Int(rect.width), height: Int(rect.height)) {
                NSGraphicsContext.pen.translateBy(x: -rect.minX, y: -rect.minY)
                scene.drawLabels()
            }
            return Data(bytes: image.bitmapData!, count: image.bytesPerRow * image.pixelsHigh)
        }
        let active = card()
        XCTAssertFalse(scene.advanceClock(reset.addingTimeInterval(-1)))
        XCTAssertTrue(scene.advanceClock(reset))
        let expired = card()
        XCTAssertTrue(active != expired)
        XCTAssertFalse(scene.advanceClock(reset.addingTimeInterval(1)))
        sample.metrics.codexLimits = [limit.empty]
        scene.update(sample, at: reset.addingTimeInterval(2))
        XCTAssertTrue(expired == card())
        XCTAssertTrue(scene.showsResets)
    }

    func testLocalTimeAndHourHandBetweenHourMarks() throws {
        let date = Date(timeIntervalSince1970: 14 * 3600 + 30 * 60 + 15)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let dial = WallClock(date, reduced: false, lighting: .day, calendar: calendar)
        XCTAssertEqual(dial.hourAngle, .pi * 2.5 / 6, accuracy: 0.0001)
        XCTAssertEqual(dial.minuteAngle, .pi, accuracy: 0.0001)
        XCTAssertEqual(dial.second, 15)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 5 * 3600 + 45 * 60))
        let shifted = WallClock(date, reduced: false, lighting: .day, calendar: calendar)
        XCTAssertEqual(shifted.hour, 8)
        XCTAssertEqual(shifted.minute, 15)
        XCTAssertEqual(shifted.second, 15)
    }

    func testClockFollowsSystemDateAcrossMidnightAndWhenAnimationIsPaused() throws {
        let scene = Studio(art: try Artwork())
        let midnight = Calendar.current.startOfDay(for: Date())
        let previous = midnight.addingTimeInterval(-1)
        scene.advanceClock(previous)
        XCTAssertEqual(scene.wallClock.hour, 11)
        XCTAssertEqual(scene.wallClock.minute, 59)
        XCTAssertEqual(scene.wallClock.second, 59)
        scene.advanceClock(midnight)
        XCTAssertEqual(scene.wallClock.hour, 0)
        XCTAssertEqual(scene.wallClock.minute, 0)
        XCTAssertEqual(scene.wallClock.second, 0)
        let initial = scene.wallClock
        scene.advance(13)
        XCTAssertEqual(scene.wallClock, initial)
        scene.advanceClock(midnight.addingTimeInterval(40))
        XCTAssertEqual(scene.wallClock.second, 40)
        scene.advanceClock(previous)
        XCTAssertEqual(scene.wallClock.second, 59)

        var options = DisplayOptions()
        options.reduced = true
        scene.configure(options: options, width: 624, maxSize: CGSize(width: 2000, height: 2000))
        scene.advanceClock(midnight)
        let still = scene.wallClock
        XCTAssertNil(still.second)
        scene.advanceClock(midnight.addingTimeInterval(59))
        XCTAssertEqual(scene.wallClock, still)
        scene.advanceClock(midnight.addingTimeInterval(60))
        XCTAssertEqual(scene.wallClock.minute, 1)
    }

    func testDialDimsWithRoomEvenWithReducedMotion() throws {
        let scene = Studio(art: try Artwork())
        var options = DisplayOptions()
        options.reduced = true
        scene.configure(options: options, width: 624, maxSize: CGSize(width: 1200, height: 900))
        func dial(_ phase: String) throws -> CGFloat {
            scene.advanceClock(Sample(phase).date)
            let image = bitmap(width: 48, height: 48) {
                scene.wallClock.draw(in: CGRect(0, 0, 48, 48))
            }
            // 九点方向的空白表盘，避开刻度和指针。
            let color = try XCTUnwrap(image.colorAt(x: 11, y: 24)?.usingColorSpace(.deviceGray))
            return color.whiteComponent
        }
        let day = try dial("default"), dusk = try dial("dusk"), night = try dial("night")
        XCTAssertLessThan(dusk, day)
        XCTAssertLessThan(night, dusk)
        XCTAssertLessThan(night, day * 0.75)
    }

    func testClockAdvancesAndMatchesHitTargetAtAllWindowSizes() throws {
        let scene = Studio(art: try Artwork())
        let date = Calendar.current.startOfDay(for: Sample().date)
        for width: CGFloat in [480, 624, 768, 960] {
            var options = DisplayOptions()
            for monitorPinned in [false, true] {
                options.monitorPinned = monitorPinned
                scene.configure(options: options, width: width, maxSize: CGSize(width: 2000, height: 2000))
                let face = scene.layout.convert(WallClock.bounds)
                XCTAssertEqual(scene.target(CGPoint(x: face.midX, y: face.midY)), .clock)
                for scale: CGFloat in [1, 2] {
                    let box = face.inset(-4).integral
                    func render(_ seconds: Double) -> Data {
                        scene.advanceClock(date.addingTimeInterval(seconds))
                        let image = bitmap(width: Int(box.width * scale), height: Int(box.height * scale), scale: scale) {
                            NSGraphicsContext.pen.translateBy(x: -box.minX, y: -box.minY)
                            scene.wallClock.draw(in: face)
                        }
                        return Data(bytes: image.bitmapData!, count: image.bytesPerRow * image.pixelsHigh)
                    }
                    let start = render(0)
                    XCTAssertNotEqual(start, render(15))
                    XCTAssertNotEqual(start, render(12 * 3600))
                    XCTAssertEqual(scene.wallClock.hour, 0)
                }
            }
        }
    }
}
