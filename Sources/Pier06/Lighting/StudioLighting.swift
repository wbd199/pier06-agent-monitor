import AppKit

/// 用本地钟表时间直接求当前光线。跨时区、唤醒或调钟后不必补播动画。
struct StudioLighting: Equatable {
    let dusk: CGFloat
    let night: CGFloat
    let dawn: Bool
    var strength: CGFloat { dusk + night }
    private var lamps: CGFloat { 0.3 * dusk + night }
    static let day = StudioLighting(phase: 0)

    init(at date: Date, calendar: Calendar = .autoupdatingCurrent, solar: SolarDay? = nil) {
        if let solar {
            let phase = solar.phase(at: date)
            self.init(phase: min(2, max(0, phase.value)), morning: phase.morning)
            return
        }
        let time = calendar.dateComponents([.hour, .minute], from: date)
        let minute = CGFloat((time.hour ?? 0) * 60 + (time.minute ?? 0))
        // 05:30–07:00 破晓，17:00–19:00 日落。0、1、2 分别为日间、金色天光、夜晚。
        let phase = max((420 - minute) / 45, (minute - 1020) / 60)
        self.init(phase: max(0, min(2, phase)), morning: minute < 420)
    }

    private init(phase: CGFloat, morning: Bool = false) {
        func ease(_ t: CGFloat) -> CGFloat { t * t * (3 - 2 * t) }
        night = ease(max(0, phase - 1))
        dusk = ease(min(1, phase)) - night
        dawn = morning && dusk > 0
    }

    func tint(_ day: Ink, _ gold: Ink, _ blue: Ink) -> Ink {
        if strength == 0 { return day }
        if night == 1 { return blue }
        func channel(_ bit: Int) -> Ink {
            let a = CGFloat(day >> bit & 255) * (1 - strength)
            let b = CGFloat(gold >> bit & 255) * dusk
            let c = CGFloat(blue >> bit & 255) * night
            return Ink((a + b + c).rounded()) << bit
        }
        return channel(16) | channel(8) | channel(0)
    }

    // 只在光照改变时绘制。桌沿和前梁随家具受光，动画、读数和挂钟另绘。
    func render(_ daylight: CGImage) -> CGImage {
        guard self != .day else { return daylight }
        return bitmap(width: daylight.width, height: daylight.height) {
            scope { ctx in
                // 先画环境光和每盏灯照亮的范围，再与原画相乘，木纹和家具轮廓仍清晰。
                rounded(Stage.bounds, 0, tint(0xffffff, 0xfcb596, 0x494775))
                glow(760, 798, 1030, 539, 0xae7ca1, 0.5 * dusk)
                glow(786, 877, 607, 462, 0x8584e3, 0.53 * night)
                glow(753, 1032, 1418, 172, 0x58c2ff, 0.7 * night)
                for x: CGFloat in [509, 999] {
                    glow(x, 218, 178, 240, 0xffcf76, lamps)
                    glow(x, 454, 440, 380, 0xffce85, lamps)
                }
                glow(752, 262, 464, 485, 0xffedb4, 0.78 * dusk)
                glow(268, 759, 235, 186, 0xffdd86, lamps)
                glow(1340, 302, 235, 236, 0xffbd83, 0.6 * lamps)
                glow(250, 513, 140, 140, 0x62d4ff, 0.78 * night)
                glow(1104, 199, 130, 187, 0x77d4ff, 0.62 * night)
                ctx.setBlendMode(.multiply)
                paint(daylight, in: Stage.bounds)
                ctx.setBlendMode(.screen)
                rounded(Stage.bounds, 0, 0x352d89, 0.26 * night)
                ctx.setBlendMode(.normal)
                viewOutside()
                lights()
                // 还原整座岛原本的透明边缘，包括海水和吊灯上端的细线。
                ctx.setBlendMode(.destinationIn)
                paint(daylight, in: Stage.bounds)
            }
        }.cgImage!
    }

