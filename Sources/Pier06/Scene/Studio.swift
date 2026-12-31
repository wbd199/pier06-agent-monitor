import AppKit
import Pier06Core

/// 单一场景模型。桌牌跟工位走，人物跟动作走，码头木牌和详情读取同一份快照。
final class Studio {
    let daylight: Artwork
    let windowSea = WindowSea()
    private(set) var lighting: StudioLighting
    var solarDay: SolarDay? {
        didSet { if solarDay != oldValue { setTime(now) } }
    }
    private var litScene: Artwork?
    private var deskImages = DeskImages()
    private var windowWaves = WaterStrip()
    private var pierWaves = WaterStrip()

    func releaseDrawingCaches() {
        deskImages = DeskImages()
        daylight.cats.clear()
        windowWaves = WaterStrip()
        pierWaves = WaterStrip()
        daylight.pierWater.clearCache()
        litScene = nil
    }
    var art: Artwork {
        if lighting == .day { return daylight }
        if let litScene { return litScene }
        let rendered = Artwork(daylight: daylight, lighting: lighting)
        litScene = rendered
        return rendered
    }
    let choreography = Choreography()
    private(set) var seating: Seating
    private(set) var groups = [String: EmployeeGroup]()
    private var seatHistory: [EmployeeMode: [String]]
    private(set) var snapshot = Snapshot()
    private(set) var options = DisplayOptions()
    private(set) var actors: [Actor] = []
    private(set) var byID: [String: Actor] = [:]
    private(set) var focus: QuotaFocus?
    private(set) var visibleLimits: [Limit] = []
    private(set) var now = Date()
    var wallClock: WallClock { WallClock(now, reduced: options.reduced, lighting: lighting) }
    private(set) var layout: Dashboard
    private(set) var resetCard: ResetCard
    private(set) var monitorCard: MonitorCard
    private(set) var monitorPage = 0
    private var snapshotDay = Date.distantPast
    private var boardSpace: CGRect?
    var previewBounds: CGRect {
        var rect = CGRect(origin: .zero, size: layout.size)
        if showsResets { rect = rect.union(resetCard.frame) }
        if showsMonitor { rect = rect.union(monitorCard.frame) }
        return rect.integral
    }

    func placeBoards(in space: CGRect?) {
        guard boardSpace != space else { return }
        boardSpace = space
        arrangeBoards()
    }

    func arrangeBoards() {
        guard !layout.miniature else { return }
        let space = boardSpace
        resetCard = ResetCard(layout: layout, limits: visibleLimits, available: space)
        func panel(right: CGFloat? = nil, above: Bool? = nil) -> MonitorCard {
            MonitorCard(layout: layout, options: options, count: snapshot.metrics.platforms.count,
                        available: space, rightEdge: right, above: above)
        }
        monitorCard = panel()
        if showsResets && showsMonitor && monitorCard.frame.inset(-4).intersects(resetCard.frame) {
            // 默认向左让出挂钟位置。贴左边时再向右移木牌，窄屏改为向另一侧展开。
            monitorCard = panel(right: resetCard.frame.minX - 8)
            if let space, monitorCard.frame.inset(-4).intersects(resetCard.frame) {
                let start = monitorCard.frame.maxX + 8
                if space.maxX - start >= resetCard.frame.width + 2 {
                    resetCard = ResetCard(layout: layout, limits: visibleLimits, available:
                        CGRect(start, space.minY, space.maxX - start, space.height))
                } else {
                    let alternate = panel(above: !resetCard.above)
                    if space.contains(alternate.frame) {
                        monitorCard = alternate
                    } else if options.monitorPinned {
                        // 竖屏贴顶时，把已固定的浮窗排在外侧，鼠标仍能直达新浮窗。
                        monitorCard = MonitorCard(layout: layout, options: options, count: snapshot.metrics.platforms.count,
                                                  available: space, after: resetCard.frame.inset(-6))
                    } else {
                        resetCard = ResetCard(layout: layout, limits: visibleLimits, available: space, after: monitorCard.frame.inset(-6))
                    }
                }
            }
        }
        monitorPage = showsMonitor ? monitorCard.page(monitorPage) : 0
    }

