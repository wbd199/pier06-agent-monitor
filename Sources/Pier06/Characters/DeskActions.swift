import AppKit
import Pier06Core

/// 每个工位只预订下一次动作，沿用场景时钟。离座或任务结束时取消。
struct DeskGesture {
    enum Kind: CaseIterable { case drink, stretch, rubEyes, scratch }
    let kind: Kind
    let start: Double
    let duration: Double
    var end: Double { start + duration }

    static func next(after previous: Self?, now: Double, reserved: [Double]) -> Self {
        let base = previous?.start ?? now
        // 每人最多排除 9 个秒点，另外五个工位即使全忙，46 个候选仍有空位。
        let slots = (45...90).map { base + Double($0) }.filter { t in
            reserved.allSatisfy { abs($0 - t) >= 4.5 }
        }
        let choices = Kind.allCases.filter { $0 != previous?.kind }
        return Self(kind: choices.randomElement()!, start: slots.randomElement()!, duration: .random(in: 2...4))
    }

    func reach(at time: Double) -> Double {
        let progress = min(1, max(0, min(time - start, end - time) / 0.55))
        return (1 - cos(.pi * progress)) / 2
    }
}

enum DeskWork {
    case typing, mouse, reading, thinking, waiting

    init(action: String) {
        switch action {
        case "思考", "整理上下文": self = .thinking
        case "搜索资料", "调用工具": self = .mouse
        case "等待定时唤醒", "执行命令", "运行测试", "生成图片": self = .waiting
        default:
            self = action.contains("查看") || action.contains("审查") ? .reading : .typing
        }
    }
}

extension Actor {
    var activeGesture: DeskGesture? {
        guard !still, desk != nil, agent.phase == .busy, let g = movement.deskGesture,
              (g.start..<g.end).contains(clock) else { return nil }
        return g
    }

    struct DeskPose {
        var body = 0
        var portrait: Int?
        var work: DeskWork?
        var gesture: DeskGesture?
        var tapping: Bool { work == .typing }
    }

    var deskPose: DeskPose {
        let variant = style == .cats ? 0 : outfit % 8
        switch agent.phase {
        case .waiting:
            return DeskPose(body: 10, portrait: pearl && variant == 2 ? 2 : nil)
        case .failed: return DeskPose(body: 9)
        case .stopped, .unknown: return DeskPose(body: 4)
        case .done: return DeskPose(body: clock - movement.phaseBegan < 2.5 ? 8 : 4)
        case .idle:
            return DeskPose(body: variant == 3 || salt % 2 == 0 ? 6 : 7, portrait: pearl && variant == 3 ? 3 : nil)
        case .busy: break
        }
        let t = tick
        let gesture = activeGesture
        var work: DeskWork? = gesture == nil ? DeskWork(action: agent.action) : nil
        if !still {
            let cycle = t % (110 + Int(salt % 31))
            if work == .typing && cycle < 20 { work = .waiting }
            if gesture == nil && agent.action.isEmpty && (50..<85).contains(cycle) {
                work = cycle < 65 ? .mouse : .reading
            }
            if work == .mouse && t % 53 >= 36 { work = .reading }
        }
        if work == .thinking && variant != 1 && variant != 2 { return DeskPose(body: 4, work: work) }
        // 眼镜特写的手已托在脸上，拿取物件时改用正面帧并保留眼镜。
        if pearl && (variant < 2 || (variant == 2 && gesture == nil && work != .mouse)) {
            return DeskPose(portrait: variant, work: work, gesture: gesture)
        }
        if variant == 1 { return DeskPose(body: 11, work: work, gesture: gesture) }
        let closed = gesture?.kind == .rubEyes || gesture?.kind == .stretch || (!still && (10...11).contains(t % 62))
        let body: Int
        if closed {
            body = 3
        } else if work != .typing || still {
            body = 0
        } else if style == .cats {
            // 左右爪轮流敲键，停一拍再继续。常规 5 fps 和短动作 10 fps 保持同一节奏。
            body = [1, 2, 1, 0, 2, 1, 2, 0, 0][(t / 2) % 9]
        } else {
            body = [1, 0, 2, 0, 1, 2, 0, 0, 0][t % 9]
        }
        return DeskPose(body: body, work: work, gesture: gesture)
    }

    // 桌面、电脑和杯子都固定在舞台坐标上。只移动人物，以原画眼睛和手腕为锚点。
    func deskOffset(_ pose: DeskPose) -> CGPoint {
        guard !still else { return .zero }
        if let g = pose.gesture {
            let reach = g.reach(at: clock)
            switch g.kind {
            case .drink: return CGPoint(x: -4 * reach, y: 2 * reach)
            case .stretch: return CGPoint(x: 0, y: -5 * reach)
            case .rubEyes: return CGPoint(x: -2 * reach, y: 3 * reach)
            case .scratch: return CGPoint(x: 3 * reach, y: 0)
            }
        }
        switch pose.work {
        case .mouse where style == .cats:
            return CGPoint(x: 2 * sin(Double(tick) * 0.18), y: tick % 13 == 5 ? 1 : 0)
        case .reading:
            let scan = CGFloat(tick % 32) / 32
            return CGPoint(x: 3 + (scan < 0.8 ? scan * 5 : (1 - scan) * 20), y: 4)
        case .waiting: return CGPoint(x: -2, y: -2)
        case .thinking: return CGPoint(x: -3, y: -1)
        default: return .zero
        }
    }

