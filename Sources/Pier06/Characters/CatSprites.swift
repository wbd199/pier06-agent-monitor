import CoreGraphics
import Foundation
import ImageIO
import Pier06Core

/// 同一个动作的不同阶段可以共用原画。只按实际显示的帧缓存，跑步与走路共用步帧。
private extension CatPose {
    var index: Int {
        switch self {
        case .typing(let i): i
        case .pause: 0
        case .blink: 3
        case .ponder: 4
        case .sleep: 5
        case .mouse: 6
        case .scan: 7
        case .drink: 8
        case .yawn: 9
        case .rub: 10
        case .scratch: 11
        case .stride(let i), .run(let i): 12 + i
        case .approach: 16
        case .away: 17
        case .sit: 18
        case .chat(let i): 18 + i
        case .stretch: 21
        case .mug: 22
        case .book: 23
        case .operate: 24
        case .rack: 25
        case .explain: 26
        case .question: 27
        case .worry: 28
        case .cheer: 29
        case .portrait: 30
        }
    }

    var flip: Bool {
        switch self {
        case .sleep(let side): side
        default: false
        }
    }

    var pawStep: Int? {
        switch self {
        case .approach(let i), .away(let i): i
        default: nil
        }
    }
}

final class CatSprites {
    private struct Key: Equatable {
        let role: Role
        let outfit: Int
        let index: Int
        let pawStep: Int?
        let size: CGSize
        let flip, mirrored: Bool
    }
    private struct Atlas {
        let source: CGImageSource
        let frames: [CGRect]
    }
    private var originals = [CatBreed: Atlas]()
    private let portraits: CGImageSource
    private let sheets = NSCache<NSString, CGImage>()
    private var recent = [(key: Key, image: CGImage)]()

    init() throws {
        func source(_ name: String, original: (Int, Int), scaled: (Int, Int)) throws -> CGImageSource {
            let source = try Artwork.imageSource(name)
            let size = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            let w = size?[kCGImagePropertyPixelWidth] as? Int
            let h = size?[kCGImagePropertyPixelHeight] as? Int
            guard let w, let h, (w, h) == original || (w, h) == scaled else { throw ArtError.missing(name) }
            return source
        }
        portraits = try source("CatPortraits", original: (1448, 1086), scaled: (900, 675))
        sheets.countLimit = 2
        for breed in CatBreed.allCases {
            let png = try source(breed.rawValue + "Cat", original: (1374, 1145), scaled: (1080, 900))
            originals[breed] = Atlas(source: png, frames: breed.frames)
        }
    }

    func clear() {
        sheets.removeAllObjects()
        recent.removeAll()
    }

    private func frame(_ breed: CatBreed, _ index: Int) -> CGImage {
        let atlas = originals[breed]!
        let portrait = index == 30
        let name = (portrait ? "CatPortraits" : breed.rawValue) as NSString
        let sheet: CGImage
        if let loaded = sheets.object(forKey: name) {
            sheet = loaded
        } else {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: portrait ? 900 : 1080,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            sheet = CGImageSourceCreateThumbnailAtIndex(portrait ? portraits : atlas.source, 0, options as CFDictionary)!
            sheets.setObject(sheet, forKey: name)
        }
        let scale = CGFloat(sheet.width) / (portrait ? 1448 : 1374)
        let box = portrait ? breed.portrait : atlas.frames[index]
        let bounds = box.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
        return sheet.cropping(to: bounds)!
    }

    func image(_ role: Role, outfit: Int, pose: CatPose, mirrored: Bool = false) -> CGImage {
        let coat = CatCoat(role)
        let index = pose.index
        let key = Key(role: role, outfit: outfit, index: index, pawStep: pose.pawStep, size: pose.size,
                      flip: pose.flip, mirrored: mirrored && (outfit != 0 || coat.breed == .ragdoll))
        if let i = recent.lastIndex(where: { $0.key == key }) {
            let entry = recent.remove(at: i)
            recent.append(entry)
            return entry.image
        }
        let leftKey = pose == .typing(2)
        let source = frame(coat.breed, leftKey ? 0 : index)
        let w = Int(pose.size.width * 3), h = Int(pose.size.height * 3)
        // 生成独立小图，避免工位上的常用帧一直持有整张图集。
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let box = placement(source, in: pose.size, index: index, breed: coat.breed)
        if pose.flip {
            ctx.translateBy(x: CGFloat(w), y: 0)
            ctx.scaleBy(x: -1, y: 1)
        }
        ctx.interpolationQuality = .high
        if let step = key.pawStep {
            drawStride(source, in: box, context: ctx, breed: coat.breed, rear: index == 17, step: step)
        } else if leftKey {
            let paw = frame(coat.breed, index)
            let pawBox = placement(paw, in: pose.size, index: index, breed: coat.breed)
            drawKeyPress(source, in: box, paw: paw, pawBox: pawBox, context: ctx)
        } else {
            ctx.draw(source, in: box)
        }
        let rect = CGRect(x: pose.flip ? CGFloat(w) - box.maxX : box.minX, y: CGFloat(h) - box.maxY,
                          width: box.width, height: box.height)
        coat.color(ctx, outfit: outfit, index: index, rect: rect, flip: pose.flip, mirrored: mirrored)
        coat.shadeEyes(ctx, index: index, mirrored: mirrored)
        let result = ctx.makeImage()!
        if recent.count == 52 { recent.removeFirst() }
        recent.append((key, result))
        return result
    }

