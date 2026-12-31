import AppKit
import Pier06Core

/// 支点和活动范围使用小图的像素坐标。沿用原画的轮廓与毛色，桌面、座位和设备不随动作移动。
struct CatMotion {
    let pivot: CGPoint
    var angle: CGFloat
    var lift: CGFloat = 0
    var limb: (mask: CGPath, movement: CGAffineTransform)?

    // 固定肩线或尾根。由关节到末端逐渐增大位移，接合处保持原位。
    mutating func tap(shoulder: CGFloat, by amount: CGFloat) {
        let paw = CGPath(rect: CGRect(shoulder, 0, 180 - shoulder, 99), transform: nil)
        limb = (paw, CGAffineTransform(a: 1, b: amount, c: 0, d: 1, tx: 0, ty: -shoulder * amount))
    }

    mutating func wag(_ tail: [CGPoint], root: CGFloat, by amount: CGFloat) {
        guard amount != 0 else { return }
        limb = (path(tail), CGAffineTransform(a: 1, b: 0, c: amount, d: 1, tx: -root * amount, ty: 0))
    }

    func draw(_ image: CGImage, in rect: CGRect, left: Bool = false) {
        guard angle != 0 || lift != 0 || limb != nil else { return paint(image, in: rect, flipped: left) }
        let box = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        scope { ctx in
            ctx.translateBy(x: left ? rect.maxX : rect.minX, y: rect.minY)
            ctx.scaleBy(x: (left ? -1 : 1) * rect.width / box.width, y: rect.height / box.height)
            // 贴近原尺寸时用双线性采样。画中画大幅缩小时保留高质量滤波。
            let quality: CGInterpolationQuality = abs(ctx.ctm.a) >= 0.7 ? .low : .high
            ctx.translateBy(x: pivot.x, y: pivot.y - lift)
            ctx.rotate(by: angle)
            ctx.translateBy(x: -pivot.x, y: -pivot.y)
            if let limb {
                // 共享的分界线只采样一次，避免两层半透明边缘透出背景。
                ctx.setShouldAntialias(false)
                scope { base in
                    base.addRect(box)
                    base.addPath(limb.mask)
                    base.clip(using: .evenOdd)
                    paint(image, in: box, quality: quality)
                }
                ctx.concatenate(limb.movement)
                ctx.addPath(limb.mask)
                ctx.clip()
            }
            paint(image, in: box, quality: quality)
        }
    }
}

extension Actor {
    // 个人动作错开节拍。接触道具时则与道具共用到达时间。
    var catTime: Double { still ? 0 : clock + Double(salt % 113) * 0.1 }
    var ponderingTime: Double { catTime.truncatingRemainder(dividingBy: 7.4) }

    func chatTime(_ index: Int) -> Double {
        still ? 3 : (clock + Double(index) * 3.2).truncatingRemainder(dividingBy: 6.4)
    }

    private func pulse(_ t: Double, _ start: Double, _ duration: Double) -> Double {
        guard t > start, t < start + duration else { return 0 }
        return 0.5 - 0.5 * cos(2 * .pi * (t - start) / duration)
    }

    func catAtDesk(_ cat: CatPose, pose: DeskPose) -> CatMotion? {
        let chin = CGPoint(x: 84, y: 119)
        if let gesture = pose.gesture {
            let elapsed = clock - gesture.start
            let reach = gesture.reach(at: clock)
            switch cat {
            case .scratch, .rub:
                let scratch = cat == .scratch
                let stroke = sin(elapsed * (scratch ? 12 : 8)) * reach
                // 脸颊靠向抬起的前爪，另一只爪子仍搭在桌沿。
                return CatMotion(pivot: CGPoint(x: 52, y: 116), angle: 0.055 * stroke, lift: 1.3 * stroke)
            case .drink:
                let swallow = pulse(elapsed, 0.35, 1.0) + pulse(elapsed, 1.55, 1.1)
                return CatMotion(pivot: chin, angle: -0.06 * swallow, lift: reach * (2 + 3 * swallow))
            case .yawn:
                return CatMotion(pivot: chin, angle: 0.08 * reach * sin(elapsed * 2.4), lift: 4 * reach)
            default: return nil
            }
        }
        switch cat {
        case .ponder, .question:
            let phase = ponderingTime
            let glance = pulse(phase, 0.3, 2.6) - 0.6 * pulse(phase, 4.4, 1.6)
            guard glance != 0 else { return nil }
            return CatMotion(pivot: chin, angle: 0.105 * glance)
        case .scan:
            return CatMotion(pivot: chin, angle: 0.044 * sin(catTime * 2.1))
        case .mouse:
            return CatMotion(pivot: chin, angle: 0.026 * sin(catTime * 3.5))
        case .cheer:
            let jump = pulse(clock - movement.phaseBegan, 0, 0.8)
            return CatMotion(pivot: chin, angle: -0.07 * jump, lift: 6 * jump)
        default: return nil
        }
    }

