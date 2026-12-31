import AppKit
import Pier06Core

extension Studio {
    func drawMiniatureSpeed() {
        guard options.showTotal else { return }
        let wall = layout.wall
        rounded(wall.inset(1.4), 1.8, 0x102e36)
        let speed = Display.speed(snapshot.shownRate())
        if speed.count <= 3 && speed.allSatisfy({ $0.isNumber || $0 == "-" }) {
            WallDisplay.number(speed, center: CGPoint(x: wall.midX, y: wall.midY),
                               step: speed.count == 3 ? 1 : 1.3, ink: WallDisplay.mint)
        } else {
            text(speed, x: wall.midX, y: wall.midY, width: wall.width - 2,
                 size: speed.count > 4 ? 6 : 7, weight: .bold, ink: WallDisplay.mint, digits: true)
        }
    }

    func drawMiniatureSeats() {
        for (i, label) in seatLabels.enumerated() {
            guard let label else { continue }
            let box = layout.tagBox(i)
            let lamp = CGRect(box.midX - 5.5, box.midY - 2.8, 11, 5.6)
            rounded(lamp, 2.8, 0x4b2a19)
            switch label.phase {
            case .busy, .done:
                rounded(lamp.insetBy(dx: 1.7, dy: 1.2), 1.5, label.phase == .busy ? 0x32ff70 : label.phase.tint)
            case .waiting, .failed, .unknown:
                text(label.phase == .failed ? "!" : "?", x: box.midX, y: box.midY + 0.4, width: 8,
                     size: 7, weight: .black, ink: label.phase == .failed ? 0xff8275 : 0xffcc37)
            case .idle, .stopped:
                let ring = CGRect(box.midX - 1.8, box.midY - 1.8, 3.6, 3.6)
                ellipse(ring, 0xbcc4ce)
                ellipse(ring.inset(0.9), 0x3a2a28)
            }
        }
    }

    func drawMiniatureDock() {
        let dock = layout.dock
        let wood = WoodSigns(lighting)
        let failed = snapshot.count(.failure)
        scope { ctx in
            ctx.translateBy(x: dock.midX - 20, y: dock.midY)
            ctx.scaleBy(x: 0.43, y: 0.43)
            drawAnchor(x: 0, y: 0, metal: failed > 0 ? wood.failure : wood.ink)
        }
        text("▶\(snapshot.running)", x: dock.midX - 4, y: dock.midY + 0.35, width: 22,
             size: 7, weight: .heavy, ink: wood.active)
        text("? \(snapshot.waiting)", x: dock.midX + 16, y: dock.midY + 0.35, width: 18,
             size: 7, weight: .heavy, ink: wood.waiting)
    }
}

/// 贴边时只更新这块木牌，避免为了显示几个数字继续绘制整间工作室。
final class EdgeTab: NSView {
    private let signal = CALayer()
    private var counts = [Int]()
    private var speed = "--"
    private var night = false
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(_ scene: Studio, visible: Bool) {
        let next = [scene.snapshot.running, scene.snapshot.waiting, scene.snapshot.count(.failure)]
        let rate = Display.speed(scene.snapshot.shownRate())
        let dim = scene.lighting.night > 0.5
        if counts != next || dim != night || speed != rate {
            counts = next
            speed = rate
            night = dim
            needsDisplay = true
        }
        let pulse = visible && !scene.options.reduced && next[1] > 0
        if !pulse {
            signal.removeFromSuperlayer()
            signal.removeAllAnimations()
        } else if signal.superlayer == nil {
            signal.frame = CGRect(27, 55, 5, 5)
            signal.cornerRadius = 2.5
            signal.backgroundColor = color(0xffc633).cgColor
            layer?.addSublayer(signal)
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.25
            fade.toValue = 1
            fade.duration = 1
            fade.autoreverses = true
            fade.repeatCount = .infinity
            signal.add(fade, forKey: "waiting")
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard counts.count == 3 else { return }
        rounded(bounds, 8, 0x48291f)
        rounded(bounds.inset(1.5), 7, night ? 0x85523a : 0xffcd81)
        rounded(bounds.inset(3), 6, night ? 0x553627 : 0xeaa461)
        for i in 0..<4 {
            let y = CGFloat(26 * i)
            rounded(CGRect(5, y + 7, 9, 1), 0.5, 0xffe3a8, 0.26)
            rounded(CGRect(15, y + 21, 15, 1), 0.5, 0x5e3019, 0.16)
            rounded(CGRect(7, y + 18, 5, 1), 0.5, 0x5e3019, 0.13)
        }
        for y: CGFloat in [25, 51, 77] {
            rounded(CGRect(4, y, 28, 1), 0.5, 0x4a2514, 0.35)
            rounded(CGRect(4, y + 1, 28, 1), 0.5, 0xffde90, 0.4)
        }
        let inks: [Ink] = night ? [0x98ffe4, 0xffdf90, 0xffa598] : [0x083f3a, 0x692e04, 0x811728]
        drawAnchor(x: 18, y: 14, metal: inks[0])
        for (i, icon) in ["▶", "?", "!"].enumerated() {
            let value = counts[i] > 99 ? "99+" : String(counts[i])
            text(icon + " " + value, x: 18, y: CGFloat(39 + 26 * i), width: 30,
                 size: value.count > 2 ? 9 : 11, weight: .heavy, ink: inks[i], digits: true)
        }
        let screen = CGRect(4, 100, 28, 24)
        rounded(screen, 4, 0x48291f)
        rounded(screen.inset(1), 3, night ? 0x102532 : 0x10363c)
        text(speed, x: screen.midX, y: 107.5, width: 26, size: speed.count <= 3 ? 11 : (speed.count == 4 ? 9 : 8),
             weight: .bold, ink: WallDisplay.mint, digits: true)
        text("tok/s", x: screen.midX, y: 118, width: 26, size: 8, weight: .semibold, ink: 0xbde4df)
    }
}
