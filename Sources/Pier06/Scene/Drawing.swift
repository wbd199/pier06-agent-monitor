import AppKit
import Pier06Core

typealias Ink = UInt32
let foam: Ink = 0xfffae9
let sea: Ink = 0x22313a
let panelTop: Ink = 0x203d43
let mist: Ink = 0xc4d4db
let jade: Ink = 0x73f3d2
let amber: Ink = 0xffd085
let scarlet: Ink = 0xff8972
let trim: Ink = 0xffca80
let edge: Ink = 0x784527
let deep: Ink = 0x192934
let track: Ink = 0x465862

func color(_ rgb: Ink, _ a: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
        blue: CGFloat(rgb & 255) / 255, alpha: a)
}

extension Phase {
    var tint: Ink {
        switch self {
        case .busy: return jade
        case .waiting: return amber
        case .failed: return scarlet
        case .idle, .stopped: return mist
        case .done: return 0xaff398
        case .unknown: return 0xafb5cc
        }
    }
}

extension Platform {
    var ink: Ink {
        switch self {
        case .codex: return jade
        case .antigravity: return amber
        case .claude: return 0xffa678
        case .deepSeek: return 0x80b7ff
        case .geminiCLI: return 0xc6adff
        case .openCode: return 0xccdadd
        case .kimi: return 0xbcd6ff
        case .qwen: return 0xbab3ff
        case .zcode: return 0xa4eee9
        case .grok: return 0xffe497
        case .minimax: return 0xff9caa
        case .pi: return 0xffbee8
        case .codeBuddy: return 0xa1e199
        case .workBuddy: return 0x99cfed
        }
    }
}

extension NSGraphicsContext {
    static var pen: CGContext { current!.cgContext }
}

extension CGRect {
    init(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        self.init(x: x, y: y, width: w, height: h)
    }
    func inset(_ v: CGFloat) -> CGRect { insetBy(dx: v, dy: v) }
}

func scope(_ draw: (CGContext) -> Void) {
    let ctx = NSGraphicsContext.pen
    ctx.saveGState()
    draw(ctx)
    ctx.restoreGState()
}

func rounded(_ frame: CGRect, _ radius: CGFloat, _ rgb: Ink, _ alpha: CGFloat = 1) {
    guard frame.width > 0 && frame.height > 0 else { return }
    let ctx = NSGraphicsContext.pen
    ctx.setFillColor(color(rgb, alpha).cgColor)
    if radius == 0 {
        ctx.fill(frame)
        return
    }
    let r = min(radius, frame.height / 2, frame.width / 2)
    ctx.addPath(CGPath(roundedRect: frame, cornerWidth: r, cornerHeight: r, transform: nil))
    ctx.fillPath()
}

func ellipse(_ rect: CGRect, _ rgb: Ink, _ alpha: CGFloat = 1) {
    let ctx = NSGraphicsContext.pen
    ctx.setFillColor(color(rgb, alpha).cgColor)
    ctx.fillEllipse(in: rect)
}

func stroke(_ start: CGPoint, _ end: CGPoint, ink: Ink, weight: CGFloat, alpha: CGFloat = 1) {
    let ctx = NSGraphicsContext.pen
    ctx.setStrokeColor(color(ink, alpha).cgColor)
    ctx.setLineWidth(weight)
    ctx.setLineCap(.round)
    ctx.move(to: start)
    ctx.addLine(to: end)
    ctx.strokePath()
}

func path(_ points: [CGPoint]) -> CGPath {
    let p = CGMutablePath()
    p.addLines(between: points)
    p.closeSubpath()
    return p
}

func fill(_ p: CGPath, _ rgb: Ink, alpha: CGFloat = 1) {
    let ctx = NSGraphicsContext.pen
    ctx.addPath(p)
    ctx.setFillColor(color(rgb, alpha).cgColor)
    ctx.fillPath()
}

func typeface(_ size: CGFloat, _ weight: NSFont.Weight, digits: Bool) -> NSFont {
    digits ? .monospacedDigitSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
}

func widthOf(_ value: String, size: CGFloat, weight: NSFont.Weight = .semibold, digits: Bool = false) -> CGFloat {
    ceil((value as NSString).size(withAttributes: [.font: typeface(size, weight, digits: digits)]).width)
}

