import AppKit
import ImageIO
import Pier06Core

/// 所有舞台坐标均对应原稿的 1536 × 1024，避免美术图层和点击区域各自缩放。
enum Stage {
    static let bounds = CGRect(0, 0, 1536, 1024)
    // 给后排桌牌留出空间，前排角色坐直时也能看到完整发顶。
    static let rearOffset: CGFloat = -22
    static let frontOffset: CGFloat = 26
    static let desks: [CGPoint] = [
        CGPoint(x: 558, y: 412), CGPoint(x: 764, y: 412), CGPoint(x: 969, y: 412),
        CGPoint(x: 562, y: 573), CGPoint(x: 770, y: 573), CGPoint(x: 972, y: 573),
    ].enumerated().map { i, point in
        CGPoint(x: point.x, y: point.y + (i < 3 ? rearOffset : frontOffset))
    }
    static let wall = CGRect(256, 98, 178, 130)
    // 桌腿之间的木围板。底图裁片、读数与鼠标共用原画尺寸，名字长度不改变家具。
    static let aprons = [
        CGRect(506, 413, 108, 32), CGRect(708, 413, 117, 32), CGRect(913, 413, 114, 32),
        CGRect(505, 620, 116, 35), CGRect(708, 620, 120, 35), CGRect(913, 620, 118, 35),
    ]
    static let apronBounds = aprons.reduce(CGRect.null) { $0.union($1) }
    static let pierSign = CGRect(470, 902, 596, 53)
    static let frontAisleY: CGFloat = 814
}

struct Texture {
    let image: CGImage
    let rect: CGRect
    init(_ source: CGImage, _ rect: CGRect) {
        self.rect = rect
        self.image = source.cropping(to: rect.integral)!
    }
    func draw() { paint(image, in: rect) }
}

enum ArtError: LocalizedError {
    case missing(String)
    var errorDescription: String? {
        switch self {
        case .missing(let name): return "无法载入工作室图层 \(name)"
        }
    }
}

/// Validate every pair in the bundle, then crop only when that character first appears.
final class CharacterKit {
    private let desk: CGImage
    private let walk: CGImage
    private let layout: SpriteLayout
    private(set) lazy var seated = layout.desk.map { desk.cropping(to: $0)! }
    private(set) lazy var moving = layout.walk.map { walk.cropping(to: $0)! }

    init(_ layout: SpriteLayout) throws {
        self.layout = layout
        desk = try Artwork.image(layout.name + "Desk", width: 1448, height: 1086)
        walk = try Artwork.image(layout.name + "Walk", width: 1448, height: 1086)
        let canvas = CGRect(0, 0, 1448, 1086)
        guard layout.desk.count == 12, layout.walk.count == 12,
              (layout.desk + layout.walk).allSatisfy({ !$0.isEmpty && canvas.contains($0) })
        else { throw ArtError.missing(layout.name) }
    }
}

final class Artwork {
    let background: CGImage
    let pierWater: PierWater
    let pearlPins: PearlAccessory.PinCache
    let original: CGImage
    private let characters: [Role: CharacterKit]
    private(set) var originals: [Texture] = []
    var screens: [Texture] = []
    var foreground: [Texture] = []
    var meetingTop: Texture!
    var armchair: Texture!
    var treadmillRail: Texture!
    var deckFront: [Texture] = []

    // SwiftPM 测试和预览直接读取源码树中的素材，安装版从应用包加载。
    private static let sourceArtwork: URL? = {
        let files = FileManager.default
        let cwd = URL(fileURLWithPath: files.currentDirectoryPath, isDirectory: true)
        for root in [cwd, Bundle.main.executableURL?.deletingLastPathComponent()].compactMap({ $0 }) {
            var folder = root.standardizedFileURL
            while folder.path != "/" {
                let artwork = folder.appendingPathComponent("Artwork/Runtime", isDirectory: true)
                if files.fileExists(atPath: folder.appendingPathComponent("Package.swift").path),
                    files.fileExists(atPath: artwork.appendingPathComponent("Island.png").path) {
                    return artwork
                }
                folder.deleteLastPathComponent()
            }
        }
        return nil
    }()

