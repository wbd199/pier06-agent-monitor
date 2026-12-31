import AppKit
import Combine
import Pier06Core
import Sparkle

/// 菜单和设置共用一个更新会话。检查频率、跳过版本和安装流程由 Sparkle 管理。
final class AppUpdates: NSObject, ObservableObject, SPUStandardUserDriverDelegate {
    private var controller: SPUStandardUpdaterController?
    @Published private(set) var canCheck = false
    @Published private(set) var automatic = false
    @Published private(set) var lastCheck: Date?
    @Published private(set) var availableVersion: String? {
        didSet { if availableVersion != oldValue { onReminder?() } }
    }
    var onReminder: (() -> Void)?
    var enabled: Bool { controller != nil }

    static var version: String { version(in: Bundle.main.infoDictionary ?? [:]) }

    static func version(in info: [String: Any]) -> String {
        guard let name = info["CFBundleShortVersionString"] as? String,
              let build = info["CFBundleVersion"] as? String else { return L("update.source") }
        let suffix = (info["Pier06Prerelease"] as? String).map { "-\($0)" } ?? ""
        return "\(name)\(suffix) (\(build))"
    }

    static var releases: URL? {
        guard let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
              let url = URL(string: feed), url.scheme == "https" else { return nil }
        return url.deletingLastPathComponent().deletingLastPathComponent()
    }

    var menuTitle: String {
        if let version = availableVersion { return L("update.view", version) }
        return L("update.check")
    }

    @MainActor func start() {
        guard controller == nil, Bundle.main.bundleURL.pathExtension == "app",
              Bundle.main.bundleIdentifier == StudioBrand.bundleIdentifier else { return }
        let manager = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: self)
        controller = manager
        manager.startUpdater()
        let updater = manager.updater
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automatic)
        updater.publisher(for: \.lastUpdateCheckDate).assign(to: &$lastCheck)
    }

    @MainActor func setAutomatic(_ value: Bool) {
        controller?.updater.automaticallyChecksForUpdates = value
    }

    @MainActor func check() {
        guard canCheck else { return }
        controller?.checkForUpdates(nil)
    }

    // 后台检查只在菜单栏提醒。用户点击菜单后，再由原生更新窗口接管。
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool { false }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        if !handleShowingUpdate { availableVersion = update.displayVersionString }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        availableVersion = nil
    }

    func standardUserDriverWillFinishUpdateSession() {
        availableVersion = nil
    }
}
