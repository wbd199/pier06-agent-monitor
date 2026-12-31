import AppKit
import Pier06Core

extension Actor {
    // 目的地在出发时就已确定，手里的道具和设备要等到抵达才启用。
    var activity: Place? {
        guard desk == nil, !movement.isWalking, agent.phase != .waiting, agent.phase != .unknown else {
            return nil
        }
        if Place.leisure.contains(movement.place) && agent.phase == .busy { return nil }
        return movement.place
    }

    func cycle(_ duration: Double) -> Double {
        still ? 0 : max(0, clock - movement.arrived).truncatingRemainder(dividingBy: duration)
    }

    func speaking(at index: Int) -> Bool {
        let speaker = Int(clock / 2.8) % 4
        return speaker == index || (index == 0 && speaker == 2)
    }

    private var steering: CGFloat { sin(cycle(3.2) * .pi / 1.6) }

    // 脚底或椅面是支点，动作不缩放原画。游戏时身体跟摇杆，发言时朝同伴探身。
    func gesture(_ action: Place, pose: Int, left: Bool, in ctx: CGContext) {
        let t = clock - movement.arrived
        var angle: CGFloat = 0
        switch action {
        case .arcade: angle = steering * 0.065
        case .stretch where pose == 7: angle = 0.15 * sin(cycle(6) * .pi / 2.1)
        case .server:
            angle = (left ? -1 : 1) * (pose == 4 ? 0.045 : 0.025) * sin(t * 4)
        default:
            if pose == 6 { angle = 0.033 * sin(t * 1.6) }
            if pose == 8 { angle = (left ? -1 : 1) * 0.06 * abs(sin(t * 3)) }
        }
        if angle != 0 {
            ctx.translateBy(x: spot.x, y: spot.y)
            ctx.rotate(by: angle)
            ctx.translateBy(x: -spot.x, y: -spot.y)
        }
    }

    // 以裙摆下沿为支点，让图集里的鞋袜随脚摆动。裁切仅限双脚，避免带动裙边和尾巴。
    private func swingFeet(_ image: CGImage, in rect: CGRect, side: Bool, length: CGFloat, offset: CGFloat) {
        let x = rect.midX + (side ? -offset : 1.5)
        let halfWidth: CGFloat = 20
        let feet = CGRect(x - halfWidth, rect.maxY - length, 2 * halfWidth, length + 1)
        scope { ctx in
            ctx.addRect(rect.insetBy(dx: -1, dy: -1))
            ctx.addRect(feet)
            ctx.clip(using: .evenOdd)
            paint(image, in: rect, flipped: side)
        }
        scope { ctx in
            let lean = (side ? -0.42 : 0) + 0.14 * sin(cycle(2.4) * .pi / 1.2)
            ctx.concatenate(CGAffineTransform(a: 1, b: 0, c: lean, d: 1, tx: -lean * feet.minY, ty: 0))
            ctx.clip(to: feet.insetBy(dx: 0, dy: -0.5))
            paint(image, in: rect, flipped: side)
        }
    }

