import AppKit
import Pier06Core
import XCTest

@testable import Pier06

func pixels(_ area: CGRect, draw: () -> Void) -> Data {
    let frame = bitmap(width: Int(area.width), height: Int(area.height)) {
        NSGraphicsContext.pen.translateBy(x: -area.minX, y: -area.minY)
        draw()
    }
    return Data(bytes: frame.bitmapData!, count: frame.bytesPerRow * frame.pixelsHigh)
}

final class SceneRenderingTests: XCTestCase {
    func testWoodFloorSeamsSurviveDesktopScaling() throws {
        let art = try Artwork()
        for width in [480, 624, 768, 960] {
            for scale in [1, 2] {
                let factor = CGFloat(width * scale) / Stage.bounds.width
                let resize = CGAffineTransform(scaleX: factor, y: factor)
                // 机房前的空地跨过多块木板。取每行均值，避免把单个木节误计为板缝。
                let aisle = CGRect(1080, 435, 150, 210).applying(resize).integral
                let data = pixels(aisle) { paint(art.background, in: Stage.bounds.applying(resize)) }
                let w = Int(aisle.width)
                var previous = 255, seams = 0
                for row in 0..<Int(aisle.height) {
                    var sum = 0
                    for x in 0..<w { sum += Int(data[4 * (row * w + x) + 1]) }
                    let green = sum / w
                    if green - previous >= 15 { seams += 1 }
                    previous = green
                }
                XCTAssertGreaterThanOrEqual(seams, 5, "\(width) pt at \(scale)x")
            }
        }
    }

    func testWoodFloorStaysBehindFurnitureAndRugs() throws {
        let art = try Artwork()
        let reference = try Artwork.image("Reference", width: 1536, height: 1024)
        for rect in [CGRect(223, 338, 80, 27), CGRect(220, 411, 75, 15),
                     CGRect(197, 480, 65, 94), CGRect(107, 727, 102, 62), CGRect(704, 731, 130, 35),
                     CGRect(1174, 755, 144, 45), CGRect(1210, 335, 16, 44), CGRect(996, 864, 26, 20)] {
            let original = pixels(rect) { paint(reference, in: Stage.bounds) }
            XCTAssertEqual(pixels(rect) { paint(art.background, in: Stage.bounds) }, original, "\(rect)")
        }
        // 比较两排桌腿各自平移前后的区域，防止铺板纹理盖住桌腿。
        for (leg, offset) in [(CGRect(496, 435, 10, 26), Stage.rearOffset),
                              (CGRect(495, 599, 10, 25), Stage.frontOffset)] {
            let original = pixels(leg) { paint(reference, in: Stage.bounds) }
            let placed = pixels(leg.offsetBy(dx: 0, dy: offset)) { paint(art.background, in: Stage.bounds) }
            XCTAssertEqual(placed, original, "\(leg)")
        }
        let deck = CGRect(721, 875, 206, 17)
        XCTAssertNotEqual(pixels(deck) { paint(art.background, in: Stage.bounds) },
                          pixels(deck) { paint(reference, in: Stage.bounds) })
    }

    func testJoineryIsInBackgroundBeforeAnyEmployeeOrReadout() throws {
        let art = try Artwork()
        let timber = try Artwork.image("Joinery", width: 1536, height: 1024)
        let empty = Sample("empty").scene(art, width: 768, scenario: "empty")
        XCTAssertEqual(Stage.aprons.count, Seating.capacity)
        for (i, face) in Stage.aprons.enumerated() {
            let panel = Texture(timber, CGRect(face.minX, face.minY, face.width, 35))
            let blank = pixels(face) { paint(art.background, in: Stage.bounds) }
            XCTAssertEqual(blank, pixels(face) { paint(panel.image, in: face) })
            XCTAssertEqual(blank, pixels(face) { art.foreground[i].draw() })
            let area = empty.layout.tagBox(i).integral
            XCTAssertEqual(pixels(area) { empty.drawTags() }, pixels(area) {})
            XCTAssertEqual(empty.target(empty.layout.labels[i]), .background)
        }
        let beam = Stage.pierSign
        let front = Texture(timber, CGRect(455, 895, 625, 47))
        XCTAssertEqual(pixels(beam) { paint(art.background, in: Stage.bounds) },
                       pixels(beam) { paint(front.image, in: CGRect(455, 895, 625, 60)) })
    }