    var showsResets: Bool { !layout.miniature && (options.resetPinned || hover.onClock) }
    var showsMonitor: Bool { !layout.miniature && (options.monitorPinned || hover.onMonitor) }
    func toggleResetPin() { options.resetPinned.toggle(); arrangeBoards() }
    func toggleMonitorPin() { options.monitorPinned.toggle(); arrangeBoards() }
    func turnMonitorPage(_ step: Int) {
        let count = monitorCard.pages
        monitorPage = (monitorPage + step + count) % count
    }
    private var width: CGFloat = 624
    private var maxSize = CGSize(width: 5000, height: 5000)
    var pointer: CGPoint?
    var hover = Target.background {
        didSet {
            let hadClock = options.resetPinned || oldValue.onClock
            let hadScreen = options.monitorPinned || oldValue.onMonitor
            if hadClock != showsResets || hadScreen != showsMonitor { arrangeBoards() }
        }
    }

    init(art: Artwork, seating: Seating = Seating(), focus: QuotaFocus? = nil,
         seatHistory: [EmployeeMode: [String]] = [:]) {
        daylight = art
        self.seatHistory = seatHistory
        lighting = StudioLighting(at: now)
        self.seating = seating
        self.focus = focus
        layout = Dashboard(width: 624, maxSize: maxSize, failure: false)
        resetCard = ResetCard(layout: layout, limits: [])
        monitorCard = MonitorCard(layout: layout, options: options, count: 0)
        arrange()
    }
    func configure(options: DisplayOptions, width: CGFloat, maxSize: CGSize) {
        let previous = self.options
        self.options = options
        self.width = width
        self.maxSize = maxSize
        choreography.reduced = options.reduced
        if previous.characterStyle != options.characterStyle {
            deskImages = DeskImages()
            if options.characterStyle != .cats { daylight.cats.clear() }
        }
        if previous.employeeMode != options.employeeMode {
            if !seating.cast.isEmpty { seatHistory[previous.employeeMode] = seating.savedSeats }
            seating = Seating(remembered: seating.wardrobe.remembered,
                              savedSeats: seatHistory[options.employeeMode] ?? [])
            assignSeats()
            choreography.changeShift(from: actors, to: seating)
            cast()
        } else if previous.reduced != options.reduced {
            choreography.plan(seating)
            cast()
        } else if previous.characterStyle != options.characterStyle {
            cast()
        }
        arrange()
        if let point = pointer { hover = target(point) }
    }
    private func setTime(_ date: Date) {
        now = date
        let next = StudioLighting(at: date, solar: solarDay)
        if next != lighting {
            lighting = next
            deskImages = DeskImages()
            litScene = nil
        }
    }
    func update(_ snapshot: Snapshot, at date: Date = Date()) {
        setTime(date)
        let needsPlan = self.snapshot.agents != snapshot.agents || needsDeparture(at: date)
        if snapshot.running == 0 && self.snapshot.running > 1 {
            let working = Set(self.snapshot.agents.filter { $0.phase == .busy }.map(\.id))
            let finished = snapshot.agents.filter { working.contains($0.id) && !$0.uncertain }
            if let last = finished.max(by: { ($0.ended ?? $0.updated) < ($1.ended ?? $1.updated) }) {
                focus = QuotaFocus(agent: last)
            }
        }
        if self.snapshot.metrics.platforms != snapshot.metrics.platforms { monitorPage = 0 }
        self.snapshot = snapshot
        snapshotDay = snapshot.metrics.dayStart ?? Calendar.current.startOfDay(for: date)
        focus = QuotaFocus.next(snapshot, previous: focus)
        if needsPlan {
            assignSeats()
            choreography.plan(seating)
            cast()
        }
        arrange()
        if let point = pointer { hover = target(point) }
    }
    private func assignSeats() {
        groups = EmployeeGroup.make(snapshot, mode: options.employeeMode)
        let members = options.employeeMode == .session ? snapshot.agents : groups.values.map(\.employee)
        seating.update(members: members, now: now)
    }
    private func arrange() {
        visibleLimits = QuotaFocus.visible(
            snapshot.metrics.limits, mode: options.mode, focus: focus, custom: options.custom)
            .filter { snapshot.metrics.platforms.contains($0.platform) }
        layout = Dashboard(width: width, maxSize: maxSize, failure: snapshot.count(.failure) > 0)
        arrangeBoards()
    }
    private func needsDeparture(at date: Date) -> Bool {
        seating.departures.values.contains { $0 <= date }
            || seating.cast.contains {
                $0.isChild && $0.phase == .failed && date.timeIntervalSince($0.updated) >= 10
            }
    }
    @discardableResult
    func advanceClock(_ date: Date) -> Bool {
        let previous = now
        let wasDawn = lighting.dawn
        setTime(date)
        if needsDeparture(at: date) {
            assignSeats()
            choreography.plan(seating)
            cast()
            return true
        }
        // 没收到新快照时也要在跨日、重置或沿用值到期的一刻刷新读数。
        // 本地时钟直接从清晨跳到相同亮度的傍晚时，木牌上的太阳也要换边。
        if showsResets && lighting.dawn != wasDawn { return true }
        return !Calendar.current.isDate(date, inSameDayAs: previous)
            || (showsResets && visibleLimits.contains { $0.valid(at: previous) != $0.valid(at: date) })
    }
    // 走动和短动作需要更密的帧。所有动作仍按实际经过的时间推进。
    var fastMotion: Bool {
        choreography.changingShift || actors.contains { actor in
            actor.movement.isWalking || actor.activeGesture != nil
                || (actor.agent.phase == .done && actor.clock - actor.movement.phaseBegan < 4)
        }
    }