    func onChair(_ image: CGImage, in rect: CGRect, side: Bool) {
        if style == .cats { return paint(image, in: rect, flipped: side) }
        switch role {
        case .claude: return swingFeet(image, in: rect, side: side, length: 14, offset: 13)
        case .deepSeek, .kimi: return swingFeet(image, in: rect, side: side, length: 21, offset: 14)
        case .qwen: return swingFeet(image, in: rect, side: side, length: 17, offset: 10)
        case .glm: return swingFeet(image, in: rect, side: side, length: 24, offset: 13)
        case .grok: return swingFeet(image, in: rect, side: side, length: 16, offset: 12)
        case .miniMax, .studio: return swingFeet(image, in: rect, side: side, length: 20, offset: 11)
        case .pearl, .iris: break
        }
        // 保留确认稿中白龙和双子的坐姿。两者的裙摆和尾巴与腿在原画上相叠。
        let x = rect.midX + (side ? -16 : (pearl ? 1 : 3))
        let y = rect.maxY - (pearl ? 17 : 25)
        scope { ctx in
            ctx.addRect(rect)
            let boots = CGRect(x - 18, y, 36, rect.maxY - y)
            ctx.addPath(CGPath(roundedRect: boots, cornerWidth: 5, cornerHeight: 5, transform: nil))
            ctx.clip(using: .evenOdd)
            paint(image, in: rect, flipped: side)
        }
        let swing = sin(cycle(2.4) * .pi / 1.2)
        let trim: Ink = pearl ? 0x775575 : 0x362345
        if side && pearl {
            ellipse(CGRect(x - 4, y - 4, 31, 19), 0x705777)
            ellipse(CGRect(x - 4, y - 5, 31, 17), 0xc2b2da)
            ellipse(CGRect(x - 4, y - 6, 31, 13), 0xfff8f8)
        }
        for sign: CGFloat in [-1, 1] {
            scope { ctx in
                ctx.translateBy(x: x + sign * 8, y: y)
                ctx.rotate(by: (side ? 0.41 : -sign * 0.074) + 0.13 * sign * swing)
                let length = rect.maxY - y + (side ? 6 : 3)
                rounded(CGRect(-8, -3, 16, length), 6, trim)
                rounded(CGRect(-6.5, -1, 13, length - 4), 5, 0xfff6fa)
                rounded(CGRect(-6, 3, 12, 3), 1, pearl ? 0xe6cbee : 0x9685da)
                rounded(CGRect(3, 2, 3, length - 5), 1, 0xaf99cf, 0.42)
                ctx.translateBy(x: side ? -3 : 0, y: length - 6)
                rounded(CGRect(-9, -9, 18, 17), 7, 0x38223a)
                rounded(CGRect(-7.5, -7.5, 15, 14), 6, pearl ? 0xb59cbd : 0x7866cd)
                rounded(CGRect(-7.5, -7.5, 15, 10), 5, pearl ? 0xfff9ff : 0x4d407e)
                rounded(CGRect(-5, -4, 6, 2), 1, 0xffffff, 0.85)
                spark(x: 1, y: -7, r: 3, ink: 0xffcb7f)
            }
        }
    }

    // 举杯时露出衣襟，蒸汽从新杯口升起。
    func sip(in rect: CGRect, image: CGImage, original: Bool, left: Bool) {
        guard !still else { return }
        let t = cycle(5.6)
        let lift = (1 - cos(.pi * min(1, max(0, min(t - 0.6, 2.8 - t) / 0.6)))) / 2
        let offset: CGFloat = original ? -6 : (left ? -1 : 1) * (pearl ? 8 : role == .iris ? 3 : 1)
        let x = rect.midX + (style == .cats ? 0 : offset)
        let y = rect.minY + (style == .cats ? 83 : original || pearl ? 89 : role == .iris ? 85 : 87)
        let radius: CGFloat = style == .cats ? 34 : original ? 20 : 18
        let rise = lift * (style == .cats ? 8 : original ? 12 : 10)
        if rise > 0 {
            let depth: CGFloat = style == .cats ? 32 : original ? 29 : 26
            let hands = CGRect(x - radius, y - rise - 1, 2 * radius, depth + rise)
            scope { ctx in
                ctx.addPath(CGPath(roundedRect: hands, cornerWidth: 9, cornerHeight: 9, transform: nil))
                ctx.clip()
                paint(image, in: rect.offsetBy(dx: 0, dy: -rise), flipped: left)
            }
        }
        for i in 0..<2 {
            let f = CGFloat((tick + i * 12) % 24) / 24
            let sx = x + CGFloat(i * 6) - 3 + sin(f * 6) * 3
            let sy = y - rise - f * 18
            stroke(
                CGPoint(x: sx, y: sy), CGPoint(x: sx + 2, y: sy - 5), ink: 0xfff9ee,
                weight: 2.5, alpha: (1 - f) * 0.8)
        }
    }

