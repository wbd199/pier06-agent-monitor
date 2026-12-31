import AppKit
import Pier06Core

/// 使用工作室坐标，允许牌子延伸到屋顶之外。浮框不占用工作室本身的布局空间。
struct ResetCard {
    let clock: CGRect
    let box: CGRect
    let pin: CGRect
    let frame: CGRect
    let above: Bool
    private let limits: [Limit]
    private let remaining: Int
    private static let header: CGFloat = 32
    private static let row: CGFloat = 26

    init(layout: Dashboard, limits: [Limit], available: CGRect? = nil, after other: CGRect? = nil) {
        let face = layout.convert(WallClock.bounds)
        let dial = face.inset(-max(3, (26 - face.width) / 2))
        clock = dial
        let width: CGFloat = Localization.current.needsMoreSpace ? 390 : 330
        let upper = other?.minY ?? dial.minY
        let lower = other?.maxY ?? dial.maxY
        let headroom = available.map { upper - $0.minY } ?? .infinity
        let below = available.map { $0.maxY - lower } ?? .infinity
        let required = Self.header + 7 + Self.row * CGFloat(max(1, limits.count)) + 13
        // 只有工作室贴住屏幕上沿、上方空间不足时，才向下展开，避免菜单栏挡住按钮。
        above = headroom >= required || headroom >= below
        let room = above ? headroom : below
        let capacity = room.isFinite ? max(2, Int((room - Self.header - 20) / Self.row)) : max(1, limits.count)
        self.limits = Array(limits.prefix(limits.count > capacity ? capacity - 1 : capacity))
        remaining = limits.count - self.limits.count
        let height = Self.header + 7 + Self.row * CGFloat(max(1, min(limits.count, capacity)))
        var x = (dial.midX - width / 2).rounded()
        if let available {
            x = max(available.minX + 5, min(x, available.maxX - width - 5))
        }
        let y = above ? floor(upper - height - 7) : ceil(lower + 7)
        box = CGRect(x, y, width, height)
        let pinWidth: CGFloat = Localization.current.needsMoreSpace ? 88 : 72
        pin = CGRect(x + width - 17 - pinWidth, y + 4, pinWidth, 24)
        frame = CGRect(x - 4, y - (above ? 4 : 9), width + 8, height + 13).integral
    }

    func hit(_ point: CGPoint, visible: Bool) -> Target? {
        if clock.contains(point) { return .clock }
        guard visible else { return nil }
        if pin.contains(point) { return .resetPin }
        if frame.contains(point) { return .resetCard }
        // 在钟和牌子之间也保持悬停，鼠标可以斜着滑向任一行。
        let near = above ? box.maxY : box.minY
        let fraction = (point.y - clock.midY) / (near - clock.midY)
        guard (0...1).contains(fraction) else { return nil }
        let left = clock.minX + (box.minX - clock.minX) * fraction
        let right = clock.maxX + (box.maxX - clock.maxX) * fraction
        return (left...right).contains(point.x) ? .resetCard : nil
    }

    private static let walnut: Ink = 0x542815
    private static let cream: Ink = 0xfff2d7

    func draw(now: Date, lighting: StudioLighting, pinned: Bool, hover: Target) {
        let finish = ResetCardLighting(light: lighting)
        // 与右上挂钟相同的木边、黄铜连接件和米色表盘。
        let center = min(box.maxX - 16, max(box.minX + 16, clock.midX))
        let link = CGRect(center - 5, above ? box.maxY - 3 : box.minY - 8, 10, 11)
        rounded(link, 3, Self.walnut)
        rounded(link.inset(1.5), 2, 0xc77d2f)
        rounded(CGRect(link.minX + 3, link.minY + 1, 2, 9), 1, 0xffe49a)
        finish.drawFrame(box, header: Self.header, sky: box.midX + 10)
        drawAnchor(x: box.minX + 29, y: pin.midY, metal: finish.anchor)
        text(L("quota.board"), x: box.minX + 42, y: pin.midY + 0.5, size: 13, weight: .heavy,
             ink: finish.title, alignment: .left)
        drawBoardPin(pin, pinned: pinned, hot: hover == .resetPin)
        let top = box.minY + Self.header
        if limits.isEmpty {
            text(L("quota.empty"), x: box.midX, y: top + Self.row / 2, size: 12, ink: finish.ink)
        }
        for (i, raw) in limits.enumerated() {
            let y = top + (CGFloat(i) + 0.5) * Self.row
            if i > 0 {
                rounded(CGRect(box.minX + 13, y - Self.row / 2, box.width - 26, 1), 0,
                        lighting.tint(0xe2c99f, 0xdc9e6c, 0x4e4c65))
            }
            drawRow(raw.valid(at: now), at: y, now: now, finish: finish)
        }
        if remaining > 0 {
            text(L("quota.more", String(remaining)), x: box.midX, y: box.maxY - 7 - Self.row / 2,
                 size: 11, ink: finish.ink)
        }
    }

