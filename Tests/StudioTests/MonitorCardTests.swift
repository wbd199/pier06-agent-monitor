import AppKit
import Pier06Core
import XCTest

@testable import Pier06

final class MonitorCardTests: XCTestCase {
    private func center(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }

    func testTodayAverageUsesElapsedLocalDayAndHandlesMissingValues() {
        XCTAssertEqual(Display.dailyAverage(output: 1_800, elapsed: 3600), "0.50")
        XCTAssertEqual(Display.dailyAverage(output: 18_600, elapsed: 14.5 * 3600), "0.36")
        XCTAssertEqual(Display.dailyAverage(output: 1, elapsed: 86_399), "<0.01")
        XCTAssertEqual(Display.dailyAverage(output: 0, elapsed: 42), "0")
        XCTAssertEqual(Display.dailyAverage(output: 8, elapsed: 0), "--")
        XCTAssertEqual(Display.dailyAverage(output: nil, elapsed: 42), "--")
        XCTAssertEqual(Display.dailyAverage(output: 8, elapsed: .nan), "--")
    }

    func testOnlyTodayOpensDetailsAndThePathFromTheWallStaysOpen() throws {
        let scene = Sample().scene(try Artwork(), width: 480, scenario: "default")
        for space in [CGRect(-400, -400, 1440, 900), CGRect(0, 0, 1200, 800)] {
            scene.placeBoards(in: space)
            let card = scene.monitorCard
            let start = center(card.screen)
            XCTAssertEqual(card.columns.map(\.0), [.live, .average, .output])
            XCTAssertEqual(card.above, space.minY < 0)
            XCTAssertTrue(space.contains(card.frame))
            for (target, end) in [(Target.monitorPin, center(card.pin)), (.monitorCard, center(card.columns[0].1)),
                                  (.monitorCard, center(card.columns[1].1)), (.today, center(card.columns[2].1))] {
                XCTAssertFalse(scene.showsMonitor)
                XCTAssertNotEqual(scene.target(end), target)
                for i in 0...100 {
                    let k = CGFloat(i) / 100
                    scene.hover = scene.target(CGPoint(x: start.x + (end.x - start.x) * k,
                                                       y: start.y + (end.y - start.y) * k))
                    XCTAssertTrue(scene.showsMonitor)
                }
                XCTAssertEqual(scene.hover, target)
                scene.hover = .background
            }
        }
    }

    func testBothPinsKeepBoundsAndActionsAtScreenEdges() throws {
        let sample = Sample("boards")
        let scene = sample.scene(try Artwork(), width: 480, scenario: "boards")
        let prefs = MemoryPreferences()
        prefs.set(true, forKey: "monitorPinned")
        XCTAssertTrue(DisplayOptions(prefs).monitorPinned)
        XCTAssertFalse(DisplayOptions(prefs).resetPinned)
        for size in StudioSettings.widths {
            let width = CGFloat(size)
            scene.configure(options: scene.options, width: width, maxSize: CGSize(width: 1400, height: 1024))
            for x in [0, -180, width - 1200] {
                for y in [-310, 0] {
                    let screen = CGRect(x, CGFloat(y), 1200, 1120)
                    scene.placeBoards(in: screen)
                    let board = scene.monitorCard, clock = scene.resetCard
                    XCTAssertTrue(screen.contains(board.frame))
                    XCTAssertTrue(screen.contains(clock.frame))
                    XCTAssertFalse(board.frame.intersects(clock.frame))
                    XCTAssertEqual(scene.target(center(board.pin)), .monitorPin)
                    XCTAssertEqual(scene.target(center(clock.pin)), .resetPin)
                    XCTAssertEqual(scene.target(center(board.screen)), .monitor)
                    XCTAssertEqual(scene.target(center(clock.clock)), .clock)
                }
            }
        }
    }

    func testOnlyPinnedCardMovesOutOfTheWayOnNarrowDisplays() throws {
        let scene = Sample("boards").scene(try Artwork(), width: 480, scenario: "boards")
        for x: CGFloat in [0, -160] {
            for y: CGFloat in [0, -625] {
                let available = CGRect(x, y, 640, 1000)
                scene.placeBoards(in: available)
                for monitorPinned in [true, false] {
                    scene.hover = .background
                    var options = scene.options
                    options.monitorPinned = monitorPinned
                    options.resetPinned = !monitorPinned
                    scene.configure(options: options, width: 480, maxSize: available.size)
                    scene.hover = monitorPinned ? .clock : .monitor
                    let board = scene.monitorCard, clock = scene.resetCard
                    XCTAssertTrue(available.contains(board.frame))
                    XCTAssertTrue(available.contains(clock.frame))
                    XCTAssertFalse(board.frame.intersects(clock.frame))
                    XCTAssertEqual(scene.target(center(board.pin)), .monitorPin)
                    XCTAssertEqual(scene.target(center(clock.pin)), .resetPin)
                    XCTAssertEqual(scene.target(center(board.screen)), .monitor)
                    XCTAssertEqual(scene.target(center(clock.clock)), .clock)
                }
            }
        }
    }

