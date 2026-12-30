import AppKit

/// 木围板和前梁属于背景。此层仅负责刻字、颜色与悬停反馈。
struct WoodSigns {
    let ink: Ink
    let active: Ink
    let waiting: Ink
    let failure: Ink
    let rim: Ink
    let dark: Bool

    init(_ light: StudioLighting, underLamps: Bool = false) {
        // 桌面在灯下始终有光。前梁靠海天光照明，入夜时才要改成浅色。
        if underLamps {
            ink = light.tint(0x462413, 0x35150d, 0x241018)
            active = light.tint(0x07443e, 0x123029, 0x062729)
            waiting = light.tint(0x793314, 0x531a0a, 0x42160f)
            failure = 0x650c13
            rim = light.tint(0xffe5b8, light.dawn ? 0xffe2bc : 0xffcf88, 0xffbf78)
            dark = false
            return
        }
        let finish = ResetCardLighting(light: light)
        ink = finish.title
        active = finish.printColor(0x073d34, 0x122b2b, 0x86ffdc, onWood: true)
        waiting = finish.printColor(0x622300, 0x4e1909, 0xffd47b, onWood: true)
        failure = finish.printColor(0x760916, 0x540314, 0xff9990, onWood: true)
        rim = light.tint(0xffe0ac, light.dawn ? 0xffebc1 : 0xffdb85, 0xffc574)
        dark = light.night > (light.dawn ? 0.53 : 0.35)
    }

    func highlight(_ frame: CGRect) {
        let face = frame.insetBy(dx: 1, dy: 1)
        rounded(face, 2, dark ? 0x301329 : rim, 0.36)
        rounded(CGRect(face.minX + 2, face.maxY - 1.3, face.width - 4, 1), 0.5, ink, 0.75)
    }

    func engraved(_ string: String, x: CGFloat, y: CGFloat, width: CGFloat, size: CGFloat,
                  weight: NSFont.Weight = .bold, color: Ink? = nil, digits: Bool = false) {
        scope { ctx in
            ctx.setAlpha(dark ? 0.85 : 0.7)
            text(string, x: x, y: y + (dark ? -0.8 : 0.8), width: width, size: size, weight: weight,
                 ink: dark ? 0x301121 : rim, digits: digits)
        }
        text(string, x: x, y: y, width: width, size: size, weight: weight, ink: color ?? ink, digits: digits)
    }
}
