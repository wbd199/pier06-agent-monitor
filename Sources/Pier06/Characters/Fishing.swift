import AppKit
import Pier06Core

extension Actor {
    // 图集中两只手的中心，相对侧坐画框的上边中点。手指盖住竿柄，卷线轮在两手之间。
    private var grip: (near: CGPoint, far: CGPoint) {
        if style == .cats { return (CGPoint(x: 23, y: 91), CGPoint(x: 48, y: 79)) }
        return switch role {
        case .pearl: (CGPoint(x: 23, y: 102), CGPoint(x: 51, y: 96))
        case .iris: (CGPoint(x: 25, y: 103), CGPoint(x: 50, y: 98))
        case .claude: (CGPoint(x: 22, y: 98), CGPoint(x: 50, y: 93))
        case .deepSeek: (CGPoint(x: 24, y: 103), CGPoint(x: 45, y: 98))
        case .kimi: (CGPoint(x: 24, y: 101), CGPoint(x: 51, y: 96))
        case .qwen: (CGPoint(x: 22, y: 101), CGPoint(x: 45, y: 96))
        case .glm: (CGPoint(x: 23, y: 99), CGPoint(x: 47, y: 95))
        case .grok: (CGPoint(x: 25, y: 102), CGPoint(x: 49, y: 97))
        case .miniMax: (CGPoint(x: 21, y: 101), CGPoint(x: 43, y: 97))
        case .studio: (CGPoint(x: 22, y: 102), CGPoint(x: 45, y: 97))
        }
    }

    func fish(image: CGImage, in rect: CGRect, seated: () -> Void) {
        let t = cycle(12)
        let wave = sin(t * .pi / 1.5)
        func pulse(_ start: Double, _ end: Double) -> Double {
            guard t > start && t < end else { return 0 }
            return 0.5 - 0.5 * cos(2 * .pi * (t - start) / (end - start))
        }
        let bite = 0.55 * pulse(4.9, 5.5) + pulse(5.8, 6.5)
        let lift = pulse(6.2, 8.8)
        // 身体和竿柄绕椅面一起转，竿尖受力下弯。浮漂用海面坐标，不能跟着椅子转。
        let pivot = CGPoint(x: rect.midX + 9, y: rect.maxY - 29)
        let lean = CGAffineTransform(translationX: pivot.x, y: pivot.y)
            .rotated(by: 0.014 * wave + 0.04 * bite - 0.145 * lift)
            .translatedBy(x: -pivot.x, y: -pivot.y)
        let hold = grip
        let hand = CGPoint(x: rect.midX + hold.near.x, y: rect.minY + hold.near.y + 3)
        let length = hold.far.x - hold.near.x
        let slope = atan2(hold.far.y - hold.near.y, length)
        let handle = CGAffineTransform(translationX: hand.x, y: hand.y).rotated(by: slope)
        let tip = CGPoint(x: 194 - 15 * lift, y: -34 + 12 * bite - 15 * lift)
        scope { ctx in
            ctx.concatenate(lean)
            seated()
            scope { ctx in
                ctx.concatenate(handle)
                drawRod(ctx, tip: tip, grip: length, turn: t)
            }
            for p in [hold.near, hold.far] {
                scope { ctx in
                    ctx.addEllipse(in: CGRect(rect.midX + p.x - 9, rect.minY + p.y - 6, 18, 12))
                    ctx.clip()
                    paint(image, in: rect)
                }
            }
        }
        // 两个桩脚在 x=1087 和 1178。上提时也给摆尾和水花留出空间。
        let surface = CGPoint(x: 1133 + 3 * sin(t * .pi / 3), y: 964 + 3 * wave)
        let float = CGPoint(x: surface.x - 3 * lift, y: surface.y - 9 + 12 * bite - 88 * lift)
        scope { ctx in
            drawLine(ctx, from: tip.applying(handle).applying(lean), to: float, tension: max(bite, lift))
            drawFloat(at: float, surface: surface, bite: bite, lift: lift, time: t)
        }
    }

    private func drawRod(_ ctx: CGContext, tip: CGPoint, grip: CGFloat, turn: Double) {
        let base = CGPoint(x: grip + 9, y: 0)
        let bend = CGPoint(x: 119, y: tip.y - 29)
        let cane = CGMutablePath()
        cane.move(to: base)
        cane.addQuadCurve(to: tip, control: bend)
        ctx.setLineCap(.round)
        for (ink, weight): (Ink, CGFloat) in [(0x46212a, 7), (0xffaa36, 3.6)] {
            ctx.addPath(cane)
            ctx.setLineWidth(weight)
            ctx.setStrokeColor(color(ink).cgColor)
            ctx.strokePath()
        }
        for f: CGFloat in [0.32, 0.72] {
            let u = 1 - f
            let x = u * u * base.x + 2 * u * f * bend.x + f * f * tip.x
            let y = 2 * u * f * bend.y + f * f * tip.y
            ellipse(CGRect(x - 4, y - 4, 8, 8), 0x502634)
            ellipse(CGRect(x - 2, y - 3, 4, 4), 0xffefa2)
        }
        rounded(CGRect(-18, -5, grip + 33, 11), 5, 0x362139)
        rounded(CGRect(-16, -3, grip + 29, 5), 2, 0xbb6442)
        for x in [-13, grip + 9] { rounded(CGRect(x, -4, 4, 9), 1, 0xffda68) }
        let reel = grip / 2
        ellipse(CGRect(reel - 10, 2, 20, 20), 0x342037)
        ellipse(CGRect(reel - 8, 4, 16, 16), 0xffcc68)
        ellipse(CGRect(reel - 5, 7, 10, 10), 0xac4d2f)
        let a = min(1, max(0, (turn - 6.2) / 1.3)) * 4 * .pi
        let knob = CGPoint(x: reel + 10 * cos(a), y: 12 + 10 * sin(a))
        stroke(CGPoint(x: reel, y: 12), knob, ink: 0x40283a, weight: 3)
        ellipse(CGRect(knob.x - 3, knob.y - 3, 6, 6), 0x322134)
        ellipse(CGRect(tip.x - 5, tip.y - 5, 10, 10), 0x49242e)
        ellipse(CGRect(tip.x - 3, tip.y - 3, 6, 6), 0xff6641)
    }