    func testWindowWavesMoveAndRepeat() {
        let sea = WindowSea()
        for area in [CGRect(477, 177, 76, 51), CGRect(689, 181, 42, 46), CGRect(731, 177, 42, 51),
                     CGRect(790, 196, 32, 10), CGRect(950, 177, 76, 51)] {
            func waves(_ t: Double) -> Data { pixels(area) { sea.draw(at: t) } }
            let start = waves(0)
            XCTAssertNotEqual(start, waves(0.1), "\(area)")
            XCTAssertNotEqual(start, waves(0.2), "\(area)")
            XCTAssertNotEqual(start, waves(0.4), "\(area)")
            XCTAssertEqual(start, waves(WindowSea.period))
        }
    }

    func testWindowWavesLeaveTheSceneryAndRoomUntouched() {
        let sea = WindowSea()
        let area = CGRect(460, 110, 580, 145)
        let protected = [
            CGRect(460, 110, 580, 66), CGRect(460, 230, 580, 25), // 天空、窗台
            CGRect(510, 176, 9, 54), CGRect(554, 176, 17, 54), CGRect(475, 194, 79, 6), // 窗棂
            CGRect(483, 225, 7, 3), CGRect(585, 175, 71, 55), // 左窗绿叶、花盆
            CGRect(657, 207, 29, 23), CGRect(884, 212, 48, 18), // 玻璃瓶、右侧绿叶
            CGRect(792, 165, 28, 31), CGRect(821, 166, 110, 20), // 帆船、灯塔、海岸
        ]
        let empty = pixels(area) {}
        for t in 0..<24 {
            let masked = pixels(area) {
                NSGraphicsContext.pen.clip(to: protected)
                sea.draw(at: Double(t) * 0.5)
            }
            XCTAssertEqual(masked, empty, "frame \(t)")
        }
    }

    func testPierWaterMovesAroundRocksAndPilingsAndRepeatsWithTheWindow() throws {
        let pier = try Artwork().pierWater
        for area in [CGRect(71, 960, 159, 34), CGRect(279, 945, 160, 41), CGRect(738, 978, 61, 19),
                     CGRect(927, 957, 92, 31), CGRect(1335, 974, 112, 19)] {
            func waves(_ t: Double) -> Data { pixels(area) { pier.draw(at: t) } }
            let start = waves(0)
            XCTAssertNotEqual(start, waves(0.1), "\(area)")
            XCTAssertNotEqual(start, waves(0.2), "\(area)")
            XCTAssertNotEqual(start, waves(0.4), "\(area)")
            XCTAssertEqual(start, waves(WindowSea.period))
        }
    }

    func testPierWaterAvoidsDeckRocksAndTransparentEdges() throws {
        let pier = try Artwork().pierWater
        let area = CGRect(0, 892, 1536, 132)
        let protected = [
            CGRect(460, 898, 615, 27), CGRect(469, 931, 30, 42), CGRect(752, 931, 31, 42),
            CGRect(100, 918, 60, 31), CGRect(160, 950, 36, 21), CGRect(1213, 949, 36, 16),
            CGRect(1398, 917, 48, 30), CGRect(0, 962, 35, 62), CGRect(1508, 962, 28, 62),
            CGRect(0, 1008, 1536, 16),
        ]
        let empty = pixels(area) {}
        for composite in [false, true] {
            let allFrames = pixels(area) {
                NSGraphicsContext.pen.clip(to: protected)
                for t in 0..<24 { pier.draw(at: Double(t) * 0.5, composite: composite) }
            }
            XCTAssertEqual(allFrames, empty)
        }
    }