    /// 两张敲键原画抬的都是屏幕后面的爪子。第二拍只将抬爪换到可见侧，
    /// 脸和花纹沿用落爪帧。与其他步帧一样，只在生成缓存小图时绘制一次。
    private func drawKeyPress(_ source: CGImage, in box: CGRect, paw: CGImage, pawBox: CGRect, context ctx: CGContext) {
        ctx.saveGState()
        ctx.addRect(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        ctx.addRect(CGRect(0, 0, 82, 29))
        ctx.clip(using: .evenOdd)
        ctx.draw(source, in: box)
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: CGRect(33, -13, 55, 65), cornerWidth: 21, cornerHeight: 19, transform: nil))
        ctx.clip()
        ctx.translateBy(x: CGFloat(ctx.width) + 3, y: 0)
        ctx.scaleBy(x: -1, y: 1)
        ctx.draw(paw, in: pawBox)
        ctx.restoreGState()
    }

    /// 前后视角各只有一张原画。固定腕关节，按步距交替抬爪，四帧沿用小图缓存。
    private func drawStride(_ source: CGImage, in box: CGRect, context ctx: CGContext,
                            breed: CatBreed, rear: Bool, step: Int) {
        let anchors = breed.pawAnchors
        let w = CGFloat(ctx.width), h = CGFloat(ctx.height)
        let joint = h - (rear ? 111 : anchors.wristY)
        let split = rear ? anchors.rearX : anchors.frontX
        let lead = rear ? anchors.rearLead : anchors.frontLead
        // 每隔两帧换支撑爪。5 fps 下可能隔帧取样，两个阶段都要能看出左右脚。
        let lift: CGFloat = step.isMultiple(of: 2) ? 8 : 16
        let rightDown = step >= 2
        let reach = joint - 7  // 原画爪底下方有 7 像素留白。
        func leg(from x: CGFloat, to end: CGFloat, length: CGFloat, raised: Bool) {
            ctx.saveGState()
            ctx.clip(to: CGRect(x: x, y: 0, width: end - x, height: joint))
            ctx.translateBy(x: 0, y: joint)
            ctx.scaleBy(x: 1, y: (reach - (raised ? lift : 0)) / length)
            ctx.draw(source, in: box.offsetBy(dx: 0, dy: -joint))
            ctx.restoreGState()
        }
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: joint, width: w, height: h - joint))
        ctx.draw(source, in: box)
        ctx.restoreGState()
        if !rear && rightDown {
            // 正面右爪被左爪遮住。先收起前腿，再让完整的落地爪从另一侧迈出。
            leg(from: 0, to: w, length: reach, raised: true)
            let outer = anchors.outerX
            ctx.saveGState()
            ctx.translateBy(x: 2 * split - 11, y: 0)
            ctx.scaleBy(x: -1, y: 1)
            ctx.move(to: CGPoint(x: outer, y: joint))
            ctx.addLine(to: CGPoint(x: split, y: joint))
            ctx.addLine(to: CGPoint(x: split, y: 0))
            ctx.addLine(to: CGPoint(x: outer + 5, y: 0))
            ctx.addLine(to: CGPoint(x: outer + 5, y: joint - 15))
            ctx.closePath()
            ctx.clip()
            ctx.draw(source, in: box)
            ctx.restoreGState()
        } else {
            leg(from: 0, to: split, length: reach, raised: rightDown)
            leg(from: split, to: w, length: reach - lead, raised: !rightDown)
        }
    }

    /// 以桌面或地面为基线。尾巴在身后，捧住的杯子和书脊要落在人物中心。
    private func placement(_ image: CGImage, in size: CGSize, index: Int, breed: CatBreed) -> CGRect {
        let w = size.width * 3, h = size.height * 3
        let shift: CGFloat = switch index {
        case 22, 23: breed == .bobtail ? -5 : -16
        case 24: -9
        case 18...20: breed == .bobtail ? -4 : -11
        default: 0
        }
        let bottom: CGFloat = index == 6 ? 2 : 4
        var maxHeight = h - bottom - 3
        if index == 5 { maxHeight -= 15 }
        if index == 30 && breed == .siamese { maxHeight -= 36 }
        if breed == .scottishFold && index < 12 { maxHeight -= 10 }
        let scale = min((w - 6 - 2 * abs(shift)) / CGFloat(image.width), maxHeight / CGFloat(image.height))
        let width = (CGFloat(image.width) * scale).rounded()
        let height = (CGFloat(image.height) * scale).rounded()
        return CGRect(x: ((w - width) / 2).rounded() + shift, y: bottom, width: width, height: height)
    }
}
