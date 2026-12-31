import AppKit
import Pier06Core
import SwiftUI

enum SettingSwitch: String {
    case pinned, locked, hiddenNames, still, showTotal, showSources, showAverage, showToday
    case showMenuIcon, showSpeedUnit
}

/// 菜单快捷操作和设置控件共用已有偏好。只有用户操作才写入，打开页面不迁移配置。
@MainActor final class StudioSettings: ObservableObject {
    nonisolated static let widths = [480, 624, 768, 960]
    let prefs: PreferenceStore
    let daylight: Daylight
    var onChange: (() -> Void)?
    var onMenuReadoutChange: (() -> Void)?
    @Published var menuReadout: MenuReadout {
        didSet {
            guard menuReadout != oldValue else { return }
            prefs.set(menuReadout.key, forKey: "menuReadout")
            onMenuReadoutChange?()
        }
    }

    init(_ prefs: PreferenceStore, daylight: Daylight? = nil) {
        self.prefs = prefs
        self.daylight = daylight ?? Daylight(prefs)
        let saved = prefs.string(forKey: "menuReadout")
        menuReadout = MenuReadout.choices(ConnectionPlan.load(prefs)).first { $0.key == saved } ?? .tasks
        prefs.register(defaults: ["width": 624, "showTotal": true, "showSources": true, "showAverage": true,
                                  "showToday": true, "showMenuIcon": true, "showSpeedUnit": true])
    }

    private func commit(_ key: String, _ value: Any, menuOnly: Bool = false) {
        objectWillChange.send()
        prefs.set(value, forKey: key)
        if menuOnly { onMenuReadoutChange?() } else { onChange?() }
    }

    func flag(_ key: SettingSwitch) -> Binding<Bool> {
        Binding(get: { self.prefs.bool(forKey: key.rawValue) },
                set: { self.commit(key.rawValue, $0, menuOnly: key == .showMenuIcon || key == .showSpeedUnit) })
    }

    var width: Int {
        get { prefs.integer(forKey: "width") }
        set { if Self.widths.contains(newValue) { commit("width", newValue) } }
    }

    var employeeMode: EmployeeMode {
        get { EmployeeMode.read(prefs) }
        set { if newValue != employeeMode { commit("employeeMode", newValue.rawValue) } }
    }

    var mode: QuotaMode {
        get { QuotaMode(rawValue: prefs.string(forKey: "quotaMode") ?? "") ?? .smart }
        set {
            if newValue == .custom, prefs.object(forKey: "quotas") == nil {
                prefs.set(visibleIDs.sorted(), forKey: "quotas")
            }
            commit("quotaMode", newValue.rawValue)
        }
    }

    private var custom: Set<String> { Set(prefs.stringArray(forKey: "quotas") ?? []) }

    func chosen(_ limit: Limit) -> Binding<Bool> {
        Binding(get: { self.custom.contains(limit.id) }, set: { enabled in
            var ids = self.custom
            if enabled { ids.insert(limit.id) } else { ids.remove(limit.id) }
            self.prefs.set(ids.sorted(), forKey: "quotas")
            self.mode = .custom
        })
    }

    @Published private(set) var visibleIDs = Set<String>()
    @Published private(set) var choices = [Limit]()
    @Published private(set) var systemReduced = false
    private(set) var now = Date()

    func refresh(_ scene: Studio) {
        let system = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if system != systemReduced { systemReduced = system }
        let ids = Set(scene.visibleLimits.map(\.id).filter { Limit(placeholder: $0) != nil })
        if ids != visibleIDs { visibleIDs = ids }
        let metrics = scene.snapshot.metrics
        let missing = custom.subtracting(metrics.limits.map(\.id)).sorted().compactMap(Limit.init(placeholder:))
        let next = (metrics.limits + missing).filter { metrics.platforms.contains($0.platform) }
            .map { $0.valid(at: scene.now) }
        let newDay = !Calendar.current.isDate(now, inSameDayAs: scene.now)
        now = scene.now
        if newDay || choices != next { choices = next }
    }
}
