import AppKit

/// 栈桥旁的浅水。遮罩仅在载入原画时建立，所有绘制仍在原有动画层上。
final class PierWater {
    // 只留当前分辨率的一张灰度图。保留窗口对齐前的变换，避免岸线移动半个像素。
    private var scaled: (area: CGRect, mask: CGImage)?
    func clearCache() { scaled = nil }

    private func clip(_ ctx: CGContext) {
        let pixels = ctx.convertToDeviceSpace(Self.bounds)
        let box = pixels.integral
        let area = pixels.offsetBy(dx: -box.minX, dy: -box.minY)
        if scaled?.area != area, box.width * box.height <= 1024 * 1024,
           let gray = CGContext(data: nil, width: Int(box.width), height: Int(box.height), bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                bitmapInfo: CGImageAlphaInfo.none.rawValue) {
            gray.translateBy(x: -box.minX, y: -box.minY)
            gray.concatenate(ctx.ctm)
            gray.clip(to: Self.bounds, mask: mask)
            gray.setFillColor(gray: 1, alpha: 1)
            gray.fill(Self.bounds.inset(-3))
            if let image = gray.makeImage() { scaled = (area, image) }
        }
        if let scaled, scaled.area == area {
            let original = ctx.ctm
            ctx.concatenate(original.inverted())
            ctx.clip(to: box, mask: scaled.mask)
            ctx.concatenate(original)
        } else {
            ctx.clip(to: Self.bounds, mask: mask)
        }
    }

    static let bounds = CGRect(0, 900, 1536, 106)
    private let mask: CGImage

    init(background: CGImage) throws {
        let width = Int(Self.bounds.width), height = Int(Self.bounds.height)
        guard let source = background.cropping(to: Self.bounds),
              let rgba = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                   bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let gray = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                   bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                   bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let input = rgba.data?.assumingMemoryBound(to: UInt8.self),
              let output = gray.data?.assumingMemoryBound(to: UInt8.self)
        else { throw ArtError.missing(L("art.water")) }
        rgba.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        for i in 0..<(width * height) {
            // 仅取原画中青蓝色的水。木桩、岩石、白色泡沫及半透明外沿保持原样。
            let r = Int(input[4 * i]), g = Int(input[4 * i + 1])
            let b = Int(input[4 * i + 2]), a = Int(input[4 * i + 3])
            let blue = min(g - r, b - r)
            output[i] = UInt8(clamping: min((blue - 36) * 5, (a - 236) * 20))
        }
        // 青苔和水面可能同色。用桩脚和礁石的弧形水线再扣掉上方的实体。
        gray.translateBy(x: 0, y: Self.bounds.maxY)
        gray.scaleBy(x: 1, y: -1)
        gray.setFillColor(gray: 0, alpha: 1)
        for (x, y, radius) in Self.contacts {
            let bend = radius * 0.23 + 2
            gray.move(to: CGPoint(x: x - radius, y: Self.bounds.minY))
            gray.addLine(to: CGPoint(x: x - radius, y: y - bend))
            gray.addQuadCurve(to: CGPoint(x: x + radius, y: y - bend), control: CGPoint(x: x, y: y + bend))
            gray.addLine(to: CGPoint(x: x + radius, y: Self.bounds.minY))
            gray.fillPath()
        }
        guard let image = gray.makeImage() else { throw ArtError.missing(L("art.water")) }
        mask = image
    }

