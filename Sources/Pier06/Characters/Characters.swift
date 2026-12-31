import AppKit
import Pier06Core

/// 只缓存工位上反复使用的特写和电脑。保留像素内偏移，呼吸动作仍与原稿对齐。
final class DeskImages {
    private struct Entry {
        let source: CGImage
        let offset: CGRect
        let scale: CGFloat
        let image: CGImage
        var bytes: Int { image.bytesPerRow * image.height }
    }
    private var recent = [Entry]()
    private(set) var bytes = 0
    private let limit = 2 * 1024 * 1024

    func draw(_ source: CGImage, in rect: CGRect) {
        let context = NSGraphicsContext.pen
        let pixels = context.convertToDeviceSpace(rect)
        let box = pixels.integral.inset(-1)
        let aligned = context.convertToUserSpace(box)
        let offset = rect.offsetBy(dx: -aligned.minX, dy: -aligned.minY)
        let scale = abs(context.ctm.a)
        let entry: Entry
        if let i = recent.firstIndex(where: { $0.source === source && $0.offset == offset && $0.scale == scale }) {
            entry = recent.remove(at: i)
        } else {
            guard box.width * box.height * 4 <= CGFloat(limit) / 4,
                  let image = bitmap(width: Int(box.width), height: Int(box.height), scale: scale, draw: {
                      NSGraphicsContext.pen.translateBy(x: -aligned.minX, y: -aligned.minY)
                      paint(source, in: rect)
                  }).cgImage else {
                paint(source, in: rect)
                return
            }
            entry = Entry(source: source, offset: offset, scale: scale, image: image)
            while bytes + entry.bytes > limit && !recent.isEmpty { bytes -= recent.removeFirst().bytes }
            bytes += entry.bytes
        }
        recent.append(entry)
        paint(entry.image, in: aligned, quality: .none)
    }
}

struct Actor {
    let agent: Agent
    var movement: Movement
    let outfit: Int
    let clock: Double
    let still: Bool
    var id: String { agent.id }
    let role: Role
    var style = CharacterStyle.girls
    var pearl: Bool { style == .girls && role == .pearl }
    var salt: UInt64 { memberNumber(id) }
    var spot: CGPoint { movement.point }
    // 四足跑步时头伸在身前，身体靠后一点避开扶手。绘制和鼠标命中共用同一中心。
    private var floorX: CGFloat { spot.x - (style == .cats && activity == .treadmill ? 29 : 0) }
    var desk: Int? { movement.isWalking ? nil : movement.place.seat }
    var tick: Int { still ? 0 : Int(clock * 10) + Int(salt % 479) }
    var sleeping: Bool { agent.phase == .idle && desk != nil }
    private var seatedHeight: CGFloat { agent.phase == .idle ? 110 : (pearl ? 141 : 124) }
    var height: CGFloat {
        if desk != nil { return seatedHeight }
        if let pose = catOnFloor { return pose.height }
        // 离座后沿用原画身高。地点、动作和在场人数都不改变人物比例。
        return pearl ? 162 : 154
    }
    var frame: CGRect {
        if let i = desk {
            let s = Stage.desks[i]
            let w: CGFloat = pearl ? 169 : 135
            return CGRect(s.x - w / 2 - (i > 2 ? 8 : 0), s.y - height, w, height + 5)
        }
        if let pose = catOnFloor {
            let width = pose.height * pose.size.width / pose.size.height
            return CGRect(floorX - width / 2, spot.y - pose.height, width, pose.height)
        }
        return CGRect(spot.x - height * 0.38, spot.y - height, height * 0.76, height)
    }
    var subtitle: String {
        if agent.phase == .waiting || agent.phase == .failed || agent.phase == .unknown {
            return agent.localizedAction
        }
        if movement.isWalking {
            if agent.phase == .busy { return agent.localizedAction + " · " + L("place.walk") }
            return L("place.walk")
        }
        if agent.phase == .idle { return sleeping ? L("place.nap") : movement.place.label }
        if agent.phase == .busy && movement.place.seat == nil {
            return movement.place.label + " · " + agent.localizedAction
        }
        return agent.localizedAction
    }

    func draw(_ art: Artwork, using cache: DeskImages? = nil) {
        if let i = desk { seated(i, art, cache) } else { standing(art) }
    }

