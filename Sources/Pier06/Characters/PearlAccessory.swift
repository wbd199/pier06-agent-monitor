import AppKit

/// 白龙娘沿用原画里的银发、金边与紫灰阴影。每套配饰在各种动作中共用一种主色。
struct PearlAccessory {
    typealias Tones = (light: Ink, middle: Ink, dark: Ink)
    private static let colors: [Tones] = [
        (0xf0e6f7, 0x9576ac, 0x604767), (0xd5e8fc, 0x7799c8, 0x44557f),
        (0xf1d6eb, 0x9a628c, 0x634161), (0xffe0df, 0xd37c92, 0x804158),
        (0xd6f0e6, 0x4c9996, 0x345f66), (0xc3e7ff, 0x4e78a8, 0x374368),
        (0xffdfd3, 0xc57b67, 0x753f45), (0xe1dbff, 0x817ac0, 0x50486d),
    ]
    typealias PinCache = NSCache<NSNumber, CGImage>
    private let pins: PinCache
    private let outfit: Int
    let tones: Tones

    init(_ outfit: Int, pins: PinCache) {
        self.outfit = outfit
        self.pins = pins
        tones = Self.tones(for: outfit)
    }

    static func tones(for outfit: Int) -> Tones {
        // 逐列为同款配饰挑选不同色相。小号工位上的相邻蓝紫、粉橘容易混在一起。
        let swatches = [
            0, 1, 2, 3, 4, 5, 6, 7,
            5, 6, 7, 0, 1, 2, 4, 3,
            3, 4, 5, 6, 2, 0, 1, 4,
        ]
        return colors[swatches[outfit % swatches.count]]
    }

    // 特写以原图局部像素为坐标。只给材质上色，亮部、眼睛、金边和外轮廓来自原画。
    func portrait(_ pose: Int, in r: CGRect) {
        switch pose {
        case 1:
            scope { ctx in
                ctx.translateBy(x: r.minX, y: r.minY)
                ctx.scaleBy(x: r.width / 582, y: r.height / 501)
                ctx.setBlendMode(.multiply)
                ctx.move(to: CGPoint(x: 177, y: 145))
                ctx.addCurve(to: CGPoint(x: 403, y: 145), control1: CGPoint(x: 229, y: 81),
                             control2: CGPoint(x: 351, y: 81))
                ctx.setLineWidth(23)
                ctx.setStrokeColor(color(tones.middle, 0.79).cgColor)
                ctx.strokePath()
                for cup in [CGRect(80, 213, 62, 104), CGRect(440, 213, 61, 103)] {
                    scope { lens in
                        lens.addEllipse(in: cup)
                        lens.clip()
                        lens.setAlpha(0.9)
                        shade(cup, [tones.light, tones.middle, tones.middle])
                    }
                }
            }
        case 2:
            scope { ctx in
                ctx.translateBy(x: r.minX, y: r.minY)
                ctx.scaleBy(x: r.width / 586, y: r.height / 503)
                ctx.setLineCap(.round)
                ctx.setStrokeColor(color(tones.dark, 0.87).cgColor)
                ctx.setLineWidth(8)
                ctx.move(to: CGPoint(x: 301, y: 308))
                ctx.addQuadCurve(to: CGPoint(x: 335, y: 303), control: CGPoint(x: 317, y: 292))
                ctx.strokePath()
                for rim in [CGRect(212, 282, 92, 68), CGRect(332, 253, 81, 68)] {
                    scope { lens in
                        lens.translateBy(x: rim.midX, y: rim.midY)
                        lens.rotate(by: -0.28)
                        let oval = CGRect(-rim.width / 2, -rim.height / 2, rim.width, rim.height)
                        lens.strokeEllipse(in: oval)
                        lens.setLineWidth(4.5)
                        lens.addEllipse(in: oval)
                        lens.replacePathWithStrokedPath()
                        lens.clip()
                        shade(oval, [tones.dark, tones.middle, tones.middle, 0xf8d8a5])
                    }
                }
            }
        case 3: draw(at: CGPoint(x: r.minX + r.width * 0.24, y: r.minY + r.height * 0.44), scale: 0.9)
        default: draw(at: CGPoint(x: r.minX + r.width * 0.26, y: r.minY + r.height * 0.36))
        }
    }

