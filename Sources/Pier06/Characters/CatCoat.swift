import CoreGraphics
import Pier06Core

/// 沿用原画的轮廓、表情和道具。0 号保留原始毛色，所有花纹共用同一套瞳色。
struct CatCoat {
    let breed: CatBreed
    let fur, mark, light: Ink
    private let mint: Bool

    init(_ role: Role) {
        mint = role == .studio
        (breed, fur, mark, light) = switch role {
        case .pearl:    (.khaoManee, 0xffede9, 0xa39ac3, 0xaea4d1)
        case .iris:     (.ragdoll, 0x7062b4, 0x453878, 0xfbeef0)
        case .claude:   (.bengal, 0xffa756, 0x964939, 0xffe6cd)
        case .deepSeek: (.russianBlue, 0x5264ac, 0x343875, 0xa4b9ff)
        case .kimi:     (.siamese, 0xffebdc, 0x644a68, 0xa17c95)
        case .qwen:     (.scottishFold, 0xb5bdfc, 0x595bb1, 0xffeee8)
        case .glm:      (.bobtail, 0x53415b, 0x887189, 0xffefe8)
        case .grok:     (.selkirk, 0xffd58e, 0x4b3950, 0xfff4e4)
        case .miniMax:  (.devon, 0xf8998c, 0xbe5866, 0xffefe7)
        case .studio:   (.khaoManee, 0x8cdaca, 0x397f8b, 0xe0ffed)
        }
    }

    // 用额心与脸宽定位纹路，随侧身、低头和歪头一起旋转。坐姿与工位特写分别标定。
    private struct Head {
        var x, y, radius, tilt: Float
        init(_ x: Float, _ y: Float, _ radius: Float, _ tilt: Float) {
            self.x = x
            self.y = y
            self.radius = radius
            self.tilt = tilt
        }
    }

    private func head(_ index: Int) -> Head {
        let upright = breed == .ragdoll || breed == .scottishFold
        let tilt: Float = upright ? -0.04 : -0.26
        let short = breed == .bobtail
        let center: Float = upright ? 0.51 : 0.45
        let level: Float = breed == .scottishFold ? 0.04 : breed == .selkirk ? 0.13 : 0.21
        let head: Head
        switch index {
        case 30:
            return switch breed {
            case .khaoManee: Head(0.60, 0.18, 0.33, -0.29)
            case .ragdoll: Head(0.35, 0.19, 0.31, 0.2)
            case .bengal: Head(0.32, 0.46, 0.27, 0.16)
            case .russianBlue: Head(0.60, 0.21, 0.34, -0.29)
            case .siamese: Head(0.28, 0.22, 0.29, 0)
            case .scottishFold: Head(0.29, 0.09, 0.28, 0.12)
            case .bobtail: Head(0.29, 0.18, 0.37, -0.38)
            case .selkirk: Head(0.37, 0.08, 0.36, 0)
            case .devon: Head(0.38, 0.18, 0.34, 0.22)
            }
        case 12...15: head = Head(0.72, 0.14, 0.29, -0.2)
        case 16: head = Head(0.51, 0.21, 0.45, tilt)
        case 17: head = Head(0.5, 0.12, 0.49, 0)
        case 18...20: head = Head(short ? 0.51 : 0.62, 0.13, short ? 0.39 : 0.35, -0.3)
        case 21: head = Head(0.65, short ? 0.27 : 0.44, 0.33, tilt)
        case 22, 23: head = Head(short ? 0.51 : 0.61, 0.12, short ? 0.45 : 0.37, index == 23 ? -0.03 : tilt / 2)
        case 24, 26: head = Head(0.54, 0.14, 0.33, -0.35)
        case 25: head = Head(0.51, 0.09, 0.32, 0)
        default:
            let lean = [4, 5, 11, 27].contains(index)
            let straight = (7...9).contains(index) || index == 29
            return Head(straight ? 0.50 : lean ? 0.45 : center, level,
                        [9, 11, 29].contains(index) ? 0.45 : 0.5,
                        straight ? (upright ? 0 : -0.10) : lean ? tilt - 0.10 : tilt)
        }
        var adjusted = head
        if breed == .scottishFold { adjusted.y -= 0.08 }
        if breed == .selkirk { adjusted.y -= 0.04 }
        if breed == .ragdoll && index != 24 && index != 26 { adjusted.tilt *= 0.52 }
        return adjusted
    }

    /// 纹路用相对脸宽表示。负坐标在左，耳尖在额心上面，眼睛在下面约 0.7 处。
    private func marking(_ number: Int, x: Float, y: Float) -> (edge: Float, pale: Bool) {
        let u = abs(x)
        let bars = max(0.079 - abs(x), 0.067 - abs(u - 0.28))
        switch number {
        case 0: return (0.57 - u - abs(y - 0.06) * 1.3, false)
        case 1: return (min(-x - 0.22 - y * 0.42, 0.18 - y - x * 0.38), false)
        case 2: return (min(u - 0.37, -y - 0.11 + u * 0.65), false)
        case 3: return (min(bars, 0.46 - y - u * 0.36, y + 0.06), false)
        case 4: return (0.56 - hypot(x - 0.78, y - 0.43), false)
        case 5: return (min(u - 0.02 - y * 0.74, 0.47 + u * 0.34 - y), false)
        case 6: return (min(0.38 - u + y * 0.13, 0.77 - y), true)
        default: return (0.13 - abs(y - 0.38 + 0.30 * cos(x * 5)), false)
        }
    }