    func draw(at seconds: Double, lighting: StudioLighting = .day, composite: Bool = false) {
        let phase = seconds.truncatingRemainder(dividingBy: WindowSea.period) / WindowSea.period
        let brightness = 1 - 0.55 * lighting.night - 0.18 * lighting.dusk
        reflections(phase: phase, brightness: brightness)
        scope { ctx in
            ctx.setAlpha(brightness)
            // 图像遮罩在 Quartz 中的垂直方向与场景相反，裁切后恢复舞台坐标。
            let flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: Self.bounds.minY + Self.bounds.maxY)
            ctx.concatenate(flip)
            if composite { clip(ctx) } else { ctx.clip(to: Self.bounds, mask: mask) }
            ctx.concatenate(flip)
            surface(ctx, phase: phase)
            breakers(ctx, phase: phase)
        }
    }

    // 原画里九处白色高光位于明水区，单独调低背浪一侧的亮度，白色浪花不参与。
    private static let glints: [(Double, Double)] = [
        (305, 970), (401, 954), (418, 979), (565, 987), (685, 976),
        (849, 976), (974, 979), (1119, 974), (1129, 954),
    ]
    private let shade = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [color(0x0096ad), color(0x00acb8, 0.79), color(0x00a7b1, 0)].map(\.cgColor) as CFArray,
        locations: [0, 0.46, 1])!

    private func reflections(phase: Double, brightness: CGFloat) {
        for (x, y) in Self.glints {
            let swell = phase * 6 * .pi + 0.03 * x + 0.4 * y
            scope { ctx in
                ctx.translateBy(x: x, y: y)
                ctx.scaleBy(x: 2.4, y: 1)
                ctx.setAlpha(brightness * (0.45 + 0.43 * cos(swell)))
                ctx.drawRadialGradient(shade, startCenter: .zero, startRadius: 0, endCenter: .zero,
                                       endRadius: 8, options: [])
            }
        }
    }

    private func surface(_ ctx: CGContext, phase: Double) {
        let angle = phase * 2 * .pi
        for row in 0..<6 {
            let d = (Double(row) / 6 + 1 - phase).truncatingRemainder(dividingBy: 1)
            let y = 905 + 97 * d
            let fade = min(1, d * 3, (1 - d) * 7)
            let seed = Double(row) * 2.4
            for col in 0..<20 {
                let k = Double(col) * 3.7 + seed
                let x = 40 + Double(col) * 77 + 19 * sin(k) + 18 * sin(2 * angle + seed)
                let crest = y + 3.5 * sin(x * 0.024 + 2 * angle + seed) + 1.5 * sin(3 * angle + k)
                let light = 0.5 + 0.5 * sin(k + 4 * angle)
                let width = (12 + 20 * light) * (0.7 + d * 0.6)
                let alpha = fade * (0.18 + 0.4 * light)
                ripple(ctx, x: x, y: crest + 3, radius: width + 5, height: 5, ink: 0x00527c, alpha: alpha * 0.82)
                ripple(ctx, x: x, y: crest, radius: width, height: 3.4, ink: 0x53ffeb, alpha: alpha)
                if light > 0.62 {
                    let shine = fade * (light - 0.62) / 0.38
                    let cx = x + width * 0.3 * sin(k + 3 * angle)
                    ripple(ctx, x: cx, y: crest, radius: width * 0.5, height: 2, ink: 0xe6fff9, alpha: shine)
                    if (row + col) % 3 == 0 {
                        spark(x: cx, y: crest, r: 3 + 4.5 * shine, ink: 0xfff6bb, alpha: shine)
                    }
                }
            }
        }
    }

    // 各桩脚与石滩接触水面的位置，沿入水轮廓向外扩散。
    private static let contacts: [(x: Double, y: Double, radius: Double)] = [
        (30, 915, 12), (57, 934, 18), (107, 969, 46), (174, 985, 47), (223, 962, 22),
        (254, 943, 20), (346, 935, 19), (446, 943, 18),
        (485, 983, 24), (619, 971, 22), (767, 983, 24), (915, 971, 22), (1049, 983, 24),
        (1087, 943, 18), (1178, 935, 19), (1232, 975, 41), (1284, 943, 20),
        (1363, 983, 48), (1428, 968, 48), (1479, 934, 18), (1506, 915, 12),
    ]

    private func breakers(_ ctx: CGContext, phase: Double) {
        ctx.setLineCap(.round)
        for (x, y, radius) in Self.contacts {
            let f = (3 * phase + x / 330).truncatingRemainder(dividingBy: 1)
            let strength = sin(.pi * f)
            let width = radius * (0.92 + 0.42 * f)
            let bottom = y + 1 + 11 * f
            let bend = width * 0.23 + 2
            ctx.move(to: CGPoint(x: x - width, y: bottom - bend))
            ctx.addQuadCurve(to: CGPoint(x: x + width, y: bottom - bend),
                             control: CGPoint(x: x, y: bottom + bend))
            ctx.setStrokeColor(color(0xd0fff9, 0.69 * strength).cgColor)
            ctx.setLineWidth(2.6 - f)
            ctx.strokePath()
        }
    }
}
