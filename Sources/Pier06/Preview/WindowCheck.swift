import AppKit
import Pier06Core

extension Desktop {
    /// 只使用离线样例与内存中的临时设置。可选导出本应用的视图，不抓取系统桌面。
    func verifyWindow() {
        func check(_ condition: Bool, _ name: String) {
            guard condition else {
                print("FAIL · " + name)
                exit(1)
            }
        }
        func click(_ command: String) {
            let choice = NSMenuItem()
            choice.representedObject = command
            handle(choice)
        }
        let scene = view.scene
        let args = CommandLine.arguments
        // 可在离线自检进程中单独检查两种外观，不更改系统或已安装实例的设置。
        if args.contains("--light") { NSApp.appearance = NSAppearance(named: .aqua) }
        if args.contains("--dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        let base = args.firstIndex(of: "--check-window").flatMap { i -> URL? in
            guard args.indices.contains(i + 1), !args[i + 1].hasPrefix("--") else { return nil }
            return URL(fileURLWithPath: args[i + 1])
        }
        func save(_ panel: NSPanel?, as name: String) {
            guard let base, let content = panel?.contentView else { return }
            let v = panel is SettingsPanel ? (content.superview ?? content) : content
            v.layoutSubtreeIfNeeded()
            v.displayIfNeeded()
            guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else {
                check(false, "缓存绘制")
                return
            }
            v.cacheDisplay(in: v.bounds, to: rep)
            if name == "window" || name == "compact" {
                let alpha = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.alphaComponent ?? 0
                check(alpha > 0.95, "场景与读数同时显示")
            }
            do { try writePNG(rep, to: base.appendingPathComponent(name + ".png").path) } catch {
                check(false, "保存离线预览")
            }
        }
        check(island.isVisible && island.level == .normal && !island.isOpaque, "默认普通窗口")
        check(island.title == StudioBrand.name && StudioBrand.name == "Pier 06", "应用名称")
        if Bundle.main.bundleURL.pathExtension == "app" {
            check(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == island.title,
                  "安装包和工作室名称一致")
            check(Bundle.main.bundleIdentifier == StudioBrand.bundleIdentifier, "安装包和工作室标识一致")
        }
        check(scene.layout.room.width == 624 && scene.layout.room.height == 416, "默认尺寸")
        check(scene.seating.seats.compactMap { $0 }.count == 6, "六工位")
        check(scene.target(scene.layout.labels[0]) == .seat(0), "桌牌点击")
        let seated = scene.seating.seats[0]!
        let frame = scene.layout.convert(scene.byID[seated]!.frame)
        check(scene.target(CGPoint(x: frame.midX, y: frame.midY)) == .actor(seated), "角色点击")
        check(scene.target(CGPoint(x: scene.layout.wall.midX, y: scene.layout.wall.midY)) == .monitor, "墙屏悬停")
        check(scene.options.showTotal && scene.options.showSources && scene.options.showToday && scene.options.showAverage, "读数默认开启")
        check(scene.visibleLimits.count == 2, "智能额度")
        check(scene.visibleLimits.allSatisfy { $0.valid(at: scene.now).used != nil }, "预览时间与额度窗口")
        check(view.animating == view.shouldAnimate, "可见性与动画时钟")
        let layout = scene.layout
        for (filter, rect) in layout.status {
            check(scene.target(CGPoint(x: rect.midX, y: rect.midY)) == .members(filter), "按计数筛选成员")
        }
        check(layout.size.width == layout.room.width, "没有外侧读数占位")
        func verifyReadouts() {
            let layout = scene.layout
            let fullSize = view.subviews.filter { $0.frame.size == layout.size }
            check(fullSize.count == 2 && fullSize.allSatisfy(\.wantsUpdateLayer), "仅背景和动画整窗提交位图")
            check(view.subviews.contains { $0.frame == layout.wall.inset(-2).integral }, "独立墙屏位置")
            check(view.subviews.contains { $0.frame == layout.dock.inset(-3).integral }, "独立栈桥读数位置")
            let original = scene.hover
            scene.hover = .seat(0)
            view.repaint()
            if let tip = scene.tooltip, let top = view.subviews.last {
                check(!top.isHidden && top.frame.contains(tip.box) && top.bounds == top.frame, "员工浮框置顶并对齐")
            } else {
                check(false, "工位悬停显示浮框")
            }
            scene.hover = original
            view.repaint()
        }
        verifyReadouts()
        menuNeedsUpdate(menu)
        check(menu.items.first?.title.hasPrefix(StudioBrand.title) == true &&
              menu.item(withTitle: "退出 " + StudioBrand.name) != nil, "菜单栏名称和退出项")
        check(menu.items.contains { $0.representedObject as? String == "update" && $0.action == nil }
              && !updates.enabled, "离线自检不启动更新或发起网络请求")
        check(menu.items.contains { $0.representedObject as? String == "front" }, "普通窗口可从菜单前移")
        check(menu.items.compactMap { $0.submenu?.title } == ["工作室大小", "浮窗置顶", "员工分组", "菜单栏显示"], "四个快捷菜单")
        check(menu.items.contains { $0.representedObject as? String == "settings" && $0.keyEquivalent == "," }, "设置入口")
        guard let context = view.menu, context !== menu, context.delegate === self else {
            check(false, "工作室右键菜单")
            return
        }
        menuNeedsUpdate(context)
        check(context.items.map(\.title) == menu.items.map(\.title), "右键与菜单栏操作一致")
        func options(_ root: NSMenu, _ name: String, _ titles: [String], selected: String) -> NSMenu {
            menuNeedsUpdate(root)
            let group = root.item(withTitle: name)?.submenu ?? NSMenu()
            let choices = group.items.prefix { !$0.isSeparatorItem }
            check(choices.map(\.title) == titles, "菜单选项 " + name)
            check(choices.filter { $0.state == .on }.map(\.title) == [selected], "菜单勾选 " + selected)
            return group
        }
        let widths = StudioSettings.widths.map { "\($0) pt" }
        let readings = ["任务数", "实时速度 · 全部客户端", "实时速度 · Codex", "实时速度 · Antigravity"]
        let choices = options(menu, "菜单栏显示", readings, selected: readings[0])
        let taskTitle = status.button?.title
        choices.performActionForItem(at: 1)
        check(status.button?.title == " 48 tok/s ?1", "菜单栏合计显示总速度和待确认数")
        choices.performActionForItem(at: 2)
        check(settings.menuReadout == .speed(.codex) && status.button?.title == " G 32 tok/s ?1"
              && status.button?.toolTip?.contains("Codex") == true, "菜单栏选择单个客户端")
        _ = options(context, "菜单栏显示", readings, selected: readings[2])
        selection.plan.enabled.remove(.codex)
        check(settings.menuReadout == .speed(nil), "断开所选客户端时显示总速度")
        selection.plan.enabled.insert(.codex)
        settings.menuReadout = .speed(.antigravity)
        check(status.button?.title == " A 16 tok/s ?1", "设置切换为 Antigravity 实时速度")
        let speedMenu = options(context, "菜单栏显示", readings, selected: readings[3])
        check(status.button?.image?.isTemplate == true, "默认使用模板锚图标")
        for command in ["menuIcon", "speedUnit"] {
            guard let index = speedMenu.items.firstIndex(where: { $0.representedObject as? String == command }) else {
                check(false, "缺少菜单栏开关 " + command)
                return
            }
            check(speedMenu.items[index].state == .on, "默认勾选 " + command)
            speedMenu.performActionForItem(at: index)
        }
        check(status.button?.image == nil && status.button?.title == "A 16 ?1"
              && status.button?.toolTip?.contains("16 tok/s") == true, "隐藏锚和单位时保留完整提示")
        settings.menuReadout = .speed(nil)
        check(status.button?.title == "48 ?1", "只显示合计数字和提醒")
        click("menuIcon")
        check(status.button?.image != nil && status.button?.title == " 48 ?1", "独立恢复图标")
        click("speedUnit")
        settings.menuReadout = .tasks
        check(status.button?.title == taskTitle, "恢复任务数")
        func contextClick(_ command: String) {
            menuNeedsUpdate(context)
            guard let index = context.items.firstIndex(where: { $0.representedObject as? String == command }) else {
                check(false, "缺少右键命令 " + command)
                return
            }
            context.performActionForItem(at: index)
        }
        func verifyClock() {
            let frame = scene.layout.convert(WallClock.bounds).integral
            guard let dial = view.subviews.first(where: { $0.frame == frame }) else {
                check(false, "挂钟与木框对齐")
                return
            }
            check(dial.hitTest(CGPoint(x: frame.midX, y: frame.midY)) == nil, "挂钟不拦截拖动")
            guard view.displayActive && island.occlusionState.contains(.visible) else { return }
            let start = scene.now
            defer { view.advanceClock(start) }
            func render(_ seconds: Double) -> Data? {
                view.advanceClock(start.addingTimeInterval(seconds))
                guard let rep = dial.bitmapImageRepForCachingDisplay(in: dial.bounds) else { return nil }
                dial.cacheDisplay(in: dial.bounds, to: rep)
                return rep.representation(using: .png, properties: [:])
            }
            let initial = render(0)
            check(initial != nil && render(60) != initial, "挂钟随分钟更新")
            check((render(15) == initial) == scene.options.reduced, "秒针响应减少动画")
        }
        verifyClock()
        func verifyLighting() {
            let start = scene.now
            defer { view.advanceClock(start) }
            check(scene.art === scene.daylight, "日间使用原画")
            let sunset = Sample("dusk").date
            view.advanceClock(sunset)
            check(scene.lighting.dusk == 1 && scene.art !== scene.daylight, "黄昏天光")
            save(island, as: "dusk")
            view.advanceClock(Sample("night").date)
            check(scene.lighting.night == 1, "夜间照明")
            save(island, as: "night")
        }
        verifyLighting()
        save(island, as: "window")
        func verifyResetCard(_ name: String) {
            let level = island.level, frame = island.frame
            let dial = CGPoint(x: scene.resetCard.clock.midX, y: scene.resetCard.clock.midY)
            func event(_ type: NSEvent.EventType, _ p: CGPoint, in panel: NSPanel) -> NSEvent {
                let screen = island.convertPoint(toScreen: view.convert(p, to: nil))
                return NSEvent.mouseEvent(with: type, location: panel.convertPoint(fromScreen: screen), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            }
            func move(_ point: CGPoint) {
                view.mouseMoved(with: event(.mouseMoved, point, in: island))
            }
            func press(_ point: CGPoint, in panel: NSPanel) {
                panel.sendEvent(event(.leftMouseDown, point, in: panel))
                panel.sendEvent(event(.leftMouseUp, point, in: panel))
            }
            func checkReadOnly(pinned: Bool) {
                guard let panel = view.resetPanel else { check(false, "显示额度牌"); return }
                press(dial, in: island)
                check(scene.hover == .clock && roster == nil && scene.options.resetPinned == pinned,
                      "单击挂钟不打开详情或改变置顶")
                let box = scene.resetCard.box
                press(CGPoint(x: box.midX, y: box.maxY - 20), in: panel)
                check(scene.hover == .resetCard && roster == nil && scene.options.resetPinned == pinned,
                      "单击额度行不打开详情或改变置顶")
                check(view.resetPanel === panel && panel.isVisible, "点击后保留原木牌")
            }
            func toggle() {
                guard let panel = view.resetPanel else { check(false, "显示额度牌"); return }
                let pin = CGPoint(x: scene.resetCard.pin.midX, y: scene.resetCard.pin.midY)
                panel.contentView?.mouseEntered(with: event(.mouseMoved, pin, in: panel))
                check(scene.hover == .resetPin, "图钉命中")
                press(pin, in: panel)
            }
            check(!scene.showsResets && view.resetPanel == nil, "收起时不拦截")
            move(dial)
            let card = scene.resetCard
            check(scene.hover == .clock && scene.showsResets, "悬停挂钟")
            check(view.resetPanel?.parent === island && view.resetPanel?.isVisible == true, "子面板随工作室显示")
            check(card.above && card.box.maxY < card.clock.minY, "额度牌位于表盘上方")
            check(island.screen?.visibleFrame.contains(view.resetPanel!.frame) == true, "额度牌不超出屏幕")
            save(view.resetPanel, as: name)
            checkReadOnly(pinned: false)
            let bridge = CGPoint(x: dial.x, y: card.box.maxY + 3)
            view.mouseExited(with: event(.mouseMoved, bridge, in: island))
            check(scene.hover == .resetCard, "挂钟和浮框之间保持显示")
            toggle()
            check(scene.options.resetPinned && DisplayOptions(prefs).resetPinned, "保存重置浮框置顶")
            checkReadOnly(pinned: true)
            move(scene.layout.labels[0])
            check(scene.showsResets && scene.hover == .seat(0), "置顶不影响桌牌")
            applyPreferences()
            check(scene.showsResets && scene.pointer == nil, "恢复置顶且鼠标离开")
            check(island.level == level && island.frame == frame && roster == nil, "独立于窗口置顶和详情")
            save(view.resetPanel, as: name + "-pinned")
            if name == "reset", let board = view.resetPanel {
                let time = scene.now, bounds = board.frame
                for phase in ["dawn", "dusk", "night"] {
                    view.advanceClock(Sample(phase).date)
                    check(view.resetPanel === board && board.frame == bounds && board.isVisible,
                          "置顶木牌跟随天色且不重开窗口")
                    save(board, as: "reset-" + phase)
                }
                view.advanceClock(time)
            }
            let offset = CGPoint(x: frame.minX - 16, y: frame.minY + 7)
            island.setFrameOrigin(offset)
            view.syncBoards()
            let dialOnScreen = island.convertPoint(toScreen: view.convert(dial, to: nil))
            check(view.resetPanel!.frame.contains(CGPoint(x: dialOnScreen.x, y: dialOnScreen.y + 28)), "拖动跟随")
            island.setFrameOrigin(frame.origin)
            view.syncBoards()
            click("visible")
            check(!island.isVisible && view.resetPanel == nil, "隐藏时不留悬窗")
            click("visible")
            check(view.resetPanel?.isVisible == true && scene.options.resetPinned, "重新显示恢复额度牌")
            click("locked")
            check(view.resetPanel?.ignoresMouseEvents == true, "额度牌跟随点击穿透")
            click("locked")
            check(view.resetPanel?.ignoresMouseEvents == false, "额度牌解除穿透")
            toggle()
            check(!scene.options.resetPinned && !DisplayOptions(prefs).resetPinned, "取消浮框置顶")
            move(CGPoint(x: scene.layout.room.minX + 6, y: 6))
            check(!scene.showsResets && view.resetPanel == nil, "移出收起")
            scene.pointer = nil
            scene.hover = .background
            view.repaint()
        }
        func verifyMonitor(_ name: String) {
            func event(_ type: NSEvent.EventType, _ point: CGPoint, _ window: NSPanel) -> NSEvent {
                let screen = island.convertPoint(toScreen: view.convert(point, to: nil))
                return NSEvent.mouseEvent(with: type, location: window.convertPoint(fromScreen: screen),
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            }
            func move(_ rect: CGRect) {
                let p = CGPoint(x: rect.midX, y: rect.midY)
                view.mouseMoved(with: event(.mouseMoved, p, island))
            }
            func press(_ rect: CGRect, in window: NSPanel) {
                let p = CGPoint(x: rect.midX, y: rect.midY)
                window.sendEvent(event(.leftMouseDown, p, window))
                window.sendEvent(event(.leftMouseUp, p, window))
            }
            let frame = island.frame
            let wall = scene.layout.wall
            check(view.monitorPanel == nil && !scene.options.monitorPinned, "大屏初始收起")
            move(wall)
            guard let panel = view.monitorPanel else { check(false, "悬停展开大屏"); return }
            check(panel.parent === island && panel.isVisible && scene.monitorCard.above, "大屏与墙屏对齐")
            check(island.screen?.visibleFrame.contains(panel.frame) == true && island.frame == frame, "展开不改变工作室大小")
            save(panel, as: name)
            press(wall, in: island)
            check(roster == nil && scene.hover == .monitor && view.monitorPanel === panel, "墙屏不打开重复窗口")
            let board = scene.monitorCard
            let p = CGPoint(x: wall.midX, y: board.box.maxY + 3)
            view.mouseExited(with: event(.mouseMoved, p, island))
            check(scene.showsMonitor && scene.hover == .monitorCard, "从墙屏移入浮窗")
            for (column, rect) in board.columns where column != .output {
                press(rect, in: panel)
                check(roster == nil && !scene.options.monitorPinned, "速度和均值没有重复详情")
            }
            press(board.pin, in: panel)
            move(scene.resetCard.clock)
            check(scene.options.monitorPinned && DisplayOptions(prefs).monitorPinned, "图钉保存")
            guard let clock = view.resetPanel else { check(false, "大屏常驻时悬停挂钟"); return }
            check(!panel.frame.intersects(clock.frame), "挂钟和数据大屏互相避让")
            click("resetPin")
            move(scene.layout.dock)
            applyPreferences()
            check(view.monitorPanel === panel && view.resetPanel === clock && !panel.frame.intersects(clock.frame),
                  "两个独立图钉恢复")
            click("locked")
            check(panel.ignoresMouseEvents && clock.ignoresMouseEvents, "两个浮窗都响应穿透")
            click("locked")
            click("resetPin")
            check(view.resetPanel == nil && view.monitorPanel === panel, "单独取消挂钟置顶")
            click("visible")
            check(view.monitorPanel == nil && view.resetPanel == nil, "工作室隐藏时浮窗收起")
            click("visible")
            guard let restored = view.monitorPanel else { check(false, "显示工作室恢复大屏"); return }
            press(scene.monitorCard.pin, in: restored)
            move(scene.layout.dock)
            check(!scene.options.monitorPinned && view.monitorPanel == nil, "取消大屏置顶后移出收起")
            scene.pointer = nil
            scene.hover = .background
            view.repaint()
        }
        verifyResetCard("reset")
        verifyMonitor("metrics")
        if base != nil {
            let pointer = scene.pointer, hover = scene.hover
            defer {
                scene.pointer = pointer
                scene.hover = hover
                view.repaint()
            }
            for i in [0, 4] {
                guard let id = scene.seating.seats[i], let actor = scene.byID[id] else {
                    check(false, "悬停样例员工")
                    continue
                }
                let frame = scene.layout.convert(actor.frame)
                let point = CGPoint(x: frame.midX, y: frame.midY)
                scene.pointer = point
                scene.hover = scene.target(point)
                check(scene.hover == .actor(id), "悬停员工")
                view.repaint()
                save(island, as: "hover-\(i)")
            }
        }
        // 只在自检进程里用另一个普通窗口模拟遮挡，不向用户桌面发送点击。
        let peer = NSWindow(
            contentRect: island.frame.insetBy(dx: 80, dy: 80), styleMask: .borderless, backing: .buffered,
            defer: false)
        peer.isOpaque = false
        peer.backgroundColor = .clear
        peer.hasShadow = false
        peer.ignoresMouseEvents = true
        func inFront(_ first: NSWindow, of second: NSWindow) -> Bool {
            guard let windows = NSWindow.windowNumbers(options: [.allApplications]),
                let a = windows.firstIndex(of: NSNumber(value: first.windowNumber)),
                let b = windows.firstIndex(of: NSNumber(value: second.windowNumber))
            else { return false }
            return a < b
        }
        peer.orderFrontRegardless()
        check(inFront(peer, of: island), "普通窗口覆盖工作室")
        applyPreferences()
        check(inFront(peer, of: island), "同步偏好不抢前排")
        let point = NSPoint(x: 12, y: 12)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: island.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            island.sendEvent(event)
        }
        check(inFront(island, of: peer), "点击工作室移到前面")
        peer.orderFrontRegardless()
        check(inFront(peer, of: island), "工作室可再次被遮挡")
        menuNeedsUpdate(menu)
        context.delegate?.menuWillOpen?(context)
        check(inFront(peer, of: island), "刷新菜单和打开右键菜单不前移")
        menu.delegate?.menuWillOpen?(menu)
        check(inFront(island, of: peer) && island.level == .normal, "打开菜单栏菜单时前移但不置顶")
        peer.orderFrontRegardless()
        check(inFront(peer, of: island), "打开菜单栏菜单后仍可被覆盖")
        click("front")
        check(inFront(island, of: peer) && island.level == .normal, "菜单前移不置顶")
        click("pinned")
        peer.orderFrontRegardless()
        menu.delegate?.menuWillOpen?(menu)
        check(island.level == .floating && inFront(island, of: peer), "置顶")
        menuNeedsUpdate(menu)
        check(!menu.items.contains { $0.representedObject as? String == "front" }, "置顶时隐藏前移入口")
        click("pinned")
        peer.orderFrontRegardless()
        check(island.level == .normal && inFront(peer, of: island), "取消置顶恢复普通窗口")
        peer.orderOut(nil)
        contextClick("locked")
        check(island.ignoresMouseEvents, "点击穿透")
        click("locked")
        settings.flag(.hiddenNames).wrappedValue.toggle()
        check(
            scene.options.concealed && directory.concealed
                && !directory.title(scene.actors[0].agent).contains("收藏"), "隐藏标题")
        settings.flag(.hiddenNames).wrappedValue.toggle()
        settings.width = 960
        verifyReadouts()
        options(context, "工作室大小", widths, selected: "960 pt").performActionForItem(at: 0)
        _ = options(menu, "工作室大小", widths, selected: "480 pt")
        check(scene.layout.room.width == 480 && view.bounds.size == scene.layout.size, "缩放")
        verifyReadouts()
        for key in [SettingSwitch.showSources, .showAverage, .showToday, .showTotal] { settings.flag(key).wrappedValue.toggle() }
        check(scene.monitorCard.columns.isEmpty && !scene.options.showTotal, "关闭常驻读数")
        for key in [SettingSwitch.showSources, .showAverage, .showToday, .showTotal] { settings.flag(key).wrappedValue.toggle() }
        settings.mode = .all
        check(scene.visibleLimits.count == 4, "全部额度")
        check(scene.layout.size.width == 480 && scene.layout.room.width == 480, "没有侧边留白")
        verifyClock()
        save(island, as: "compact")
        verifyResetCard("reset-compact")
        verifyMonitor("monitor-compact")
        settings.chosen(scene.visibleLimits[0]).wrappedValue = true
        check(scene.options.mode == .custom && scene.visibleLimits.count == 1, "自定义额度")
        settings.mode = .smart
        settings.width = 624
        _ = options(context, "工作室大小", widths, selected: "624 pt")
        settings.flag(.still).wrappedValue.toggle()
        check(!view.animating && scene.options.reduced, "静态模式")
        verifyClock()
        func verifyPicture() {
            menuDidClose(menu)
            let normal = island.frame
            let seats = scene.seating.seats
            let area = island.screen!.visibleFrame
            island.setFrameOrigin(CGPoint(x: area.maxX - normal.width - 3, y: normal.minY))
            view.onMove?()
            let docked = island.frame
            check(!view.showingTab && !view.pictureHover.enabled && docked.maxX == area.maxX, "默认只贴边不收纳")
            click("monitorPin")
            contextClick("hideAtEdge")
            let normalTab = island.frame
            check(view.showingTab && normalTab.maxX == area.maxX && !view.animating && view.monitorPanel == nil,
                  "普通模式收起并隐藏浮窗")
            view.pictureHover.setExpanded(true)
            check(island.frame == docked && view.monitorPanel != nil, "普通模式展开至原始尺寸")
            view.onMove?()
            check(view.showingTab && island.frame == normalTab, "普通模式展开后贴边松手立即收纳")
            click("monitorPin")
            click("hideAtEdge")
            check(!view.showingTab && island.frame == docked, "关闭收纳还原普通窗口")
            island.setFrameOrigin(normal.origin)
            view.onMove?()
            let restored = island.frame
            contextClick("pictureInPicture")
            let mini = island.frame
            check(mini.size == PicturePlacement.size && scene.layout.miniature && island.level == .floating,
                  "画中画默认尺寸和置顶")
            save(island, as: "picture")
            click("monitorPin")
            click("resetPin")
            check(view.resetPanel == nil && view.monitorPanel == nil, "小窗暂时收起常驻浮窗")
            view.pictureHover.setExpanded(true)
            check(island.frame.size == restored.size && island.frame.contains(mini)
                  && view.resetPanel != nil && view.monitorPanel != nil, "展开恢复两个浮窗")
            click("monitorPin")
            click("resetPin")
            options(menu, "展开大小", widths, selected: "624 pt").performActionForItem(at: 0)
            check(scene.layout.room.width == 480 && scene.seating.seats == seats, "展开尺寸与工位")
            view.pictureHover.setExpanded(false)
            check(island.frame == mini, "画中画缩回原位")
            island.setFrameOrigin(CGPoint(x: area.minX + 2, y: mini.minY))
            view.onMove?()
            check(!view.showingTab && island.frame.minX == area.minX, "画中画沿用关闭的收纳开关")
            click("hideAtEdge")
            let tab = island.frame
            check(view.showingTab && !view.animating && tab.minX == area.minX, "贴边收纳")
            save(island, as: "edge-tab")
            let original = scene.snapshot
            var faster = original
            faster.metrics.speeds[.codex] = Rate(1234)
            let sign = view.subviews.first { $0 is EdgeTab }?.layer
            sign?.displayIfNeeded()
            view.receive(faster, at: scene.now)
            check(sign?.needsDisplay() == true && !view.animating, "只更新速度时重绘木牌")
            save(island, as: "edge-tab-fast")
            sign?.displayIfNeeded()
            view.receive(faster, at: scene.now)
            check(sign?.needsDisplay() == false && !view.animating, "相同读数不重绘木牌")
            view.receive(original, at: scene.now)
            view.pictureHover.setExpanded(true)
            check(!view.showingTab && island.frame.contains(tab), "从侧边木牌直接展开")
            view.pictureHover.setExpanded(false)
            check(island.frame == tab, "展开后回到侧边木牌")
            view.pictureHover.setExpanded(true)
            view.onMove?()
            check(view.showingTab && scene.layout.miniature, "画中画放大后贴边松手立即收纳")
            settings.flag(.hideAtEdge).wrappedValue = false
            check(!view.showingTab && island.frame.size == mini.size, "关闭收纳仍然吸附")
            click("pictureInPicture")
            let resized = StudioPosition(frame: restored, visible: area)
                .frame(size: CGSize(width: 480, height: 320), visible: area)
            check(island.frame == resized && island.level == .normal, "普通窗口沿用画中画的展开大小")
            options(context, "工作室大小", widths, selected: "480 pt").performActionForItem(at: 1)
            click("pictureInPicture")
            check(island.frame.minX == area.minX && island.level == .floating && settings.width == 624, "记住小窗位置")
            settings.flag(.hideAtEdge).wrappedValue = true
            settings.flag(.still).wrappedValue = false
            check(view.showingTab && !view.shouldAnimate && !view.animating, "收纳木牌暂停场景动画")
            click("locked")
            check(!view.showingTab && !view.pictureHover.enabled && island.ignoresMouseEvents, "穿透时保留小窗")
            click("locked")
            check(view.showingTab && view.pictureHover.enabled, "解除穿透恢复收纳")
            view.pictureHover.setExpanded(true)
            island.setFrameOrigin(CGPoint(x: area.minX + 8, y: island.frame.minY))
            view.onMove?()
            if let sign = view.transitionTab {
                let target = island.convertToScreen(sign.convert(sign.bounds, to: nil))
                check(target.minX == area.minX && target.size == PicturePlacement.tab
                      && view.pictureZoom != nil && !view.animating, "松手后暂停场景，缩向贴边木牌")
            } else {
                check(false, "贴边收纳缺少过渡木牌")
            }
            click("pictureInPicture")
            check(view.transitionTab == nil && view.pictureZoom == nil, "切换模式时清除未完成的收纳动画")

            // 在屏幕坐标中核对放大的首帧和缩小的末帧，避免窗口回位掩盖动画偏移。
            let frame = island.frame
            let size = PicturePlacement.size
            for x in [frame.minX, frame.maxX - size.width] {
                for y in [frame.minY, frame.maxY - size.height] {
                    let small = CGRect(origin: CGPoint(x: x, y: y), size: size)
                    for expanding in [true, false] {
                        view.animatePicture(from: small, expanding: expanding) {}
                        defer { view.cancelPictureZoom() }
                        guard let layer = view.layer, let parent = view.superview,
                              let zoom = layer.animation(forKey: "pictureZoom") as? CABasicAnimation,
                              let value = (expanding ? zoom.fromValue : zoom.toValue) as? NSValue else {
                            check(false, "缺少画中画缩放动画")
                            return
                        }
                        let probe = CALayer()
                        probe.bounds = layer.bounds
                        probe.anchorPoint = layer.anchorPoint
                        probe.position = layer.position
                        probe.transform = value.caTransform3DValue
                        let actual = island.convertToScreen(parent.convert(probe.frame, to: nil))
                        check(abs(actual.midX - small.midX) < 0.01 && abs(actual.midY - small.midY) < 0.01
                              && abs(actual.width - small.width) < 0.01 && abs(actual.height - small.height) < 0.01,
                              "画中画缩放端点应与小窗重合")
                    }
                }
            }
        }
        verifyPicture()
        click("visible")
        menu.delegate?.menuWillOpen?(menu)
        check(!island.isVisible && !view.animating, "隐藏暂停")
        click("visible")
        check(island.isVisible, "显示")
        view.visibilityChanged(NSWorkspace.screensDidSleepNotification)
        check(!view.animating && !view.displayActive && view.isHidden, "熄屏暂停")
        let previous = scene.snapshot
        var fresh = previous
        fresh.metrics.speeds[.codex] = Rate(936)
        for canvas in view.subviews { canvas.needsDisplay = false }
        view.receive(fresh, at: scene.now)
        check(scene.snapshot == fresh && !view.subviews.contains(where: { $0.needsDisplay }), "熄屏只收数据不绘图")
        view.receive(previous, at: scene.now)
        view.visibilityChanged(NSWorkspace.sessionDidResignActiveNotification)
        view.visibilityChanged(NSWorkspace.screensDidWakeNotification)
        check(!view.animating && !view.displayActive, "用户切换期间保持暂停")
        view.visibilityChanged(NSWorkspace.sessionDidBecomeActiveNotification)
        check(view.displayActive && !view.isHidden && view.animating == view.shouldAnimate, "用户回来后恢复")
        verifyClock()
        func verifyEmployees() {
            let modes = EmployeeMode.allCases.map(\.title)
            let seats = scene.seating.seats
            let rates = scene.snapshot.metrics
            func finish() {
                for _ in 0..<210 where scene.choreography.changingShift { scene.advance(0.1) }
                check(!scene.choreography.changingShift, "完成换班")
                view.repaint()
            }
            options(context, "员工分组", modes, selected: "按会话").performActionForItem(at: 2)
            check(settings.employeeMode == .client && scene.groups.count == 2, "右键按客户端")
            check(scene.options.reduced || scene.choreography.departing.count == 6, "原班员工离场")
            finish()
            check(scene.actors.count == 2 && scene.snapshot.metrics == rates, "客户端员工与原会话用量")
            check(scene.groups["client/Antigravity"]?.label(concealed: true, mode: .client) == "Antigravity",
                  "Antigravity 的客户端桌牌和工位标识使用全称")
            save(island, as: "clients")
            guard let g = scene.groups.first(where: { $0.value.employee.source.platform == .codex }) else {
                check(false, "Codex 分组")
                return
            }
            act(.actor(g.key))
            check(directory.groupID == g.key && directory.rows.count == 5, "查看客户端内全部会话")
            save(roster, as: "client-sessions")
            act(.members(.all))
            check(directory.rows.count == 2, "按客户端查看全体员工")
            save(roster, as: "employees")
            directory.query = "Antigravity"
            check(directory.rows.count == 1 && directory.rows.first?.source.platform == .antigravity, "按全称查找 Antigravity")
            directory.query = ""
            hideRoster()
            options(menu, "员工分组", modes, selected: "按客户端").performActionForItem(at: 1)
            finish()
            check(scene.groups.count == 7 && scene.actors.count == 6, "同一个项目共用员工")
            save(island, as: "projects")
            settings.employeeMode = .session
            finish()
            _ = options(context, "员工分组", modes, selected: "按会话")
            check(scene.seating.seats == seats && scene.actors.count == 6, "还原会话工位")
        }
        verifyEmployees()
        func detailCentered() -> Bool {
            guard let frame = roster?.frame else { return false }
            return abs(frame.midX - island.frame.midX) <= 0.5 && abs(frame.midY - island.frame.midY) <= 0.5
        }
        peer.orderFrontRegardless()
        act(.seat(1))
        check(roster?.isVisible == true && directory.selected == scene.seating.seats[1], "成员详情")
        check(roster?.parent === island && roster?.isMovable == false, "成员详情依附工作室")
        check(detailCentered(), "成员详情在工作室内居中")
        let original = island.frame, popup = roster!.frame
        island.setFrameOrigin(original.offsetBy(dx: -15, dy: 6).origin)
        check(roster?.frame == popup.offsetBy(dx: -15, dy: 6), "成员详情随工作室拖动")
        island.setFrameOrigin(original.origin)
        check(roster?.level == .normal && inFront(roster!, of: peer), "主动打开详情时前移")
        peer.orderFrontRegardless()
        check(inFront(peer, of: roster!), "普通窗口可覆盖详情")
        peer.orderOut(nil)
        click("pinned")
        check(roster?.level == .floating, "打开的详情跟随置顶")
        click("pinned")
        check(roster?.level == .normal, "打开的详情取消置顶")
        click("locked")
        check(roster?.ignoresMouseEvents == true, "详情跟随点击穿透")
        click("locked")
        check(roster?.ignoresMouseEvents == false, "详情解除点击穿透")
        click("visible")
        check(roster?.isVisible == false && roster?.parent == nil, "隐藏工作室时收起详情")
        click("visible")
        act(.seat(1))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            save(self.roster, as: "roster")
            self.act(.members(.waiting))
            check(self.directory.filter == .waiting && self.directory.rows.count == 1, "待确认筛选")
            self.act(.members(.all))
            check(self.directory.selected == nil && !self.directory.includeOffDuty, "成员列表")
            check(detailCentered(), "成员列表在工作室内居中")
            let screen = scene.layout.wall
            scene.hover = .monitor
            self.view.repaint()
            guard let board = self.view.monitorPanel,
                  let output = scene.monitorCard.columns.first(where: { $0.0 == .output })?.1 else {
                check(false, "可查看今日用量")
                return
            }
            let location = CGPoint(x: output.midX, y: output.midY)
            check(scene.target(location) == .today && board.isVisible && scene.target(CGPoint(x: screen.midX, y: screen.midY)) == .monitor,
                  "只有今日输出进入明细")
            self.act(scene.target(location))
            scene.hover = .background
            self.view.repaint()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                let counts = self.directory.snapshot.shownUsage()
                check(self.directory.showingToday && self.roster?.parent === self.island, "今日用量依附工作室")
                check(detailCentered(), "今日用量在工作室内居中")
                check(counts?.output.value == self.directory.snapshot.shownOutput()
                    && counts?.input.value == 270_800 && counts?.total.value == 289_400
                    && counts?.cacheRead.value == 198_400 && counts?.reasoning.value == 7_006,
                    "输入、输出、缓存与推理")
                save(self.roster, as: "today")
                self.hideRoster()
                check(self.roster?.isVisible == false, "关闭详情")
                click("pinned")
                contextClick("settings")
                guard let panel = self.settingsPanel else { check(false, "打开设置"); return }
                check(self.island.level == .floating && panel.level == .normal, "工作室置顶时设置仍是普通窗口")
                peer.setFrame(panel.frame, display: false)
                peer.orderFrontRegardless()
                check(inFront(peer, of: panel), "普通窗口可以覆盖设置")
                click("pinned")
                check(inFront(peer, of: panel), "取消置顶不前移设置")
                let appearances: [NSAppearance.Name] = [.aqua, .darkAqua]
                check(panel.appearance == nil && panel.effectiveAppearance.bestMatch(from: appearances)
                      == NSApp.effectiveAppearance.bestMatch(from: appearances), "设置跟随系统外观")
                check(panel.isVisible && panel.page == .studio && self.selection.plan == ConnectionPlan(), "默认工作室设置")
                click("settings")
                check(self.settingsPanel === panel && inFront(panel, of: peer), "主动打开设置时复用窗口并前移")
                peer.orderOut(nil)
                check(panel.toolbar?.items.count == SettingsPage.allCases.count, "原生设置工具栏标签")
                contextClick("locked")
                check(self.settings.flag(.locked).wrappedValue && self.island.ignoresMouseEvents, "穿透时可访问设置")
                self.settings.flag(.locked).wrappedValue = false
                check(!self.island.ignoresMouseEvents, "从设置解除穿透")
                peer.orderFrontRegardless()
                self.settings.flag(.pinned).wrappedValue = true
                self.menuNeedsUpdate(self.menu)
                check(self.menu.items.first { $0.representedObject as? String == "pinned" }?.state == .on
                      && self.island.level == .floating && panel.level == .normal && inFront(peer, of: panel),
                      "工作室置顶不改变设置的层级和前后顺序")
                peer.orderOut(nil)
                click("pinned")
                check(!self.settings.flag(.pinned).wrappedValue && panel.level == .normal, "菜单同步设置")
                let pages: [(SettingsPage, String)] = [
                    (.studio, "settings"), (.readouts, "readouts"), (.quotas, "quotas"),
                    (.clients, "sources"), (.updates, "updates"), (.models, "models"),
                ]
                @MainActor func visit(_ index: Int) {
                    if index == pages.count {
                        self.selection.plan.models.remove(.claude)
                        let plan = ConnectionPlan.load(self.prefs)
                        check(!plan.models.contains(.claude) && plan.enabled.contains(.deepSeek), "独立保存来源和模型")
                        self.selection.plan = ConnectionPlan()
                        panel.cancelOperation(nil)
                        check(self.settingsPanel == nil && !panel.isVisible, "关闭设置")
                        click("settings")
                        check(self.settingsPanel?.page == .models && self.settingsPanel?.isVisible == true, "重开记住页面")
                        self.settingsPanel?.close()
                        self.view.receive(Snapshot(), at: scene.now)
                        click("menuIcon")
                        check(self.status.button?.image == nil && self.status.button?.title == "0", "空闲时保留菜单入口")
                        self.menuDidClose(self.menu)
                        click("pictureInPicture")
                        self.settings.width = 480
                        let home = self.island.frame
                        self.view.pictureHover.setExpanded(true)
                        check(self.view.pictureZoom != nil && !self.view.showingTab, "从木牌展开动画")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            check(self.view.pictureZoom == nil && self.view.pictureHover.expanded, "展开动画结束")
                            click("list")
                            guard let detail = self.roster, detail.parent === self.island else {
                                check(false, "展开画中画后打开成员浮窗")
                                return
                            }
                            // 小尺寸下详情比工作室高，指针移到超出的部分也要维持展开。
                            let room = self.island.frame
                            let y = detail.frame.maxY > room.maxY + 3 ? detail.frame.maxY - 3 : detail.frame.minY + 3
                            let point = CGPoint(x: detail.frame.midX, y: y)
                            check(room.contains(CGPoint(x: detail.frame.midX, y: detail.frame.midY))
                                  && !room.contains(point), "小窗详情覆盖工作室中心且有可操作的外沿")
                            let outside = CGPoint(x: self.island.frame.minX - 2000, y: self.island.frame.minY - 2000)
                            self.view.checkPicturePointer(at: outside)
                            self.view.checkPicturePointer(at: point)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) {
                                check(self.view.pictureHover.expanded && detail.isVisible, "移入成员浮窗取消缩回")
                                self.view.checkPicturePointer(at: outside)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) {
                                    check(self.island.frame == home && self.view.showingTab && !self.view.animating,
                                          "缩回原位并暂停绘制")
                                    check(!detail.isVisible && detail.parent == nil, "收起后不留独立详情窗口")
                                    print("OK · 窗口、画中画、角色、大小与图钉快捷菜单、系统外观、六页设置、额度、今日用量、独立开关、成员详情、接入、偏好保存")
                                    NSApp.terminate(nil)
                                }
                            }
                        }
                        return
                    }
                    let (page, name) = pages[index]
                    if panel.page != page {
                        guard let item = panel.toolbar?.items.first(where: { $0.label == page.title }),
                              let action = item.action else {
                            check(false, "缺少工具栏操作 " + name)
                            return
                        }
                        check(NSApp.sendAction(action, to: item.target, from: item), "点击工具栏 " + name)
                    }
                    if page == .quotas {
                        self.settings.mode = .custom
                        check(self.settings.choices.count == 4 && scene.visibleLimits.count == 1, "额度页保留选择")
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        check(panel.page == page && panel.title == StudioBrand.name + " · " + page.title, "工具栏导航 " + name)
                        save(panel, as: name)
                        if page == .studio {
                            let light = self.settings.daylight
                            let original = scene.lighting
                            check(light.mode == .fixed && scene.solarDay == nil, "默认日照不请求定位")
                            light.select(.automatic)
                            check(light.schedule == nil && light.status.contains("固定时间") && scene.lighting == original,
                                  "无定位服务时保持固定光线")
                            save(panel, as: "daylight-unavailable")
                            light.select(.city)
                            check(light.city == nil && scene.solarDay == nil, "未选城市时沿用固定光线")
                            if let example = SunCity.named("北京") { light.selectCity(example) }
                            check(scene.solarDay != nil && light.status.contains("日出") && light.status.contains("日落"),
                                  "手选城市立即更新场景")
                            save(panel, as: "daylight-city")
                            let seats = scene.seating.seats
                            self.settings.language = .english
                            self.menuNeedsUpdate(self.menu)
                            check(panel.title == "Pier 06 · Studio" && panel.toolbar?.items.first?.label == "Studio"
                                  && self.menu.items.contains { $0.title == "Settings…" }
                                  && light.status.contains("Beijing") && light.status.contains("Sunrise"),
                                  "打开设置时切换语言，菜单、工具栏与日照同步更新")
                            self.settings.language = .simplified
                            check(light.status.contains("北京") && scene.seating.seats == seats,
                                  "切回中文不改变城市和工位")
                            light.select(.fixed)
                            check(scene.solarDay == nil && scene.lighting == original, "恢复原有固定时段")
                        }
                        if page == .clients { self.selection.plan.enabled.insert(.deepSeek) }
                        if page == .readouts {
                            self.settings.flag(.showAverage).wrappedValue = false
                            check(!scene.monitorCard.columns.contains { $0.0 == .average }, "单独隐藏今日平均")
                            self.settings.flag(.showAverage).wrappedValue = true
                        }
                        visit(index + 1)
                    }
                }
                visit(0)
            }
        }
    }
}
