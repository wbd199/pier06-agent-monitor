import AppKit
import Pier06Core
import SwiftUI

enum SettingSwitch: String {
    case pinned, locked, hiddenNames, still, showTotal, showSources, showAverage, showToday
    case showMenuIcon, showSpeedUnit, pictureInPicture, hideAtEdge
}

/// 菜单快捷操作和设置控件共用同一份偏好。
@MainActor final class StudioSettings: ObservableObject {
    nonisolated static let widths = [480, 624, 768, 960]
    let prefs: PreferenceStore
    let daylight: Daylight
    let loginItem: LoginItem
    var onChange: (() -> Void)?
    var onMenuReadoutChange: (() -> Void)?
    var onLanguageChange: (() -> Void)?
    @Published var language: AppLanguage {
        didSet {
            guard language != oldValue else { return }
            prefs.set(language.rawValue, forKey: "language")
            onLanguageChange?()
        }
    }
    @Published var menuReadout: MenuReadout {
        didSet {
            guard menuReadout != oldValue else { return }
            prefs.set(menuReadout.key, forKey: "menuReadout")
            onMenuReadoutChange?()
        }
    }

    init(_ prefs: PreferenceStore, daylight: Daylight? = nil, loginService: LoginService? = nil) {
        self.prefs = prefs
        language = AppLanguage.read(prefs)
        loginItem = LoginItem(service: loginService)
        self.daylight = daylight ?? Daylight(prefs)
        let saved = prefs.string(forKey: "menuReadout")
        menuReadout = MenuReadout.choices(ConnectionPlan.load(prefs)).first { $0.key == saved } ?? .tasks
        // 合并旧尺寸时优先保留当前模式的选择，之后两个模式只读写 width。
        if let expanded = prefs.object(forKey: "pip.width") as? Int {
            if Self.widths.contains(expanded),
               prefs.bool(forKey: "pictureInPicture") || prefs.object(forKey: "width") == nil {
                prefs.set(expanded, forKey: "width")
            }
            prefs.removeObject(forKey: "pip.width")
        }
        prefs.register(defaults: ["width": 624, "pip.pinned": true,
                                  "showTotal": true, "showSources": true, "showAverage": true,
                                  "showToday": true, "showMenuIcon": true, "showSpeedUnit": true])
    }

    private func commit(_ key: String, _ value: Any, menuOnly: Bool = false) {
        objectWillChange.send()
        prefs.set(value, forKey: key)
        if menuOnly { onMenuReadoutChange?() } else { onChange?() }
    }

    var pictureInPicture: Bool { prefs.bool(forKey: "pictureInPicture") }
    func windowKey(_ name: String) -> String { pictureInPicture ? "pip." + name : name }
    var sizeTitle: String { pictureInPicture ? L("window.large") : L("window.size") }

    func flag(_ key: SettingSwitch) -> Binding<Bool> {
        let name = key == .pinned || key == .locked ? windowKey(key.rawValue) : key.rawValue
        return Binding(get: { self.prefs.bool(forKey: name) },
                       set: { self.commit(name, $0, menuOnly: key == .showMenuIcon || key == .showSpeedUnit) })
    }

    var width: Int {
        get { prefs.integer(forKey: "width") }
        set { if Self.widths.contains(newValue) { commit("width", newValue) } }
    }

    var employeeMode: EmployeeMode {
        get { EmployeeMode.read(prefs) }
        set { if newValue != employeeMode { commit("employeeMode", newValue.rawValue) } }
    }

    var characterStyle: CharacterStyle {
        get { CharacterStyle.read(prefs) }
        set { if newValue != characterStyle { commit("characterStyle", newValue.rawValue) } }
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