    static func image(_ name: String, width: Int, height: Int) throws -> CGImage {
        let file: URL
        if Bundle.main.bundleURL.pathExtension == "app" {
            guard Bundle.main.bundleIdentifier == StudioBrand.bundleIdentifier,
                let resource = Bundle.main.url(forResource: name, withExtension: "png") else {
                throw ArtError.missing(name)
            }
            file = resource
        } else {
            guard let local = sourceArtwork else { throw ArtError.missing(name) }
            file = local.appendingPathComponent("\(name).png")
        }
        guard let png = CGImageSourceCreateWithURL(file as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(png, 0, nil), image.width == width, image.height == height
        else { throw ArtError.missing(name) }
        return image
    }

    init() throws {
        let reference = try Self.image("Reference", width: 1536, height: 1024)
        original = reference
        background = try Self.dayScene(reference)
        pierWater = try PierWater(background: background)
        pearlPins = PearlAccessory.PinCache()
        characters = try Dictionary(uniqueKeysWithValues: Role.allCases.map { role in
            (role, try CharacterKit(.layout(for: role)))
        })
        prepareFurniture()
        try preparePoses(reference)
    }

    private static func dayScene(_ reference: CGImage) throws -> CGImage {
        // 打包时合成无字场景。安装版直接读取合成图，省去解码原画和铺设地板的开销。
        if Bundle.main.bundleURL.pathExtension == "app" {
            return try image("StudioDay", width: 1536, height: 1024)
        }
        let timber = try Self.image("Joinery", width: 1536, height: 1024)
        let empty = try Self.image("Island", width: 1536, height: 1024)
        // 用空场景还原工位与茶水间，保留原图的海岸轮廓与其他家具。
        return bitmap(width: 1536, height: 1024) {
            paint(reference, in: Stage.bounds)
            Texture(empty, CGRect(1228, 267, 128, 164)).draw()
            Texture(empty, CGRect(463, 264, 603, 58)).draw()
            // 空场景按两排工位独立定位。中间过道沿用两排之间的地板，铺板纹理时一起处理。
            let rear = Stage.rearOffset, front = Stage.frontOffset
            func drawRow(_ regions: [CGRect], offset: CGFloat) {
                scope { ctx in
                    ctx.clip(to: regions)
                    ctx.translateBy(x: 0, y: offset)
                    // 原稿内部也有半透明像素，覆盖旧位置以免模糊或加深轮廓。
                    ctx.setBlendMode(.copy)
                    paint(reference, in: Stage.bounds)
                    // 只替换原稿中有人物的部分，保留原桌面与桌腿。
                    ctx.clip(to: [CGRect(463, 264, 603, 167), CGRect(659, 465, 397, 123)])
                    paint(empty, in: Stage.bounds)
                }
            }
            // 机柜底座在右上，第一段仅绘到它的左边缘。
            drawRow([CGRect(463, 322 + rear, 577, -rear), CGRect(463, 322, 603, 158 + rear)], offset: rear)
            let aisle = Texture(empty, CGRect(463, 476, 603, 10))
            paint(aisle.image, in: CGRect(463, 480 + rear, 603, front - rear))
            drawRow([CGRect(463, 480 + front, 603, 161)], offset: front)
            WoodFloor.draw()
            // 手绘稿只取桌腿之间和栈桥前沿。与地板一起成景，再生成光照、海水和家具遮挡。
            scope { ctx in
                ctx.setBlendMode(.copy)
                for box in Stage.aprons {
                    let source = CGRect(box.minX, box.minY, box.width, 35)
                    paint(Texture(timber, source).image, in: box)
                }
                let beam = Texture(timber, CGRect(455, 895, 625, 47))
                paint(beam.image, in: CGRect(455, 895, 625, Stage.pierSign.maxY - 895))
            }
        }.cgImage!
    }

    // 光线变化时只重做背景与家具遮挡，图集和海水遮罩仍与白天共用。
    init(daylight: Artwork, lighting: StudioLighting) {
        background = lighting.render(daylight.background)
        pierWater = daylight.pierWater
        pearlPins = daylight.pearlPins
        original = daylight.original
        characters = daylight.characters
        originals = daylight.originals
        prepareFurniture()
    }

    private func prepareFurniture() {
        for (i, anchor) in Stage.desks.enumerated() {
            let front = i >= 3
            let offset = front ? Stage.frontOffset : Stage.rearOffset
            let base = (front ? 490 : 328) + offset
            let lower = (front ? 633 : 471) + offset
            let box = CGRect(anchor.x - 84, base, 168, lower - base)
            let desk = Texture(background, box)
            let laptop = [563, 770, 974, 565, 775, 980][i]
            let mug = [500, 704, 908, 502, 705, 909][i]
            let y = CGFloat(front ? (i == 3 ? 533 : 536) : 381) + offset
            let x = CGFloat(laptop)
            let cupX = CGFloat(mug)
            let cupY = CGFloat(front ? 535 : 385) + offset
            // 将杯子、屏幕和键盘前沿单独置于双手之前。
            let screenMask = CGMutablePath()
            screenMask.addRoundedRect(
                in: CGRect(x, y, front ? 60 : 57, front ? 43 : 41), cornerWidth: 6, cornerHeight: 6)
            screenMask.addRoundedRect(in: CGRect(cupX, cupY, 24, 35), cornerWidth: 8, cornerHeight: 8)
            screenMask.addRoundedRect(in: CGRect(cupX - 6, cupY + 10, 9, 13), cornerWidth: 4, cornerHeight: 4)
            screenMask.addRoundedRect(in: CGRect(x - 27, anchor.y + (front ? 0 : 3), 43, 7), cornerWidth: 2, cornerHeight: 2)
            screens.append(Self.clipped(desk, to: screenMask))
            let mask = CGMutablePath()
            mask.addRoundedRect(in: CGRect(anchor.x - 32, base, 74, 72), cornerWidth: 20, cornerHeight: 20)
            mask.addRoundedRect(in: CGRect(anchor.x - 78, anchor.y - 17, 157, 42), cornerWidth: 8, cornerHeight: 8)
            mask.addRect(CGRect(anchor.x - 78, anchor.y + 16, 155, lower - anchor.y - 16))
            mask.addPath(screenMask)
            foreground.append(Self.clipped(desk, to: mask))
        }
        func overlay(_ rect: CGRect, _ points: [CGFloat]) -> Texture {
            let coords = stride(from: 0, to: points.count, by: 2).map { CGPoint(x: points[$0], y: points[$0 + 1]) }
            return Self.clipped(Texture(background, rect), to: path(coords))
        }
        meetingTop = overlay(
            CGRect(197, 293, 142, 121),
            [
                200, 344, 220, 323, 244, 317, 250, 299, 269, 294, 291, 299, 300, 314, 324, 325, 337, 342, 335, 360,
                316, 371, 274, 384, 273, 407, 258, 407, 256, 385, 221, 376, 201, 360,
            ])
        armchair = overlay(
            CGRect(193, 752, 162, 87),
            [
                195, 797, 206, 790, 212, 770, 230, 771, 240, 782, 239, 775, 246, 769, 256, 770,
                274, 790, 281, 819, 281, 833, 268, 830, 248, 812, 223, 816, 200, 809,
                195, 797,
            ])
        treadmillRail = overlay(
            CGRect(1381, 585, 70, 80),
            [
                1383, 610, 1392, 603, 1398, 603, 1396, 595, 1427, 587, 1439, 592, 1442, 604,
                1442, 636, 1411, 650, 1408, 616, 1408, 657, 1397, 657, 1397, 616, 1388, 620, 1383, 617,
            ])
        let deckTable = overlay(
            CGRect(699, 747, 117, 122),
            [
                716, 812, 736, 791, 757, 786, 753, 773, 769, 756, 787, 758, 803, 771, 799, 789, 809, 797, 812, 818,
                783, 834, 786, 858, 778, 858, 769, 835, 745, 844, 737, 861, 731, 858, 734, 835,
            ])
        let palm = overlay(
            CGRect(430, 666, 168, 210),
            [
                434, 733, 439, 715, 453, 705, 474, 697, 487, 698, 469, 691, 453, 691, 466, 677, 480, 670, 493, 670,
                507, 677, 518, 693,
                530, 677, 547, 670, 562, 671, 575, 683, 550, 697, 573, 700, 588, 712, 594, 730, 593, 737, 568, 727,
                553, 725,
                563, 743, 565, 767, 557, 789, 547, 785, 533, 763, 524, 753, 519, 804, 524, 815, 537, 811, 546, 825,
                542, 860,
                530, 869, 507, 869, 495, 863, 492, 826, 502, 815, 498, 792, 505, 753, 485, 764, 470, 776, 463, 763,
                468, 740, 479, 725, 454, 728,
            ])
        // 横穿过道时人物从两把躺椅后面走过，走到露台前沿后再画到椅子前。
        let chair: [CGFloat] = [
            589, 774, 591, 768, 596, 766, 601, 767, 657, 755, 663, 757, 668, 763, 693, 815, 705, 818,
            709, 821, 709, 833, 600, 833, 601, 801,
        ]
        let opposite = chair.enumerated().map { $0.offset.isMultiple(of: 2) ? 1533 - $0.element : $0.element }
        deckFront = [
            palm, deckTable, overlay(CGRect(588, 754, 123, 79), chair),
            overlay(CGRect(822, 754, 123, 79), opposite),
        ]
    }

    private func preparePoses(_ reference: CGImage) throws {
        // 工位特写保留原图分辨率，绘制时再缩放到原有工位尺寸，和键盘、桌面遮挡对齐。
        let portraits = try Self.image("PearlPoses", width: 1358, height: 1159)
        func pearl(_ crop: CGRect, width: Int, height: Int) -> Texture {
            let image = Texture(portraits, crop).image
            return Texture(image: image, rect: CGRect(x: 0, y: 0, width: width, height: height))
        }

        // Gemini 仍使用工作室原画里的两个姿态。
        func pose(_ rect: CGRect, _ points: [CGFloat]) -> Texture {
            let p = stride(from: 0, to: points.count, by: 2).map { CGPoint(x: points[$0], y: points[$0 + 1]) }
            return Self.clipped(Texture(reference, rect), to: path(p))
        }
        originals = [
            pearl(CGRect(48, 37, 577, 498), width: 173, height: 144),
            pearl(CGRect(727, 36, 582, 501), width: 173, height: 144),
            pearl(CGRect(47, 617, 586, 503), width: 174, height: 147),
            pearl(CGRect(769, 644, 541, 440), width: 145, height: 125),
            pose(
                CGRect(892, 470, 130, 113),
                [
                    893, 576, 895, 560, 907, 547, 904, 536, 908, 530, 901, 523, 901, 512, 910, 501, 914, 501, 913,
                    482, 928, 486, 937, 492, 943, 488, 945, 477, 956, 471, 966, 470, 975, 476, 978, 485, 989, 488,
                    1006, 482, 1006, 503, 1014, 508, 1021, 523, 1017, 535, 990, 537, 983, 579, 968, 582, 952, 578,
                    926, 580, 907, 580,
                ]),
            pose(
                CGRect(1233, 272, 116, 154),
                [
                    1246, 296, 1245, 281, 1263, 288, 1270, 294, 1274, 291, 1276, 281, 1286, 272, 1299, 275, 1303,
                    285, 1311, 291, 1328, 282, 1329, 305, 1343, 311, 1346, 324, 1343, 329, 1349, 343, 1342, 348,
                    1346, 358, 1343, 371, 1338, 378, 1341, 396, 1336, 410, 1320, 418, 1300, 418, 1297, 425, 1271,
                    425, 1267, 416, 1251, 411, 1253, 400, 1236, 393, 1234, 376, 1238, 365, 1233, 356, 1238, 346,
                    1234, 338, 1238, 330, 1236, 318, 1241, 306, 1248, 302,
                ]),
        ]
    }

    private static func clipped(_ source: Texture, to mask: CGPath) -> Texture {
        let r = source.rect
        let png = bitmap(width: Int(r.width), height: Int(r.height)) {
            scope { ctx in
                ctx.translateBy(x: -r.minX, y: -r.minY)
                ctx.addPath(mask)
                ctx.clip()
                source.draw()
            }
        }.cgImage!
        return Texture(image: png, rect: r)
    }

    subscript(_ role: Role) -> CharacterKit { characters[role]! }
}

extension Texture {
    init(image: CGImage, rect: CGRect) {
        self.image = image
        self.rect = rect
    }
}
