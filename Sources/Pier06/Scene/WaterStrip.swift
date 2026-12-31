import AppKit

/// 水面每 0.4 秒采样一次。每片水域只留最近一帧，缩放或光线变化立即重画。
struct WaterStrip {
    private var last: (frame: Int, transform: CGAffineTransform, lighting: StudioLighting, image: CGImage)?

    mutating func paintFrame(_ bounds: CGRect, at seconds: Double, lighting: StudioLighting,
                             miniature: Bool = false, draw: () -> Void) {
        let ctx = NSGraphicsContext.pen
        let pixels = ctx.convertToDeviceSpace(bounds).integral
        let rect = ctx.convertToUserSpace(pixels)
        // 小窗中的水面只有十几个点高，延长缓存时间，水波位置仍取当前时间。
        let frame = Int(seconds * (miniature ? 1.25 : 2.5) + 0.0001)
        if let last, last.frame == frame, last.transform == ctx.ctm, last.lighting == lighting,
           last.image.colorSpace == ctx.colorSpace {
            paint(last.image, in: rect, quality: .none)
            return
        }
        guard let space = ctx.colorSpace,
              let strip = canvasBitmap(width: Int(pixels.width), height: Int(pixels.height), space: space)
        else { draw(); return }
        // convertToDeviceSpace 的原点在窗口左上。窄位图的纵轴要按自身高度翻转。
        let scale = pixels.width / rect.width
        strip.translateBy(x: 0, y: pixels.height)
        strip.scaleBy(x: scale, y: -scale)
        strip.translateBy(x: -rect.minX, y: -rect.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: strip, flipped: true)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        guard let image = strip.makeImage() else { draw(); return }
        last = (frame, ctx.ctm, lighting, image)
        paint(image, in: rect, quality: .none)
    }
}