    private func tabby(_ number: Int, x: Float, y: Float) -> (edge: Float, pale: Bool) {
        let u = abs(x)
        switch number {
        case 0: return (min(0.45 - y, 0.41 - u - 0.40 * y), false)
        case 1: return (min(0.78 - y, 0.20 + y * 0.12 - abs(x + 0.03)), true)
        case 2: return (max(0.094 - hypot(x + 0.35, y - 0.23), 0.10 - hypot(x + 0.08, y - 0.37),
                            0.11 - hypot(x - 0.18, y - 0.18), 0.088 - hypot(x - 0.37, y - 0.34)), false)
        case 3: return (min(0.91 - hypot(x + 0.82, y - 0.09), -x - 0.06 - y * 0.14), false)
        case 4: return (min(0.61 - u, 0.075 - abs(y - 0.32 - 0.16 * cos(u * 9))), false)
        case 5: return (0.50 + 0.12 * u - y, false)
        case 6: return (min(0.50 - hypot(x + 0.55, y - 0.32), 0.82 - y), true)
        default: return (min(0.45 - y, 0.105 - abs(u - 0.18 - y * 0.37)), false)
        }
    }

    private func pigment(_ n: Int, x: Float, y: Float) -> (edge: Float, pale: Bool) {
        let u = abs(x)
        switch breed {
        case .bengal, .scottishFold: return tabby(n, x: x, y: y)
        case .ragdoll, .bobtail, .devon:
            switch n {
            case 1: return (0.15 + 0.65 * y - u, true)
            case 2: return (0.38 - hypot(x - 0.34, y - 0.12), true)
            case 3: return (0.40 - y - 0.31 * u, false)
            case 4: return (0.49 - hypot(x + 0.52, y - 0.50), true)
            case 5: return (min(u - 0.15 * y, 0.42 + u * 0.38 - y), false)
            default: return marking(n, x: x, y: y)
            }
        case .selkirk:
            switch n {
            case 1: return (0.44 - hypot(x - 0.77, y - 0.13), false)
            case 2: return (0.21 - hypot(x - 0.44, y - 0.28), false)
            case 3: return (0.31 - hypot(x - 0.18, y - 0.14), false)
            case 4: return (0.6 - hypot(x - 0.82, y - 0.44), false)
            default: return marking(n, x: x, y: y)
            }
        case .siamese:
            switch n {
            case 1: return (0.46 - hypot(x, y - 0.39), false)
            case 2: return (0.42 - hypot(u - 0.69, y - 0.27), false)
            default: return marking(n, x: x, y: y)
            }
        case .russianBlue: return tabby(n, x: x, y: y)
        case .khaoManee: return marking(n, x: x, y: y)
        }
    }

