import Foundation
import XCTest

@testable import Pier06

final class SolarDayTests: XCTestCase {
    private let zone = TimeZone(identifier: "Asia/Shanghai")!
    private let winter = ISO8601DateFormatter().date(from: "2026-12-30T04:00:00Z")!
    private let summer = ISO8601DateFormatter().date(from: "2026-06-21T04:00:00Z")!

    func testSolarEventsAndLightingShareOneTimeline() throws {
        let day = try XCTUnwrap(SolarDay(on: winter, at: SunPoint(39.9, 116.4), zone: zone))
        let clock = ISO8601DateFormatter()
        XCTAssertEqual(day.sunrise.timeIntervalSince(clock.date(from: "2026-12-29T23:36:00Z")!), 0, accuracy: 90)
        XCTAssertEqual(day.sunset.timeIntervalSince(clock.date(from: "2026-12-30T08:57:00Z")!), 0, accuracy: 90)
        func light(_ base: Date, _ minute: Int) -> StudioLighting {
            StudioLighting(at: base.addingTimeInterval(TimeInterval(60 * minute)), solar: day)
        }
        XCTAssertEqual(light(day.sunrise, -45).night, 1)
        XCTAssertTrue(light(day.sunrise, 0).dawn)
        XCTAssertEqual(light(day.sunrise, 0).dusk, 1)
        XCTAssertEqual(light(day.sunrise, 45), .day)
        XCTAssertEqual(light(day.sunset, -60), .day)
        XCTAssertFalse(light(day.sunset, 0).dawn)
        XCTAssertEqual(light(day.sunset, 0).dusk, 1)
        XCTAssertEqual(light(day.sunset, 60).night, 1)
        let longest = try XCTUnwrap(SolarDay(on: summer, at: SunPoint(39.9, 116.4), zone: zone))
        XCTAssertGreaterThan(longest.sunset.timeIntervalSince(longest.sunrise), 14 * 3600)
        XCTAssertLessThan(day.sunset.timeIntervalSince(day.sunrise), 10 * 3600)
    }

    func testSolarCalendarHandlesDateLineAndDaylightSaving() throws {
        for (zoneID, point, date) in [
            ("Pacific/Kiritimati", SunPoint(1.9, -157.4), winter),
            ("Pacific/Auckland", SunPoint(-36.8, 174.8), summer),
            ("America/New_York", SunPoint(40.7, -74), ISO8601DateFormatter().date(from: "2026-03-08T05:00:00Z")!),
            ("America/New_York", SunPoint(40.7, -74), ISO8601DateFormatter().date(from: "2026-11-01T04:00:00Z")!)
        ] {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = try XCTUnwrap(TimeZone(identifier: zoneID))
            let day = try XCTUnwrap(SolarDay(on: date, at: point, zone: cal.timeZone))
            XCTAssertTrue(cal.isDate(day.sunrise, inSameDayAs: date))
            XCTAssertTrue(cal.isDate(day.sunset, inSameDayAs: date))
            XCTAssertTrue((5...8).contains(cal.component(.hour, from: day.sunrise)))
            XCTAssertTrue((16...21).contains(cal.component(.hour, from: day.sunset)))
            XCTAssertTrue(ResetCardLighting(light: StudioLighting(at: day.sunrise, solar: day)).dawn)
        }
    }

    func testPolarAndInvalidLocationsDoNotProduceInvalidColors() throws {
        for point in [SunPoint(82, 0), SunPoint(98, 30), SunPoint(66, 200), SunPoint(.nan, 0)] {
            XCTAssertNil(SolarDay(on: winter, at: point, zone: zone))
            XCTAssertNil(SolarDay(on: summer, at: point, zone: zone))
        }
        let day = try XCTUnwrap(SolarDay(on: summer, at: SunPoint(65.7, 120), zone: zone))
        for minute in 0..<1440 {
            let light = StudioLighting(at: day.sunrise.addingTimeInterval(Double(minute * 60)), solar: day)
            XCTAssertTrue((0...1).contains(light.strength))
        }
    }
}
