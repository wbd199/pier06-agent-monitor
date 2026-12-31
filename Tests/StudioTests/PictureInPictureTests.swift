import AppKit
import Pier06Core
import XCTest

@testable import Pier06

@MainActor final class PictureInPictureTests: XCTestCase {
    func testEdgeSwitchIsSharedAndOffByDefault() {
        let prefs = MemoryPreferences()
        let settings = StudioSettings(prefs)
        XCTAssertFalse(settings.flag(.hideAtEdge).wrappedValue)
        settings.flag(.hideAtEdge).wrappedValue = true
        settings.flag(.pictureInPicture).wrappedValue = true
        XCTAssertTrue(StudioSettings(prefs).flag(.hideAtEdge).wrappedValue)
        settings.flag(.hideAtEdge).wrappedValue = false
        settings.flag(.pictureInPicture).wrappedValue = false
        XCTAssertFalse(settings.flag(.hideAtEdge).wrappedValue)
    }

    func testNormalWindowRestoresAfterDraggingTab() {
        let area = CGRect(-1440, 30, 1440, 870)
        for width in StudioSettings.widths {
            let size = CGSize(width: width, height: width * 2 / 3)
            for x in [area.minX, area.maxX - size.width] {
                let home = CGRect(x, 100, size.width, size.height)
                let placement = PicturePlacement(home: home, area: area)
                XCTAssertFalse(placement.isPictureInPicture)
                let tab = placement.restingFrame(hideAtEdge: true)
                XCTAssertEqual(tab.size, PicturePlacement.tab)
                XCTAssertEqual(PicturePlacement(dropped: tab, area: area, homeSize: size).home, home)
                let offEdge = tab.offsetBy(dx: x == area.minX ? 40 : -40, dy: 0)
                let moved = PicturePlacement(dropped: offEdge, area: area, homeSize: size)
                XCTAssertEqual(moved.restingFrame(hideAtEdge: true).size, size)
            }
        }
    }

    func testModesShareWidthButKeepSeparateWindowFlagsAfterRelaunch() {
        let prefs = MemoryPreferences()
        let settings = StudioSettings(prefs)
        XCTAssertEqual(StudioSettings.widths, [480, 624, 768, 960])
        settings.width = 768
        settings.flag(.locked).wrappedValue = true
        settings.flag(.pictureInPicture).wrappedValue = true
        XCTAssertEqual(settings.width, 768)
        XCTAssertTrue(settings.flag(.pinned).wrappedValue)
        XCTAssertFalse(settings.flag(.locked).wrappedValue)
        settings.width = 960
        settings.flag(.hideAtEdge).wrappedValue = false
        let restored = StudioSettings(prefs)
        XCTAssertTrue(restored.pictureInPicture)
        XCTAssertEqual(restored.width, 960)
        XCTAssertFalse(restored.flag(.hideAtEdge).wrappedValue)
        restored.flag(.pictureInPicture).wrappedValue = false
        XCTAssertEqual(restored.width, 960)
        XCTAssertNil(prefs.object(forKey: "pip.width"))
        XCTAssertFalse(restored.flag(.pinned).wrappedValue)
        XCTAssertTrue(restored.flag(.locked).wrappedValue)
    }

    func testOldWidthsMergeOnceUsingTheActiveMode() {
        for picture in [false, true] {
            let prefs = MemoryPreferences()
            prefs.set(picture, forKey: "pictureInPicture")
            prefs.set(624, forKey: "width")
            prefs.set(960, forKey: "pip.width")
            let settings = StudioSettings(prefs)
            XCTAssertEqual(settings.width, picture ? 960 : 624)
            XCTAssertNil(prefs.object(forKey: "pip.width"))
            settings.width = 480
            settings.flag(.pictureInPicture).wrappedValue.toggle()
            XCTAssertEqual(StudioSettings(prefs).width, 480)
        }
    }

    func testExpandingTowardScreenInteriorAndRestoringHome() {
        for area in [CGRect(0, 40, 1280, 720), CGRect(-960, -132, 960, 660)] {
            for x in [area.minX + 8, area.midX - 100, area.maxX - 197] {
                for y in [area.minY + 2, area.midY - 100, area.maxY - 130] {
                    let placement = PicturePlacement(dropped: CGRect(x, y, 192, 128), area: area)
                    let resting = placement.restingFrame(hideAtEdge: true)
                    XCTAssertTrue(placement.home.contains(resting))
                    XCTAssertEqual(resting.size, x == area.midX - 100 ? PicturePlacement.size : PicturePlacement.tab)
                    XCTAssertEqual(PicturePlacement(dropped: resting, area: area).home, placement.home)
                    XCTAssertEqual(placement.restingFrame(hideAtEdge: false), placement.home)
                    for width in StudioSettings.widths {
                        let size = CGSize(width: width, height: width * 2 / 3)
                        let frame = placement.expandedFrame(size: size)
                        XCTAssertTrue(area.contains(frame))
                        XCTAssertTrue(frame.contains(placement.home))
                    }
                }
            }
        }
    }

    func testDropUnderPointerRequiresFreshHover() async throws {
        let hover = PictureHover()
        hover.enabled = true
        hover.setExpanded(true)
        hover.reset(waitForExit: true)
        XCTAssertFalse(hover.expanded)
        hover.pointer(inside: true)
        try await Task.sleep(for: .milliseconds(550))
        XCTAssertFalse(hover.expanded)
        hover.pointer(inside: false)
        hover.pointer(inside: true)
        try await Task.sleep(for: .milliseconds(550))
        XCTAssertTrue(hover.expanded)
    }

    func testHoverDelaysAndMenuCancellation() async throws {
        let hover = PictureHover()
        hover.enabled = true
        var transitions = [Bool]()
        hover.onChange = { transitions.append($0) }
        hover.pointer(inside: true)
        hover.pointer(inside: false)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(transitions.isEmpty)
        hover.pointer(inside: true)
        try await Task.sleep(for: .milliseconds(550))
        XCTAssertEqual(transitions, [true])
        hover.pointer(inside: false)
        hover.suspended = true
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertTrue(hover.expanded)
        hover.suspended = false
        hover.pointer(inside: false)
        hover.pointer(inside: true)
        XCTAssertEqual(transitions, [true])
        hover.pointer(inside: false)
        try await Task.sleep(for: .milliseconds(950))
        XCTAssertEqual(transitions, [true, false])
    }
}