    // 纸沿书脊立起，自右向左落下。纸张背面在越过中线后才可见。
    func read(in rect: CGRect, left: Bool) {
        let t = cycle(3.8)
        guard t >= 2.3, t < 3.5 else { return }
        let f = (t - 2.3) / 1.2
        let curl = sin(.pi * f)
        let spine = rect.midX + (left ? -1 : 1) * (pearl ? -4 : 1)
        let top: CGFloat
        if style == .cats {
            top = rect.minY + 91
        } else {
            switch role {
            case .pearl: top = rect.minY + 94
            case .iris: top = rect.minY + 91
            case .deepSeek: top = rect.minY + 88
            default: top = rect.minY + 85
            }
        }
        let compact = style == .cats || (!pearl && role != .iris)
        let dx = (compact ? 20 : 23) * cos(.pi * f)
        let dy = -6 - (compact ? 7 : 15) * curl
        scope { ctx in
            ctx.translateBy(x: spine, y: top)
            let page = CGMutablePath()
            page.move(to: .zero)
            page.addQuadCurve(
                to: CGPoint(x: dx + curl * 7, y: dy), control: CGPoint(x: dx * 0.7 + 12 * curl, y: dy - 5))
            page.addLine(to: CGPoint(x: dx - curl * 6, y: dy + 8))
            page.addQuadCurve(
                to: CGPoint(x: 0, y: 4), control: CGPoint(x: dx * 0.5 - curl * 13, y: dy + 9))
            page.closeSubpath()
            ctx.addPath(page)
            ctx.setFillColor(color(f < 0.5 ? 0xfff6d5 : 0xffdfab).cgColor)
            ctx.setStrokeColor(color(0x845138).cgColor)
            ctx.setLineWidth(1.5)
            ctx.drawPath(using: .fillStroke)
            stroke(
                CGPoint(x: dx + curl * 6, y: dy), CGPoint(x: dx - curl * 5, y: dy + 7), ink: 0xfffef5,
                weight: 2)
        }
    }
}

extension Actor {
    // 机柜指示灯、屏幕和跑带属于背景，始终画在所有角色身后。
    func drawEquipment() {
        switch activity {
        case .arcade: drawGame()
        case .treadmill: drawBelt()
        case .server: drawRack()
        default: break
        }
    }

    // 在街机斜面上画接星星小游戏。每次接住一颗星，摇杆换向，按键闪亮。
    private func drawGame() {
        // 原画的固定摇杆被可动控制台接管。
        fill(
            path([
                CGPoint(x: 277, y: 520), CGPoint(x: 291, y: 517),
                CGPoint(x: 305, y: 542), CGPoint(x: 280, y: 548),
            ]), 0xf67741)
        scope { ctx in
            ctx.concatenate(CGAffineTransform(a: 1, b: -0.23, c: 0.32, d: 1, tx: 217, ty: 495))
            let screen = CGPath(
                roundedRect: CGRect(0, 0, 52, 44), cornerWidth: 4, cornerHeight: 4, transform: nil)
            fill(screen, 0x092644)
            ctx.addPath(screen)
            ctx.clip()
            let t = cycle(3.2)
            let drop = (t + 0.8).truncatingRemainder(dividingBy: 1.6) / 1.6
            let x: CGFloat = (t < 0.8 || t >= 2.4) ? 40 : 12
            for i in 0..<6 {
                let y = (CGFloat(i * 17) + t * 13.75).truncatingRemainder(dividingBy: 44)
                rounded(CGRect(CGFloat(5 + i * 8), y, 2, 2), 0, 0x67deff, 0.65)
            }
            if drop < 0.22 {
                let r = 5 + 50 * drop
                for i in -1...1 {
                    spark(x: 52 - x + r * CGFloat(i), y: 32 - r, r: 4, ink: 0xffef79, alpha: 1 - drop * 4)
                }
            }
            let y = -4 + 35 * drop
            spark(x: x, y: y, r: 9, ink: 0xffb32d)
            spark(x: x, y: y, r: 5, ink: 0xfffee6)
            let player = 26 + steering * 14
            rounded(CGRect(player - 10, 35, 20, 5), 1, 0x39d7ff)
            rounded(CGRect(player - 6, 32, 12, 4), 1, 0xb2fffa)
            rounded(CGRect(player - 3, 40, 6, 3), 0, 0xffad4d)
        }
    }