    func drawCatActivity(_ cat: CatPose, image: CGImage, in rect: CGRect, left: Bool) {
        guard !still else { return paint(image, in: rect, flipped: left) }
        let t = catTime
        let hips = CGPoint(x: 94, y: 147)
        var motion: CatMotion
        switch cat {
        case .book:
            // 以书脊为支点。沿行扫读，翻页时略抬头。
            let page = cycle(3.8)
            let progress = page < 2.3 ? page / 2.3 : max(0, (3.5 - page) / 1.2)
            let track = (1 - cos(.pi * progress)) / 2
            motion = CatMotion(pivot: CGPoint(x: 94, y: 101), angle: 0.1 * (track - 0.5),
                               lift: 1.5 * pulse(page, 2.3, 1.2))
        case .mug:
            let sip = cycle(5.6)
            let swallow = pulse(sip, 1.0, 0.8) + pulse(sip, 1.9, 0.8)
            motion = CatMotion(pivot: CGPoint(x: 94, y: 96), angle: -0.055 * swallow)
        case .rack:
            let reach = cycle(4.6)
            let tap = pulse(reach, 0.1, 1.2) + pulse(reach, 1.5, 0.75) + 0.7 * pulse(reach, 2.3, 0.75)
            motion = CatMotion(pivot: hips, angle: 0.04 * tap)
            motion.tap(shoulder: role == .qwen ? 140 : 130, by: 0.17 - 0.46 * tap)
        case .stretch:
            let time = cycle(5.8)
            let stretch = pulse(time, 0.1, 4.6)
            motion = CatMotion(pivot: CGPoint(x: 88, y: 128), angle: 0.046 * stretch)
            let root: CGFloat = role == .glm ? 25 : 47
            motion.wag([.zero, CGPoint(x: 122, y: 0), CGPoint(x: 122, y: root), CGPoint(x: 0, y: root)],
                       root: root, by: 0.32 * stretch - 0.16 * pulse(time, 3.5, 1.6))
        case .explain:
            let turn = clock.truncatingRemainder(dividingBy: 2.8)
            let point = pulse(turn, 0, 1.4) + 0.7 * pulse(turn, 1.4, 1.0)
            motion = CatMotion(pivot: hips, angle: 0.075 * point)
        case .chat, .sit, .operate:
            let phase = t.truncatingRemainder(dividingBy: 4.8)
            let flick = pulse(phase, 0, 1.9) + 0.6 * pulse(phase, 2.2, 1.1)
            var nod = 0.0
            if case .chat(let i) = activity {
                let time = chatTime(i)
                nod = pulse(time, 0, 1.35) + 0.68 * pulse(time, 1.4, 1) + 0.45 * pulse(time, 4.6, 0.9)
            }
            motion = CatMotion(pivot: hips, angle: 0.075 * nod)
            // 蓬尾与身体的外轮廓相连，改用轻微探身。其余尾尖沿耳后空隙单独摆动。
            if role == .glm || role == .iris || role == .grok || role == .miniMax || role == .qwen {
                motion.angle += 0.042 * flick
            } else if cat == .operate {
                motion.wag([CGPoint(x: 0, y: 58), CGPoint(x: 42, y: 58), CGPoint(x: 51, y: 76),
                            CGPoint(x: 56, y: 96), CGPoint(x: 0, y: 96)], root: 96, by: 0.245 * flick)
            } else {
                motion.wag([CGPoint(x: 0, y: 45), CGPoint(x: 56, y: 45), CGPoint(x: 62, y: 60),
                            CGPoint(x: 65, y: 70), CGPoint(x: 65, y: 89), CGPoint(x: 0, y: 89)],
                           root: 89, by: 0.26 * flick)
            }
        case .portrait:
            let glance = pulse(t.truncatingRemainder(dividingBy: 6.5), 1, 2.5)
            motion = CatMotion(pivot: CGPoint(x: 108, y: 151), angle: -0.055 * glance)
        default: return paint(image, in: rect, flipped: left)
        }
        motion.draw(image, in: rect, left: left)
    }
}