    // 只缓存用到的发饰，动画帧沿用同一张小图。角色转向时连同发饰镜像。
    func draw(at point: CGPoint, scale: CGFloat = 1, flipped: Bool = false) {
        guard outfit != 0 else { return }
        let key = NSNumber(value: outfit)
        let pin: CGImage
        if let ready = pins.object(forKey: key) {
            pin = ready
        } else {
            let tile = bitmap(width: 144, height: 144, scale: 3) {
                let ctx = NSGraphicsContext.pen
                ctx.translateBy(x: 24, y: 24)
                ctx.setLineJoin(.round)
                ctx.setLineCap(.round)
                ctx.rotate(by: -0.26)
                switch outfit % 8 {
                case 0: outfit >= 16 ? flower() : ribbon()
                case 1: jewel(CGRect(-9.5, -13, 19, 26))
                case 2: drop()
                case 3: ribbon()
                case 4: flower()
                case 5: stars()
                case 6:
                    jewel(CGRect(-12, -12, 24, 24))
                    spark(x: 0, y: 0, r: 6, ink: 0xfff3c2)
                default:
                    for dx: CGFloat in [-7, 7] {
                        stroke(CGPoint(x: dx, y: -8), CGPoint(x: dx - 5, y: 12), ink: 0x73515a, weight: 3)
                        stroke(CGPoint(x: dx, y: -8), CGPoint(x: dx - 5, y: 12), ink: 0xffd48d, weight: 1.5)
                        jewel(CGRect(dx - 6, -11, 12, 13))
                    }
                }
            }
            guard let image = tile.cgImage else { return }
            pin = image
            pins.setObject(pin, forKey: key)
        }
        let radius = 24 * scale
        paint(pin, in: CGRect(point.x - radius, point.y - radius, radius * 2, radius * 2), flipped: flipped)
    }