    func testPagingShowsAllEnabledClientsAndRetainsTheirCombinedTotal() throws {
        let sample = Sample()
        let scene = sample.scene(try Artwork(), width: 624, scenario: "default")
        var data = sample.snapshot
        data.metrics.platforms = Platform.allCases
        data.metrics.speeds = Dictionary(uniqueKeysWithValues: Platform.allCases.map { ($0, Rate(2)) })
        scene.update(data, at: sample.date)
        scene.hover = .monitor
        let card = scene.monitorCard
        XCTAssertEqual(card.capacity, 6)
        XCTAssertEqual(card.pages, 3)
        XCTAssertEqual(scene.target(center(card.previous)), .previousPage)
        XCTAssertEqual(scene.target(center(card.next)), .nextPage)
        scene.turnMonitorPage(-1)
        XCTAssertEqual(scene.monitorPage, card.pages - 1)
        scene.turnMonitorPage(1)
        XCTAssertEqual(scene.monitorPage, 0)
        scene.turnMonitorPage(1)
        scene.update(data, at: sample.date)
        XCTAssertEqual(scene.monitorPage, 1)
        XCTAssertEqual(scene.snapshot.shownRate()?.value, Double(2 * Platform.allCases.count))
        scene.hover = .background
        XCTAssertEqual(scene.monitorPage, 0)
        scene.toggleMonitorPin()
        scene.turnMonitorPage(1)
        scene.update(sample.snapshot, at: sample.date)
        XCTAssertEqual(scene.monitorPage, 0)
        XCTAssertTrue(scene.showsMonitor)
        XCTAssertEqual(scene.monitorCard.pages, 1)
        XCTAssertNotEqual(scene.target(center(scene.monitorCard.next)), .nextPage)
    }

    func testNoExternalReadoutsAndNoQuotasOnTheMonitor() throws {
        let sample = Sample()
        let scene = sample.scene(try Artwork(), width: 480, scenario: "default")
        var data = sample.snapshot
        func render(_ monitor: Bool) -> Data {
            let r = monitor ? scene.monitorCard.frame : CGRect(origin: .zero, size: scene.layout.size)
            let rep = bitmap(width: Int(r.width), height: Int(r.height)) {
                NSGraphicsContext.pen.translateBy(x: -r.minX, y: -r.minY)
                if monitor { scene.drawMonitorCard() } else { scene.drawLabels() }
            }
            return Data(bytes: rep.bitmapData!, count: rep.bytesPerRow * rep.pixelsHigh)
        }
        let a = render(false), b = render(true)
        data.metrics.speeds = [.codex: Rate(16), .antigravity: Rate(32)]
        scene.update(data, at: sample.date)
        XCTAssertTrue(render(false) == a)
        let c = render(true)
        XCTAssertTrue(c != b)
        data.metrics.daily[.codex] = DailyUsage(TokenUsage(output: 789_123))
        scene.update(data, at: sample.date)
        XCTAssertTrue(render(false) == a)
        let d = render(true)
        XCTAssertTrue(d != c)
        data.metrics.codexLimits = []
        data.metrics.antigravityLimits = []
        scene.update(data, at: sample.date)
        XCTAssertTrue(render(true) == d)
    }

    func testOvernightPinDoesNotDivideYesterdaysOutputByTodaysSeconds() throws {
        let sample = Sample()
        let scene = sample.scene(try Artwork(), width: 480, scenario: "monitor-pinned")
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: sample.date)!
        func panel() -> Data {
            let r = scene.monitorCard.frame
            let image = bitmap(width: Int(r.width), height: Int(r.height)) {
                NSGraphicsContext.pen.translateBy(x: -r.minX, y: -r.minY)
                scene.drawMonitorCard()
            }
            return Data(bytes: image.bitmapData!, count: image.bytesPerRow * image.pixelsHigh)
        }
        let today = panel()
        XCTAssertTrue(scene.advanceClock(tomorrow))
        XCTAssertTrue(panel() != today)
        scene.update(sample.snapshot, at: tomorrow)
        XCTAssertTrue(panel() == today)
    }
}
