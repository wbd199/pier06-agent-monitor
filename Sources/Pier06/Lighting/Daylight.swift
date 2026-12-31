import CoreLocation
import Pier06Core
import SwiftUI

enum DaylightMode: String, CaseIterable {
    case automatic = "跟随所在地"
    case city = "手动选城市"
    case fixed = "固定时间"
}

/// 每次只保存一个城市级位置。记录当天是否已尝试，重开工作室不会反复唤起定位。
private struct LocationCache: Codable {
    let zone: String
    var attempted: Date?
    var point: SunPoint?
    var measured: Date?

    mutating func discardPoint() {
        point = nil
        measured = nil
    }
}

@MainActor final class Daylight: ObservableObject {
    private static let cacheKey = "daylight.location"
    private static let lifetime: TimeInterval = 72 * 3600
    private let prefs: PreferenceStore
    private let makeLocator: () -> SunLocating?
    private let clock: () -> Date
    private let localZone: () -> TimeZone
    private var locator: SunLocating?
    private var pending: (id: UUID, deadline: Date)?
    private var validFrom = Date.distantPast
    private var refreshAt = Date.distantPast
    private var cache: LocationCache?
    private var calculation: (day: Date, zone: TimeZone, point: SunPoint, result: SolarDay?)?

    @Published private(set) var mode: DaylightMode
    @Published private(set) var city: SunCity?
    @Published private(set) var status = ""
    @Published private(set) var canAuthorize = false
    private(set) var schedule: SolarDay?
    var onChange: ((SolarDay?) -> Void)?

    init(_ prefs: PreferenceStore, locator: @escaping () -> SunLocating? = { SunLocation() },
         clock: @escaping () -> Date = Date.init, zone: @escaping () -> TimeZone = { .current }) {
        self.prefs = prefs
        self.makeLocator = locator
        self.clock = clock
        self.localZone = zone
        mode = prefs.string(forKey: "daylight.mode").flatMap(DaylightMode.init) ?? .fixed
        city = prefs.string(forKey: "daylight.city").flatMap(SunCity.named)
        if mode == .automatic, let data = prefs.data(forKey: Self.cacheKey) {
            cache = try? JSONDecoder().decode(LocationCache.self, from: data)
        }
    }

    func select(_ selection: DaylightMode) {
        guard mode != selection else { return }
        mode = selection
        prefs.set(mode.rawValue, forKey: "daylight.mode")
        if mode != .automatic {
            cancelRequest()
            locator?.permissionChanged = nil
            locator = nil
            clearLocation()
        }
        refresh()
        if canAuthorize { authorize() }
    }

    func selectCity(_ value: SunCity) {
        guard value != city else { return }
        city = value
        prefs.set(value.name, forKey: "daylight.city")
        if mode == .city { refresh() }
    }

    func authorize() {
        guard mode == .automatic, canAuthorize else { return }
        locator?.askPermission()
    }

    /// 复用挂钟。绝大部分秒只比较两个日期，不读偏好、不查权限、不重新求太阳位置。
    func tick(_ date: Date) {
        if date >= refreshAt || date < validFrom { refresh() }
    }

    func refresh() {
        let now = clock()
        let selectedCity = mode == .city ? city : nil
        let zone = selectedCity?.zone ?? localZone()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let day = calendar.dateInterval(of: .day, for: now)!
        validFrom = day.start
        refreshAt = mode == .fixed ? .distantFuture : day.end
        canAuthorize = false

        switch mode {
        case .fixed:
            show(nil, L("light.times"))
        case .city:
            guard let city = selectedCity else {
                show(nil, L("light.noCity"))
                return
            }
            calculate(city.point, day: day.start, zone: zone, source: L("light.localCity", city.localizedName))
        case .automatic:
            if locator == nil {
                locator = makeLocator()
                locator?.permissionChanged = { [weak self] in self?.refresh() }
            }
            guard let locator, locator.authorization == .authorizedAlways else {
                cancelRequest()
                clearLocation()
                canAuthorize = locator?.authorization == .notDetermined
                show(nil, canAuthorize ? L("light.notAllowed") : L("light.off"))
                return
            }
            if cache?.zone != zone.identifier || (cache?.attempted ?? .distantPast) > now {
                cancelRequest()
                clearLocation()
            }
            var state = cache ?? LocationCache(zone: zone.identifier)
            if let point = state.point, let time = state.measured, point.valid,
               time <= now, now.timeIntervalSince(time) < Self.lifetime {
                refreshAt = min(refreshAt, time.addingTimeInterval(Self.lifetime))
            } else if state.point != nil || state.measured != nil {
                state.discardPoint()
                store(state)
            }
            if let pending, pending.deadline <= now { cancelRequest() }
            let request = pending == nil && !day.contains(state.attempted ?? .distantPast)
            if request {
                state.attempted = now
                store(state)
                pending = (UUID(), now.addingTimeInterval(25))
            }
            if let pending { refreshAt = min(refreshAt, pending.deadline) }
            if let point = state.point {
                let current = state.measured.map { day.contains($0) } ?? false
                calculate(point, day: day.start, zone: zone, source: current ? L("light.here") : L("light.last"))
            } else {
                show(nil, pending == nil ? L("light.failed") : L("light.locating"))
            }
            if request, let id = pending?.id {
                locator.request { [weak self] location in self?.received(location, id: id) }
            }
        }
    }

    private func received(_ location: CLLocation?, id: UUID) {
        guard mode == .automatic, let request = pending, request.id == id, var state = cache else { return }
        pending = nil
        let now = clock()
        if let location, now < request.deadline, locator?.authorization == .authorizedAlways,
           state.zone == localZone().identifier, CLLocationCoordinate2DIsValid(location.coordinate),
           (0...50000).contains(location.horizontalAccuracy),
           (-5...900).contains(now.timeIntervalSince(location.timestamp)) {
            state.point = SunPoint(location.coordinate.latitude, location.coordinate.longitude)
            state.measured = now
            store(state)
        }
        refresh()
    }

    private func calculate(_ point: SunPoint, day: Date, zone: TimeZone, source: String) {
        if calculation?.day != day || calculation?.zone != zone || calculation?.point != point {
            calculation = (day, zone, point, SolarDay(on: day, at: point, zone: zone))
        }
        if let result = calculation?.result {
            show(result, source + " · " + result.label(in: zone))
        } else {
            show(nil, L("light.incomplete"))
        }
    }

    private func show(_ next: SolarDay?, _ message: String) {
        if status != message { status = message }
        guard next != schedule else { return }
        schedule = next
        onChange?(next)
    }

    private func cancelRequest() {
        guard pending != nil else { return }
        pending = nil
        locator?.cancel()
    }

    private func store(_ value: LocationCache) {
        cache = value
        prefs.set(try? JSONEncoder().encode(value), forKey: Self.cacheKey)
    }

    private func clearLocation() {
        cache = nil
        calculation = nil
        prefs.removeObject(forKey: Self.cacheKey)
    }
}
