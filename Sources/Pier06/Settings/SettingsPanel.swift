import AppKit
import SwiftUI

enum SettingsPage: String, CaseIterable {
    case studio, readouts, quotas, clients, models, updates

    var title: String {
        switch self {
        case .studio: return L("page.studio")
        case .readouts: return L("page.readouts")
        case .quotas: return L("page.quotas")
        case .clients: return L("page.clients")
        case .models: return L("page.models")
        case .updates: return L("page.updates")
        }
    }

    var symbol: String {
        switch self {
        case .studio: return "house.fill"
        case .readouts: return "chart.bar.fill"
        case .quotas: return "gauge.with.dots.needle.50percent"
        case .clients: return "desktopcomputer"
        case .models: return "person.2.fill"
        case .updates: return "arrow.triangle.2.circlepath"
        }
    }

    var height: CGFloat {
        switch self {
        case .studio: return 792
        case .readouts: return 694
        case .quotas: return 502
        case .clients, .models: return 594
        case .updates: return 308
        }
    }
}

private final class SettingsTabs: NSTabViewController {
    var didSelectPage: ((SettingsPage) -> Void)?

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        if let page = tabViewItem?.identifier as? String, let selected = SettingsPage(rawValue: page) {
            didSelectPage?(selected)
        }
    }
}

/// 复用原生偏好窗口的工具栏。只响应用户打开设置的操作，不切换前台应用。
final class SettingsPanel: NSPanel {
    private let pages = SettingsTabs()
    private let settings: StudioSettings
    var onPageChange: (() -> Void)?
    private(set) var page: SettingsPage
    private static let pageKey = "settings.page"

    init(settings: StudioSettings, sources: ConnectionState, artwork: Artwork, updates: AppUpdates) {
        self.settings = settings
        page = SettingsPage(rawValue: settings.prefs.string(forKey: Self.pageKey) ?? "") ?? .studio
        super.init(contentRect: CGRect(0, 0, 642, page.height), styleMask: [.titled, .closable, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isRestorable = false
        tabbingMode = .disallowed
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        pages.tabStyle = .toolbar
        pages.transitionOptions = []
        for section in SettingsPage.allCases {
            let body = SettingsPageView(page: section, settings: settings, sources: sources, artwork: artwork, updates: updates)
            let host = NSHostingController(rootView: body)
            host.sizingOptions = []
            host.title = section.title
            let item = NSTabViewItem(viewController: host)
            item.identifier = section.rawValue
            item.label = section.title
            item.image = NSImage(systemSymbolName: section.symbol, accessibilityDescription: section.title)
            pages.addTabViewItem(item)
        }
        contentViewController = pages
        toolbarStyle = .preference
        select(page)
        title = StudioBrand.name + " · " + page.title
        pages.didSelectPage = { [weak self] section in
            guard let self, self.page != section else { return }
            self.page = section
            self.title = StudioBrand.name + " · " + section.title
            self.settings.prefs.set(section.rawValue, forKey: Self.pageKey)
            if self.isVisible, let screen = self.screen { self.fit(on: screen) }
            self.onPageChange?()
        }
    }

    private func select(_ page: SettingsPage) {
        if let index = SettingsPage.allCases.firstIndex(of: page) {
            pages.selectedTabViewItemIndex = index
        }
    }

    func refreshLanguage() {
        for (index, item) in pages.tabViewItems.enumerated() {
            let section = SettingsPage.allCases[index]
            let title = section.title
            item.label = title
            item.viewController?.title = title
            item.image = NSImage(systemSymbolName: section.symbol, accessibilityDescription: title)
        }
        for (item, section) in zip(toolbar?.items ?? [], SettingsPage.allCases) {
            item.label = section.title
            item.paletteLabel = section.title
        }
        title = StudioBrand.name + " · " + page.title
    }

    func fit(on screen: NSScreen, center: Bool = false) {
        let available = screen.visibleFrame.insetBy(dx: 8, dy: 8)
        let size = frameRect(forContentRect: CGRect(0, 0, 642, page.height)).size
        let w = min(size.width, available.width), h = min(size.height, available.height)
        let x = center ? available.midX - w / 2 : frame.minX
        let y = center ? available.midY - h / 2 : frame.maxY - h
        setFrame(CGRect(max(available.minX, min(x, available.maxX - w)).rounded(),
                        max(available.minY, min(y, available.maxY - h)).rounded(), w, h), display: true)
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "w" {
            close()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