    /// 返回本帧是否还需要刷新读数层，包括静止指针下移动的员工浮框。
    @discardableResult
    func advance(_ delta: Double) -> Bool {
        let arriving = choreography.arrivingCount
        let previous = hoveredActor
        choreography.advance(by: delta, seating: seating)
        cast()
        let tagsChanged = arriving != choreography.arrivingCount
        guard let pointer else { return tagsChanged }
        let next = target(pointer)
        if next != hover {
            hover = next
            return true
        }
        guard let previous, let current = hoveredActor else { return tagsChanged }
        // 桌牌浮框固定在工位上方。只有人物浮框需要逐步跟随员工。
        return tagsChanged || previous.movement.isWalking != current.movement.isWalking
            || (hover == .actor(current.id) && previous.frame != current.frame)
    }
    private func cast() {
        if !choreography.departing.isEmpty {
            actors = choreography.departing.sorted { ($0.spot.y, $0.id) < ($1.spot.y, $1.id) }
            for i in actors.indices { actors[i].style = options.characterStyle }
            byID = [:]
            return
        }
        actors = seating.cast.compactMap { a -> Actor? in
            guard let m = choreography.visitors[a.id] else { return nil }
            return Actor(
                agent: a, movement: m, outfit: seating.wardrobe.outfits[a.id] ?? 0, clock: choreography.seconds,
                still: options.reduced, role: a.role, style: options.characterStyle)
        }.sorted { ($0.spot.y, $0.id) < ($1.spot.y, $1.id) }
        byID = Dictionary(uniqueKeysWithValues: actors.map { ($0.id, $0) })
    }

