import AppKit

/// 木板只随静态背景绘制一次。绘制在所有前景裁片之前，角色经过时接缝保持连续。
enum WoodFloor {
    private static let area = CGRect(0, 289, 1536, 610)

    static func draw() {
        scope { ctx in
            guard let mask = floorMask(ctx) else { return }
            let flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: area.minY + area.maxY)
            ctx.concatenate(flip)
            ctx.clip(to: area, mask: mask)
            ctx.concatenate(flip)

            // 固定铺法。向前景逐渐加宽，相邻排的短边交错。
            let offsets: [CGFloat] = [40, 166, 90, 212, 119, 22, 155]
            var y = area.minY, row = 0
            while y < area.maxY {
                let height = CGFloat(23 + row / 2)
                let length = 215 + CGFloat(row * 3)
                var x = -offsets[row % offsets.count], col = 0
                while x < area.maxX {
                    let seed = (row * 37 + col * 23 + row * col * 7) % 101
                    let width = length + CGFloat(seed % 37) - 18
                    plank(CGRect(x, y, width, height), seed: seed)
                    x += width
                    col += 1
                }
                y += height
                row += 1
            }
        }
    }

    // 只沿相连的地面铺板。原画的深色轮廓会隔开同色的桌面、书架和木栏。
    private static func floorMask(_ ctx: CGContext) -> CGImage? {
        let w = Int(area.width), h = Int(area.height)
        guard ctx.width == w, ctx.height >= Int(area.maxY), ctx.bitsPerPixel == 32,
              let rgba = ctx.data?.assumingMemoryBound(to: UInt8.self),
              let gray = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                   space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let mask = gray.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let stride = ctx.bytesPerRow
        let first = rgba + Int(area.minY) * stride
        memset(mask, 0, w * h)
        func open(_ x: Int, _ y: Int) -> Bool {
            guard x >= 0, x < w, mask[y * w + x] == 0 else { return false }
            let p = first + y * stride + 4 * x
            let r = Int(p[0]), g = Int(p[1]), b = Int(p[2])
            return r > 220 && (142...204).contains(g) && (87...157).contains(b)
                && (50...99).contains(r - g) && (32...78).contains(g - b)
        }
        // 工位前的走道和台阶下的露台各有一个起点，逐行展开相邻的空地。
        var spans = [(755, 670 - Int(area.minY)), (802, 881 - Int(area.minY))]
        while let (x, y) = spans.popLast() {
            guard open(x, y) else { continue }
            var left = x, right = x
            while open(left - 1, y) { left -= 1 }
            while open(right + 1, y) { right += 1 }
            memset(mask + y * w + left, 255, right - left + 1)
            for next in [y - 1, y + 1] where next >= 0 && next < h {
                var inside = false
                for i in left...right {
                    let free = open(i, next)
                    if free && !inside { spans.append((i, next)) }
                    inside = free
                }
            }
        }
        return gray.makeImage()
    }

    private static let tones: [Ink] = [0xffce80, 0xe17c36, 0xffb65c, 0xf89745, 0xffda91, 0xe58a4c, 0xffb968]
    private static let light: Ink = 0xffedb2
    private static let shadow: Ink = 0x944319

    private static func plank(_ box: CGRect, seed: Int) {
        let x = box.minX, y = box.minY, w = box.width, h = box.height
        rounded(box, 0, tones[seed % tones.count], 0.28)
        rounded(CGRect(x, y, w, 2), 0, shadow, 0.46)
        rounded(CGRect(x, y + 2, w, 2), 0, light, 0.48)
        rounded(CGRect(x, box.maxY - 3, w, 3), 0, shadow, 0.08)
        rounded(CGRect(x, y + 2, 2, h - 2), 0, shadow, 0.36)
        rounded(CGRect(x + 2, y + 3, 2, h - 4), 0, light, 0.39)
        for i in 0...2 {
            let n = (seed * (13 + 2 * i) + i * 29) % 103
            let length = CGFloat(28 + n % 63)
            let a = x + 8 + (w - length - 16) * CGFloat(n) / 103
            let b = y + 6 + (h - 11) * CGFloat(i * 12 + n % 9) / 36
            let line = CGMutablePath()
            line.move(to: CGPoint(x: a, y: b))
            line.addQuadCurve(to: CGPoint(x: a + length, y: b + 1),
                              control: CGPoint(x: a + length * 0.4, y: b - 3))
            line.addQuadCurve(to: CGPoint(x: a, y: b), control: CGPoint(x: a + length * 0.5, y: b + 1))
            fill(line, i == 1 ? light : shadow, alpha: i == 1 ? 0.4 : 0.18)
        }
        if seed.isMultiple(of: 4) {
            let k = x + 50 + (w - 100) * CGFloat(seed % 43) / 43
            let v = box.midY + CGFloat(seed % 7) - 2
            let radius = CGFloat(9 + seed % 9)
            for dir: CGFloat in [-1, 1] {
                let arc = CGMutablePath()
                arc.move(to: CGPoint(x: k - 43, y: v + dir * 2))
                arc.addCurve(to: CGPoint(x: k + 42, y: v + dir * 2),
                             control1: CGPoint(x: k - 6, y: v + dir * 4),
                             control2: CGPoint(x: k - 8, y: v + dir * 11))
                arc.addQuadCurve(to: CGPoint(x: k - 43, y: v + dir * 2),
                                 control: CGPoint(x: k, y: v + dir * 7))
                fill(arc, shadow, alpha: 0.18)
            }
            ellipse(CGRect(k - radius, v - 2, 2 * radius, 5), light, 0.50)
            ellipse(CGRect(k - radius * 0.7, v - 2, radius, 4), shadow, 0.45)
        }
    }
}
