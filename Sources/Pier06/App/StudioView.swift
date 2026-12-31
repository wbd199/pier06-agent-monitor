import AppKit
import Pier06Core

/// 静态海岛、动画和读数分别由窗口合成器缓存，文字与背景不参与逐帧重绘。
private final class Canvas: NSView {
    enum Part { case background, tags, animation, wall, dock, tooltip }
    let scene: Studio
    let part: Part
    init(_ scene: Studio, _ part: Part) {
        self.scene = scene
        self.part = part
        super.init(frame: CGRect(origin: .zero, size: scene.layout.size))
        if part == .background || part == .animation { autoresizingMask = [.width, .height] }
        wantsLayer = true
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    // 整窗图层直接提交屏幕分辨率的位图，避免大画布逐帧绘制时长期占用图形缓冲区。
    override var wantsUpdateLayer: Bool { part == .background || part == .animation }

    override func updateLayer() {
        guard !bounds.isEmpty, let layer else { return }
        let scale = window?.backingScaleFactor ?? layer.contentsScale
        guard let space = window?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
              let context = canvasBitmap(width: Int(bounds.width * scale), height: Int(bounds.height * scale), space: space)
        else { return }
        context.translateBy(x: 0, y: CGFloat(context.height))
        context.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        render()
        NSGraphicsContext.restoreGraphicsState()
        layer.contents = context.makeImage()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if wantsUpdateLayer { needsDisplay = true }
    }

    func fit(_ rect: CGRect) {
        guard frame != rect else { return }
        frame = rect
        bounds = rect
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        render()
    }

    private func render() {
        switch part {
        case .background: paint(scene.art.background, in: scene.layout.room)
        case .tags: scene.drawTags()
        case .animation: scene.drawActors(compositeWater: true)
        case .wall: scene.drawMonitor()
        case .dock: scene.drawDock()
        case .tooltip: scene.drawTooltip()
        }
    }
}

/// 视图边界取整，钟面仍按原稿坐标居中。更新指针只需重画这块小画布。
private final class ClockFace: NSView {
    private var dial = CGRect.zero
    private var time: WallClock?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(_ scene: Studio) {
        let box = scene.layout.convert(WallClock.bounds)
        let value = scene.wallClock
        guard box != dial || value != time || frame != box.integral else { return }
        dial = box
        time = value
        if frame != box.integral { frame = box.integral }
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        time?.draw(in: dial.offsetBy(dx: -frame.minX, dy: -frame.minY))
    }
}

final class StudioView: NSView {
    let scene: Studio
    let pictureHover = PictureHover()
    var pictureZoom: UUID?
    var transitionTab: EdgeTab?
    private var closingToTab: Bool { transitionTab != nil && !pictureHover.expanded }
    private var edgeTab: EdgeTab?
    var showingTab: Bool { edgeTab != nil }
    private(set) var resetPanel: NSPanel?
    private(set) var monitorPanel: NSPanel?
    weak var detailPanel: NSPanel?
    var action: ((Target) -> Void)?
    var onMove: (() -> Void)?
    private var start: (mouse: CGPoint, window: CGPoint)?
    private var dragged = false
    private var tracker: NSTrackingArea?
    private let picture: Canvas
    private let clockFace = ClockFace(frame: .zero)
    private let tags: Canvas
    private let animation: Canvas
    private let wall: Canvas
    private let dock: Canvas
    private let tooltip: Canvas
    private var lastSeats = [Studio.SeatLabel?]()
    private var lastCounts = [Int]()
    private var lastReadable = false
    private var lastSpeed = ""
    private var lastLive = false
    private var lastTip: Studio.Tooltip?
    private var lastHover = Target.background
    private var tickTimer: Timer?
    private var lastUptime: TimeInterval = 0
    var animating: Bool { tickTimer != nil }
    // Adapted from Agent Speed v1.13.2 OrbWindowVisibilityMonitor. The two notifications can overlap.
    private var screensAsleep = false
    private var sessionInactive = false
    var displayActive: Bool { !screensAsleep && !sessionInactive }

