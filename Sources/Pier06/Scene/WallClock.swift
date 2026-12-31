import AppKit

/// 只覆盖原稿上木框内的表盘。读取系统本地时间，不随角色动画累加。
struct WallClock: Equatable {
    static let bounds = CGRect(1269, 90.5, 48, 48)

    let hour: Int
    let minute: Int
    let second: Int?
    let lighting: StudioLighting

    init(_ date: Date, reduced: Bool, lighting: StudioLighting, calendar: Calendar = .autoupdatingCurrent) {
        self.lighting = lighting
        let time = calendar.dateComponents([.hour, .minute, .second], from: date)
        hour = (time.hour ?? 0) % 12
        minute = time.minute ?? 0
        second = reduced ? nil : time.second
    }

    // 从正上方开始，顺时针计量。小时针随分钟在两个整点之间移动。
    var hourAngle: CGFloat { (CGFloat(hour) + CGFloat(minute) / 60) * .pi / 6 }
    var minuteAngle: CGFloat { CGFloat(minute) * .pi / 30 }

    func draw(in frame: CGRect) {
        scope { ctx in
            let scale = frame.width / Self.bounds.width
            ctx.translateBy(x: frame.midX, y: frame.midY)
            ctx.scaleBy(x: scale, y: scale)
            let tint = lighting.tint
            ellipse(CGRect(-21.5, -21.5, 43, 43), tint(0xf2c5a0, 0xda8d68, 0x75617a))
            ellipse(CGRect(-21, -20, 42, 41), tint(0xfff1d9, 0xffc48c, 0xa597a3))
            let marks = tint(0x78402a, 0x663024, 0x39253e)
            let hands = tint(0x402032, 0x391a28, 0x21162d)
            func point(_ angle: CGFloat, _ length: CGFloat) -> CGPoint {
                CGPoint(x: sin(angle) * length, y: -cos(angle) * length)
            }
            for i in 0..<12 {
                let a = CGFloat(i) * .pi / 6
                let major = i.isMultiple(of: 3)
                stroke(point(a, major ? 16.7 : 18.1), point(a, 19.3),
                       ink: marks, weight: major ? 2.5 : 1.8)
            }
            stroke(.zero, point(hourAngle, 10.2), ink: hands, weight: 4.6)
            stroke(.zero, point(minuteAngle, 15.4), ink: hands, weight: 3.1)
            if let second {
                let angle = CGFloat(second) * .pi / 30
                stroke(point(angle, -4.8), point(angle, 16.7), ink: tint(0xe43623, 0xb42a20, 0x88293f), weight: 1.9)
            }
            ellipse(CGRect(-2.8, -2.8, 5.6, 5.6), tint(0x863721, 0x742922, 0x48253b))
            ellipse(CGRect(-1.5, -1.5, 3, 3), tint(0xffc875, 0xffad59, 0xc98e65))
        }
    }
}
