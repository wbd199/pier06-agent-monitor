import AppKit

/// 记录普通窗口或画中画小窗的落点，侧边木牌和展开位置都从这里计算。
struct PicturePlacement {
    static let size = CGSize(width: 192, height: 128)
    static let tab = CGSize(width: 36, height: 128)
    let home: CGRect
    let area: CGRect
    var isPictureInPicture: Bool { home.size == Self.size }

    init(home: CGRect, area: CGRect) {
        self.home = home
        self.area = area
    }

    init(dropped frame: CGRect, area: CGRect, homeSize size: CGSize = Self.size) {
        func snap(_ low: CGFloat, _ high: CGFloat, _ min: CGFloat, _ max: CGFloat, _ length: CGFloat) -> CGFloat {
            if low - min <= 12 { return min }
            if max - high <= 12 { return max - length }
            let nearLow = low + high <= min + max
            let origin = nearLow ? low : high - length
            return Swift.max(min, Swift.min(max - length, origin.rounded()))
        }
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
    private var waitingForExit = false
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

    func reset(waitForExit: Bool = false) {
        cancel()
        expanded = false
        waitingForExit = waitForExit
    }

    func pointer(inside: Bool) {
        // 松手时木牌可能正好在指针下方，移出后才接受下一次悬停。
        if !inside { waitingForExit = false }
        guard !waitingForExit else { return }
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
        waitingForExit = false
        expanded = value
        onChange?(value)
    }
}

extension StudioView {
    /// 过渡期间让合成器缩放现有图层，只在端点改变窗口和画布的分辨率。
    func animatePicture(from small: CGRect, expanding: Bool, finish: @escaping @MainActor () -> Void) {
        let current = pictureZoom == nil ? nil : layer?.presentation()?.transform
        cancelPictureZoom()
        guard let window, let superview, let layer, !scene.options.reduced, window.isVisible,
              layer.bounds.width > small.width else {
            finish()
            return
        }
        // 位移使用父图层的坐标系，方向可能与工作室内部的绘制坐标相反。
        let target = superview.convert(window.convertFromScreen(small), from: nil)
        let scale = target.width / layer.bounds.width
        let anchor = layer.anchorPoint
        let dx = target.minX + target.width * anchor.x - layer.position.x
        let dy = target.midY + layer.bounds.height * scale * (anchor.y - 0.5) - layer.position.y
        let smallTransform = CATransform3DScale(CATransform3DMakeTranslation(dx, dy, 0), scale, scale, 1)
        let zoom = CABasicAnimation(keyPath: "transform")
        zoom.fromValue = current ?? (expanding ? smallTransform : CATransform3DIdentity)
        zoom.toValue = expanding ? CATransform3DIdentity : smallTransform
        zoom.duration = 0.22
        zoom.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        zoom.fillMode = .forwards
        zoom.isRemovedOnCompletion = false
        let token = UUID()
        pictureZoom = token
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            Task { @MainActor in
                guard let self, self.pictureZoom == token else { return }
                self.cancelPictureZoom()
                finish()
            }
        }
        layer.add(zoom, forKey: "pictureZoom")
        CATransaction.commit()
    }

    func cancelPictureZoom() {
        guard pictureZoom != nil else { return }
        pictureZoom = nil
        layer?.removeAnimation(forKey: "pictureZoom")
    }
}
