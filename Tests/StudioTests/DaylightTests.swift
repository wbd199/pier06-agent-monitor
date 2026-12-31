import CoreLocation
import Pier06Core
import XCTest

@testable import Pier06

private final class FakeLocation: SunLocating {
    var authorization: CLAuthorizationStatus = .authorizedAlways {
        didSet { permissionChanged?() }
    }
    var permissionChanged: (() -> Void)?
    var prompts = 0, requests = 0
    var pending: ((CLLocation?) -> Void)?
    func askPermission() { prompts += 1 }
    func request(_ reply: @escaping (CLLocation?) -> Void) {
        XCTAssertNil(pending)
        requests += 1
        pending = reply
    }
    func cancel() { pending = nil }
    func finish(_ location: CLLocation? = nil) {
        let reply = pending
        XCTAssertNotNil(reply)
        pending = nil
        reply?(location)
    }
}

@MainActor private final class DaylightFixture {
    let prefs = MemoryPreferences()
    let locator = FakeLocation()
    var zone = TimeZone(identifier: "Asia/Shanghai")!
    var time = ISO8601DateFormatter().date(from: "2026-12-30T04:00:00Z")!
    var locatorCount = 0
    func make() -> Daylight {
        Daylight(prefs, locator: { self.locatorCount += 1; return self.locator },
                 clock: { self.time }, zone: { self.zone })
    }
    func location(age: Double = 0, accuracy: Double = 3000, latitude: Double = 39.92875) -> CLLocation {
        CLLocation(coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: 116.40732),
                   altitude: 0, horizontalAccuracy: accuracy, verticalAccuracy: -1, timestamp: time.addingTimeInterval(-age))
    }
    func advance(_ model: Daylight, by seconds: Double) {
        time.addTimeInterval(seconds)
        model.tick(time)
    }
}

@MainActor final class DaylightTests: XCTestCase {
    func testMissingOrUnknownCityUsesFixedLightWithoutRequestingLocation() {
        for name in [nil, "Unlisted"] as [String?] {
            let f = DaylightFixture()
            if let name { f.prefs.set(name, forKey: "daylight.city") }
            let model = f.make()
            model.select(.city)
            XCTAssertNil(model.city)
            XCTAssertNil(model.schedule)
            XCTAssertTrue(model.status.contains("固定时间"))
            XCTAssertEqual(f.locatorCount, 0)
        }
    }

    func testFixedAndManualNeverCreateLocatorAndPersistSelection() throws {
        let f = DaylightFixture()
        let model = f.make()
        model.refresh()
        XCTAssertEqual(model.mode, .fixed)
        XCTAssertNil(model.schedule)
        model.select(.city)
        let names = SunCity.regions.flatMap(\.cities)
        XCTAssertEqual(Set(names.map(\.name)).count, names.count)
        for city in names {
            XCTAssertNotNil(TimeZone(identifier: city.zoneID), city.name)
            model.selectCity(city)
            XCTAssertNotNil(model.schedule, city.name)
            XCTAssertTrue(model.status.contains(city.name))
        }
        model.selectCity(try XCTUnwrap(SunCity.named("纽约")))
        let first = try XCTUnwrap(model.schedule)
        f.advance(model, by: 7200) // 纽约当地跨日，北京仍是同一天。
        XCTAssertNotEqual(first, model.schedule)
        let restored = f.make()
        restored.refresh()
        XCTAssertEqual(restored.mode, .city)
        XCTAssertEqual(restored.city?.name, "纽约")
        XCTAssertEqual(restored.schedule, model.schedule)
        restored.select(.fixed)
        XCTAssertNil(restored.schedule)
        XCTAssertEqual(f.locatorCount, 0)
    }

    func testOnlyExplicitSelectionPromptsAndRevocationDropsCache() {
        let f = DaylightFixture()
        f.locator.authorization = .notDetermined
        var model = f.make()
        model.refresh()
        XCTAssertEqual(f.locator.prompts, 0)
        model.select(.automatic)
        XCTAssertNil(model.schedule)
        XCTAssertTrue(model.canAuthorize)
        XCTAssertEqual(f.locator.prompts, 1)
        model = f.make()
        model.refresh()
        XCTAssertEqual(f.locator.prompts, 1)
        XCTAssertEqual(f.locator.requests, 0)
        f.locator.authorization = .authorizedAlways
        f.locator.finish(f.location())
        XCTAssertNotNil(model.schedule)
        XCTAssertNotNil(f.prefs.data(forKey: "daylight.location"))
        f.locator.authorization = .denied
        XCTAssertNil(model.schedule)
        XCTAssertNil(f.prefs.object(forKey: "daylight.location"))
        XCTAssertTrue(model.status.contains("固定时间"))
        f.advance(model, by: 86400)
        XCTAssertEqual(f.locator.requests, 1)
    }

