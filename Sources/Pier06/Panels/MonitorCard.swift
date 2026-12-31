import AppKit
import Pier06Core

extension Display {
    /// 与今日用量使用相同的本地日界线。空闲时间也在分母里，夏令时按实际秒数计算。
    static func dailyAverage(output: Int?, elapsed: TimeInterval) -> String {
        guard let output, output >= 0, elapsed.isFinite, elapsed > 0 else { return "--" }
        if output == 0 { return "0" }
        let value = Double(output) / max(1, elapsed)
        let locale = Localization.current.locale
        if value < 0.01 { return "<" + String(format: "%.2f", locale: locale, 0.01) }
        if value >= 1000 { return speed(Rate(value)) }
        return String(format: value >= 10 ? "%.1f" : "%.2f", locale: locale, value)
    }
}

/// 左上角墙屏的扩展屏幕。位置与手势都按工作室坐标计算，浮窗不占常驻空间。
struct MonitorCard {
    enum Column: CaseIterable {
        case live, average, output

        var title: String {
            switch self {
            case .live: return L("wall.live")
            case .average: return L("wall.average")
            case .output: return L("wall.output")
            }
        }
    }

    let screen: CGRect
    let box: CGRect
    let frame: CGRect
    let above: Bool
    let pin: CGRect
    let previous: CGRect
    let next: CGRect
    let columns: [(Column, CGRect)]
    let capacity: Int
    let pages: Int
    private static let row: CGFloat = 29
    private static let header: CGFloat = 72
    private static let footer: CGFloat = 14
    private static let pager: CGFloat = 27
    private static let padding: CGFloat = 12

    init(layout: Dashboard, options: DisplayOptions, count: Int, available: CGRect? = nil,
         rightEdge: CGFloat? = nil, above preferred: Bool? = nil, after other: CGRect? = nil) {
        let wall = layout.wall
        screen = wall
        let fields = Column.allCases.filter { column in
            switch column {
            case .live: return options.showSources
            case .average: return options.showAverage
            case .output: return options.showToday
            }
        }
        let width: CGFloat = [286, 256, 314, 390][fields.count]
        let upper = other?.minY ?? wall.minY
        let lower = other?.maxY ?? wall.maxY
        let top = available.map { upper - $0.minY } ?? .infinity
        let bottom = available.map { $0.maxY - lower } ?? .infinity
        let fixed = Self.header + Self.footer
        let rows = min(6, max(1, count))
        let heightNeeded = fixed + CGFloat(rows) * Self.row + Self.padding + (count > rows ? Self.pager : 0)
        above = preferred ?? (top >= heightNeeded || top >= bottom)
        let room = above ? top : bottom
        let paged = count > rows || room < heightNeeded
        let space = room - Self.padding - fixed - (paged ? Self.pager : 0)
        capacity = space.isFinite ? min(6, max(1, Int(space / Self.row))) : 6
        pages = max(1, (count + capacity - 1) / capacity)
        let height = fixed + CGFloat(min(rows, capacity)) * Self.row + (pages > 1 ? Self.pager : 0)
        let left = available?.minX ?? -.infinity
        let right = min(available?.maxX ?? .infinity, rightEdge ?? .infinity)
        let x = max(left + 4, min((wall.midX - width / 2).rounded(), right - width - 4))
        let y = above ? floor(upper - height - 7) : ceil(lower + 7)
        box = CGRect(x, y, width, height)
        frame = CGRect(x - 4, y - (above ? 3 : 8), width + 8, height + 11).integral
        pin = CGRect(x + 19, y + 14, Localization.current.needsMoreSpace ? 88 : 74, 24)
        previous = CGRect(box.maxX - 110, box.maxY - 36, 28, 23)
        next = CGRect(box.maxX - 44, box.maxY - 36, 28, 23)
        let span = (width - 15 - 114) / CGFloat(max(1, fields.count))
        let columnHeight = height - 26 - (pages > 1 ? Self.pager : 0)
        columns = fields.enumerated().map { index, field in
            let start = x + 114 + CGFloat(index) * span
            return (field, CGRect(start, y + 13, span, columnHeight))
        }
    }

