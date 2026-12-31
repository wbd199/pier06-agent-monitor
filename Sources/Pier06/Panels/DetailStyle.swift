import AppKit
import SwiftUI

/// 静态外框只随尺寸、内容类型或场景光线更新，滚动和数据刷新由上面的 SwiftUI 控件处理。
struct DetailBackdrop: NSViewRepresentable, Equatable {
    let light: StudioLighting
    let today: Bool
    let group: Bool

    func makeNSView(context: Context) -> FrameView { FrameView() }

    func updateNSView(_ view: FrameView, context: Context) {
        if view.style != self {
            view.style = self
            view.needsDisplay = true
        }
    }

    final class FrameView: NSView {
        var style: DetailBackdrop?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func draw(_ dirtyRect: NSRect) {
            guard let style, bounds.width > 40, bounds.height > 60 else { return }
            let box = bounds.inset(1)
            if style.today {
                drawMonitorFrame(box, lighting: style.light)
                WallDisplay.bolt(x: 26, y: 28, width: 12, ink: amber)
                let rule = CGRect(22, 45, bounds.width - 44, 1)
                rounded(rule, 0, 0x091e27)
                rounded(rule.offsetBy(dx: 0, dy: 1), 0, jade, 0.25)
            } else {
                let finish = ResetCardLighting(light: style.light)
                finish.drawFrame(box, header: 39, sky: style.group ? nil : box.midX + 36)
                if !style.group { drawAnchor(x: 28, y: 20.5, metal: finish.anchor) }
            }
        }
    }
}

struct PanelKey: ButtonStyle {
    var copper = false
    func makeBody(configuration: Configuration) -> some View {
        let face = RoundedRectangle(cornerRadius: 6)
        configuration.label
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(c(foam))
            .background(LinearGradient(colors: copper ? [c(0xc85b30), c(0x9d3a20)] : [c(0x287571), c(0x174b4c)],
                                       startPoint: .top, endPoint: .bottom), in: face)
            .overlay(face.inset(by: 1).strokeBorder(c(foam).opacity(0.22), lineWidth: 0.8))
            .overlay(face.strokeBorder(c(copper ? 0x762d16 : 0x123b3d), lineWidth: 1))
            .brightness(configuration.isPressed ? -0.12 : 0)
    }
}

extension ResetCardLighting {
    var rule: Ink { light.tint(0xe2c99f, 0xdc9e6c, 0x4e4c65) }
    var alert: Ink { printColor(0x9e291b, 0x79110c, 0xff9288) }
    var collaboration: Ink { printColor(0x275c8c, 0x31376e, 0x9edcff) }
}
