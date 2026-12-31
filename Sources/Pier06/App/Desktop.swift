import AppKit
import Pier06Core
import ServiceManagement
import SwiftUI

/// 不激活应用的面板只在用户点击时前移，保持普通层级和其他应用的键盘焦点。
private class StudioPanel: NSPanel {
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown && level == .normal && !ignoresMouseEvents {
            orderFrontRegardless()
        }
        super.sendEvent(event)
    }
}

private final class DetailPanel: StudioPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
    override func performClose(_ sender: Any?) { close() }
}

@MainActor final class Desktop: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let directory = Directory()
    private var reader: Reader?
    let prefs: PreferenceStore
    let menu = NSMenu()
    private let contextMenu = NSMenu()
    private(set) var status: NSStatusItem!
    var island: NSPanel!
    var view: StudioView!
    var roster: NSPanel?
    private(set) var settingsPanel: SettingsPanel?
    let settings: StudioSettings
    let updates = AppUpdates()
    let selection: ConnectionState
    private var monitor: Monitor?
    private var clock: Timer?
    private var antigravityRunning = false
    private var lastRequest: (Bool, Bool)?
    private let verify: Bool
    private var scene: Studio { view.scene }
    private var picture: PicturePlacement?
    private var size: CGFloat {
        settings.pictureInPicture && view?.pictureHover.expanded != true
            ? PicturePlacement.size.width : CGFloat(settings.width)
    }
    private var lastWardrobe = [String: Int]()
    private var lastSeats = [EmployeeMode: [String]]()
    private var lastFocus: QuotaFocus?
    private var positions = [String: StudioPosition]()

    init(plan: ConnectionPlan, verify: Bool) {
        reader = verify ? nil : Reader(keepRecent: true, plan: plan)
        selection = ConnectionState(plan: plan, preview: verify)
        self.verify = verify
        prefs = verify ? MemoryPreferences() : UserDefaults.standard
        let preview = verify ? Daylight(prefs, locator: { nil }, clock: { Sample().date }) : nil
        settings = StudioSettings(prefs, daylight: preview, loginService: verify ? nil : SMAppService.mainApp)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !verify { Localization.select(settings.language) }
        settings.onLanguageChange = { [weak self] in self?.refreshLanguage() }
        let art: Artwork
        do { art = try Artwork() } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            NSApp.terminate(nil)
            return
        }
        settings.onChange = { [weak self] in
            self?.applyPreferences()
            self?.constrainAndSave()
        }
        settings.onMenuReadoutChange = { [weak self] in
            guard let self else { return }
            self.updateStatus(self.scene.snapshot)
        }
        selection.onChange = { [weak self] next in
            guard let self else { return }
            next.save(self.prefs)
            if case .speed(let platform?) = self.settings.menuReadout, !next.enabled.contains(platform) {
                self.settings.menuReadout = .speed(nil)
            }
            self.monitor?.configure(next)
        }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.setAccessibilityLabel(StudioBrand.title)
        status.button?.imagePosition = .imageLeading
        status.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        status.menu = menu
        menu.delegate = self

        loadPositions()
        let screen = savedScreen()
        let sample = verify ? Sample() : nil
        lastWardrobe = prefs.dictionary(forKey: "appearance") as? [String: Int] ?? [:]
        for mode in EmployeeMode.allCases { lastSeats[mode] = prefs.stringArray(forKey: mode.seatsKey) }
        if let raw = prefs.string(forKey: "lastPlatform"), let platform = Platform(rawValue: raw),
            let group = prefs.string(forKey: "lastGroup")
        {
            lastFocus = QuotaFocus(platform: platform, group: group)
        }
        let seats = sample?.seating ?? Seating(remembered: lastWardrobe, savedSeats: lastSeats[.session] ?? [])
        let room = Studio(art: art, seating: seats, focus: lastFocus, seatHistory: lastSeats)
        room.choreography.initialScene = sample?.positions ?? [:]
        room.configure(options: DisplayOptions(prefs), width: size, maxSize: screen.visibleFrame.size)
        let bounds = initialFrame(screen, size: room.layout.size)
        island = StudioPanel(
            contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        island.title = StudioBrand.name
        island.isOpaque = false
        island.backgroundColor = .clear
        island.hasShadow = false
        island.isReleasedWhenClosed = false
        island.becomesKeyOnlyIfNeeded = true
        island.hidesOnDeactivate = false
        island.acceptsMouseMovedEvents = true
        view = StudioView(scene: room)
        // A launch during sleep will not receive the earlier screensDidSleep notification.
        if !verify, !NSScreen.screens.isEmpty, NSScreen.screens.allSatisfy({ screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
                else { return false }
            return CGDisplayIsAsleep(number.uint32Value) != 0
        }) {
            view.visibilityChanged(NSWorkspace.screensDidSleepNotification)
        }
        settings.daylight.onChange = { [weak self] schedule in
            guard let self else { return }
            self.scene.solarDay = schedule
            self.view.repaint(background: true)
        }
        settings.daylight.refresh()
        contextMenu.delegate = self
        contextMenu.allowsContextMenuPlugIns = false
        view.menu = contextMenu
        // 过渡时木牌与工作室并排合成，木牌不随工作室一起缩放。
        let content = NSView(frame: view.frame)
        content.wantsLayer = true
        content.addSubview(view)
        island.contentView = content
        view.action = { [weak self] target in self?.act(target) }
        view.onMove = { [weak self] in self?.constrainAndSave(chosen: true) }
        view.pictureHover.onChange = { [weak self] expanded in self?.zoomPicture(expanded) }
        directory.close = { [weak self] in self?.hideRoster() }
        directory.layout = { [weak self] in self?.resizeRoster() }
        island.delegate = self
        applyPreferences()
        updateStatus(scene.snapshot)
        island.orderFrontRegardless()
        view.scheduleAnimation()
        constrainAndSave()
        menuNeedsUpdate(menu)
        menuNeedsUpdate(contextMenu)
        registerObservers()
        if let sample {
            receive(sample.snapshot, at: sample.date)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.verifyWindow() }
        } else if let reader {
            updates.onReminder = { [weak self] in
                guard let self else { return }
                self.updateStatus(self.scene.snapshot)
            }
            updates.start()
            self.reader = nil
            let listener = Monitor(reader: reader) { [weak self] next in self?.receive(next) }
            monitor = listener
            listener.start(displayActive: view.displayActive)
            appsChanged()
            let timer = Timer(timeInterval: 1, target: self, selector: #selector(clockTick(_:)), userInfo: nil, repeats: true)
            timer.fireDate = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) + 1)
            timer.tolerance = 0.14
            clock = timer
            if !view.displayActive { timer.fireDate = .distantFuture }
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func refreshLanguage() {
        Localization.select(settings.language)
        settings.daylight.refresh()
        settingsPanel?.refreshLanguage()
        StudioBrand.menuIcon.accessibilityDescription = StudioBrand.title
        status.button?.setAccessibilityLabel(StudioBrand.title)
        updateStatus(scene.snapshot)
        view.refreshAccessibility()
        scene.arrangeBoards()
        view.repaint()
        directory.update(scene)
        if roster?.isVisible == true { resizeRoster() }
    }

    private func registerObservers() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didWakeNotification,
            NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
        ] {
            workspace.addObserver(self, selector: #selector(wake), name: name, object: nil)
        }
        for name in [
            NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
        ] {
            workspace.addObserver(self, selector: #selector(visibilityChanged(_:)), name: name, object: nil)
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification]
        {
            workspace.addObserver(self, selector: #selector(appsChanged), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(wake), name: .NSProcessInfoPowerStateDidChange, object: nil)
        for name in [Notification.Name.NSSystemTimeZoneDidChange, .NSSystemClockDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(clockChanged), name: name, object: nil)
        }
    }
    func applicationWillTerminate(_ notification: Notification) {
        clock?.invalidate()
        monitor?.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        island?.orderFrontRegardless()
        view?.scheduleAnimation()
        return true
    }
    func windowDidChangeOcclusionState(_ notification: Notification) {
        if notification.object as? NSWindow === island { view?.scheduleAnimation() }
        demand()
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        guard island != nil, !NSScreen.screens.isEmpty else { return }
        let screen = savedScreen()
        restoreFrame(on: screen)
        if roster?.isVisible == true { resizeRoster() }
        settingsPanel?.fit(on: settingsPanel?.screen ?? screen)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc private func clockChanged() {
        guard !verify, let view, view.displayActive else { return }
        settings.daylight.refresh()
        view.advanceClock(Date())
    }
    @objc private func wake() {
        guard island != nil else { return }
        clockChanged()
        applyPreferences()
        if view.displayActive { monitor?.wake() }
    }
    @objc private func visibilityChanged(_ notification: Notification) {
        guard let view else { return }
        let wasActive = view.displayActive
        view.visibilityChanged(notification.name)
        guard wasActive != view.displayActive else { return }
        monitor?.setDisplayActive(view.displayActive)
        clock?.fireDate = view.displayActive ? Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) + 1) : .distantFuture
        if view.displayActive { clockChanged() }
        demand()
    }
    @objc private func appsChanged() {
        guard !verify else { return }
        antigravityRunning = NSWorkspace.shared.runningApplications.contains { application in
            let id = application.bundleIdentifier?.lowercased() ?? ""
            return id.contains("antigravity") || application.localizedName?.lowercased() == "antigravity"
        }
        demand()
    }
    private func demand() {
        guard let monitor, view != nil else { return }
        let onDesktop =
            !view.showingTab && scene.showsResets && !scene.snapshot.feeds.isEmpty && island.isVisible
            && (island.occlusionState.contains(.visible) || view.resetPanel?.occlusionState.contains(.visible) == true)
            && (scene.visibleLimits.contains { $0.platform == .antigravity } || hasAntigravitySelection)
        let inSettings = settingsPanel?.isVisible == true && settingsPanel?.page == .quotas
        let want = view.displayActive && (onDesktop || inSettings)
        guard lastRequest?.0 != want || lastRequest?.1 != antigravityRunning else { return }
        lastRequest = (want, antigravityRunning)
        monitor.demand(antigravityVisible: want, antigravityRunning: antigravityRunning)
    }
    private var hasAntigravitySelection: Bool {
        scene.options.mode == .custom && scene.options.custom.contains {
            $0.hasPrefix(Platform.antigravity.rawValue + "/")
        }
    }
    @objc private func clockTick(_ timer: Timer) {
        guard view != nil, view.displayActive else { return }
        if view.animating != view.shouldAnimate { view.scheduleAnimation() }
        let now = Date()
        settings.daylight.tick(now)
        view.advanceClock(now)
        if roster?.isVisible == true { directory.update(scene) }
        // 即使没有新会话，跨日和额度重置时也应刷新正在查看的时间和用量。
        if settingsPanel?.isVisible == true && settingsPanel?.page == .quotas { settings.refresh(scene) }
        demand()
    }
    private func receive(_ snapshot: Snapshot, at date: Date = Date()) {
        view.receive(snapshot, at: date)
        if settingsPanel?.isVisible == true {
            if selection.feeds != snapshot.feeds { selection.feeds = snapshot.feeds }
            settings.refresh(scene)
        }
        updateStatus(snapshot)
        if roster?.isVisible == true { directory.update(scene) }
        if !verify { saveSeating() }
        demand()
    }
    private func updateStatus(_ snapshot: Snapshot) {
        let showIcon = prefs.bool(forKey: SettingSwitch.showMenuIcon.rawValue)
        if (status.button?.image != nil) != showIcon {
            status.button?.image = showIcon ? StudioBrand.menuIcon : nil
        }
        let n = snapshot.running
        let w = snapshot.waiting
        let e = snapshot.count(.failure)
        let reminder = updates.availableVersion == nil ? "" : " ↑"
        let reading: String
        var value = Display.summary(snapshot)
        switch settings.menuReadout {
        case .tasks:
            reading = n > 0 || !showIcon ? " \(n)" : ""
        case .speed(let platform):
            let number = Display.speed(snapshot.shownRate(platform))
            let speed = number + " tok/s"
            let showUnit = prefs.bool(forKey: SettingSwitch.showSpeedUnit.rawValue)
            reading = " " + (platform.map { $0.badge + " " } ?? "") + (showUnit ? speed : number)
            value = (platform?.localizedName ?? L("reading.all")) + " " + speed + " · " + value
        }
        let label = reminder + reading + (w > 0 ? " ?\(w)" : "") + (e > 0 ? " !\(e)" : "")
        let title = showIcon ? label : label.trimmingCharacters(in: .whitespaces)
        if status.button?.title != title { status.button?.title = title }
        if let version = updates.availableVersion { value += " · " + L("menu.update", version) }
        let toolTip = StudioBrand.title + "　" + value
        if status.button?.toolTip != toolTip {
            status.button?.toolTip = toolTip
            status.button?.setAccessibilityValue(value)
        }
    }
    private func saveSeating() {
        let seats = scene.seating
        guard !seats.cast.isEmpty else { return }
        let mode = scene.options.employeeMode
        if lastSeats[mode] != seats.savedSeats {
            lastSeats[mode] = seats.savedSeats
            prefs.set(lastSeats[mode], forKey: mode.seatsKey)
        }
        if lastWardrobe != seats.wardrobe.remembered {
            lastWardrobe = seats.wardrobe.remembered
            prefs.set(lastWardrobe, forKey: "appearance")
        }
        if let focus = scene.focus, lastFocus != focus {
            lastFocus = focus
            prefs.set(focus.platform.rawValue, forKey: "lastPlatform")
            prefs.set(focus.group, forKey: "lastGroup")
        }
    }
    private func loadPositions() {
        positions = prefs.data(forKey: settings.windowKey("displayPositions")).flatMap {
            try? JSONDecoder().decode([String: StudioPosition].self, from: $0)
        } ?? [:]
    }
    private func savedScreen() -> NSScreen {
        if let key = prefs.string(forKey: settings.windowKey("preferredDisplay")),
            let selected = NSScreen.screens.first(where: { $0.studioDisplayKey == key }) {
            return selected
        }
        if let saved = prefs.string(forKey: settings.windowKey("origin")) {
            let p = NSPointFromString(saved)
            if let selected = NSScreen.screens.first(where: { $0.frame.contains(p) }) { return selected }
        }
        return NSScreen.main ?? NSScreen.screens[0]
    }
    private func initialFrame(_ screen: NSScreen, size: CGSize) -> CGRect {
        let area = screen.visibleFrame
        if let position = positions[screen.studioDisplayKey] { return position.frame(size: size, visible: area) }
        var p = CGPoint(x: area.maxX - size.width - 20, y: area.minY + 14)
        if let saved = prefs.string(forKey: settings.windowKey("origin")) {
            let saved = NSPointFromString(saved)
            if screen.frame.contains(saved) { p = saved }
        }
        return clamped(CGRect(origin: p, size: size), screen)
    }
    private func clamped(_ frame: CGRect, _ screen: NSScreen) -> CGRect {
        let area = screen.visibleFrame
        var rect = frame
        rect.origin.x = max(area.minX, min(rect.minX, area.maxX - rect.width)).rounded()
        rect.origin.y = max(area.minY, min(rect.minY, area.maxY - rect.height)).rounded()
        return rect
    }
    private func restoreFrame(on screen: NSScreen) {
        view.cancelPictureZoom()
        view.pictureHover.reset()
        scene.pointer = nil
        scene.hover = .background
        scene.configure(options: DisplayOptions(prefs), width: size, maxSize: screen.visibleFrame.size)
        let frame = initialFrame(screen, size: scene.layout.size)
        placeWindow(PicturePlacement(home: frame, area: screen.visibleFrame))
    }

    private func placeWindow(_ placement: PicturePlacement, afterDrop: Bool = false) {
        picture = placement
        let resting = restingFrame(placement)
        let tab = resting.size == PicturePlacement.tab
        view.pictureHover.enabled = !island.ignoresMouseEvents
            && (placement.isPictureInPicture || tab)
        if afterDrop && tab {
            view.pictureHover.reset(waitForExit: resting.contains(NSEvent.mouseLocation))
            zoomPicture(false)
            return
        }
        displayPicture(at: view.pictureHover.expanded
            ? placement.expandedFrame(size: scene.layout.size) : resting)
    }

    private func restingFrame(_ placement: PicturePlacement) -> CGRect {
        placement.restingFrame(hideAtEdge: settings.flag(.hideAtEdge).wrappedValue && !island.ignoresMouseEvents)
    }

    private func displayPicture(at frame: CGRect) {
        view.showTab(frame.size == PicturePlacement.tab)
        if island.frame != frame { island.setFrame(frame, display: false) }
        view.scheduleAnimation()
    }

    private func zoomPicture(_ expand: Bool) {
        guard let picture else { return }
        let small = expand && view.pictureZoom == nil ? island.frame : restingFrame(picture)
        scene.pointer = nil
        scene.hover = .background
        if expand {
            scene.configure(options: scene.options, width: size, maxSize: picture.area.size)
            let large = picture.expandedFrame(size: scene.layout.size)
            displayPicture(at: large)
            view.animatePicture(from: small, expanding: true) { [weak self] in
                self?.view.checkPicturePointer()
            }
        } else {
            hideRoster()
            view.animatePicture(from: small, expanding: false) { [weak self] in
                guard let self else { return }
                self.scene.configure(options: self.scene.options, width: self.size, maxSize: picture.area.size)
                self.displayPicture(at: small)
                if self.view.showingTab { self.view.checkPicturePointer() }
                self.demand()
            }
            view.syncBoards()
        }
        demand()
    }

    private func constrainAndSave(chosen: Bool = false) {
        let screen = island.screen ?? savedScreen()
        if chosen {
            view.cancelPictureZoom()
            scene.pointer = nil
            scene.hover = .background
            scene.configure(options: scene.options, width: size, maxSize: screen.visibleFrame.size)
            let homeSize = settings.pictureInPicture ? PicturePlacement.size : scene.layout.size
            let placement = PicturePlacement(dropped: island.frame, area: screen.visibleFrame, homeSize: homeSize)
            placeWindow(placement, afterDrop: true)
            demand()
        }
        let key = screen.studioDisplayKey
        let home = picture?.home ?? island.frame
        let position = StudioPosition(frame: home, visible: screen.visibleFrame)
        if positions[key] != position {
            positions[key] = position
            if let data = try? JSONEncoder().encode(positions) { prefs.set(data, forKey: settings.windowKey("displayPositions")) }
        }
        let preferred = settings.windowKey("preferredDisplay")
        if chosen || prefs.string(forKey: preferred) == nil { prefs.set(key, forKey: preferred) }
        if prefs.string(forKey: preferred) == key {
            prefs.set(NSStringFromPoint(home.origin), forKey: settings.windowKey("origin"))
        }
    }
    func applyPreferences() {
        let switched = settings.pictureInPicture != picture?.isPictureInPicture
        if switched { loadPositions() }
        let screen = switched ? savedScreen() : island.screen ?? savedScreen()
        let pinned = settings.flag(.pinned).wrappedValue
        let level: NSWindow.Level = pinned ? .floating : .normal
        let behavior: NSWindow.CollectionBehavior = [
            .canJoinAllSpaces, pinned ? .stationary : .managed, .ignoresCycle,
            settings.pictureInPicture ? .fullScreenAuxiliary : .fullScreenNone,
        ]
        // 唤醒和无关设置也会经过这里，避免重新排序已被其他应用遮住的窗口。
        if island.collectionBehavior != behavior { island.collectionBehavior = behavior }
        if island.level != level { island.level = level }
        if settingsPanel != nil { selection.concealed = prefs.bool(forKey: "hiddenNames") }
        island.ignoresMouseEvents = settings.flag(.locked).wrappedValue
        if island.ignoresMouseEvents { view.pictureHover.enabled = false }
        view.cancelPictureZoom()
        scene.hover = .background
        scene.pointer = nil
        let previousMode = scene.options.employeeMode
        if let picture, !switched {
            scene.configure(options: DisplayOptions(prefs), width: size, maxSize: screen.visibleFrame.size)
            var home = picture.home
            if !picture.isPictureInPicture && home.size != scene.layout.size {
                let new = scene.layout.size
                let x = home.minX == screen.visibleFrame.minX ? home.minX : home.maxX - new.width
                home = clamped(CGRect(x, home.minY, new.width, new.height), screen)
            }
            placeWindow(PicturePlacement(home: home, area: screen.visibleFrame))
        } else {
            restoreFrame(on: screen)
        }
        if previousMode != scene.options.employeeMode && !verify { saveSeating() }
        directory.update(scene)
        settings.refresh(scene)
        demand()
    }

    func act(_ target: Target) {
        switch target {
        case .resetPin:
            scene.toggleResetPin()
            prefs.set(scene.options.resetPinned, forKey: "resetPinned")
            view.repaint()
        case .actor(let id): showRoster(member: id)
        case .seat(let i):
            if let id = scene.seating.seats[i] { showRoster(member: id) }
        case .members(let filter): showRoster(filter: filter)
        case .monitorPin:
            scene.toggleMonitorPin()
            prefs.set(scene.options.monitorPinned, forKey: "monitorPinned")
            view.repaint()
        case .previousPage, .nextPage:
            scene.turnMonitorPage(target == .nextPage ? 1 : -1)
            view.syncBoards()
        case .today: showRoster(today: true)
        case .background, .clock, .resetCard, .monitor, .monitorCard: break
        }
    }

    private func showSettings() {
        settings.refresh(scene)
        selection.feeds = scene.snapshot.feeds
        selection.concealed = scene.options.concealed
        if settingsPanel == nil {
            let panel = SettingsPanel(settings: settings, sources: selection, artwork: scene.daylight, updates: updates)
            panel.delegate = self
            panel.onPageChange = { [weak self] in self?.demand() }
            panel.fit(on: island.screen ?? savedScreen(), center: true)
            settingsPanel = panel
            selection.panel = panel
        }
        settingsPanel?.makeKeyAndOrderFront(nil)
        settingsPanel?.orderFrontRegardless()
        demand()
    }

    func windowWillClose(_ notification: Notification) {
        if let roster, notification.object as? NSWindow === roster {
            view.detailPanel = nil
            roster.parent?.removeChildWindow(roster)
            if view.pictureHover.expanded { view.checkPicturePointer() }
            return
        }
        guard let settingsPanel, notification.object as? NSWindow === settingsPanel else { return }
        self.settingsPanel = nil
        selection.panel = nil
        demand()
    }

    private func showRoster(member: String? = nil, filter: MemberFilter = .all, today: Bool = false) {
        // 菜单也可打开详情，先恢复它所依附的工作室。
        if !island.isVisible {
            island.orderFrontRegardless()
            view.scheduleAnimation()
        }
        if view.showingTab || scene.layout.miniature { view.pictureHover.setExpanded(true) }
        directory.update(scene)
        if roster == nil {
            let panel = DetailPanel(
                contentRect: CGRect(0, 0, 478, 360), styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered, defer: false)
            panel.title = StudioBrand.name
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.isMovable = false
            let content = NSHostingView(rootView: Roster(model: directory))
            content.sizingOptions = []
            content.addTrackingArea(NSTrackingArea(rect: .zero,
                options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited], owner: view, userInfo: nil))
            panel.contentView = content
            panel.delegate = self
            roster = panel
        }
        view.detailPanel = roster
        directory.select(member, filter: filter, today: today)
        guard roster?.parent === island else { return }
        roster?.makeKeyAndOrderFront(nil)
        // 未激活的菜单栏应用仅用 makeKeyAndOrderFront 可能排在当前应用后面。
        roster?.orderFrontRegardless()
        if view.pictureHover.expanded { view.checkPicturePointer() }
        demand()
    }
    func hideRoster() {
        guard view.detailPanel != nil else { return }
        roster?.close()
        demand()
    }
    private func resizeRoster() {
        guard let panel = roster else { return }
        let screen = (island.isVisible ? island.screen : nil) ?? NSScreen.main ?? savedScreen()
        let height: CGFloat
        if directory.showingToday {
            height = scene.snapshot.metrics.platforms.count > 2 ? 370 : 336
        } else if directory.showingGroups {
            let count = directory.includeOffDuty ? directory.groups.count : scene.seating.cast.count
            height = min(585, max(212, 134 + CGFloat(count) * 39))
        } else {
            let count = directory.group?.sessions.count ??
                (directory.includeOffDuty ? directory.count(.all) : scene.seating.cast.count)
            height = min(585, max(343, 198 + CGFloat(count) * 36))
        }
        let standard: CGFloat = directory.showingToday ? 504 : 478
        let w = min(screen.visibleFrame.width, Localization.current.needsMoreSpace ? 572 : standard)
        let h = min(screen.visibleFrame.height - 24, height)
        panel.setContentSize(CGSize(width: w, height: h))
        view.syncBoards()
    }
    func menuWillOpen(_ menu: NSMenu) {
        view.pictureHover.suspended = true
        guard menu === self.menu, island.isVisible, island.level == .normal else { return }
        island.orderFrontRegardless()
    }

    func menuDidClose(_ menu: NSMenu) {
        view.pictureHover.suspended = false
        view.checkPicturePointer()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let s = scene.snapshot
        let error = s.count(.failure)
        let text = StudioBrand.title + "     " + Display.summary(s, includeZeroErrors: false)
        menu.addItem(NSMenuItem(title: text, action: nil, keyEquivalent: ""))
        func item(_ title: String, _ command: Any, _ key: String = "", on: Bool? = nil, in parent: NSMenu? = nil) {
            let choice = NSMenuItem(title: title, action: #selector(handle(_:)), keyEquivalent: key)
            choice.target = self
            choice.representedObject = command
            if let checked = on { choice.state = checked ? .on : .off }
            (parent ?? menu).addItem(choice)
        }
        func submenu(_ title: String) -> NSMenu {
            let options = NSMenu(title: title)
            menu.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = options
            return options
        }
        item(L("menu.all"), "list", "l")
        if s.waiting > 0 { item(L("menu.waiting"), "waiting") }
        if error > 0 { item(L("menu.failed"), "failure") }
        item(L("menu.usage"), "data", "d")
        menu.addItem(.separator())
        if island.isVisible && island.level == .normal {
            item(L("menu.front"), "front")
        }
        item(island.isVisible ? L("menu.hide") : L("menu.show"), "visible")
        item(L("menu.move"), "move")
        item(L("window.pip"), "pictureInPicture", on: settings.pictureInPicture)
        item(L("window.dock"), "hideAtEdge", on: settings.flag(.hideAtEdge).wrappedValue)
        item(L("window.pin"), "pinned", on: settings.flag(.pinned).wrappedValue)
        item(L("window.lock"), "locked", on: settings.flag(.locked).wrappedValue)
        menu.addItem(.separator())
        let sizes = submenu(settings.sizeTitle)
        for width in StudioSettings.widths {
            item("\(width) pt", width, on: settings.width == width, in: sizes)
        }
        let boards = submenu(L("menu.pin"))
        item(L("reading.wall"), "monitorPin", on: scene.options.monitorPinned, in: boards)
        item(L("menu.clock"), "resetPin", on: scene.options.resetPinned, in: boards)
        let employees = submenu(L("group.title"))
        for mode in EmployeeMode.allCases {
            item(mode.title, mode, on: settings.employeeMode == mode, in: employees)
        }
        let readouts = submenu(L("reading.menu"))
        for reading in MenuReadout.choices(selection.plan) {
            item(reading.title, reading, on: settings.menuReadout == reading, in: readouts)
        }
        readouts.addItem(.separator())
        item(L("reading.icon"), "menuIcon", on: settings.flag(.showMenuIcon).wrappedValue, in: readouts)
        if case .speed = settings.menuReadout {
            item(L("reading.units"), "speedUnit", on: settings.flag(.showSpeedUnit).wrappedValue, in: readouts)
        }
        item(L("menu.settings"), "settings", ",")
        item(updates.menuTitle, "update")
        if !updates.canCheck { menu.items.last?.action = nil }
        menu.addItem(.separator())
        item(L("menu.quit"), "quit", "q")
    }

    @objc func handle(_ item: NSMenuItem) {
        if let reading = item.representedObject as? MenuReadout {
            settings.menuReadout = reading
            return
        }
        if let mode = item.representedObject as? EmployeeMode {
            settings.employeeMode = mode
            return
        }
        if let width = item.representedObject as? Int {
            settings.width = width
            return
        }
        guard let command = item.representedObject as? String else { return }
        switch command {
        case "update":
            DispatchQueue.main.async { [weak self] in self?.updates.check() }
            return
        case "settings":
            showSettings()
            return
        case "front":
            island.orderFrontRegardless()
            return
        case "visible":
            if view.pictureHover.enabled { restoreFrame(on: island.screen ?? savedScreen()) }
            if island.isVisible { island.orderOut(nil) } else { island.orderFrontRegardless() }
            view.scheduleAnimation()
            demand()
            return
        case "move":
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? savedScreen()
            prefs.removeObject(forKey: settings.windowKey("origin"))
            positions[screen.studioDisplayKey] = nil
            restoreFrame(on: screen)
            island.orderFrontRegardless()
            constrainAndSave(chosen: true)
            return
        case "list":
            act(.members(.all))
            return
        case "data":
            act(.today)
            return
        case "monitorPin":
            act(.monitorPin)
            return
        case "resetPin":
            act(.resetPin)
            return
        case "waiting":
            act(.members(.waiting))
            return
        case "failure":
            act(.members(.failure))
            return
        case "quit":
            NSApp.terminate(nil)
            return
        case "pictureInPicture": settings.flag(.pictureInPicture).wrappedValue.toggle()
        case "hideAtEdge": settings.flag(.hideAtEdge).wrappedValue.toggle()
        case "pinned": settings.flag(.pinned).wrappedValue.toggle()
        case "menuIcon": settings.flag(.showMenuIcon).wrappedValue.toggle()
        case "speedUnit": settings.flag(.showSpeedUnit).wrappedValue.toggle()
        case "locked": settings.flag(.locked).wrappedValue.toggle()
        default: return
        }
    }
}
