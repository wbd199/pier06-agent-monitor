import AppKit
import Pier06Core

/// 墙屏与展开后的大屏共用点阵字形和闪电标记。
enum WallDisplay {
    static let mint: Ink = 0x86ffdc
    private static let digits: [[Int]] = [
        [14, 17, 17, 17, 17, 17, 14], [4, 12, 4, 4, 4, 4, 14], [14, 17, 1, 2, 4, 8, 31],
        [30, 1, 1, 14, 1, 1, 30], [2, 6, 10, 18, 31, 2, 2], [31, 16, 16, 30, 1, 1, 30],
        [14, 16, 16, 30, 17, 17, 14], [31, 1, 2, 4, 8, 8, 8], [14, 17, 17, 14, 17, 17, 14],
        [14, 17, 17, 15, 1, 1, 14],
        [0, 0, 0, 31, 0, 0, 0],
    ]

    static func number(_ string: String, center: CGPoint, step: CGFloat, ink: Ink) {
        func cells(_ ch: Character) -> Int { ch == "." || ch == "," || ch.isWhitespace ? 2 : 5 }
        let length = string.reduce(-2) { $0 + cells($1) + 2 }
        scope { ctx in
            ctx.setShouldAntialias(false)
            ctx.setFillColor(color(ink).cgColor)
            var x = center.x - CGFloat(length) * step * 0.5
            let y = center.y - step * 3.5
            for ch in string {
                if ch == "." || ch == "," {
                    ctx.fill(CGRect(x, y + step * 5, 2 * step, 2 * step))
                    if ch == "," { ctx.fill(CGRect(x, y + step * 7, step, step)) }
                } else if !ch.isWhitespace {
                    let glyph = digits[ch.wholeNumberValue ?? 10]
                    for row in 0..<7 {
                        for col in 0..<5 where glyph[row] & (16 >> col) != 0 {
                            ctx.fill(CGRect(x + CGFloat(col) * step, y + CGFloat(row) * step, step, step))
                        }
                    }
                }
                x += CGFloat(cells(ch) + 2) * step
            }
        }
    }

    static func bolt(x: CGFloat, y: CGFloat, width: CGFloat, ink: Ink) {
        scope { ctx in
            ctx.translateBy(x: x, y: y - width * 0.6)
            ctx.scaleBy(x: width / 9, y: width / 9)
            fill(path([CGPoint(x: 4, y: 0), CGPoint(x: 8, y: 0), CGPoint(x: 5, y: 4), CGPoint(x: 9, y: 4),
                       CGPoint(x: 2, y: 11), CGPoint(x: 3, y: 6), CGPoint(x: 0, y: 6)]), ink)
        }
    }
}

extension Studio {
    func drawMonitor() {
        if layout.miniature { return drawMiniatureSpeed() }
        let frame = layout.wall
        let selected = showsMonitor
        guard options.showTotal else {
            if selected {
                let p = NSBezierPath(roundedRect: frame, xRadius: 6, yRadius: 6)
                p.lineWidth = 1.5
                color(jade).setStroke()
                p.stroke()
            }
            return
        }
        let r = CGRect(
            frame.minX + frame.width * 0.08, frame.minY + frame.height * 0.11, frame.width * 0.84,
            frame.height * 0.788)
        let rate = snapshot.shownRate()
        let live = (rate?.value ?? 0) > 0
        let digitColor: Ink = live ? WallDisplay.mint : mist
        let display = Display.speed(rate)
        let unitSize = min(11, max(8, layout.room.width * 0.0176))
        let labelWidth = widthOf("tok/s", size: unitSize)
        let bolt = frame.width * 0.10
        let gap = layout.room.width * 0.004
        let unitY = r.midY + r.height * 0.28
        rounded(r, 3.6, selected ? jade : track)
        rounded(r.inset(1), 3, 0x11323a)
        let grid = CGFloat(display.count * 7 - 2)
        let step = min(r.width * 0.91 / grid, r.height * 0.52 / 7)
        if display.allSatisfy({ $0.isNumber || $0 == "-" }) {
            WallDisplay.number(display, center: CGPoint(x: r.midX, y: r.midY - r.height * 0.12), step: step,
                               ink: digitColor)
        } else {
            text(
                display, x: r.midX, y: r.midY - r.height * 0.13, width: r.width - 4, size: r.height * 0.4,
                weight: .bold, ink: digitColor, digits: true)
        }
        let x = r.midX - (labelWidth + gap + bolt) * 0.5
        WallDisplay.bolt(x: x, y: unitY, width: bolt, ink: live ? amber : mist)
        text("tok/s", x: x + bolt + gap, y: unitY, size: unitSize, alignment: .left)
    }

    private func tagLabel(_ a: Agent) -> String {
        groups[a.id]?.label(concealed: options.concealed, mode: options.employeeMode)
            ?? Display.shortProject(a, concealed: options.concealed)
    }

    struct SeatLabel: Equatable {
        let name: String
        let platform: Platform
        let phase: Phase
        let highlighted: Bool
    }

    var seatLabels: [SeatLabel?] {
        seating.seats.enumerated().map { i, item in
            guard let id = item, !choreography.isArriving(id), let a = byID[id]?.agent else { return nil }
            return SeatLabel(name: tagLabel(a), platform: a.source.platform, phase: a.phase,
                             highlighted: hover == .seat(i) || hover == .actor(id))
        }
    }