    func deskHands(_ pose: DeskPose, art: Artwork, at origin: CGPoint, cup: CGPoint) {
        let chin = pose.work == .thinking && pose.body != 4 && pose.portrait != 2
        guard pose.gesture != nil || pose.work == .mouse || agent.phase == .failed || chin else { return }
        let props = art.props
        let eye = pearl ? -52.0 : -46.0
        let tones = ornaments
        let sleeve: Ink = pearl ? 0xefe1f6 : tones.dark
        func hand(_ image: CGImage, x: CGFloat, y: CGFloat, width: CGFloat, angle: CGFloat = 0, flip: Bool = false) {
            scope { ctx in
                ctx.translateBy(x: origin.x + x, y: origin.y + y)
                ctx.rotate(by: angle)
                let height = width * CGFloat(image.height) / CGFloat(image.width)
                paint(image, in: CGRect(-width / 2, -height / 2, width, height), flipped: flip)
            }
        }
        func arm(_ side: CGFloat, to x: CGFloat, _ y: CGFloat) {
            // 短袖口绕弯肘转动，肩部藏在发梢下面。
            let shoulder = CGPoint(x: origin.x + 18 * side, y: origin.y - 13)
            let wrist = CGPoint(x: origin.x + x, y: origin.y + y)
            let lift = min(1, max(0, (-y - 17) / 38))
            let elbow = CGPoint(x: origin.x + side * (22 + 17 * lift), y: origin.y - 10 - 16 * lift)
            let outline: Ink = 0x482c42
            for (width, ink) in [(25.0, outline), (22, sleeve), (15, pearl ? 0xfff8ff : tones.middle)] {
                stroke(shoulder, elbow, ink: ink, weight: width)
            }
            scope { ctx in
                let length = hypot(wrist.x - elbow.x, wrist.y - elbow.y)
                ctx.translateBy(x: wrist.x, y: wrist.y)
                ctx.rotate(by: atan2(elbow.y - wrist.y, elbow.x - wrist.x) - .pi / 2)
                let shape = CGMutablePath()
                shape.move(to: CGPoint(x: -8, y: 0))
                shape.addCurve(to: CGPoint(x: -12, y: length), control1: CGPoint(x: -9, y: length * 0.45),
                               control2: CGPoint(x: -14, y: length * 0.6))
                shape.addCurve(to: CGPoint(x: 12, y: length), control1: CGPoint(x: -11, y: length + 13),
                               control2: CGPoint(x: 11, y: length + 13))
                shape.addQuadCurve(to: CGPoint(x: 8, y: 0), control: CGPoint(x: 14, y: length * 0.6))
                shape.closeSubpath()
                fill(shape, outline)
                ctx.addPath(shape)
                ctx.setLineWidth(2.4)
                ctx.setStrokeColor(color(outline).cgColor)
                ctx.strokePath()
                scope { ctx in
                    ctx.addPath(shape)
                    ctx.clip()
                    let inks = [sleeve, pearl ? 0xfffcff : tones.middle, sleeve, pearl ? 0xb7a2cd : outline]
                    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                              colors: inks.map { color($0).cgColor } as CFArray, locations: nil)!
                    ctx.drawLinearGradient(gradient, start: CGPoint(x: -13, y: 0), end: CGPoint(x: 13, y: 0),
                                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
                rounded(CGRect(-10, -3, 20, 10), 4, outline)
                rounded(CGRect(-9, -2, 18, 8), 3, 0xfff6f1)
                rounded(CGRect(-9, 2, 18, 2), 1, 0xe5b269)
                if length > 15 { spark(x: 0, y: 14, r: 3.5, ink: 0xffd387) }
            }
        }
        if chin {
            arm(-1, to: -18, eye + 23)
            hand(props.fist, x: -15, y: eye + 16, width: 19, angle: 0.4)
            return
        }
        if pose.work == .mouse {
            let t = still ? 0 : Double(tick % 36) * .pi / 18
            let x = -17 + 4 * sin(t)
            let click = !still && [7, 11, 26].contains(tick % 36)
            let y = -6 + 1.5 * cos(t * 2) + (click ? 2 : 0)
            hand(props.mouse, x: x, y: y, width: 23, angle: 0.09 * sin(t))
            return
        }
        guard let g = pose.gesture else {
            let worry = still ? 0 : sin(min(2, clock - movement.phaseBegan) * .pi * 4) * 2
            for side: CGFloat in [-1, 1] {
                arm(side, to: 43 * side, eye + 4)
                hand(props.fingers, x: 40 * side + worry, y: eye - 9, width: 19, angle: side * 0.6, flip: side > 0)
            }
            return
        }
        let f = g.reach(at: clock)
        let wave = sin((clock - g.start) * .pi * 3) * f
        switch g.kind {
        case .drink:
            let x = (cup.x - origin.x - 3) * (1 - f) - 6 * f
            let y = (cup.y - origin.y) * (1 - f) + (eye + 25 + wave) * f
            arm(-1, to: x - 14, y + 8)
            hand(props.cup, x: x, y: y, width: 33, angle: f * 0.18)
            hand(props.grip, x: x - 12, y: y + 3, width: 16)
        case .stretch:
            for side: CGFloat in [-1, 1] {
                let x = side * (19 + 35 * f) + 2 * wave
                let y = -10 - (pearl ? 62 : 55) * f
                arm(side, to: x, y + 8)
                hand(props.palm, x: x + side * 3, y: y - 3, width: 23, angle: side * 0.4, flip: side < 0)
            }
        case .rubEyes:
            let x = -17 + wave * 3
            let y = -9 + (eye + 12) * f + wave
            arm(-1, to: x - 2, y + 7)
            hand(props.fist, x: x, y: y, width: 20, angle: 0.35)
        case .scratch:
            let x = -17 - 31 * f
            let y = -10 + (eye - 5) * f + wave * 3
            arm(-1, to: x - 3, y + 9)
            hand(props.fingers, x: x, y: y, width: 19, angle: 0.5 + 0.25 * wave)
        }
    }
}