    func target(_ p: CGPoint) -> Target {
        // 叠放时，真正的屏面和按钮优先于另一块浮窗的悬停通道。
        if layout.wall.contains(p) { return .monitor }
        if resetCard.clock.contains(p) { return .clock }
        if showsMonitor && monitorCard.frame.contains(p) { return monitorCard.hit(p, visible: true) ?? .monitorCard }
        if let target = resetCard.hit(p, visible: showsResets) { return target }
        if let target = monitorCard.hit(p, visible: showsMonitor) { return target }
        for (filter, box) in layout.status where box.contains(p) { return .members(filter) }
        guard choreography.departing.isEmpty else { return .background }
        let point = layout.location(p)
        for (i, id) in seating.seats.enumerated() {
            if let id, !choreography.isArriving(id), byID[id] != nil,
               Stage.aprons[i].insetBy(dx: -16, dy: -6).contains(point) {
                if let actor = actors.last(where: {
                    $0.desk == nil && $0.spot.y > Stage.aprons[i].minY && $0.frame.contains(point)
                        && !choreography.passingDoor($0)
                }) { return .actor(actor.id) }
                return .seat(i)
            }
        }
        for actor in actors.reversed() {
            if choreography.passingDoor(actor) { continue }
            if actor.frame.inset(-5).contains(point) || markerBox(actor).contains(point) { return .actor(actor.id) }
        }
        for (i, seat) in Stage.desks.enumerated() where seating.seats[i] != nil {
            if CGRect(seat.x - 72, seat.y - 19, 146, 49).contains(point) { return .seat(i) }
        }
        return .background
    }
    func drawAll() {
        paint(art.background, in: layout.room)
        wallClock.draw(in: layout.convert(WallClock.bounds))
        drawTags()
        drawActors()
        drawLabels()
    }
    func drawActors(compositeWater: Bool = false) {
        scope { ctx in
            ctx.translateBy(x: layout.room.minX, y: layout.room.minY)
            ctx.scaleBy(x: layout.scale, y: layout.scale)
            ctx.clip(to: Stage.bounds)
            if !options.reduced { ambience(compositeWater: compositeWater) }
            let cache = compositeWater ? deskImages : nil
            let rearEdge = Stage.desks[0].y + 14
            let frontEdge = Stage.desks[3].y + 16
            let moving = actors.filter { $0.desk == nil }
            for actor in moving { actor.drawEquipment() }
            for actor in moving where actor.spot.y <= rearEdge { actor.draw(art) }
            if moving.contains(where: { $0.frame.intersects(art.meetingTop.rect) && $0.spot.y <= rearEdge }) {
                art.meetingTop.draw()
            }
            restoreFurniture(0...2, walkers: moving, upper: 0, lower: rearEdge)
            for actor in actors where (actor.desk ?? 9) < 3 { actor.draw(art, using: cache) }
            for actor in moving where actor.spot.y > rearEdge && actor.spot.y <= frontEdge {
                if choreography.passingDoor(actor) {
                    // 在右侧通道内渐隐，避免角色被透明窗口的边缘切断。
                    let fraction = (1470 - actor.spot.x) / 150
                    guard fraction > 0 else { continue }
                    scope { layer in
                        layer.setAlpha(fraction * fraction * (3 - 2 * fraction))
                        layer.beginTransparencyLayer(in: actor.frame.inset(-20), auxiliaryInfo: nil)
                        actor.draw(art)
                        layer.endTransparencyLayer()
                    }
                } else {
                    actor.draw(art)
                }
            }
            restoreFurniture(3...5, walkers: moving, upper: rearEdge, lower: frontEdge)
            for actor in actors where (actor.desk ?? -1) >= 3 { actor.draw(art, using: cache) }
            for actor in moving where actor.spot.y > frontEdge && actor.spot.y <= 830 { actor.draw(art) }
            for layer in art.deckFront {
                if moving.contains(where: { $0.spot.y <= 830 && $0.frame.intersects(layer.rect) }) {
                    layer.draw()
                }
            }
            for actor in moving where actor.spot.y > 830 { actor.draw(art) }
            if choreography.departing.isEmpty {
                for actor in actors where !choreography.passingDoor(actor) { drawMarker(actor) }
            }
        }
    }