    func visibilityChanged(_ name: Notification.Name) {
        let before = displayActive
        switch name {
        case NSWorkspace.screensDidSleepNotification: screensAsleep = true
        case NSWorkspace.screensDidWakeNotification: screensAsleep = false
        case NSWorkspace.sessionDidResignActiveNotification: sessionInactive = true
        case NSWorkspace.sessionDidBecomeActiveNotification: sessionInactive = false
        default: return
        }
        guard before != displayActive else { return }
        isHidden = !displayActive
        scheduleAnimation()
    }

    private var visible: Bool {
        displayActive && window?.isVisible == true && window?.occlusionState.contains(.visible) == true
    }

    var shouldAnimate: Bool { visible && !scene.options.reduced && !showingTab && !closingToTab }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }

    init(scene: Studio) {
        self.scene = scene
        picture = Canvas(scene, .background)
        tags = Canvas(scene, .tags)
        animation = Canvas(scene, .animation)
        wall = Canvas(scene, .wall)
        dock = Canvas(scene, .dock)
        tooltip = Canvas(scene, .tooltip)
        super.init(frame: CGRect(origin: .zero, size: scene.layout.size))
        wantsLayer = true
        autoresizingMask = [.width, .height]
        clockFace.wantsLayer = true
        clockFace.setAccessibilityElement(false)
        clockFace.update(scene)
        updateReadouts(force: true)
        for canvas in [picture, clockFace, tags, animation, wall, dock, tooltip] { addSubview(canvas) }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        refreshAccessibility()
    }

    func refreshAccessibility() {
        setAccessibilityLabel(L("access.members", StudioBrand.title))
        setAccessibilityValue(Display.summary(scene.snapshot))
        (monitorPanel?.contentView as? BoardView)?.refreshAccessibility()
        (resetPanel?.contentView as? BoardView)?.refreshAccessibility()
    }

    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func accessibilityPerformPress() -> Bool {
        action?(.members(.all))
        return true
    }

    func showTab(_ show: Bool) {
        guard show != showingTab else { return }
        if show {
            for canvas in subviews { canvas.isHidden = true }
            picture.layer?.contents = nil
            animation.layer?.contents = nil
            let tab = EdgeTab(frame: CGRect(origin: .zero, size: PicturePlacement.tab))
            tab.wantsLayer = true
            tab.setAccessibilityElement(false)
            addSubview(tab)
            edgeTab = tab
        } else {
            edgeTab?.removeFromSuperview()
            edgeTab = nil
            for canvas in subviews { canvas.isHidden = false }
        }
    }

    // 墙屏、码头和浮框只占各自的区域。速度变化不再重绘六块工位牌。
    private func updateReadouts(force: Bool = false) {
        let force = force || lastHover != scene.hover
        lastHover = scene.hover
        let layout = scene.layout
        tags.fit(layout.convert(Stage.apronBounds).inset(-1).integral)
        wall.fit(layout.wall.inset(-2).integral)
        dock.fit(layout.dock.inset(-3).integral)
        let seats = scene.seatLabels
        if force || seats != lastSeats {
            lastSeats = seats
            tags.needsDisplay = true
        }
        let snapshot = scene.snapshot
        let counts = layout.status.map { snapshot.count($0.0) }
        let readable = snapshot.metrics.platforms.contains(where: snapshot.readable)
        if force || counts != lastCounts || readable != lastReadable {
            lastCounts = counts
            lastReadable = readable
            dock.needsDisplay = true
        }
        let rate = scene.options.showTotal ? snapshot.shownRate() : nil
        let speed = Display.speed(rate)
        let live = (rate?.value ?? 0) > 0
        if force || speed != lastSpeed || live != lastLive {
            lastSpeed = speed
            lastLive = live
            wall.needsDisplay = true
        }
        let tip = scene.tooltip
        if force || tip != lastTip {
            lastTip = tip
            tooltip.isHidden = tip == nil
            tooltip.fit(tip?.box.inset(-3).integral ?? .zero)
            tooltip.needsDisplay = tip != nil
        }
    }