    private func shade(_ rect: CGRect, _ inks: [Ink]) {
        let colors = inks.map { color($0).cgColor } as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: colors, locations: nil) else { return }
        NSGraphicsContext.pen.drawLinearGradient(
            gradient, start: CGPoint(x: rect.midX, y: rect.minY), end: CGPoint(x: rect.midX, y: rect.maxY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private func enamel(_ shape: CGPath, _ inks: [Ink], edge: Ink, width: CGFloat = 1.2) {
        scope { ctx in
            ctx.addPath(shape)
            ctx.clip()
            shade(shape.boundingBoxOfPath, inks)
        }
        let ctx = NSGraphicsContext.pen
        ctx.addPath(shape)
        ctx.setLineWidth(width)
        ctx.setStrokeColor(color(edge).cgColor)
        ctx.strokePath()
    }

    private func jewel(_ r: CGRect, pearl: Bool = false) {
        enamel(CGPath(ellipseIn: r, transform: nil), [0xfff4c8, 0xe7a551, 0xffed9e, 0xbb8039], edge: 0x684450)
        let inset = r.inset(r.width * 0.12)
        let colors: [Ink] = pearl ? [0xfffdf2, 0xffedc5, 0xde9163] : [tones.light, tones.middle, tones.dark]
        enamel(CGPath(ellipseIn: inset, transform: nil), colors, edge: pearl ? 0xa87149 : tones.dark, width: 0.8)
        ellipse(CGRect(r.minX + r.width * 0.26, r.minY + r.height * 0.19, r.width * 0.31, r.height * 0.24),
                0xfffefb, 0.88)
    }

    private func ribbon() {
        for side: CGFloat in [-1, 1] {
            scope { ctx in
                ctx.scaleBy(x: side, y: 1)
                let tail = path([CGPoint(x: 1, y: -2), CGPoint(x: 11, y: 2), CGPoint(x: 13, y: 15),
                                 CGPoint(x: 8, y: 12), CGPoint(x: 5, y: 17)])
                enamel(tail, [tones.dark, tones.middle, tones.light], edge: tones.dark)
                let loop = CGMutablePath()
                loop.move(to: CGPoint(x: 1, y: -2))
                loop.addCurve(to: CGPoint(x: 16, y: -8), control1: CGPoint(x: 10, y: -13),
                              control2: CGPoint(x: 16, y: -13))
                loop.addQuadCurve(to: CGPoint(x: 14, y: 6), control: CGPoint(x: 20, y: 3))
                loop.addQuadCurve(to: CGPoint(x: 0, y: 3), control: CGPoint(x: 9, y: 9))
                loop.closeSubpath()
                enamel(loop, [tones.light, tones.middle, tones.middle, tones.dark], edge: tones.dark)
                stroke(CGPoint(x: 3, y: 0), CGPoint(x: 11, y: -3), ink: tones.dark, weight: 1.3, alpha: 0.7)
                stroke(CGPoint(x: 4, y: 2), CGPoint(x: 10, y: 3), ink: tones.light, weight: 1, alpha: 0.8)
                stroke(CGPoint(x: 9, y: -7), CGPoint(x: 13, y: -9), ink: 0xfff2ea, weight: 1.3, alpha: 0.9)
            }
        }
        jewel(CGRect(-4.5, -5, 9, 10), pearl: true)
    }

    private func flower() {
        for i in 0..<5 {
            scope { ctx in
                ctx.rotate(by: CGFloat(i) * .pi * 0.4)
                let petal = CGMutablePath()
                petal.move(to: CGPoint(x: 0, y: 0))
                petal.addCurve(to: CGPoint(x: 0, y: -14), control1: CGPoint(x: -7, y: -4),
                               control2: CGPoint(x: -9, y: -16))
                petal.addCurve(to: CGPoint(x: 0, y: 0), control1: CGPoint(x: 9, y: -17),
                               control2: CGPoint(x: 7, y: -5))
                enamel(petal, [tones.light, tones.middle, tones.dark], edge: tones.dark)
                stroke(CGPoint(x: 0, y: -5), CGPoint(x: -1, y: -9), ink: tones.light, weight: 1, alpha: 0.65)
            }
        }
        jewel(CGRect(-4.8, -4.8, 9.6, 9.6), pearl: true)
    }

    private func drop() {
        let gem = CGMutablePath()
        gem.move(to: CGPoint(x: 0, y: -14))
        gem.addCurve(to: CGPoint(x: 0, y: 12), control1: CGPoint(x: -10, y: -5), control2: CGPoint(x: -16, y: 11))
        gem.addCurve(to: CGPoint(x: 0, y: -14), control1: CGPoint(x: 16, y: 11), control2: CGPoint(x: 10, y: -5))
        let ctx = NSGraphicsContext.pen
        ctx.addPath(gem)
        ctx.setLineWidth(5)
        ctx.setStrokeColor(color(0x75464f).cgColor)
        ctx.strokePath()
        enamel(gem, [tones.light, tones.middle, tones.dark], edge: 0xffdb80, width: 2.6)
        ellipse(CGRect(-5, -4, 4.7, 7), 0xfff7ed, 0.83)
        ellipse(CGRect(0, 6, 5, 2.5), tones.light, 0.78)
    }

    private func stars() {
        for n: CGFloat in [-1, 1, 0] {
            let x = 12 * n, y = abs(n) * 3
            let r: CGFloat = n == 0 ? 13 : 7
            spark(x: x, y: y, r: r + 1, ink: 0x704638)
            spark(x: x, y: y, r: r - 1, ink: 0xffdb7c)
        }
        let cut = path([CGPoint(x: 0, y: -14), CGPoint(x: -10.5, y: 0),
                        CGPoint(x: 0, y: 14), CGPoint(x: 10.5, y: 0)])
        let ctx = NSGraphicsContext.pen
        ctx.addPath(cut)
        ctx.setLineWidth(3.3)
        ctx.setStrokeColor(color(0x76504a).cgColor)
        ctx.strokePath()
        enamel(cut, [tones.light, tones.middle, tones.middle, tones.dark], edge: 0xffdf91, width: 1.4)
        spark(x: -1, y: -2, r: 3.7, ink: 0xfff9df)
    }
}