    private func restoreFurniture(_ row: ClosedRange<Int>, walkers: [Actor], upper: CGFloat, lower: CGFloat) {
        for index in row {
            let layer = art.foreground[index]
            guard walkers.contains(where: {
                $0.spot.y > upper && $0.spot.y <= lower && $0.frame.intersects(layer.rect)
            }) else { continue }
            if choreography.changingShift && walkers.contains(where: {
                $0.movement.shiftSeat == index && abs($0.spot.y - Stage.desks[index].y) < 36
            }) {
                // 起身和坐下时，椅背在人物身后，桌面和电脑仍遮住身体下部。
                scope { ctx in
                    let top = Stage.desks[index].y - 17
                    ctx.clip(to: CGRect(layer.rect.minX, top, layer.rect.width, layer.rect.maxY - top))
                    layer.draw()
                }
                art.screens[index].draw()
            } else {
                // 从桌后经过只需恢复桌面与椅背，避免空白木围板盖住已经绘好的字。
                scope { ctx in
                    let r = layer.rect
                    ctx.clip(to: CGRect(r.minX, r.minY, r.width, Stage.aprons[index].minY - r.minY))
                    layer.draw()
                }
            }
        }
    }
    func drawLabels() {
        drawMonitor()
        drawDock()
        if showsResets { drawResetCard() }
        if showsMonitor { drawMonitorCard() }
        // 读数层位于动画层之上，悬浮框最后绘制以覆盖墙屏和两排桌牌。
        drawTooltip()
    }

    // 置顶期间不会每分钟重建额度牌，绘制时直接取场景当前光线。
    func drawResetCard() {
        resetCard.draw(now: now, lighting: lighting, pinned: options.resetPinned, hover: hover)
    }

    func drawMonitorCard() {
        monitorCard.draw(snapshot, at: now, dayStart: snapshotDay, page: monitorPage, lighting: lighting,
                         pinned: options.monitorPinned, hover: hover)
    }

    private func markerBox(_ actor: Actor) -> CGRect {
        let frame = actor.frame
        if let seat = actor.desk, seat >= 3 {
            // 前排头顶正好是后排桌牌，提示移到耳侧的过道位置。
            let anchor = Stage.desks[seat]
            return CGRect(anchor.x + 57, anchor.y - 87, 44, 44)
        }
        let offset: CGFloat = actor.desk == nil ? 0.32 : 0.29
        return CGRect(frame.midX + frame.width * offset - 22, frame.minY - 17, 44, 44)
    }
    private func drawMarker(_ actor: Actor) {
        let state = groups[actor.id]?.alert ?? actor.agent.phase
        if state == .waiting || state == .failed || state == .unknown || state == .done {
            var box = markerBox(actor)
            if !options.reduced { box.origin.y += CGFloat(sin(choreography.seconds * 3)) * 1.6 }
            ellipse(box.offsetBy(dx: 1, dy: 4), edge, 0.28)
            ellipse(box, edge)
            ellipse(box.inset(3), state.tint)
            let symbol = state == .waiting ? "?" : (state == .failed ? "!" : (state == .unknown ? "…" : "✓"))
            text(
                symbol, x: box.midX, y: box.midY, width: 43, size: state == .unknown ? 26 : 34, weight: .heavy,
                ink: deep)
            if state == .done && !options.reduced {
                let t = choreography.seconds - actor.movement.phaseBegan
                if t < 4 {
                    for i in 0..<5 {
                        let f = (Double(i) / 5 + t * 0.8).truncatingRemainder(dividingBy: 1)
                        let x = actor.frame.midX + (CGFloat(i) - 2) * 31
                        spark(x: x, y: actor.frame.minY + 43 - 51 * f, r: 8, ink: 0xffeda1, alpha: 1 - f)
                    }
                }
            }
        } else if actor.sleeping && !options.reduced && actor.tick % 146 < 40 {
            let f = CGFloat(actor.tick % 146) / 40
            let x = actor.frame.midX + 47 + f * 17
            let y = actor.frame.minY + 26 - f * 30
            text("z", x: x + 1, y: y + 1, size: 18 + f * 5, weight: .black, ink: edge)
            text("z", x: x, y: y, size: 18 + f * 5, weight: .black, ink: foam)
        } else if actor.desk == nil && state == .busy && !actor.movement.isWalking {
            let r = actor.frame
            ellipse(CGRect(r.midX - 9, r.maxY - 13, 18, 18), deep, 0.95)
            ellipse(CGRect(r.midX - 6, r.maxY - 10, 12, 12), actor.agent.isChild ? 0xa0d9ff : jade)
        }
    }