    private func drawLine(_ ctx: CGContext, from tip: CGPoint, to float: CGPoint, tension: CGFloat) {
        let line = CGMutablePath()
        line.move(to: tip)
        line.addQuadCurve(to: float, control: CGPoint(
            x: (tip.x + float.x) / 2 + 14 * (1 - tension), y: (tip.y + float.y) / 2))
        for (ink, width): (Ink, CGFloat) in [(0x482738, 3.8), (0xfff6d6, 1.65)] {
            ctx.addPath(line)
            ctx.setLineWidth(width)
            ctx.setStrokeColor(color(ink).cgColor)
            ctx.strokePath()
        }
    }

    private func drawFloat(at p: CGPoint, surface: CGPoint, bite: CGFloat, lift: CGFloat, time: Double) {
        scope { ctx in
            ctx.translateBy(x: surface.x, y: surface.y)
            let ripple = time.truncatingRemainder(dividingBy: 1.5) / 1.5
            let r = 13 + 18 * ripple
            ctx.setLineWidth(2.8)
            ctx.setStrokeColor(color(0xc1ffff, 1 - ripple).cgColor)
            ctx.strokeEllipse(in: CGRect(-r, -r / 3, 2 * r, r * 2 / 3))
            ellipse(CGRect(-15, -3, 30, 7), 0x013c59, 0.55 * (1 - lift))
        }
        if lift > 0 {
            scope { ctx in
                ctx.clip(to: CGRect(0, 0, 1536, surface.y))
                ctx.translateBy(x: p.x, y: p.y + 29)
                stroke(CGPoint(x: 0, y: -24), .zero, ink: 0xfff7d9, weight: 2.4)
                ctx.rotate(by: 0.30 * sin(time * 14))
                let flick = 5 * cos(time * 14)
                let fin = path([CGPoint(x: 0, y: 21), CGPoint(x: flick + 11, y: 38),
                                CGPoint(x: flick, y: 34), CGPoint(x: flick - 11, y: 38)])
                fill(fin, 0xff762d)
                ctx.addPath(fin)
                ctx.setLineWidth(2.5)
                ctx.setLineJoin(.round)
                ctx.setStrokeColor(color(0x743633).cgColor)
                ctx.strokePath()
                ellipse(CGRect(-12, -2, 24, 32), 0x71302a)
                ellipse(CGRect(-10, 0, 20, 28), 0xff8c22)
                ellipse(CGRect(1, 3, 8, 22), 0xffdf81)
                ellipse(CGRect(-13, 12, 11, 7), 0xf14b1d)
                stroke(CGPoint(x: -7, y: 21), CGPoint(x: 0, y: 23), ink: 0xffed95, weight: 2.8)
                ellipse(CGRect(-6, 4, 7, 7), 0x382539)
                ellipse(CGRect(-5, 5, 3, 3), 0xfffdf5)
            }
        }
        scope { ctx in
            ctx.clip(to: CGRect(0, 0, 1536, surface.y + 1))
            ctx.translateBy(x: p.x, y: p.y)
            ctx.rotate(by: 0.12 * sin(time * .pi / 1.5) + bite * 0.36)
            rounded(CGRect(-3, -20, 6, 17), 3, 0x4e272d)
            rounded(CGRect(-1.5, -19, 3, 9), 1, 0xffd84a)
            ellipse(CGRect(-12, -12, 24, 26), 0x44202b)
            ellipse(CGRect(-9.5, -10, 19, 21), 0xfff9da)
            ctx.clip(to: CGRect(-11, -11, 22, 12))
            ellipse(CGRect(-9.5, -10, 19, 21), 0xff422f)
            ellipse(CGRect(-6, -7, 6, 4), 0xffdbad)
        }
        // 鱼出水和落水各激起一簇水滴，沿抛物线落回同一块水面。
        let f = (time - (time < 8 ? 6.6 : 8.2)) / 0.7
        if f > 0 && f < 1 {
            for i: CGFloat in [-2, -1, 1, 2] {
                let x = surface.x - 2 + i * (5 + 11 * f)
                let y = surface.y - (38 - 10 * abs(i)) * 4 * f * (1 - f)
                ellipse(CGRect(x - 3, y - 4, 6, 8), 0x65f1ff)
                ellipse(CGRect(x - 2, y - 4, 4, 4), foam)
            }
        }
    }
}