    private func drawRow(_ limit: Limit, at y: CGFloat, now: Date, finish: ResetCardLighting) {
        let x = box.minX
        let tone: Ink = limit.platform == .codex ? 0x096858 : 0x9b4616
        let valueInk = limit.platform == .codex ? finish.codex : finish.antigravity
        let label = limit.platform == .codex ? limit.platform.localizedName : limit.group
        let labelSize = max(9, 11.5 * min(1, 76 / max(1, widthOf(label, size: 11.5))))
        let badge = CGRect(x + 14, y - 7, 14, 14)
        rounded(badge, 4, tone)
        text(limit.platform.badge, x: badge.midX, y: y + 0.3, size: 10.5, weight: .heavy)
        text(label, x: x + 33, y: y, width: 77, size: labelSize, ink: finish.ink, alignment: .left)
        text(limit.period, x: x + 133, y: y, width: 25, size: 11, ink: finish.period, alignment: .right)
        drawGauge(limit.used, x: x + 151, y: y, tone: tone, lighting: finish.light)
        text(L("quota.used"), x: x + 165, y: y, size: 10.5, weight: .medium, ink: finish.caption, alignment: .left)
        let value = Display.percent(limit.used) + (limit.carried ? "*" : "")
        let extra = (box.width - 330) / 2
        text(value, x: x + 231 + extra, y: y, width: 44, size: 12, weight: .bold, ink: valueInk, alignment: .right, digits: true)
        rounded(CGRect(x + 239 + extra, y - 7, 1, 14), 0, finish.light.tint(0xd8b37d, 0xcb895e, 0x685771))
        text(Display.reset(limit.reset, now: now), x: box.maxX - 14, y: y, width: 71 + extra, size: 11.5,
             ink: limit.reset == nil ? finish.missing : finish.ink, alignment: .right, digits: true)
    }

    private func drawGauge(_ percent: Double?, x: CGFloat, y: CGFloat, tone: Ink, lighting: StudioLighting) {
        let rim = CGRect(x - 10, y - 10, 20, 20)
        lighting.glow(x, y, 19, 14, 0xffaf47, 0.35 * lighting.night)
        ellipse(rim, Self.walnut)
        ellipse(rim.inset(1), lighting.tint(0xd99d47, 0xdc8534, 0xffc75d))
        ellipse(rim.inset(2), lighting.tint(0xfffbec, 0xffefd2, 0xffedb4))
        let center = CGPoint(x: x, y: y)
        func point(_ angle: CGFloat, _ r: CGFloat) -> CGPoint {
            CGPoint(x: x + r * sin(angle), y: y - r * cos(angle))
        }
        scope { ctx in
            ctx.setLineWidth(3.5)
            ctx.setStrokeColor(color(0xe4d2ac).cgColor)
            ctx.strokeEllipse(in: rim.inset(4))
            guard let percent else { return }
            let angle = CGFloat(percent / 100) * .pi * 2
            ctx.setStrokeColor(color(tone).cgColor)
            ctx.addArc(center: center, radius: 6, startAngle: -.pi / 2, endAngle: angle - .pi / 2, clockwise: false)
            ctx.strokePath()
            for i in 0..<4 {
                let a = .pi * CGFloat(i) / 2
                stroke(point(a, 6), point(a, 8), ink: Self.cream, weight: 1)
            }
            stroke(center, point(angle, 6), ink: 0xa43820, weight: 1.5)
            ellipse(CGRect(x - 1.5, y - 1.5, 3, 3), Self.walnut)
        }
    }

}

func drawBoardPin(_ pin: CGRect, pinned: Bool, hot: Bool) {
    let label = pinned ? (hot ? L("wall.unpin") : L("wall.pinned")) : L("wall.pin")
    let badge = pin.inset(1.5)
    rounded(badge.offsetBy(dx: 0, dy: 1), 6, 0x542815)
    rounded(badge, 6, pinned ? 0x85371d : 0x174144)
    rounded(badge.inset(1), 5, pinned ? (hot ? 0xc85f32 : 0xae4526) : (hot ? 0x287976 : 0x215d5b))
    rounded(CGRect(badge.minX + 5, badge.minY + 1, badge.width - 10, 1), 0.5, foam, 0.3)
    let size = 11 * min(1, (badge.width - 24) / max(1, widthOf(label, size: 11, weight: .bold)))
    let offset = pin.midX - (widthOf(label, size: size, weight: .bold) + 15) / 2
    scope { ctx in
        ctx.translateBy(x: offset + 5, y: pin.midY)
        if !pinned { ctx.rotate(by: .pi / 5) }
        stroke(CGPoint(x: 0, y: 1), CGPoint(x: 0, y: 6), ink: foam, weight: 1.3)
        rounded(CGRect(-3.5, -5, 7, 1.8), 0.8, 0xffe5a2)
        fill(path([CGPoint(x: -2, y: -4), CGPoint(x: 2, y: -4), CGPoint(x: 2, y: -1),
                   CGPoint(x: 4, y: 1.5), CGPoint(x: -4, y: 1.5), CGPoint(x: -2, y: -1)]), 0xffc059)
    }
    text(label, x: offset + 15, y: pin.midY, size: size, weight: .bold, alignment: .left)
}