    func drawTags() {
        if layout.miniature { return drawMiniatureSeats() }
        let wood = WoodSigns(lighting, underLamps: true)
        let s = layout.tagSize
        for (i, item) in seatLabels.enumerated() {
            guard let label = item else { continue }
            let r = layout.tagBox(i)
            if label.highlighted { wood.highlight(r) }
            let y = r.midY - 0.16
            let shown = label.name
            let client = options.employeeMode == .client
            let inset = client ? s * 0.16 : s * 1.03
            if !client {
                let platform = label.platform
                let tint = platform == .codex ? wood.active : platform == .antigravity ? wood.waiting : wood.ink
                wood.engraved(platform.badge, x: r.minX + s * 0.55, y: y, width: s, size: s * 0.9,
                              weight: .heavy, color: tint)
            }
            let w = r.width - 1.12 * s - inset
            drawName(shown, x: r.minX + inset + w / 2, y: y, width: w, size: s, wood: wood)
            drawSeatStatus(label.phase, in: r, size: s)
        }
    }

    /// 深色灯座隔开木色和发光面，工作用亮绿实心灯，空闲只留银灰色环。
    private func drawSeatStatus(_ phase: Phase, in box: CGRect, size: CGFloat) {
        let x = box.maxX - size * 0.60, y = box.midY
        func dot(_ scale: CGFloat) -> CGRect {
            let diameter = size * scale * 0.86
            return CGRect(x - diameter / 2, y - diameter / 2, diameter, diameter)
        }
        ellipse(dot(1.12).offsetBy(dx: 0, dy: 0.6), 0xffdf99, 0.62)
        ellipse(dot(1.06), 0x342127)
        ellipse(dot(0.89), 0x24343b)
        if phase == .idle || phase == .stopped {
            ellipse(dot(0.68), 0xb2b9be)
            ellipse(dot(0.41), 0x24343b)
            return
        }
        let lens: Ink = phase == .busy ? 0x32ff66 : phase.tint
        ellipse(dot(0.98), lens, 0.25)
        ellipse(dot(0.76), lens)
        ellipse(dot(0.19).offsetBy(dx: -size * 0.15, dy: -size * 0.18), 0xffffea, 0.92)
    }

    func drawDock() {
        if layout.miniature { return drawMiniatureDock() }
        let box = layout.dock
        let wood = WoodSigns(lighting)
        let unit = min(1.03, layout.statusScale)
        // 中文保留「3 主任务」，其他语言以标签开头，数字独立于名词的单复数。
        let direction: CGFloat = Localization.current.isChinese ? 1 : -1
        for (filter, r) in layout.status {
            let y = box.midY - box.height * 0.025
            if filter != .all {
                let d = 2.3 * unit
                let stud = CGRect(r.minX - d / 2, y - d / 2, d, d)
                ellipse(stud.offsetBy(dx: 0, dy: 0.8), wood.rim, 0.7)
                ellipse(stud, wood.ink, 0.75)
            }
            if hover == .members(filter) {
                wood.highlight(CGRect(r.minX, box.minY + 1, r.width, box.height - 2))
            }
            if filter == .all {
                let alert = snapshot.count(.failure) > 0
                let tint: Ink = alert ? wood.failure
                    : (snapshot.metrics.platforms.contains(where: snapshot.readable) ? wood.active : wood.ink)
                let mark = StudioBrand.signName
                let s = 13.5 * unit
                let nameWidth = widthOf(mark, size: s, weight: .heavy)
                let w = min(r.width - 3, nameWidth + 19 * unit)
                let x = r.midX - w / 2
                scope { ctx in
                    ctx.translateBy(x: x + 7 * unit, y: y)
                    ctx.scaleBy(x: unit, y: unit)
                    drawAnchor(x: 0, y: 0, metal: tint)
                }
                // 较长的本地名称只收窄字宽，保留与旁边读数一致的字高。
                scope { ctx in
                    ctx.translateBy(x: r.midX + 8.5 * unit, y: y)
                    ctx.scaleBy(x: min(1, (w - 17 * unit) / nameWidth), y: 1)
                    wood.engraved(mark, x: 0, y: 0, width: nameWidth + 1, size: s, weight: .heavy)
                }
                continue
            }
            let n = String(snapshot.count(filter))
            let accent = filter == .failure ? wood.failure : (filter == .waiting ? wood.waiting : wood.active)
            let size = (n.count > 2 ? 13 : 15) * unit
            let labelSize = 12.7 * unit
            let number = widthOf(n, size: size, weight: .heavy, digits: true)
            let title = filter.signTitle
            let label = widthOf(title, size: labelSize, weight: .bold)
            let gap = 3.5 * unit
            let fit = min(1, (r.width - 3) / (label + number + gap))
            wood.engraved(n, x: r.midX - direction * (label + gap) * fit / 2, y: y,
                          width: number * fit + 1, size: size * fit, weight: .heavy,
                          color: n == "0" ? wood.ink : accent, digits: true)
            wood.engraved(title, x: r.midX + direction * (number + gap) * fit / 2, y: y,
                          width: label * fit + 1, size: labelSize * fit)
        }
    }

    // 短编号和客户端全名优先放全。长项目名最多收窄四分之一，悬停可查看原文。
    private func drawName(_ value: String, x: CGFloat, y: CGFloat, width: CGFloat, size: CGFloat, wood: WoodSigns) {
        let measured = widthOf(value, size: size, weight: .bold)
        let fit = size * min(1, max(0.82, width / max(1, measured)))
        let natural = fit == size ? measured : widthOf(value, size: fit, weight: .bold)
        let complete = options.employeeMode == .client || options.concealed || value.count <= 4
        let span = max(width, min(natural + 0.5, width / (complete ? 0.5 : 0.75)))
        scope { ctx in
            ctx.translateBy(x: x, y: y)
            ctx.scaleBy(x: width / span, y: 1)
            wood.engraved(value, x: 0, y: 0, width: span, size: fit)
        }
    }
}