    var hoveredActor: Actor? {
        switch hover {
        case .actor(let id): return byID[id]
        case .seat(let index): return seating.seats[index].flatMap { byID[$0] }
        default: return nil
        }
    }

    func drawTooltip() { tooltip?.draw() }

    struct Tooltip: Equatable {
        let box: CGRect
        let content: String
        let lighting: StudioLighting

        func draw() {
            let wood = ResetCardLighting(light: lighting)
            rounded(box.offsetBy(dx: 0, dy: 2), 6, 0x38190e, 0.34)
            rounded(box, 6, lighting.tint(0x542815, 0x482036, 0x100e25))
            rounded(box.inset(1), 5, lighting.tint(0xffde99, 0xffbc6c, 0xcd8748))
            rounded(box.inset(2), 4, wood.paper)
            for x in [box.minX + 6, box.maxX - 6] {
                ellipse(CGRect(x - 1.5, box.midY - 1.5, 3, 3), wood.period)
            }
            text(content, x: box.midX, y: box.midY, width: box.width - 18, size: 12, ink: wood.ink)
        }
    }

    var tooltip: Tooltip? {
        guard let actor = hoveredActor else { return nil }
        let a = actor.agent
        let content: String
        if let group = groups[a.id] {
            let name = group.label(concealed: options.concealed, mode: options.employeeMode)
            let speed = Display.speed(group.rate(in: snapshot, mode: options.employeeMode))
            var parts = [name, L("count.sessions", String(group.sessions.count)), L("count.running", String(group.running))]
            if group.waiting > 0 { parts.append(L("count.waiting", String(group.waiting))) }
            if group.failures > 0 { parts.append(L("count.errors", String(group.failures))) }
            content = (parts + [speed + " tok/s"]).joined(separator: " · ")
        } else {
            var parts = [a.source.platform.localizedName]
            if !options.concealed, !a.project.isEmpty { parts.append(a.project) }
            let identity = (parts + [a.shortID]).joined(separator: " · ")
            content = identity + "   " + actor.subtitle
        }
        let w = min(widthOf(content, size: 12) + 22, layout.room.width * 0.78)
        var origin = layout.convert(actor.frame)
        if case .seat(let i) = hover {
            let anchor = Stage.desks[i]
            origin = layout.convert(CGRect(anchor.x - 78, anchor.y - 145, 156, 154))
        }
        let x = max(layout.room.minX + 4, min(origin.midX - w / 2, layout.room.maxX - w - 4))
        let box = CGRect(x, max(layout.room.minY + 3, origin.minY - 29), w, 24)
        return Tooltip(box: box, content: content, lighting: lighting)
    }

    private func ambience(compositeWater: Bool) {
        let t = choreography.seconds
        if compositeWater {
            windowWaves.paintFrame(windowSea.bounds, at: t, lighting: lighting, miniature: layout.miniature) {
                windowSea.draw(at: t, lighting: lighting)
            }
            pierWaves.paintFrame(PierWater.bounds, at: t, lighting: lighting, miniature: layout.miniature) {
                art.pierWater.draw(at: t, lighting: lighting, composite: true)
            }
        } else {
            windowSea.draw(at: t, lighting: lighting)
            art.pierWater.draw(at: t, lighting: lighting)
        }
        for i in 0..<7 {
            let x = CGFloat(1072 + (i % 2) * 65)
            let y = CGFloat(157 + i * 15)
            if sin(t * 4.2 + Double(i) * 1.7) > 0.25 {
                rounded(CGRect(x, y, 5, 3), 1, i % 3 == 0 ? amber : jade, 0.94)
            }
        }
    }
}
