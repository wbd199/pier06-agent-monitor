import AppKit
import Pier06Core
import XCTest

@testable import Pier06

final class LightingTests: XCTestCase {
    func testQuotaTextKeepsContrastThroughBothTransitions() throws {
        let calendar = Calendar.current
        let midnight = calendar.startOfDay(for: Sample().date)
        func luminance(_ ink: Ink) -> Double {
            func linear(_ shift: Int) -> Double {
                let value = Double(ink >> shift & 255) / 255
                return value < 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
        }
        for minute in 0..<1440 {
            let time = try XCTUnwrap(calendar.date(byAdding: .minute, value: minute, to: midnight))
            let finish = ResetCardLighting(light: StudioLighting(at: time))
            let background = luminance(finish.paper)
            for ink in [finish.ink, finish.caption, finish.period, finish.codex, finish.antigravity] {
                let text = luminance(ink)
                let ratio = (max(text, background) + 0.05) / (min(text, background) + 0.05)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "第 \(minute) 分钟的读数")
            }
        }
    }

    func testPinnedClockChangesInPlaceWithoutAnimationOrNewQuotas() throws {
        let scene = Studio(art: try Artwork())
        var options = DisplayOptions()
        options.resetPinned = true
        options.reduced = true
        scene.configure(options: options, width: 480, maxSize: CGSize(width: 1200, height: 900))
        var sample = Snapshot()
        sample.metrics.codexLimits = [Limit(.codex, group: "Codex", period: "5h", used: 24)]
        scene.update(sample, at: Sample().date)
        let original = scene.resetCard
        func pixels() -> Data {
            let frame = scene.resetCard.frame
            XCTAssertEqual(frame, original.frame)
            XCTAssertEqual(scene.resetCard.pin, original.pin)
            XCTAssertTrue(scene.showsResets)
            let rep = bitmap(width: Int(frame.width), height: Int(frame.height)) {
                NSGraphicsContext.pen.translateBy(x: -frame.minX, y: -frame.minY)
                scene.drawResetCard()
            }
            return Data(bytes: rep.bitmapData!, count: rep.bytesPerRow * rep.pixelsHigh)
        }
        let day = pixels()
        scene.advanceClock(Sample("dawn").date)
        let morning = pixels()
        XCTAssertTrue(scene.advanceClock(Sample("dusk").date))
        let dusk = pixels()
        scene.advanceClock(Sample("night").date)
        let night = pixels()
        XCTAssertEqual(Set([morning, day, dusk, night]).count, 4)
        scene.advanceClock(Sample("night").date.addingTimeInterval(30))
        XCTAssertTrue(night == pixels())
        scene.advanceClock(Sample().date)
        XCTAssertTrue(day == pixels())
        XCTAssertEqual(scene.snapshot.metrics, sample.metrics)
    }

    func testLocalScheduleAcrossTheWholeDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        func light(_ minute: Int) -> StudioLighting {
            StudioLighting(at: Date(timeIntervalSince1970: Double(minute * 60)), calendar: calendar)
        }
        XCTAssertEqual(light(330).night, 1)
        XCTAssertEqual(light(375).dusk, 1)
        XCTAssertEqual(light(420), .day)
        XCTAssertEqual(light(1020), .day)
        XCTAssertEqual(light(1080).dusk, light(375).dusk)
        XCTAssertEqual(light(1080).night, light(375).night)
        XCTAssertTrue(light(375).dawn)
        XCTAssertFalse(light(1080).dawn)
        XCTAssertEqual(light(1140), light(330))
        XCTAssertEqual(light(1439), light(0))
        for minute in 0..<1440 {
            let a = light(minute), b = light(minute + 1)
            XCTAssertTrue((0...1).contains(a.strength))
            XCTAssertLessThan(abs(a.night - b.night) + abs(a.dusk - b.dusk), 0.07)
            let transition = (330..<420).contains(minute) || (1020..<1140).contains(minute)
            XCTAssertEqual(a != b, transition, "第 \(minute) 分钟")
        }
    }

    func testSameInstantInDifferentLocalTimeZones() throws {
        let instant = Date(timeIntervalSince1970: 12 * 3600 + 15 * 60)
        var calendar = Calendar(identifier: .gregorian)
        for (offset, expected): (Int, String) in [(0, "default"), (345, "dusk"), (480, "night"), (-360, "dawn")] {
            calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: offset * 60))
            let light = StudioLighting(at: instant, calendar: calendar)
            XCTAssertEqual(light, StudioLighting(at: Sample(expected).date))
        }
    }

    func testBackgroundReuseAndResyncWithReducedMotion() throws {
        let day = try Artwork()
        let scene = Studio(art: day)
        var options = DisplayOptions()
        options.reduced = true
        scene.configure(options: options, width: 624, maxSize: CGSize(width: 1600, height: 1200))
        let sunset = Sample("dusk").date
        scene.advanceClock(Sample().date)
        XCTAssertTrue(scene.art === day)
        scene.advanceClock(sunset)
        let dusk = scene.art
        XCTAssertFalse(dusk === day)
        scene.advanceClock(sunset.addingTimeInterval(59))
        scene.advance(60)
        XCTAssertTrue(scene.art === dusk)
        scene.update(Snapshot(), at: sunset.addingTimeInterval(60))
        XCTAssertFalse(scene.art === dusk)
        let late = Sample("night").date
        scene.advanceClock(late)
        let night = scene.art
        scene.advanceClock(late.addingTimeInterval(4 * 3600))
        XCTAssertTrue(scene.art === night)
        XCTAssertTrue(night.irisCoffee === day.irisCoffee)
        XCTAssertTrue(night.pearlPortraits[0].image === day.pearlPortraits[0].image)
        XCTAssertTrue(night.props.cup === day.props.cup)
        XCTAssertEqual(night.foreground.count, day.foreground.count)
        scene.advanceClock(Sample().date)
        XCTAssertTrue(scene.art === day)
    }

    func testSkyLampAndTransparentIslandEdge() throws {
        let art = try Artwork()
        let day = NSBitmapImageRep(cgImage: art.background)
        func render(_ name: String) -> NSBitmapImageRep {
            NSBitmapImageRep(cgImage: StudioLighting(at: Sample(name).date).render(art.background))
        }
        let dusk = render("dusk"), night = render("night")
        func rgb(_ image: NSBitmapImageRep, _ x: Int, _ y: Int) -> NSColor {
            image.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
        }
        XCTAssertGreaterThan(rgb(dusk, 750, 164).redComponent, 0.93)
        XCTAssertLessThan(rgb(night, 717, 125).redComponent, 0.28)
        XCTAssertGreaterThan(rgb(night, 742, 133).redComponent, 0.85)
        for (x, y) in [(509, 142), (999, 142), (315, 710), (865, 146)] {
            XCTAssertGreaterThan(rgb(night, x, y).greenComponent, 0.8)
        }
        XCTAssertGreaterThan(rgb(night, 545, 468).redComponent, rgb(night, 1410, 468).redComponent + 0.2)
        for (x, y) in [(0, 0), (509, 4), (1400, 1008), (106, 44), (751, 320), (766, 992)] {
            for image in [dusk, night] {
                XCTAssertEqual(rgb(image, x, y).alphaComponent, rgb(day, x, y).alphaComponent, accuracy: 0.005)
            }
        }
    }
}