    func testWaterReusesOneFrameUntilTimeScaleOrLightingChanges() {
        var strip = WaterStrip()
        var draws = 0
        let bounds = CGRect(0, 0, 60, 20)
        func render(_ time: Double, scale: CGFloat = 1, lighting: StudioLighting = .day) -> Data {
            pixels(CGRect(0, 0, 120, 40)) {
                NSGraphicsContext.pen.scaleBy(x: scale, y: scale)
                strip.paintFrame(bounds, at: time, lighting: lighting) {
                    draws += 1
                    ellipse(bounds, jade)
                }
            }
        }
        let first = render(0)
        XCTAssertEqual(first, render(0.2))
        XCTAssertEqual(draws, 1)
        _ = render(0.4)
        XCTAssertEqual(draws, 2)
        XCTAssertNotEqual(first, render(0.4, scale: 2))
        XCTAssertEqual(draws, 3)
        let night = StudioLighting(at: Sample("night").date)
        _ = render(0.4, scale: 2, lighting: night)
        _ = render(0.6, scale: 2, lighting: night)
        XCTAssertEqual(draws, 4)
        _ = render(0)
        XCTAssertEqual(draws, 5)
    }

    func testCompositedWaterPreservesPositionsAndTransparentEdges() throws {
        let studio = Studio(art: try Artwork())
        for width: CGFloat in [480, 624, 960] {
            studio.configure(options: DisplayOptions(), width: width, maxSize: CGSize(width: 2400, height: 1800))
            for scale: CGFloat in [1, 2] {
                func render(_ composite: Bool) -> NSBitmapImageRep {
                    bitmap(width: Int(studio.layout.size.width * scale),
                           height: Int(studio.layout.size.height * scale), scale: scale) {
                        studio.drawActors(compositeWater: composite)
                    }
                }
                let original = render(false), layered = render(true)
                for region in [studio.windowSea.bounds, PierWater.bounds] {
                    let box = studio.layout.convert(region).inset(-2)
                    var visible = 0, different = 0, outside = 0
                    for y in max(0, Int(box.minY * scale))..<min(original.pixelsHigh, Int(ceil(box.maxY * scale))) {
                        let a = original.bitmapData! + y * original.bytesPerRow
                        let b = layered.bitmapData! + y * layered.bytesPerRow
                        for x in max(0, Int(box.minX * scale))..<min(original.pixelsWide, Int(ceil(box.maxX * scale))) {
                            let alpha = 4 * x + 3
                            if a[alpha] > 0 { visible += 1 }
                            if a[alpha] == 0 && b[alpha] > 4 { outside += 1 }
                            if abs(Int(a[alpha]) - Int(b[alpha])) > 4 { different += 1 }
                        }
                    }
                    XCTAssertGreaterThan(visible, 80)
                    XCTAssertLessThanOrEqual(different, visible / 100)
                    XCTAssertEqual(outside, 0)
                }
                studio.advance(0.3)
            }
        }
    }

    func testSeaUsesTheSceneClockAndRestoresStillArtWithReducedMotion() throws {
        let studio = Studio(art: try Artwork())
        for width: CGFloat in [480, 624, 960] {
            var options = DisplayOptions()
            func apply() {
                studio.configure(options: options, width: width, maxSize: CGSize(width: 2000, height: 2000))
            }
            apply()
            for region in [CGRect(466, 154, 565, 84), CGRect(0, 894, 1536, 130)] {
                let area = studio.layout.convert(region).integral
                let background = pixels(area) { paint(studio.art.background, in: studio.layout.room) }
                // 木梁在背景内，刻字在读数层。分别验证静止水层和最终合成。
                let still = pixels(area) {
                    paint(studio.art.background, in: studio.layout.room)
                    studio.drawDock()
                }
                func render() -> Data { pixels(area) { studio.drawAll() } }
                let first = render()
                studio.advance(0.5)
                XCTAssertNotEqual(first, render())
                options.reduced = true
                apply()
                XCTAssertEqual(still, render())
                studio.advance(1)
                XCTAssertEqual(still, render())
                XCTAssertEqual(background, pixels(area) {
                    paint(studio.art.background, in: studio.layout.room)
                    studio.drawActors()
                })
                options.reduced = false
                apply()
                XCTAssertNotEqual(still, render())
            }
        }
    }
}