    func drawControls(image: CGImage, rect: CGRect) {
        let panel = path([
            CGPoint(x: 246, y: 560), CGPoint(x: 309, y: 544),
            CGPoint(x: 322, y: 557), CGPoint(x: 246, y: 576),
        ])
        fill(panel, 0x682637)
        fill(
            path([
                CGPoint(x: 246, y: 560), CGPoint(x: 310, y: 544),
                CGPoint(x: 320, y: 554), CGPoint(x: 246, y: 572),
            ]), 0xde402b)
        stroke(CGPoint(x: 248, y: 561), CGPoint(x: 309, y: 546), ink: 0xffaa64, weight: 2)
        let base = CGPoint(x: 284, y: 554)
        let grip = CGPoint(x: 282 + 5 * steering, y: 539 - 3 * steering)
        ellipse(CGRect(275, 549, 18, 9), 0x552d30)
        stroke(base, grip, ink: 0x302033, weight: 6)
        stroke(base, grip, ink: 0xc7e8ee, weight: 2)
        ellipse(CGRect(grip.x - 8, grip.y - 8, 16, 16), 0x641e27)
        ellipse(CGRect(grip.x - 6, grip.y - 6, 12, 12), 0xf34024)
        ellipse(CGRect(grip.x - 4, grip.y - 5, 5, 4), 0xffe6ae)
        let hit = abs(steering) > 0.91
        ellipse(CGRect(297, 550, 17, 8), 0x5e2830)
        ellipse(CGRect(298, hit ? 549 : 546, 15, 8), hit ? 0xfaff98 : 0x49dbad)
        // 近侧手腕跟随按钮起落，盖在控制台上方。
        scope { ctx in
            let hand = CGPoint(x: rect.midX - (style == .cats ? 23 : pearl ? 26 : 25),
                               y: rect.minY + (style == .cats ? 91 : pearl ? 103 : 102))
            ctx.translateBy(x: steering * 3, y: hit ? 2 : -3)
            ctx.addEllipse(in: CGRect(hand.x - 11, hand.y - 7, 22, 14))
            ctx.clip()
            paint(image, in: rect, flipped: true)
        }
        if hit {
            spark(x: 258, y: 541, r: 8, ink: 0xfff39c)
            spark(x: 302, y: 544, r: 6, ink: 0xffffbe)
        }
    }

    private func drawBelt() {
        guard !still else { return }
        // 沿两根轨道向后卷动。低电量模式每 0.2 秒一帧，位移须小于半个接缝间距。
        scope { ctx in
            ctx.concatenate(CGAffineTransform(a: 1, b: -0.32, c: 1, d: 0.37, tx: 1281, ty: 668))
            ctx.clip(to: CGRect(0, 0, 84, 36))
            let travel = cycle(0.5) * 60
            for i in 0...3 {
                let x = CGFloat(i * 30) - travel
                rounded(CGRect(x, 0, 6, 36), 0, 0x292036, 0.82)
                rounded(CGRect(x + 5, 0, 2, 36), 0, 0xf4c0a1, 0.55)
                rounded(CGRect(x, 25, 7, 11), 0, 0xffbb55)
            }
        }
        scope { ctx in
            ctx.concatenate(CGAffineTransform(a: 1, b: 0.22, c: -0.47, d: 1, tx: 1393, ty: 544))
            rounded(CGRect(0, 0, 31, 20), 3, 0x10383d)
            let level = Int(cycle(1) * 5)
            for i in 0..<5 {
                let h = CGFloat(5 + i * 2)
                rounded(CGRect(CGFloat(3 + i * 5), 16 - h, 3.5, h), 0.7, jade, i <= level ? 1 : 0.25)
            }
        }
    }

    private func drawRack() {
        guard !still else { return }
        let right = activity == .server(1)
        let x: CGFloat = right ? 1123 : 1059
        for i in 0..<5 {
            let f = (cycle(2) / 2 + Double(i) * 0.2).truncatingRemainder(dividingBy: 1)
            let y = CGFloat(161 + i * 18)
            rounded(CGRect(x, y, 37, 6), 2, 0x102631)
            rounded(CGRect(x, y, 37 * f, 6), 2, i == 1 ? amber : jade)
        }
    }
}