    func repaint(background: Bool = false) {
        guard displayActive else { return }
        if let edgeTab {
            edgeTab.update(scene, visible: visible)
            syncBoards()
            return
        }
        if background {
            picture.needsDisplay = true
            clockFace.update(scene)
        }
        animation.needsDisplay = true
        updateReadouts(force: true)
        syncBoards()
    }
    // 小窗挂在工作室上方，跟随拖动和层级。收起时移除，工作室本身不伸缩。
    func syncBoards() {
        let open = !showingTab && !closingToTab
        if open, let window, window.isVisible, scene.showsResets || scene.showsMonitor {
            scene.placeBoards(in: window.screen.map { convert(window.convertFromScreen($0.visibleFrame), from: nil) })
        }
        resetPanel = sync(resetPanel, kind: .clock, visible: open && scene.showsResets)
        monitorPanel = sync(monitorPanel, kind: .monitor, visible: open && scene.showsMonitor)
        if let panel = detailPanel {
            guard let window, window.isVisible, open, !scene.layout.miniature else {
                panel.close()
                return
            }
            attach(panel, to: window, frame: detailFrame(panel.frame.size, in: window))
        }
    }

    private func detailFrame(_ size: CGSize, in window: NSWindow) -> CGRect {
        let room = window.frame
        let area = window.screen?.visibleFrame ?? room
        let x = max(area.minX, min(room.midX - size.width / 2, area.maxX - size.width))
        let y = max(area.minY, min(room.midY - size.height / 2, area.maxY - size.height))
        return CGRect(x.rounded(), y.rounded(), size.width, size.height)
    }

    private func sync(_ existing: NSPanel?, kind: BoardKind, visible: Bool) -> NSPanel? {
        guard let window, window.isVisible, visible else {
            if let panel = existing {
                panel.parent?.removeChildWindow(panel)
                panel.orderOut(nil)
            }
            return nil
        }
        let rect = window.convertToScreen(convert(kind.frame(in: scene), to: nil))
        let panel: NSPanel
        if let existing {
            panel = existing
        } else {
            panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.acceptsMouseMovedEvents = true
            panel.contentView = BoardView(studio: self, kind: kind)
        }
        attach(panel, to: window, frame: rect)
        panel.contentView?.needsDisplay = true
        return panel
    }

    private func attach(_ panel: NSPanel, to window: NSWindow, frame: CGRect) {
        let behavior: NSWindow.CollectionBehavior = [.ignoresCycle,
            window.collectionBehavior.contains(.fullScreenAuxiliary) ? .fullScreenAuxiliary : .fullScreenNone]
        if panel.collectionBehavior != behavior { panel.collectionBehavior = behavior }
        panel.ignoresMouseEvents = window.ignoresMouseEvents
        if panel.level != window.level { panel.level = window.level }
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        if panel.parent !== window { window.addChildWindow(panel, ordered: .above) }
    }
    func receive(_ snapshot: Snapshot, at date: Date = Date()) {
        let room = scene.layout.room
        let lighting = scene.lighting
        let previous = scene.snapshot.agents
        scene.update(snapshot, at: date)
        setAccessibilityValue(Display.summary(snapshot))
        guard displayActive else { return }
        if let edgeTab {
            edgeTab.update(scene, visible: visible)
            return
        }
        guard visible else {
            // The parent may be covered while its pinned cards are still visible.
            if resetPanel != nil || monitorPanel != nil { syncBoards() }
            return
        }
        if room != scene.layout.room || lighting != scene.lighting {
            repaint(background: true)
        } else {
            refreshClockFace()
            updateReadouts()
            syncBoards()
            if !animating && previous != snapshot.agents { animation.needsDisplay = true }
        }
    }
    func advanceClock(_ date: Date) {
        let lighting = scene.lighting
        let changed = scene.advanceClock(date)
        if let edgeTab {
            if lighting != scene.lighting { edgeTab.update(scene, visible: visible) }
            return
        }
        if changed || lighting != scene.lighting {
            if visible { repaint(background: lighting != scene.lighting) } else if displayActive { syncBoards() }
        } else if displayActive && scene.options.showAverage && monitorPanel?.occlusionState.contains(.visible) == true {
            // 没有新输出时，平均值的分母仍随原有挂钟增加。
            monitorPanel?.contentView?.needsDisplay = true
        }
        refreshClockFace()
    }
    private func refreshClockFace() {
        if displayActive && window?.occlusionState.contains(.visible) == true { clockFace.update(scene) }
    }
    func scheduleAnimation() {
        tickTimer?.invalidate()
        tickTimer = nil
        if closingToTab { return }
        if !visible || showingTab {
            scene.releaseDrawingCaches()
            edgeTab?.update(scene, visible: visible)
        }
        guard displayActive else { return }
        if visible { repaint(background: true) } else { syncBoards() }
        guard shouldAnimate else { return }
        lastUptime = ProcessInfo.processInfo.systemUptime
        updateFrameRate()
    }