    private func seated(_ index: Int, _ art: Artwork, _ cache: DeskImages?) {
        let pose = deskPose
        // 扫读和短动作的连续位移会产生大量仅用一次的亚像素位置。电脑仍可复用。
        func draw(_ image: CGImage, in box: CGRect, moving: Bool = false) {
            if let cache, !moving { cache.draw(image, in: box) } else { paint(image, in: box) }
        }
        let moving = pose.gesture != nil || pose.work == .reading || (style == .cats && pose.work == .mouse)
        let front = index >= 3
        let anchor = Stage.desks[index]
        let variant = outfit % 8
        let offset = deskOffset(pose)
        let x = anchor.x - (front ? 13 : 0) + offset.x
        let y = anchor.y + (front ? 5 : 0) + offset.y
        let drinking = pose.gesture?.kind == .drink
        if drinking {
            let cup = art.cups[index]
            rounded(CGRect(cup.x - 18, cup.y - 16, 34, 34), 6, 0xf1a55f)
            ellipse(CGRect(cup.x - 14, cup.y + 8, 27, 9), 0x974527, 0.45)
        }
        let breathing = still ? 0.0 : sin(Double(tick) * 0.23)
        let bob = (breathing > 0.3 ? 1.0 : (breathing < -0.7 ? -1.0 : 0.0)) * (sleeping ? 1.6 : 0.9)
        if style == .cats {
            let cat = catPose(pose)
            let sprite = art.cats.image(role, outfit: outfit, pose: cat)
            let w: CGFloat = sleeping ? 148 : 164
            let h = w * CGFloat(sprite.height) / CGFloat(sprite.width)
            let frame = CGRect(x - w / 2 - (sleeping ? 9 : 0), y + 7 - h, w, h)
            if sleeping && !still {
                // 趴睡时前爪贴住桌沿，呼吸只用三档高度，复用工位缓存。
                let rise = (1 - cos(1.8 * catTime)).rounded() * 1.5
                draw(sprite, in: CGRect(frame.minX, frame.minY - rise, w, h + rise))
            } else if !still, let motion = catAtDesk(cat, pose: pose) {
                motion.draw(sprite, in: frame)
            } else {
                draw(sprite, in: frame.offsetBy(dx: 0, dy: bob), moving: moving)
            }
        } else if let original = pose.portrait {
            let sprite = art.pearlPortraits[original]
            let dx: CGFloat = [0, -1, 0, -16][original]
            let dy: CGFloat = [3, 4, 7, 15][original]
            let origin = CGPoint(x: x + dx - sprite.rect.width / 2, y: y + dy - sprite.rect.height + bob)
            let rect = CGRect(origin: origin, size: sprite.rect.size)
            if drinking {
                // 白龙特写左下角也画有半只杯子。
                scope { ctx in
                    ctx.addRect(rect)
                    ctx.addRect(CGRect(origin.x + 26, origin.y + 117, 26, 27))
                    ctx.clip(using: .evenOdd)
                    paint(sprite.image, in: rect)
                }
            } else {
                draw(sprite.image, in: rect, moving: moving)
            }
            if outfit != 0 {
                PearlAccessory(outfit, pins: art.pearlPins).portrait(original, in: CGRect(origin: origin, size: sprite.rect.size))
            }
            if original <= 2 && !still && ((12...13).contains(tick % 64) || pose.gesture?.kind == .rubEyes || pose.gesture?.kind == .stretch) {
                // 特写以舞台尺寸定位眼睛，歪头的眼镜款沿镜片角度眨眼。
                let eyes: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
                    (72, 88, 105, 87), (72, 88, 105.5, 87.5), (76, 91.5, 110, 82),
                ]
                let e = eyes[original]
                let tilt = atan2(e.3 - e.1, e.2 - e.0)
                for (px, py) in [(e.0, e.1), (e.2, e.3)] {
                    scope { ctx in
                        ctx.translateBy(x: origin.x + px, y: origin.y + py)
                        ctx.rotate(by: tilt)
                        if original == 2 {
                            ellipse(CGRect(-10.6, -5.5, 21.6, 13.2), 0xffede6)
                        } else {
                            ellipse(CGRect(-11.6, -5.8, 23.2, 12.9), 0xffe2d6)
                        }
                        ctx.move(to: CGPoint(x: -7, y: 0))
                        ctx.addQuadCurve(to: CGPoint(x: 7, y: 0), control: CGPoint(x: 0, y: 4))
                        ctx.setLineCap(.round)
                        ctx.setLineWidth(1.9)
                        ctx.setStrokeColor(color(0x48293f).cgColor)
                        ctx.strokePath()
                    }
                }
            }
            if pose.tapping && original < 2 && !still {
                tap(at: CGPoint(x: x, y: y))
            }
        } else {
            let body = pose.body
            let h: CGFloat = sleeping ? 116 : (pearl ? 141 : 125)
            let sprite = art[role].seated[body]
            let originalNap = sleeping && (pearl || role == .iris)
            let w = originalNap ? h * 1.17 : h * CGFloat(sprite.width) / CGFloat(sprite.height)
            let r = CGRect(x - w / 2 - (sleeping ? 10 : 0), y - h + bob + 1, w, h)
            draw(sprite, in: r, moving: moving)
            if body == 11 && pose.tapping && !still { tap(at: CGPoint(x: x, y: y)) }
            accessory(
                art, bounds: r, variant: variant, front: true,
                glasses: body == 0 || body == 1 || body == 2 || body == 3 || body == 11)
        }
        if style == .girls && pose.work != .mouse {
            deskHands(pose, art: art, at: CGPoint(x: x, y: y + bob), cup: art.cups[index])
        }
        // 将显示器与水杯重新叠在角色前方，键盘只遮住手腕下沿。
        let screen = art.screens[index]
        if sleeping {
            scope { ctx in
                ctx.clip(to: CGRect(anchor.x - 1, anchor.y - 47, 85, 77))
                draw(screen.image, in: screen.rect)
            }
        } else if drinking {
            scope { ctx in
                ctx.clip(to: CGRect(anchor.x - 26, anchor.y - 47, 110, 77))
                draw(screen.image, in: screen.rect)
            }
        } else {
            draw(screen.image, in: screen.rect)
        }
        if style == .girls && pose.work == .mouse {
            deskHands(pose, art: art, at: CGPoint(x: x, y: y), cup: art.cups[index])
        }
        if agent.phase == .busy {
            let light: CGFloat = still ? 0.85 : 0.68 + 0.22 * CGFloat(sin(Double(tick) * 0.18))
            rounded(CGRect(anchor.x + 11, anchor.y - (front ? 36 : 29), 44, 2.6), 1.2, jade, light)
            ellipse(CGRect(anchor.x + 47, anchor.y + 3, 3.5, 3.5), jade, 0.96)
        }
    }

    private func tap(at p: CGPoint) {
        let k = tick % 10
        guard k < 7 else { return }
        let x = p.x + ((k / 2).isMultiple(of: 2) ? -10 : 0)
        let y = p.y - 6 - CGFloat(k % 3) * 1.5
        ellipse(CGRect(x - 5, y - 5, 11, 9), 0xc28577)
        ellipse(CGRect(x - 4, y - 4, 9, 7), 0xffe1cf)
        stroke(CGPoint(x: x - 1, y: y - 3), CGPoint(x: x, y: y), ink: 0xeab8a6, weight: 0.9)
    }

    private func standing(_ art: Artwork) {
        let action = activity
        let feline = catOnFloor
        var pose = 11
        var left = false
        var x = floorX
        var y = spot.y
        if movement.isWalking {
            // 帧跟实际步距绑定，低帧率时仍然走相同距离。
            let blend = movement.chairBlend
            if blend < 0.55 {
                let step = movement.strideFrame
                pose = movement.back ? 4 : step
                left = !movement.back && !(style == .cats && movement.facingFront) && movement.facingLeft
                y -= step.isMultiple(of: 2) ? 0 : 3
                if feline != nil && (movement.back || movement.facingFront) {
                    // 扣除纵向步帧底部的留白，让支撑爪踩在影子上。
                    y += 6
                    x += [0, -2.5, 0, 2.5][step]
                }
            }
            // 从椅子上起身时先面向桌面，再侧身迈步。只移动锚点，不缩放人物。
            if blend > 0, let seat = movement.shiftSeat {
                x -= (seat >= 3 ? 13 : 0) * blend
                y += (height - seatedHeight + (seat >= 3 ? 5 : 0)) * blend
            }
        } else if let action {
            switch action {
            case .coffee, .lounge: pose = 5
            case .reading: pose = 6
            case .arcade:
                pose = 9
                left = true
                y += pearl ? 7 : 0
            case .stretch: pose = cycle(6) < 4.2 ? 7 : 11
            case .treadmill:
                pose = still ? 10 : [10, 0, 1, 2][(tick / 2) % 4]
                if case .run(let step) = feline {
                    y -= [0, 3, 0, 5][step]
                } else {
                    y -= pose % 2 == 0 ? 0 : 3
                }
            case .fishing: pose = 9
            case .meeting(let i):
                pose = speaking(at: i) ? 8 : 6
                left = i == 2
            case .server(let i):
                pose = cycle(8) < 5.6 ? 4 : 9
                left = i == 1
            case .chat(let i):
                pose = (Int(clock / 2.6) + i) % 2 == 0 ? 8 : 5
                left = i == 1
            case .support(let i), .roaming(let i):
                pose = (tick / 38) % 3 == 1 ? 6 : 8
                left = i % 2 == 0
            case .exit, .desk: break
            }
            if style == .girls && !still && action != .fishing { y += (tick / 10) % 2 == 1 ? 1 : 0 }
        }
        let mug = style == .girls && role == .iris && outfit == 0 && pose == 5 && action == .coffee
        let image: CGImage
        if let feline {
            image = art.cats.image(role, outfit: outfit, pose: feline, mirrored: left)
        } else {
            image = mug ? art.irisCoffee : art[role].moving[pose]
        }
        let h = height
        let w = CGFloat(image.width) / CGFloat(image.height) * h
        let rect = CGRect(x - w / 2, y - h, w, h)
        if action == .fishing {
            fish(image: image, in: rect) {
                if feline != nil {
                    drawCatActivity(.operate, image: image, in: rect, left: false)
                } else {
                    scope { ctx in
                        ctx.translateBy(x: 2 * rect.midX, y: 0)
                        ctx.scaleBy(x: -1, y: 1)
                        onChair(image, in: rect, side: true)
                    }
                }
                ornament(art, in: rect, left: false, mug: false, profile: false, pose: pose)
            }
            return
        }
        if action != .reading && action != .arcade && action != .lounge {
            ellipse(CGRect(spot.x - height * 0.26, spot.y - 6, height * 0.52, 12), 0x73402d, 0.22)
        }
        scope { ctx in
            if let action, !still, feline == nil || action == .arcade {
                gesture(action, pose: pose, left: left, in: ctx)
            }
            if let feline, action != nil {
                drawCatActivity(feline, image: image, in: rect, left: left)
            } else if action == .reading || action == .lounge || action == .arcade {
                onChair(image, in: rect, side: left)
            } else {
                paint(image, in: rect, flipped: left)
            }
            if pose == 5 && (feline == nil || feline == .mug) { sip(in: rect, image: image, original: mug, left: left) }
            if pose == 6 && (feline == nil || feline == .book) { read(in: rect, left: left) }
            ornament(art, in: rect, left: left, mug: mug, profile: action == .treadmill, pose: pose)
        }
        switch action {
        case .reading: art.armchair.draw()
        case .treadmill: art.treadmillRail.draw()
        case .arcade: drawControls(image: image, rect: rect)
        default: break
        }
    }

    private func ornament(_ art: Artwork, in rect: CGRect, left: Bool, mug: Bool, profile: Bool, pose: Int) {
        guard style == .girls else { return }
        let w = rect.width
        let h = rect.height
        if pearl {
            guard outfit != 0 else { return }
            // 侧面的结饰比正面更接近画面中心，随侧身、跑步和镜像朝向定位。
            let u: CGFloat
            switch pose {
            case 0...3: u = 0.53
            case 9: u = 0.45
            case 10: u = 0.61
            default: u = 0.27
            }
            let pin = CGPoint(x: rect.minX + w * (left ? 1 - u : u), y: rect.minY + h * (pose == 9 ? 0.33 : 0.30))
            PearlAccessory(outfit, pins: art.pearlPins).draw(at: pin, scale: 0.84, flipped: left)
            return
        }
        let accent = CGPoint(
            x: left ? rect.maxX - w * 0.16 : rect.minX + w * (profile ? 0.36 : 0.18),
            y: rect.minY + h * 0.27)
        if outfit != 0 && mug == false {
            let variant = outfit % 8
            let size: CGFloat = 11
            switch variant {
            case 1: earmuff(at: accent, size: size)
            case 2:
                ellipse(CGRect(accent.x - size, accent.y - size, 2 * size, 2 * size), dark)
                spark(x: accent.x, y: accent.y, r: size * 0.86, ink: 0xffe2a5)
            case 3: bow(at: accent, size: size)
            case 4: flower(at: accent, size: size)
            case 5:
                for i: CGFloat in [-1, 0, 1] {
                    spark(
                        x: rect.midX + i * size * 1.4, y: rect.minY + size * (1.5 + abs(i) * 0.75), r: size * 0.95,
                        ink: dark)
                    spark(
                        x: rect.midX + i * size * 1.4, y: rect.minY + size * (1.5 + abs(i) * 0.75), r: size * 0.7,
                        ink: 0xffda7d)
                }
            case 6: bow(at: CGPoint(x: rect.midX, y: rect.minY + size * 1.5), size: size * 1.12)
            case 7:
                flower(at: accent, size: size)
                flower(at: CGPoint(x: accent.x + (left ? -14 : 14), y: accent.y - 7), size: size * 0.7)
            default: break
            }
            if outfit >= 8 {
                tierOrnament(
                    at: CGPoint(x: rect.midX + (left ? 16 : -16), y: rect.maxY - rect.height * 0.25), size: size)
            }
        }
    }

    var ornaments: (light: Ink, middle: Ink, dark: Ink) {
        switch role {
        case .pearl: return PearlAccessory.tones(for: outfit)
        case .iris: return (0xa8bcff, 0x7375dc, 0x463586)
        case .claude: return (0xffe2b7, 0xf3894e, 0x803e2c)
        case .deepSeek: return (0xc5e9ff, 0x6494de, 0x273c75)
        case .kimi: return (0xf8f6ff, 0xa3addd, 0x262953)
        case .qwen: return (0xffe7bc, 0x7386df, 0x2a387c)
        case .glm: return (0xf7f2ff, 0x7783b1, 0x282235)
        case .grok: return (0xffe4ba, 0x952940, 0x30232d)
        case .miniMax: return (0xffeee1, 0xff9285, 0xbc3e56)
        case .studio: return (0xc5f4e8, 0x49afaf, 0x24465a)
        }
    }
    private var light: Ink { ornaments.light }
    private var dark: Ink { ornaments.dark }
    private var middle: Ink { ornaments.middle }

    private func accessory(_ art: Artwork, bounds r: CGRect, variant: Int, front: Bool, glasses: Bool) {
        if pearl && !(variant == 2 && glasses) {
            guard outfit != 0 else { return }
            let pin = CGPoint(x: r.minX + r.width * 0.245, y: r.minY + r.height * 0.36)
            PearlAccessory(outfit, pins: art.pearlPins).draw(at: pin, scale: sleeping ? 0.93 : 1)
            return
        }
        let c = CGPoint(x: r.minX + r.width * 0.17, y: r.minY + r.height * (front ? 0.38 : 0.26))
        let s: CGFloat = front ? 12 : 10
        switch variant {
        case 1:
            if sleeping || !glasses { earmuff(at: c, size: s) }
        case 2:
            if glasses {
                let cy = r.minY + r.height * 0.635
                for side: CGFloat in [-1, 1] {
                    let x = r.midX + r.width * 0.129 * side
                    ellipse(CGRect(x - 12, cy - 11, 24, 22), 0xeff5ff, 0.11)
                    let frame = NSBezierPath(ovalIn: CGRect(x - 12, cy - 11, 24, 22))
                    frame.lineWidth = 1.9
                    color(0x663344).setStroke()
                    frame.stroke()
                    stroke(CGPoint(x: x - 7, y: cy - 5), CGPoint(x: x - 3, y: cy - 8), ink: 0xfff9dc, weight: 1.3)
                }
                stroke(CGPoint(x: r.midX - 5, y: cy), CGPoint(x: r.midX + 5, y: cy), ink: 0x663344, weight: 1.5)
            } else {
                bow(at: c, size: s)
            }
        case 3: bow(at: c, size: s * 1.15)
        case 4: flower(at: c, size: s * 1.1)
        case 5:
            let p = CGPoint(x: r.midX, y: r.minY + r.height * 0.17)
            for a: CGFloat in [-1, 0, 1] {
                spark(x: p.x + 12 * a, y: p.y + abs(a) * 4, r: a == 0 ? 10 : 6, ink: 0xad6b39)
                spark(x: p.x + 12 * a, y: p.y + abs(a) * 4, r: a == 0 ? 8 : 4, ink: 0xffde7e)
            }
        case 6:
            ellipse(CGRect(c.x - 13, c.y - 14, 27, 27), dark)
            ellipse(CGRect(c.x - 11, c.y - 12, 23, 23), middle)
            spark(x: c.x + 1, y: c.y, r: 9, ink: 0xffe9ae)
        case 7:
            for dx: CGFloat in [-11, 9] {
                let x = r.midX + dx
                stroke(
                    CGPoint(x: x, y: r.minY + 16), CGPoint(x: x + dx * 0.65, y: r.minY + 2), ink: dark, weight: 2)
                ellipse(CGRect(x + dx * 0.65 - 6, r.minY - 4, 12, 12), dark)
                ellipse(CGRect(x + dx * 0.65 - 4, r.minY - 2, 8, 8), light)
            }
        default: break
        }
        if outfit >= 8 {
            let p = CGPoint(x: r.midX + 8, y: r.maxY - (front ? 20 : 38))
            tierOrnament(at: p, size: s * 0.88)
        }
    }
    private func tierOrnament(at p: CGPoint, size s: CGFloat) {
        if outfit >= 16 {
            flower(at: p, size: s)
            let gold = CGPoint(x: p.x + s * 0.6, y: p.y + s * 1.5)
            stroke(p, gold, ink: dark, weight: 1.8)
            spark(x: gold.x, y: gold.y, r: s * 0.68, ink: 0xffdd83)
        } else {
            bow(at: p, size: s)
        }
    }
    private func earmuff(at p: CGPoint, size s: CGFloat) {
        ellipse(CGRect(p.x - s, p.y - s * 1.25, s * 2, s * 2.5), dark)
        ellipse(CGRect(p.x - s * 0.82, p.y - s * 1.1, s * 1.62, s * 2.15), 0xffda92)
        ellipse(CGRect(p.x - s * 0.61, p.y - s * 0.95, s * 1.21, s * 1.87), middle)
        ellipse(CGRect(p.x - s * 0.44, p.y - s * 0.72, s * 0.81, s * 0.87), light)
    }
    private func bow(at p: CGPoint, size: CGFloat) {
        for s: CGFloat in [-1, 1] {
            let a = p.x + s * size * 0.74
            ellipse(CGRect(a - size * 0.72, p.y - size * 0.8, size * 1.44, size * 1.6), dark)
            ellipse(CGRect(a - size * 0.56, p.y - size * 0.66, size * 1.12, size * 1.18), middle)
            ellipse(CGRect(a - size * 0.41, p.y - size * 0.51, size * 0.7, size * 0.43), light)
        }
        ellipse(CGRect(p.x - 5, p.y - 5, 10, 10), dark)
        ellipse(CGRect(p.x - 3, p.y - 3, 6, 6), 0xffd673)
    }
    private func flower(at p: CGPoint, size: CGFloat) {
        for i in 0..<5 {
            let angle = CGFloat(i) * CGFloat.pi * 0.4
            let x = p.x + size * 0.61 * sin(angle)
            let y = p.y + size * 0.61 * cos(angle)
            ellipse(CGRect(x - size * 0.55, y - size * 0.55, size * 1.1, size * 1.1), dark)
            ellipse(CGRect(x - size * 0.4, y - size * 0.4, size * 0.8, size * 0.8), light)
        }
        ellipse(CGRect(p.x - size * 0.36, p.y - size * 0.36, size * 0.72, size * 0.72), 0xffbd54)
    }
}
