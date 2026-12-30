import AppKit

/// 只覆盖原稿上木框内的表盘。读取系统本地时间，不随角色动画累加。
struct WallClock: Equatable {
    static let bounds = CGRect(1269, 90.5, 48, 48)

    let hour: Int
    let minute: Int
    let second: Int?

    init(_ date: Date, reduced: Bool, calendar: Calendar = .autoupdatingCurrent) {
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
            ellipse(CGRect(-21.5, -21.5, 43, 43), 0xf2c5a0)
            ellipse(CGRect(-21, -20, 42, 41), 0xfff1d9)
            func point(_ angle: CGFloat, _ length: CGFloat) -> CGPoint {
                CGPoint(x: sin(angle) * length, y: -cos(angle) * length)
            }
            for i in 0..<12 {
                let a = CGFloat(i) * .pi / 6
                let major = i.isMultiple(of: 3)
                stroke(point(a, major ? 16.7 : 18.1), point(a, 19.3),
                       ink: 0x78402a, weight: major ? 2.5 : 1.8)
            }
            stroke(.zero, point(hourAngle, 10.2), ink: 0x402032, weight: 4.6)
            stroke(.zero, point(minuteAngle, 15.4), ink: 0x402032, weight: 3.1)
            if let second {
                let angle = CGFloat(second) * .pi / 30
                stroke(point(angle, -4.8), point(angle, 16.7), ink: 0xe43623, weight: 1.9)
            }
            ellipse(CGRect(-2.8, -2.8, 5.6, 5.6), 0x863721)
            ellipse(CGRect(-1.5, -1.5, 3, 3), 0xffc875)
        }
    }
}