func text(
    _ value: String, x: CGFloat, y: CGFloat, width: CGFloat = 500, size: CGFloat,
    weight: NSFont.Weight = .semibold, ink: Ink = foam, alignment: NSTextAlignment = .center,
    digits: Bool = false
) {
    guard width > 0, !value.isEmpty else { return }
    let style = NSMutableParagraphStyle()
    style.alignment = alignment
    style.lineBreakMode = .byTruncatingTail
    let font = typeface(size, weight, digits: digits)
    let height = ceil(font.ascender - font.descender + font.leading)
    let dx = alignment == .center ? width / 2 : (alignment == .right ? width : 0)
    let box = CGRect(x - dx, y - height / 2 - 0.35, width, height + 3)
    (value as NSString).draw(
        in: box, withAttributes: [.font: font, .foregroundColor: color(ink), .paragraphStyle: style])
}

// 窗口画布与其缓存共用预乘 BGRA 和屏幕色彩空间，避免合成时逐像素转换。
func canvasBitmap(width: Int, height: Int, space: CGColorSpace) -> CGContext? {
    let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                     bytesPerRow: 0, space: space, bitmapInfo: format)
}

// AppKit 与离屏预览都用左上角作原点，尺寸按逻辑点指定。
func bitmap(width: Int, height: Int, scale: CGFloat = 1, draw: () -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    NSGraphicsContext.saveGraphicsState()
    ctx.clear(CGRect(0, 0, CGFloat(width), CGFloat(height)))
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: scale, y: -scale)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func paint(_ image: CGImage, in frame: CGRect, flipped: Bool = false, quality: CGInterpolationQuality = .high) {
    scope { ctx in
        ctx.translateBy(x: flipped ? frame.maxX : frame.minX, y: frame.maxY)
        ctx.scaleBy(x: flipped ? -1 : 1, y: -1)
        ctx.interpolationQuality = quality
        ctx.draw(image, in: CGRect(origin: .zero, size: frame.size))
    }
}

func brand(_ platform: Platform, in rect: CGRect) {
    rounded(rect, rect.height * 0.24, platform.ink)
    text(
        platform.badge, x: rect.midX, y: rect.midY + 0.2, width: rect.width, size: rect.height * 0.78,
        weight: .heavy, ink: deep)
}

func spark(x: CGFloat, y: CGFloat, r: CGFloat, ink: Ink, alpha: CGFloat = 1) {
    fill(
        path([
            CGPoint(x: x, y: y - r * 1.2), CGPoint(x: x + r * 0.25, y: y - r * 0.22),
            CGPoint(x: x + r, y: y), CGPoint(x: x + r * 0.25, y: y + r * 0.22),
            CGPoint(x: x, y: y + r * 1.2), CGPoint(x: x - r * 0.25, y: y + r * 0.22),
            CGPoint(x: x - r, y: y), CGPoint(x: x - r * 0.25, y: y - r * 0.22),
        ]), ink, alpha: alpha)
}

// 两端逐渐收尖，亮面略偏向一侧，避免缩小时像一整排横线。
func ripple(_ ctx: CGContext, x: Double, y: Double, radius: Double, height: Double,
            ink: Ink, alpha: Double) {
    let start = CGPoint(x: x - radius, y: y)
    ctx.move(to: start)
    ctx.addQuadCurve(to: CGPoint(x: x + radius, y: y), control: CGPoint(x: x - 0.3 * radius, y: y - height))
    ctx.addQuadCurve(to: start, control: CGPoint(x: x + 0.1 * radius, y: y + height))
    ctx.setFillColor(color(ink, alpha).cgColor)
    ctx.fillPath()
}

func drawAnchor(x: CGFloat, y: CGFloat, metal: Ink, eye: Ink? = 0xffda8c) {
    scope { ctx in
        ctx.setStrokeColor(color(metal).cgColor)
        ctx.setLineWidth(1.7)
        ctx.strokeEllipse(in: CGRect(x - 2.15, y - 7.15, 4.3, 4.3))
    }
    if let eye { ellipse(CGRect(x - 1.3, y - 6.3, 2.6, 2.6), eye) }
    stroke(CGPoint(x: x, y: y - 2), CGPoint(x: x, y: y + 7), ink: metal, weight: 2)
    stroke(CGPoint(x: x - 4, y: y), CGPoint(x: x + 4, y: y), ink: metal, weight: 1.8)
    for sign: CGFloat in [-1, 1] {
        let tip = CGPoint(x: x + sign * 6, y: y + 3)
        stroke(CGPoint(x: x, y: y + 7), tip, ink: metal, weight: 2)
        stroke(CGPoint(x: tip.x, y: y + 2), CGPoint(x: tip.x, y: y + 4), ink: metal, weight: 2)
    }
}
