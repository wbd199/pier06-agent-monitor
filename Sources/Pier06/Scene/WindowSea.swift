import AppKit

/// 后窗外的水面。所有波纹共享一条海平线，在每块玻璃里连续通过。
struct WindowSea {
    static let period: Double = 12
    let bounds: CGRect
    private let water: CGPath

    // 使用场景坐标避开窗棂、海岸、帆船和窗台上的花瓶。透明的动画层不重画整间房。
    init() {
        let mask = CGMutablePath()
        for x: CGFloat in [477, 521, 950, 994] {
            mask.addRect(CGRect(x, 177, 31, 15))
        }
        mask.addRects([
            CGRect(483, 203, 25, 21), CGRect(521, 203, 31, 25),
            CGRect(573, 177, 10, 13), CGRect(573, 190, 5, 36),
            CGRect(950, 203, 31, 25), CGRect(994, 203, 10, 6),
        ])
        mask.addPath(path([
            CGPoint(x: 657, y: 177), CGPoint(x: 788, y: 177), CGPoint(x: 791, y: 196),
            CGPoint(x: 821, y: 196), CGPoint(x: 821, y: 186), CGPoint(x: 932, y: 186),
            CGPoint(x: 932, y: 207), CGPoint(x: 898, y: 204), CGPoint(x: 878, y: 210),
            CGPoint(x: 857, y: 228), CGPoint(x: 687, y: 228), CGPoint(x: 687, y: 205),
            CGPoint(x: 661, y: 205), CGPoint(x: 657, y: 196),
        ]))
        water = mask
        bounds = mask.boundingBoxOfPath.integral
    }

    // 淡化原画上固定的白色光斑，让高光随波峰移动，保留原有的蓝绿色渐变。
    private let reflection = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [color(0x00bbf6, 0), color(0x00bbf6, 0.74), color(0x00bbf6, 0)].map(\.cgColor) as CFArray,
        locations: [0, 0.5, 1])!

    func draw(at seconds: Double, lighting: StudioLighting = .day) {
        let phase = seconds.truncatingRemainder(dividingBy: Self.period) / Self.period
        let angle = phase * 2 * .pi
        let shadow = lighting.tint(0x0575cc, 0x804593, 0x111b57)
        let foam = lighting.tint(0x92f9ff, 0xffb583, 0x609cea)
        let beam = lighting.tint(0x9cfcff, 0xffb239, 0x70acff)
        let glint = lighting.tint(0xf5ffff, 0xffeb90, 0xc9eaff)
        scope { ctx in
            ctx.addPath(water)
            ctx.clip()
            if lighting.strength < 1 {
                ctx.setAlpha(1 - lighting.strength)
                ctx.drawLinearGradient(reflection, start: CGPoint(x: 720, y: 0), end: CGPoint(x: 784, y: 0), options: [])
                ctx.setAlpha(1)
            }
            // 远处波距密、波峰窄。靠近窗台时，波距、宽度和前进速度随透视一起增大。
            for row in 0..<8 {
                let seed = Double(row) * 2.4
                let depth = (Double(row) / 8 + phase).truncatingRemainder(dividingBy: 1)
                let y = 177 + 52 * depth * (0.45 + 0.55 * depth)
                let fade = min(1, min(depth, 1 - depth) * 9)
                let swell = 0.65 + depth
                let drift = 10 * sin(2 * angle + seed)
                for column in 0..<12 {
                    let offset = seed + Double(column) * 4.1
                    let x = 485 + Double(column) * 47 + 13 * sin(offset) + drift
                    let crest = y + swell * sin(3 * angle + offset)
                    let light = 0.5 + 0.5 * sin(5 * angle + offset)
                    let width = swell * (5 + 11 * light)
                    let a = fade * (0.12 + 0.36 * light)
                    ripple(ctx, x: x, y: crest + 2, radius: width, height: 2.2 * swell, ink: shadow, alpha: a * 0.7)
                    ripple(ctx, x: x, y: crest, radius: width, height: 1.6 * swell, ink: foam, alpha: a)
                    if (row + column) % 4 == 1, light > 0.8 {
                        spark(x: x, y: crest, r: 2.6 * swell, ink: 0xeaffff, alpha: fade * (light - 0.8) * 3.8)
                    }
                }
                let x = 752 + (4 + 10 * depth) * sin(seed + 3 * angle)
                let shine = 0.5 + 0.5 * cos(seed + angle * 5)
                let radius = (5 + shine * 12) * swell
                ripple(ctx, x: x, y: y, radius: radius * 1.2, height: 5 * swell,
                       ink: beam, alpha: 0.4 * fade * shine)
                ripple(ctx, x: x, y: y, radius: radius * 0.9, height: 2 * swell,
                       ink: glint, alpha: fade * (0.25 + 0.75 * shine))
                spark(x: x, y: y, r: swell * (1 + 4 * shine), ink: 0xfffee2, alpha: fade * shine)
            }
            // 船底的细浪逐圈扩开，留出船身和海岸线。
            for i in 0..<2 {
                let f = (3 * phase + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
                let w = 10 + 25 * f
                let y = 196 + 5 * f
                ctx.setStrokeColor(color(0xe0ffff, 0.68 * sin(f * .pi)).cgColor)
                ctx.setLineWidth(1.5)
                ctx.move(to: CGPoint(x: 806 - w, y: y))
                ctx.addQuadCurve(to: CGPoint(x: 806 + w, y: y), control: CGPoint(x: 806, y: y + 5))
                ctx.strokePath()
            }
        }
    }
}