    func testOncePerDayAndRecentlyKnownPositionOnFailure() throws {
        let f = DaylightFixture()
        var model = f.make()
        model.select(.automatic)
        let firstTime = f.time
        f.locator.finish(f.location())
        let initial = try XCTUnwrap(model.schedule)
        let data = try XCTUnwrap(f.prefs.data(forKey: "daylight.location"))
        let cache = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let saved = try XCTUnwrap(cache["point"] as? [String: Double])
        XCTAssertEqual(saved, ["latitude": 39.9, "longitude": 116.4])
        for _ in 0..<3600 { f.advance(model, by: 1) }
        model = f.make()
        model.refresh()
        XCTAssertEqual(f.locator.requests, 1)
        XCTAssertEqual(initial, model.schedule)
        f.advance(model, by: 12 * 3600)
        XCTAssertEqual(f.locator.requests, 2)
        f.locator.finish()
        XCTAssertNotEqual(initial, model.schedule)
        XCTAssertEqual(model.schedule, SolarDay(on: f.time, at: SunPoint(39.9, 116.4), zone: f.zone))
        XCTAssertTrue(model.status.contains("上次位置"))
        model = f.make()
        model.refresh()
        XCTAssertEqual(f.locator.requests, 2)
        f.time = firstTime.addingTimeInterval(72 * 3600 - 1)
        model.tick(f.time)
        f.locator.finish()
        XCTAssertNotNil(model.schedule)
        f.advance(model, by: 1)
        XCTAssertNil(model.schedule)
        XCTAssertTrue(model.status.contains("固定时间"))
        XCTAssertEqual(f.locator.requests, 3)
        f.advance(model, by: 86400)
        f.locator.finish(f.location())
        XCTAssertNotNil(model.schedule)
    }

    func testFirstFailureStaysFixedUntilNextDayEvenAfterRestart() {
        let f = DaylightFixture()
        let model = f.make()
        model.select(.automatic)
        f.locator.finish()
        XCTAssertNil(model.schedule)
        XCTAssertTrue(model.status.contains("固定时间"))
        let reopened = f.make()
        reopened.refresh()
        for _ in 0..<6 { reopened.refresh() }
        XCTAssertEqual(f.locator.requests, 1)
        f.advance(reopened, by: 86400)
        f.locator.finish(f.location())
        XCTAssertEqual(f.locator.requests, 2)
        XCTAssertNotNil(reopened.schedule)
    }

    func testLateFixIgnoredAfterCancellationOrTimeout() {
        for switchMode in [true, false] {
            let f = DaylightFixture()
            let model = f.make()
            model.select(.automatic)
            let late = f.locator.pending
            if switchMode {
                model.select(.fixed)
                XCTAssertNil(f.prefs.object(forKey: "daylight.location"))
            } else {
                f.advance(model, by: 26)
            }
            XCTAssertNil(f.locator.pending)
            late?(f.location())
            XCTAssertNil(model.schedule)
            XCTAssertTrue(model.status.contains(switchMode ? "清晨" : "固定时间"))
        }
    }

    func testUnusableCoordinatesAndPolarDaysFallBack() {
        for i in 0..<5 {
            let f = DaylightFixture()
            let model = f.make()
            model.select(.automatic)
            let locations = [f.location(age: 3600), f.location(accuracy: -1),
                             f.location(accuracy: 80000), f.location(latitude: 92), f.location(latitude: 88)]
            f.locator.finish(locations[i])
            XCTAssertNil(model.schedule)
            XCTAssertTrue(model.status.contains("固定时间"))
            if i == 4 { XCTAssertTrue(model.status.contains("日出日落")) }
        }
    }

    func testDelayedResultFromAnotherTimeZoneCannotReplaceNewRequest() {
        let f = DaylightFixture()
        let model = f.make()
        model.select(.automatic)
        let first = f.locator.pending
        f.zone = TimeZone(identifier: "Europe/London")!
        model.refresh()
        XCTAssertEqual(f.locator.requests, 2)
        first?(f.location())
        XCTAssertNil(model.schedule)
        f.locator.finish()
        XCTAssertNil(model.schedule)
        XCTAssertTrue(model.status.contains("固定时间"))
    }

    func testTimeZoneChangeCannotReuseOldLocation() {
        let f = DaylightFixture()
        let model = f.make()
        model.select(.automatic)
        f.locator.finish(f.location())
        XCTAssertNotNil(model.schedule)
        f.zone = TimeZone(identifier: "Europe/London")!
        model.refresh()
        XCTAssertNil(model.schedule)
        f.locator.finish()
        XCTAssertNil(model.schedule)
        XCTAssertEqual(f.locator.requests, 2)
        XCTAssertTrue(model.status.contains("固定时间"))
    }
}
