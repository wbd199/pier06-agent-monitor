import CoreGraphics

/// 加载时检查图集和帧边界，首次用到相应姿势时再裁切。
final class CharacterKit {
    private let desk: CGImage
    private let walk: CGImage
    private let layout: SpriteLayout
    private(set) lazy var seated = layout.desk.map { desk.cropping(to: $0)! }
    private(set) lazy var moving = layout.walk.map { walk.cropping(to: $0)! }

    static let previewHeight: CGFloat = 86

    // 裁图与原图共享像素。给设置页单独绘制一张 2× 小图，避免 SwiftUI 留住整张动作图集。
    private(set) lazy var settingsPreview: CGImage = {
        let frame = layout.walk[11]
        let height = Self.previewHeight * 2
        let width = (height * frame.width / frame.height).rounded()
        return bitmap(width: Int(width), height: Int(height)) {
            paint(walk.cropping(to: frame)!, in: CGRect(0, 0, width, height))
        }.cgImage!
    }()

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

/// 960 点窗口在 2× 屏上最多需要 42 像素宽的杯子。所有角色共用一张缩略图。
struct DeskProps {
    let fist, fingers, palm, cup, mouse, grip: CGImage

    init() throws {
        let sheet = try Artwork.image("DeskProps", width: 192, height: 128, thumbnail: 192)
        func part(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGImage {
            sheet.cropping(to: CGRect(x, y, w, h))!
        }
        fist = part(16, 20, 36, 34)
        fingers = part(79, 14, 36, 41)
        palm = part(137, 13, 45, 42)
        cup = part(8, 76, 45, 42)
        mouse = part(76, 76, 38, 42)
        grip = part(139, 79, 38, 36)
    }
}

extension Artwork {
    static func loadPearlPortraits() throws -> [Texture] {
        // 工位特写保留原图分辨率，绘制时再缩放到原有工位尺寸，和键盘、桌面遮挡对齐。
        let portraits = try Self.image("PearlPoses", width: 1358, height: 1159)
        func pearl(_ crop: CGRect, width: Int, height: Int) -> Texture {
            let image = Texture(portraits, crop).image
            return Texture(image: image, rect: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return [
            pearl(CGRect(48, 37, 577, 498), width: 173, height: 144),
            pearl(CGRect(727, 36, 582, 501), width: 173, height: 144),
            pearl(CGRect(47, 617, 586, 503), width: 174, height: 147),
            pearl(CGRect(769, 644, 541, 440), width: 145, height: 125),
        ]
    }

    static func irisWithMug(from reference: CGImage) -> CGImage {
        Texture(reference, CGRect(1233, 272, 116, 154), outline: [
            1246, 296, 1245, 281, 1263, 288, 1270, 294, 1274, 291, 1276, 281, 1286, 272, 1299, 275, 1303,
            285, 1311, 291, 1328, 282, 1329, 305, 1343, 311, 1346, 324, 1343, 329, 1349, 343, 1342, 348,
            1346, 358, 1343, 371, 1338, 378, 1341, 396, 1336, 410, 1320, 418, 1300, 418, 1297, 425, 1271,
            425, 1267, 416, 1251, 411, 1253, 400, 1236, 393, 1234, 376, 1238, 365, 1233, 356, 1238, 346,
            1234, 338, 1238, 330, 1236, 318, 1241, 306, 1248, 302,
        ]).image
    }
}