    private func updateFrameRate() {
        let interval = !scene.layout.miniature && scene.fastMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled ? 0.1 : 0.2
        guard tickTimer?.timeInterval != interval else { return }
        tickTimer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            // 计时器只注册在主运行循环，同步更新当前帧，避免排队绘制旧帧。
            MainActor.assumeIsolated { self?.animateFrame() }
        }
        timer.tolerance = interval * 0.15
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    private func animateFrame() {
        let now = ProcessInfo.processInfo.systemUptime
        if scene.advance(min(0.35, max(0, now - lastUptime))) { updateReadouts() }
        lastUptime = now
        animation.needsDisplay = true
        updateFrameRate()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracker { removeTrackingArea(tracker) }
        let area = NSTrackingArea(
            rect: bounds, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self, userInfo: nil)
        addTrackingArea(area)
        tracker = area
    }

    private func location(_ event: NSEvent) -> CGPoint {
        var point = event.locationInWindow
        if let source = event.window, let window, source !== window {
            point = window.convertPoint(fromScreen: source.convertPoint(toScreen: point))
        }
        return convert(point, from: nil)
    }

    override func mouseEntered(with event: NSEvent) {
        // 详情窗口只延续已展开的工作室，不触发场景命中或从菜单唤起小窗。
        if let detailPanel, event.window === detailPanel {
            if pictureHover.expanded { pictureHover.pointer(inside: true) }
            return
        }
        mouseMoved(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        if closingToTab {
            checkPicturePointer()
            return
        }
        if start == nil { pictureHover.pointer(inside: true) }
        if showingTab || scene.layout.miniature {
            NSCursor.openHand.set()
            return
        }
        let point = location(event)
        let target = scene.target(point)
        scene.pointer = point
        if scene.hover != target {
            scene.hover = target
            repaint()
        }
        switch target {
        case .background, .clock, .resetCard, .monitor, .monitorCard: NSCursor.openHand.set()
        default: NSCursor.pointingHand.set()
        }
    }

    override func mouseExited(with event: NSEvent) {
        if pictureHover.expanded || showingTab || closingToTab { checkPicturePointer() }
        else if start == nil { pictureHover.pointer(inside: false) }
        if let detailPanel, event.window === detailPanel { return }
        if showingTab || closingToTab || scene.layout.miniature {
            NSCursor.arrow.set()
            return
        }
        // 在挂钟和子窗口之间移动会先收到一次退出，不能在进入图钉前收起。
        let point = location(event)
        if (scene.showsResets && scene.resetCard.hit(point, visible: true) != nil)
            || (scene.showsMonitor && scene.monitorCard.hit(point, visible: true) != nil) {
            mouseMoved(with: event)
            checkPicturePointer()
            return
        }
        NSCursor.arrow.set()
        scene.pointer = nil
        scene.hover = .background
        repaint()
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        if event.modifierFlags.contains(.control) {
            rightMouseDown(with: event)
            return
        }
        if pictureZoom != nil && !pictureHover.expanded { pictureHover.setExpanded(true) }
        start = (NSEvent.mouseLocation, window.frame.origin)
        pictureHover.cancel()
        dragged = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start, let window else { return }
        let mouse = NSEvent.mouseLocation
        let dx = mouse.x - start.mouse.x
        let dy = mouse.y - start.mouse.y
        if hypot(dx, dy) > 3 { dragged = true }
        guard dragged else { return }
        NSCursor.closedHand.set()
        window.setFrameOrigin(CGPoint(x: start.window.x + dx, y: start.window.y + dy))
        syncBoards()
    }

    override func mouseUp(with event: NSEvent) {
        guard start != nil else { return }
        start = nil
        if dragged {
            onMove?()
            if !pictureHover.enabled { mouseMoved(with: event) }
            if pictureHover.expanded { checkPicturePointer() }
            return
        }
        if showingTab || scene.layout.miniature {
            pictureHover.setExpanded(true)
            return
        }
        mouseMoved(with: event)
        action?(scene.target(location(event)))
    }

    func checkPicturePointer(at mouse: CGPoint = NSEvent.mouseLocation) {
        guard pictureHover.enabled, start == nil, let window else { return }
        if closingToTab, let tab = transitionTab {
            pictureHover.pointer(inside: window.convertToScreen(tab.convert(tab.bounds, to: nil)).contains(mouse))
            return
        }
        let inside = window.frame.contains(mouse) || (window.childWindows ?? []).contains { panel in
            panel.isVisible && panel.frame.contains(mouse)
        }
        pictureHover.pointer(inside: inside)
    }

    override func rightMouseDown(with event: NSEvent) {
        start = nil
        dragged = false
        guard let menu = menu(for: event) else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}

private enum BoardKind {
    case clock, monitor
    func frame(in scene: Studio) -> CGRect {
        self == .clock ? scene.resetCard.frame : scene.monitorCard.frame
    }
}

/// 两块浮窗共享拖动、右键和坐标换算，不监听其他应用的鼠标。
private final class BoardView: NSView {
    private weak var studio: StudioView?
    private let kind: BoardKind
    override var isFlipped: Bool { true }

    init(studio: StudioView, kind: BoardKind) {
        self.studio = studio
        self.kind = kind
        super.init(frame: CGRect(origin: .zero, size: kind.frame(in: studio.scene).size))
        autoresizingMask = [.width, .height]
        addTrackingArea(NSTrackingArea(rect: .zero,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self, userInfo: nil))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        refreshAccessibility()
    }

    func refreshAccessibility() {
        setAccessibilityLabel(kind == .clock ? L("access.clock") : L("access.wall"))
    }

    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func accessibilityPerformPress() -> Bool {
        studio?.action?(kind == .clock ? .resetPin : .monitorPin)
        return true
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let scene = studio?.scene else { return }
        let rect = kind.frame(in: scene)
        NSGraphicsContext.pen.translateBy(x: -rect.minX, y: -rect.minY)
        if kind == .clock { scene.drawResetCard() } else { scene.drawMonitorCard() }
    }
    override func mouseEntered(with event: NSEvent) { studio?.mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) { studio?.mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { studio?.mouseExited(with: event) }
    override func mouseDown(with event: NSEvent) { studio?.mouseDown(with: event) }
    override func mouseDragged(with event: NSEvent) { studio?.mouseDragged(with: event) }
    override func mouseUp(with event: NSEvent) { studio?.mouseUp(with: event) }
    override func rightMouseDown(with event: NSEvent) { studio?.rightMouseDown(with: event) }
}
