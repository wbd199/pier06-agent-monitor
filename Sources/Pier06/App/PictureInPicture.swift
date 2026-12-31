import AppKit

/// 只记住小窗的落点。展开和收纳都从同一位置计算，避免反复缩放后漂移。
struct PicturePlacement {
    static let size = CGSize(width: 192, height: 128)
    static let tab = CGSize(width: 36, height: 108)
    let home: CGRect
    let area: CGRect

    init(home: CGRect, area: CGRect) {
        self.home = home
        self.area = area
    }

    init(dropped frame: CGRect, area: CGRect) {
        func snap(_ low: CGFloat, _ high: CGFloat, _ min: CGFloat, _ max: CGFloat, _ length: CGFloat) -> CGFloat {
            if low - min <= 12 { return min }
            if max - high <= 12 { return max - length }
            let nearLow = low + high <= min + max
            let origin = nearLow ? low : high - length
            return Swift.max(min, Swift.min(max - length, origin.rounded()))
        }
        let size = Self.size
        let frame = frame.size == Self.tab ? frame.insetBy(dx: 0, dy: (frame.height - size.height) / 2) : frame
        home = CGRect(snap(frame.minX, frame.maxX, area.minX, area.maxX, size.width),
                      snap(frame.minY, frame.maxY, area.minY, area.maxY, size.height), size.width, size.height)
        self.area = area
    }

    func restingFrame(hideAtEdge: Bool) -> CGRect {
        guard hideAtEdge, home.minX == area.minX || home.maxX == area.maxX else { return home }
        let tab = Self.tab
        return CGRect(home.minX == area.minX ? area.minX : area.maxX - tab.width,
                      home.midY - tab.height / 2, tab.width, tab.height)
    }

    func expandedFrame(size: CGSize) -> CGRect {
        let x = home.midX <= area.midX ? home.minX : home.maxX - size.width
        let y = home.midY <= area.midY ? home.minY : home.maxY - size.height
        return CGRect(max(area.minX, min(x, area.maxX - size.width)),
                      max(area.minY, min(y, area.maxY - size.height)), size.width, size.height)
    }
}

/// 只在指针进出时安排一次操作。移动、右键菜单和子窗口沿用工作室的事件。
@MainActor final class PictureHover {
    var onChange: ((Bool) -> Void)?
    private var pending: Timer?
    private var requested: Bool?
    private(set) var expanded = false
    var enabled = false {
        didSet { if !enabled { reset() } }
    }
    var suspended = false {
        didSet { if suspended { cancel() } }
    }

    func cancel() {
        pending?.invalidate()
        pending = nil
        requested = nil
    }

    func reset() {
        cancel()
        expanded = false
    }

    func pointer(inside: Bool) {
        guard enabled, !suspended, requested != inside else { return }
        cancel()
        guard expanded != inside else { return }
        requested = inside
        let timer = Timer(timeInterval: inside ? 0.4 : 0.8, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.setExpanded(inside) }
        }
        pending = timer
        RunLoop.main.add(timer, forMode: .default)
    }

    func setExpanded(_ value: Bool) {
        cancel()
        guard enabled, !suspended, expanded != value else { return }
        expanded = value
        onChange?(value)
    }
}

extension StudioView {
    /// 过渡期间让合成器缩放现有图层，只在端点改变窗口和画布的分辨率。
    func animatePicture(from small: CGRect, to large: CGRect, expanding: Bool, finish: @escaping @MainActor () -> Void) {
        cancelPictureZoom()
        guard let layer, !scene.options.reduced, window?.isVisible == true, large.width > small.width else {
            finish()
            return
        }
        let scale = small.width / large.width
        let anchor = layer.anchorPoint
        let dx = small.minX - large.minX + (small.width - large.width) * anchor.x
        let dy = isFlipped ? large.maxY - small.maxY : small.minY - large.minY
        let offset = dy + (small.height - large.height * scale) / 2 + (scale - 1) * large.height * anchor.y
        let smallTransform = CATransform3DScale(CATransform3DMakeTranslation(dx, offset, 0), scale, scale, 1)
        let zoom = CABasicAnimation(keyPath: "transform")
        zoom.fromValue = expanding ? smallTransform : CATransform3DIdentity
        zoom.toValue = expanding ? CATransform3DIdentity : smallTransform
        zoom.duration = 0.18
        zoom.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        zoom.fillMode = .forwards
        zoom.isRemovedOnCompletion = false
        layer.add(zoom, forKey: "pictureZoom")
        let duration = zoom.duration
        pictureZoom = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(duration)) } catch { return }
            guard let self else { return }
            self.pictureZoom = nil
            self.layer?.removeAnimation(forKey: "pictureZoom")
            finish()
        }
    }

    func cancelPictureZoom() {
        guard let pictureZoom else { return }
        pictureZoom.cancel()
        self.pictureZoom = nil
        layer?.removeAnimation(forKey: "pictureZoom")
    }
}