    func page(_ index: Int) -> Int { min(max(0, index), pages - 1) }

    func hit(_ point: CGPoint, visible: Bool) -> Target? {
        if screen.contains(point) { return .monitor }
        guard visible else { return nil }
        if frame.contains(point) {
            if pin.contains(point) { return .monitorPin }
            if pages > 1 {
                if previous.contains(point) { return .previousPage }
                if next.contains(point) { return .nextPage }
            }
            if columns.contains(where: { $0.0 == .output && $0.1.contains(point) }) { return .today }
            return .monitorCard
        }
        // 鼠标斜移到图钉或最外一列时，在屏幕和浮窗之间保持一条连续通道。
        let near = above ? box.maxY : box.minY
        let progress = (point.y - screen.midY) / (near - screen.midY)
        guard (0...1).contains(progress) else { return nil }
        let left = screen.minX + (frame.minX - screen.minX) * progress
        let right = screen.maxX + (frame.maxX - screen.maxX) * progress
        return (left...right).contains(point.x) ? .monitorCard : nil
    }

    func draw(_ snapshot: Snapshot, at date: Date, dayStart: Date, page index: Int, lighting: StudioLighting,
              pinned: Bool, hover: Target) {
        let now = Calendar.current.startOfDay(for: date)
        let elapsed = date.timeIntervalSince(now)
        let current = now == dayStart
        let metrics = snapshot.metrics
        let page = page(index)
        let clients = metrics.platforms.dropFirst(page * capacity).prefix(capacity)
        let x = box.minX, y = box.minY
        let mint = WallDisplay.mint
        let muted: Ink = 0xc2d4ce
        let totalRate = snapshot.shownRate()?.value ?? 0
        drawCase(lighting)
        drawBoardPin(pin, pinned: pinned, hot: hover == .monitorPin)
        let totalY = y + 51
        WallDisplay.bolt(x: x + 23, y: totalY, width: 11, ink: amber)
        let title = columns.isEmpty ? L("page.clients") : L("wall.total")
        text(title, x: x + 40, y: totalY, size: 13, weight: .bold, alignment: .left)
        if columns.isEmpty {
            text(L("wall.state"), x: box.maxX - 25, y: totalY, size: 12, ink: muted, alignment: .right)
        }
        for (kind, column) in columns {
            let output = kind == .output
            if output && hover == .today { rounded(column, 6, amber, 0.1) }
            let unit = output ? " tok ›" : " tok/s"
            let label = kind.title + unit
            let size = 11 * min(1, (column.width - 4) / max(1, widthOf(label, size: 11)))
            text(label, x: column.midX, y: pin.midY, width: column.width, size: size,
                 ink: output ? amber : muted)
        }
        drawValues(nil, at: totalY)
        let rule = CGRect(x + 20, y + Self.header - 3, box.width - 40, 1)
        rounded(rule, 0, 0x091e27)
        rounded(rule.offsetBy(dx: 0, dy: 1), 0, mint, 0.23)
        if clients.isEmpty {
            text(L("wall.empty"), x: box.midX, y: y + Self.header + Self.row / 2, size: 12, ink: muted)
        }
        for (i, platform) in clients.enumerated() {
            let mid = y + Self.header + (CGFloat(i) + 0.5) * Self.row
            let state = snapshot.feeds.status(for: platform) ?? .missing
            let name = platform.localizedName
            let width = (columns.first?.1.minX ?? box.maxX - 90) - x - 39
            let meter = columns.contains { $0.0 == .live }
            brand(platform, in: CGRect(x + 20, mid - 7, 14, 14))
            text(name, x: x + 40, y: mid - (meter ? 2.5 : 0), width: width,
                 size: min(12, 12 * width / max(1, widthOf(name, size: 12))),
                 ink: state.readable ? foam : muted, alignment: .left)
            if meter {
                let live = snapshot.shownRate(platform)?.value ?? 0
                let share = totalRate > 0 ? live / totalRate : 0
                // 灯条表示该客户端在全体实时输出中的占比，空闲时全部熄灭。
                for step in 0..<12 {
                    let lit = CGFloat(step) < (share * 12).rounded()
                    rounded(CGRect(x + 40 + CGFloat(step) * 5.5, mid + 6, 4.5, 2.5), 0.5,
                            lit ? platform.ink : 0x395258)
                }
            }
            if columns.isEmpty {
                text(state.localizedTitle, x: box.maxX - 25, y: mid, size: 11.5,
                     ink: state.readable ? mint : amber, alignment: .right)
            }
            drawValues(platform, at: mid)
        }
        if pages > 1 {
            text(L("count.clients", String(metrics.platforms.count)), x: x + 21, y: next.midY, size: 11, ink: mist, alignment: .left)
            for (rect, selected, symbol) in [(previous, Target.previousPage, "‹"), (next, .nextPage, "›")] {
                rounded(rect.inset(2), 5, hover == selected ? 0x36726f : 0x275056)
                text(symbol, x: rect.midX, y: rect.midY - 1, size: 17, weight: .bold, ink: mint)
            }
            text("\(page + 1)/\(pages)", x: (previous.midX + next.midX) / 2, y: next.midY, size: 11, digits: true)
        }

        func drawValues(_ platform: Platform?, at mid: CGFloat) {
            let isTotal = platform == nil
            let usage = current ? snapshot.shownUsage(platform) : nil
            let output = usage?.output.value
            let incomplete = usage?.output.partial == true
                || (platform.map { metrics.incomplete.contains($0) } ?? !metrics.incomplete.isEmpty)
            let pending = platform.map { metrics.pending.contains($0) } ?? !metrics.pending.isEmpty
            for (kind, column) in columns {
                let value: String
                let ink: Ink
                switch kind {
                case .live:
                    value = Display.speed(snapshot.shownRate(platform))
                    ink = mint
                case .average:
                    value = Display.dailyAverage(output: output, elapsed: elapsed)
                    ink = 0x9bdafb
                case .output:
                    value = Display.number(output)
                    ink = amber
                }
                let marker = kind != .live && incomplete && output != nil ? "*" : ""
                let shown = pending && kind != .live ? L("wall.pending") : value + marker
                if isTotal && shown.count <= 6 && shown.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," || $0.isWhitespace }) {
                    WallDisplay.number(shown, center: CGPoint(x: column.midX, y: mid), step: 2, ink: ink)
                    continue
                }
                let weight: NSFont.Weight = isTotal ? .bold : .semibold
                let size: CGFloat = isTotal ? 16 : 13
                let width = column.width - 6
                let measured = widthOf(shown, size: size, weight: weight, digits: true)
                let fitted = max(9, min(size, size * width / max(measured, 1)))
                let compact = kind == .output && widthOf(shown, size: fitted, weight: weight, digits: true) > width
                text(compact ? Display.compact(output) + marker : shown, x: column.midX, y: mid, width: width + 1,
                     size: compact ? size : fitted, weight: weight, ink: value == "--" ? muted : ink,
                     alignment: .center, digits: true)
            }
        }
    }

    /// 按墙上那台显示器的外壳画，光线只影响金属、玻璃和接头，读数始终清晰。
    private func drawCase(_ light: StudioLighting) {
        let frame = light.tint(0x40475a, 0x544253, 0x32344f)
        let brass = light.tint(0xe5b568, 0xffaf63, 0xcd8748)
        let tipY = above ? box.maxY + 2 : box.minY - 2
        let tipX = min(max(screen.midX, box.minX + 23), box.maxX - 23)
        let socket = CGRect(tipX - 14, tipY - 6, 28, 12)
        rounded(socket, 3, 0x322328)
        rounded(socket.inset(1.5), 2, brass)
        rounded(socket.insetBy(dx: 5, dy: 0), 1, frame)
        rounded(socket.insetBy(dx: 7, dy: 2), 1, 0x19313b)
        drawMonitorFrame(box, lighting: light)
    }
}
