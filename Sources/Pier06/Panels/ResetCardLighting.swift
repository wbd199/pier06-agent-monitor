import AppKit

/// 沿用窗外的日照与灯光进度。晨光偏杏色，夕阳偏铜红，夜间用深蓝底和暖色字。
struct ResetCardLighting {
    let light: StudioLighting
    var dawn: Bool { light.dawn }

    var wood: CGGradient {
        let top = light.tint(0xffca7d, dawn ? 0xffe0a2 : 0xffb463, 0x68465a)
        let middle = light.tint(0xe99b50, dawn ? 0xf1ab7f : 0xe47b41, 0x473047)
        let base = light.tint(0xc57039, dawn ? 0xbd7663 : 0xa44932, 0x291c37)
        return CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [color(top).cgColor, color(middle).cgColor, color(base).cgColor] as CFArray,
            locations: [0, 0.52, 1])!
    }

    var paper: Ink { light.tint(0xfff2d7, dawn ? 0xffead7 : 0xffd599, 0x1b2542) }
    var title: Ink { printColor(0x452715, 0x38180e, 0xffefc7, onWood: true) }
    var anchor: Ink { printColor(0x1e5051, 0x363246, 0xffce74, onWood: true) }

    // 晨光的木纹和底纸比暮色亮。按各自底色切换墨色，在临界亮度使用纯黑或纯白。
    func printColor(_ day: Ink, _ gold: Ink, _ night: Ink, onWood: Bool = false) -> Ink {
        let n = light.night
        guard n > 0 && n < 1 else { return light.tint(day, gold, night) }
        let pivot: CGFloat = onWood ? (dawn ? 0.53 : 0.35) : (dawn ? 0.59 : 0.54)
        let bright = n > pivot
        let amount = bright ? max(0, (n - pivot - 0.02) / (0.98 - pivot)) : (1 - n / pivot)
        let accent = bright ? night : gold
        func channel(_ shift: Int) -> Ink {
            let value = CGFloat(accent >> shift & 255) * amount
            return Ink((value + (bright ? 255 * (1 - amount) : 0)).rounded()) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }
    var ink: Ink { printColor(0x452715, 0x411e14, 0xffedc4) }
    var period: Ink { printColor(0x88552b, 0x60331a, 0xeabf95) }
    var caption: Ink { printColor(0x835534, 0x60331a, 0xeabf95) }
    var missing: Ink { printColor(0x8e6843, 0x703e22, 0xc6bdd7) }
    var codex: Ink { printColor(0x096858, 0x004e46, 0x72ebd9) }
    var antigravity: Ink { printColor(0x9b4616, 0x792d11, 0xffb858) }

    /// 木纹中间的空白处与海面呼应，日间保留原木纹。
    func drawSky(x: CGFloat, y: CGFloat) {
        guard light.strength > 0 else { return }
        if light.dusk > 0 {
            scope { ctx in
                ctx.setAlpha(light.dusk)
                let sun = x + (dawn ? -12 : 12)
                light.glow(sun, y, 44, 14, dawn ? 0xfff4c5 : 0xffb236, 0.85)
                scope { sky in
                    sky.clip(to: CGRect(sun - 9, y - 10, 18, 12))
                    ellipse(CGRect(sun - 7, y - (dawn ? 9 : 6), 14, 14), dawn ? 0xfff9da : 0xffe399)
                }
                for (i, length) in [32, 18, 9].enumerated() {
                    let w = CGFloat(length)
                    rounded(CGRect(sun - w / 2, y + 2 + CGFloat(i * 3), w, 1.5), 0.75, 0xfff2c0)
                }
                for (dx, dy) in [(24, -3), (35, -7)] {
                    let px = sun + CGFloat(dawn ? dx : -dx), py = y + CGFloat(dy)
                    for sign: CGFloat in [-1, 1] {
                        stroke(CGPoint(x: px, y: py + 1.5), CGPoint(x: px + sign * 3.5, y: py - 0.5),
                               ink: 0x6e3837, weight: 1.4)
                    }
                }
            }
        }
        if light.night > 0 {
            scope { ctx in
                ctx.setAlpha(light.night)
                light.glow(x, y, 23, 15, 0xffab5f, 0.38)
                ctx.move(to: CGPoint(x: x + 2, y: y - 8))
                ctx.addCurve(to: CGPoint(x: x + 8, y: y + 4), control1: CGPoint(x: x - 11, y: y - 6),
                             control2: CGPoint(x: x - 4, y: y + 15))
                ctx.addQuadCurve(to: CGPoint(x: x + 2, y: y - 8), control: CGPoint(x: x - 1, y: y + 3))
                ctx.setFillColor(color(0xffe49c).cgColor)
                ctx.fillPath()
                for (dx, dy, r) in [(-40, 1, 2), (-21, -4, 3), (19, 4, 2), (36, -3, 3)] {
                    spark(x: x + CGFloat(dx), y: y + CGFloat(dy), r: CGFloat(r), ink: 0xffe4ac)
                }
            }
        }
    }
}