    // 原稿有些动作只画了金眼。保留原有眼形与眉毛，粉金色收在瞳仁下缘。
    func shadeEyes(_ ctx: CGContext, index: Int, mirrored: Bool) {
        guard breed == .ragdoll, let eyes = CatBreed.ragdollEyes(index),
              let bytes = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return }
        let radius = index < 12 || index == 27 ? 6 : 5
        let stride = ctx.bytesPerRow
        func tint(_ center: (Int, Int), pink: Bool) {
            let (x, y) = center
            guard x >= radius, y >= radius, x + radius < ctx.width, y + radius < ctx.height else { return }
            let ink = SIMD3<Float>(35, 15, 45)
            let iris = pink ? SIMD3<Float>(188, 83, 123) : SIMD3<Float>(192, 120, 51)
            for dy in -radius...radius {
                let light = min(1, max(0, Float(dy) * 2 / Float(radius)))
                for dx in -radius...radius where dx * dx + dy * dy <= radius * radius {
                    let pixel = bytes + (y + dy) * stride + (x + dx) * 4
                    let red = Float(pixel[0])
                    guard red > 60, red > Float(pixel[2]) else { continue }
                    let rgb = ink + (iris - ink) * light * ((red - 60) / 195)
                    pixel[0] = UInt8(rgb.x)
                    pixel[1] = UInt8(rgb.y)
                    pixel[2] = UInt8(rgb.z)
                }
            }
        }
        tint(eyes.left, pink: !mirrored)
        tint(eyes.right, pink: mirrored)
    }

    func color(_ ctx: CGContext, outfit: Int, index: Int, rect: CGRect, flip: Bool, mirrored: Bool) {
        guard (outfit != 0 || mint), let bytes = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return }
        let h = head(index)
        let radius = h.radius * Float(rect.width)
        let rear = index == 17 || index == 25
        let reverse = (mirrored != flip) != rear
        let n = outfit % 8, group = outfit / 8
        func rgb(_ color: Ink) -> SIMD3<Float> {
            SIMD3(Float(color >> 16), Float(color >> 8 & 255), Float(color & 255))
        }
        let base = rgb(fur), dark = rgb(mark), pale = rgb(light)
        let isTabby = breed == .bengal || breed == .scottishFold
        let body = (12...26).contains(index) || index == 30
        let walk = (12...15).contains(index)
        let width = ctx.width
        for row in Int(rect.minY)..<Int(rect.maxY) {
            let v = Float(row - Int(rect.minY)) / Float(rect.height)
            let dy = (v - h.y) * Float(rect.height) / radius
            for column in Int(rect.minX)..<Int(rect.maxX) {
                let p = bytes + (row * width + column) * 4
                guard p[3] > 232 else { continue }
                let r = Float(p[0]), g = Float(p[1]), b = Float(p[2])
                // 保留原图深色描边、五官、耳内粉色、腮红和道具的颜色。
                if r < 59 || g < 36 || g > r + 48 || (r < 80 && breed != .bobtail && breed != .russianBlue) { continue }
                let t = Float((flip ? width - 1 - column : column) - Int(rect.minX)) / Float(rect.width)
                let dx = (t - h.x) / h.radius
                let x = (dx + dy * h.tilt) * (reverse ? -1 : 1)
                let y = dy - dx * h.tilt
                let u = abs(x)
                let pixel = SIMD3(r, g, b)
                var value = mint ? pixel * base / 255 : pixel
                if breed == .devon {
                    if u > 0.37 + max(0, y * 0.65) || y > 0.65 && g < 160 { continue }
                } else if breed == .siamese && r < 180 && y < 0.27 {
                    continue
                } else if breed == .ragdoll {
                    if r > g + 28 || (y > 0.35 && u < 0.52 && r > b) { continue }
                } else if r - g > 35 && b > g - 25 && g > 117 { continue }
                if outfit != 0 && u < 1.01 && y > -0.55 && y < 1.04 {
                    var (edge, white) = pigment(n, x: group == 2 ? -x : x, y: y)
                    if group == 1 {
                        let cheek = min(0.075 - abs(y - 0.47 - u * 0.09), u - 0.53)
                        if cheek > -0.03 { (edge, white) = (cheek, true) }
                    } else if group == 2 {
                        let spot = 0.185 - hypot(x + 0.55, y - 0.37)
                        if spot > -0.03 { (edge, white) = (spot, !white) }
                    }
                    // 先还原原画的虎斑底毛，再画新的额纹，避免原来的三道纹透出来。
                    if isTabby && u < 0.53 && y < 0.50 && y > -0.15 && r > 90 {
                        let stripe: Float = breed == .bengal ? (247 - r) / 42 : (181 - r) / 24
                        let color = breed == .bengal ? SIMD3<Float>(251, 163, 88) : base
                        value += (color - value) * min(1, max(0, stripe)) * min(1, (0.5 - y) * 12)
                    }
                    if edge > -0.03 {
                        let shade = max(0.87, min(1.02, 0.83 + 0.17 * value.x / base.x))
                        let dye = (white ? pale : dark) * shade
                        let coverage = min(1, 0.50 + edge * 16, (1.04 - y) * 10)
                        value += (dye - value) * coverage
                    }
                } else if body && outfit != 0 && !rear && index != 16 {
                    if breed == .khaoManee && t < (walk ? 0.24 : 0.30 + 0.04 * sin(v * 8)) {
                        let stroke = abs(v - 0.85 + t * 0.65)
                        if (n == 1 && v < (walk || index == 21 ? 0.26 : 0.50)) ||
                           (n == 2 && sin(v * 45) > 0 && v < 0.57) ||
                           (n == 3 && (stroke < 0.03 || abs(stroke - 0.12) < 0.03)) ||
                           (n == 4 && t < 0.22 && v > 0.54) || n == 5 {
                            value = dark * (r / 255)
                        }
                    }
                    if breed == .bengal && g < 194 {
                        // 定稿中的豹猫朝左，步帧中的豹猫朝右。
                        let t = index == 30 ? 1 - t : t
                        let flank = walk ? hypot((t - 0.46) / 0.27, (v - 0.63) / 0.16) :
                            hypot((t - 0.31) / 0.21, (v - (index == 30 ? 0.51 : 0.65)) / 0.19)
                        if n == 1 && (index == 30 ? t > 0.28 && v < 0.22 : t < 0.16 && v < 0.46) { value = pale }
                        if flank < 1 && (n == 2 || n == 4) {
                            let curve: Float = (index == 30 ? 0.60 : 0.72) - 0.14 * sin((t - 0.12) * 9)
                            let marble = abs(v - curve) < 0.029 || abs(v - curve - 0.145) < 0.026
                            let spots = cos(t * 51 + sin(v * 30)) * sin(v * 47) > 0.41
                            value = (n == 2 ? spots : marble) ? dark : base * (0.95 + 0.05 * sin(v * 14))
                        }
                    }
                }
                if value == pixel { continue }
                p[0] = UInt8(clamping: Int(value.x))
                p[1] = UInt8(clamping: Int(value.y))
                p[2] = UInt8(clamping: Int(value.z))
            }
        }
    }
}