    func glow(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ ink: Ink, _ a: CGFloat) {
        guard a > 0 else { return }
        scope { ctx in
            ctx.translateBy(x: x, y: y)
            ctx.scaleBy(x: rx, y: ry)
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [a, a * 0.63, 0].map { color(ink, $0).cgColor } as CFArray, locations: [0, 0.42, 1])!
            ctx.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0,
                                   endCenter: .zero, endRadius: 1, options: [])
        }
    }

    private func lights() {
        scope { ctx in
            ctx.setBlendMode(.screen)
            for x: CGFloat in [509, 999] {
                glow(x, 148, 93, 90, 0xff941d, 0.68 * lamps)
                glow(x, 141, 38, 28, 0xffcf37, lamps)
                ellipse(CGRect(x - 10, 139, 20, 8), 0xfff2a0, lamps)
                glow(x, 331, 232, 175, 0xffab51, 0.17 * lamps)
            }
            glow(315, 707, 81, 71, 0xffab23, 0.87 * lamps)
            glow(286, 772, 112, 84, 0xffb848, 0.28 * lamps)
            glow(249, 509, 49, 42, 0x00cfff, 0.50 * night)
            for x: CGFloat in [1072, 1138] {
                glow(x, 201, 37, 72, 0x25eaff, 0.29 * night)
            }
            ctx.translateBy(x: 315, y: 710)
            ctx.rotate(by: 0.22)
            ellipse(CGRect(-18, -4, 36, 8), 0xffec80, lamps)
        }
    }

    // 与舞台同一坐标系。避开窗框、吊灯、绿植、窗台花瓶和玻璃罐。
    private static let panes: CGPath = {
        let p = CGMutablePath()
        func pane(_ pairs: [CGFloat]) {
            p.addPath(path(stride(from: 0, to: pairs.count, by: 2).map {
                CGPoint(x: pairs[$0], y: pairs[$0 + 1])
            }))
        }
        for (x, w): (CGFloat, CGFloat) in [(476, 28), (517, 33), (715, 62), (789, 61),
                                           (954, 29), (985, 10), (1004, 22)] {
            p.addRect(CGRect(x, 85, w, 15))
        }
        pane([574,99, 581,90, 585,85, 621,85, 625,91, 628,85, 631,85, 631,99])
        pane([667,99, 667,92, 665,85, 678,85, 678,91, 683,99])
        pane([694,99, 700,94, 697,85, 705,85, 705,99])
        pane([860,85, 864,85, 869,100, 860,100])
        pane([872,100, 878,91, 885,93, 886,85, 928,85, 928,100])
        for x: CGFloat in [476, 520, 949, 993] {
            p.addRect(CGRect(x, 164, 34, 30))
        }
        p.addRects([CGRect(520, 201, 34, 29), CGRect(949, 201, 34, 29)])
        pane([476,201, 510,201, 510,230, 490,230, 476,215])
        pane([993,201, 1026,201, 1026,208, 1000,216, 993,223])
        pane([476,111, 493,111, 477,130, 483,137, 496,141, 506,149, 509,149, 509,157, 476,157])
        pane([522,111, 554,111, 554,157, 520,157, 520,143, 537,137, 542,130])
        pane([949,111, 982,111, 966,130, 972,137, 983,141, 983,157, 949,157])
        pane([993,149, 1005,149, 1012,141, 1026,137, 1026,157, 993,157])
        pane([1012,111, 1026,111, 1026,124])
        pane([571,111, 638,111, 638,183, 619,170, 599,183, 584,193, 589,206, 579,217,
              594,224, 603,219, 603,230, 571,230])
        pane([655,125, 663,117, 662,111, 933,111, 933,212, 903,206, 882,218,
              864,230, 686,230, 686,210, 677,206, 660,209, 655,220])
        return p
    }()

    private func viewOutside() {
        scope { ctx in
            ctx.addPath(Self.panes)
            ctx.clip()
            // 远岸、帆船、灯塔保留原画轮廓，天空单独铺渐变。
            rounded(CGRect(470, 80, 570, 154), 0, 0x231966, 0.35 * night)
            fill(path([
                CGPoint(x: 470, y: 175), CGPoint(x: 795, y: 175), CGPoint(x: 792, y: 192),
                CGPoint(x: 818, y: 195), CGPoint(x: 818, y: 181), CGPoint(x: 933, y: 185),
                CGPoint(x: 944, y: 175), CGPoint(x: 1040, y: 175), CGPoint(x: 1040, y: 232),
                CGPoint(x: 470, y: 232),
            ]), 0xba426e, alpha: 0.49 * dusk)
            scope { sky in
                sky.addPath(path([
                    CGPoint(x: 470, y: 80), CGPoint(x: 1040, y: 80), CGPoint(x: 1040, y: 175),
                    CGPoint(x: 943, y: 175), CGPoint(x: 933, y: 151), CGPoint(x: 876, y: 165),
                    CGPoint(x: 871, y: 162), CGPoint(x: 873, y: 136), CGPoint(x: 865, y: 130),
                    CGPoint(x: 857, y: 138), CGPoint(x: 858, y: 165), CGPoint(x: 844, y: 162),
                    CGPoint(x: 813, y: 175), CGPoint(x: 811, y: 167), CGPoint(x: 805, y: 175),
                    CGPoint(x: 470, y: 175),
                ]))
                sky.clip()
                let a = 0.72 * dusk + 0.91 * night
                let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                    color(tint(0x0072ff, 0x67358a, 0x111137), a),
                    color(tint(0x69baff, 0xff6364, 0x212163), a),
                    color(tint(0xd5f5ff, 0xffce60, 0x6453ad), a),
                ].map(\.cgColor) as CFArray, locations: [0, 0.63, 1])!
                sky.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 81), end: CGPoint(x: 0, y: 175), options: [])
                glow(752, 171, 113, 51, 0xff962a, 0.81 * dusk)
                ellipse(CGRect(736, 152 + 48 * night, 32, 32), 0xfff1aa, dusk)
                moonAndStars()
            }
            ctx.setBlendMode(.screen)
            glow(752, 178, 69, 34, 0xff9533, dusk)
            glow(752, 202, 45, 64, 0xff9e31, 0.81 * dusk)
            glow(752, 205, 42, 57, 0x54a4ff, 0.53 * night)
            for i in 0..<8 {
                let x = 752 + sin(Double(i) * 2.3) * 9
                ripple(ctx, x: x, y: 177 + Double(i) * 6.5, radius: Double(8 + i * 2),
                       height: 3, ink: 0xffdb62, alpha: dusk * 0.86)
            }
            fill(path([CGPoint(x: 865, y: 147), CGPoint(x: 933, y: 128), CGPoint(x: 933, y: 151)]),
                 0xffdf80, alpha: night * 0.21)
            glow(865, 147, 18, 15, 0xffb628, lamps)
            rounded(CGRect(860, 144, 10, 6), 2, 0xffee99, lamps)
        }
    }

    private func moonAndStars() {
        let visible = max(0, 2 * night - 1)
        guard visible > 0 else { return }
        for (x, y): (CGFloat, CGFloat) in [
            (491, 153), (582, 131), (616, 149), (681, 149), (703, 121),
            (724, 139), (738, 92), (774, 156), (803, 124), (824, 144), (887, 125), (917, 117), (962, 149),
        ] {
            spark(x: x, y: y, r: 3, ink: 0xfff9d1, alpha: 0.94 * visible)
        }
        glow(752, 134, 37, 37, 0xffd871, 0.4 * visible)
        let moon = CGMutablePath()
        moon.move(to: CGPoint(x: 756, y: 119))
        moon.addCurve(to: CGPoint(x: 766, y: 141), control1: CGPoint(x: 727, y: 113),
                      control2: CGPoint(x: 736, y: 165))
        moon.addCurve(to: CGPoint(x: 756, y: 119), control1: CGPoint(x: 751, y: 144),
                      control2: CGPoint(x: 745, y: 127))
        fill(moon, 0xfff6bc, alpha: visible)
    }
}
