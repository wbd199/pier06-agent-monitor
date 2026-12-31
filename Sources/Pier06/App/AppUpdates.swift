import AppKit
import Combine
import Pier06Core
import Sparkle

enum UpdateChannel: String {
    case stable, preview

    var allowedChannels: Set<String> { self == .preview ? ["alpha"] : [] }

    func feedOverride(in info: [String: Any]) -> String? {
        self == .preview ? info["Pier06PreviewFeedURL"] as? String : nil
    }
}

/// 菜单和设置共用一个更新会话。检查频率、跳过版本和安装流程由 Sparkle 管理。
final class AppUpdates: NSObject, ObservableObject, SPUStandardUserDriverDelegate {
    private let prefs: PreferenceStore
    private var controller: SPUStandardUpdaterController?
    @Published private(set) var channel: UpdateChannel
    @Published private(set) var checking = false
    @Published private(set) var canCheck = false
    @Published private(set) var automatic = false
    @Published private(set) var lastCheck: Date?
    @Published private(set) var availableVersion: String? {
        didSet { if availableVersion != oldValue { onReminder?() } }
    }
    var onReminder: (() -> Void)?
    var enabled: Bool { controller != nil }

    init(_ prefs: PreferenceStore) {
        self.prefs = prefs
        channel = prefs.string(forKey: "updateChannel").flatMap(UpdateChannel.init(rawValue:)) ?? .stable
        super.init()
    }

    static var version: String { version(in: Bundle.main.infoDictionary ?? [:]) }

    static func version(in info: [String: Any]) -> String {
        guard let name = info["CFBundleShortVersionString"] as? String,
              let build = info["CFBundleVersion"] as? String else { return "源码构建" }
        let suffix = (info["Pier06Alpha"] as? Int).map { "-alpha.\($0)" } ?? ""
        return "\(name)\(suffix) (\(build))"
    }

    static var releases: URL? {
        guard let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
              let url = URL(string: feed), url.scheme == "https" else { return nil }
        return url.deletingLastPathComponent().deletingLastPathComponent()
    }

    var menuTitle: String {
        if let version = availableVersion { return "查看更新 \(version)…" }
        return "检查更新…"
    }

    @MainActor func start() {
        guard controller == nil, Bundle.main.bundleURL.pathExtension == "app",
              Bundle.main.bundleIdentifier == StudioBrand.bundleIdentifier else { return }
        let manager = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        controller = manager
        manager.startUpdater()
        let updater = manager.updater
        updater.publisher(for: \.sessionInProgress).assign(to: &$checking)
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automatic)
        updater.publisher(for: \.lastUpdateCheckDate).assign(to: &$lastCheck)
    }

    @MainActor func setChannel(_ value: UpdateChannel) {
        guard value != channel, !checking else { return }
        channel = value
        prefs.set(value.rawValue, forKey: "updateChannel")
        availableVersion = nil
        controller?.updater.resetUpdateCycleAfterShortDelay()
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

extension AppUpdates: SPUUpdaterDelegate {
    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        channel.allowedChannels
    }

    func feedURLString(for updater: SPUUpdater) -> String? {
        channel.feedOverride(in: Bundle.main.infoDictionary ?? [:])
    }
}
