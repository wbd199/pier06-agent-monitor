import AppKit

// 让挂钟和成员名册共用木框，让大屏和今日用量共用显示器外壳。
extension ResetCardLighting {
    func drawFrame(_ box: CGRect, header: CGFloat, sky: CGFloat?) {
        let lighting = light
        let walnut: Ink = 0x542815
        let centerY = box.minY + header / 2
        rounded(box.offsetBy(dx: 0, dy: 3), 12, 0x38190e, 0.28)
        rounded(box, 12, lighting.tint(0x482312, 0x482036, 0x100e25))
        rounded(box.inset(1.5), 10.5, lighting.tint(0x9b4726, 0x933a30, 0x764345))
        rounded(box.inset(2).offsetBy(dx: 0, dy: -0.5), 10, lighting.tint(0xffdd94, 0xffc776, 0xd29958))
        let plank = CGRect(box.minX + 2.5, box.minY + 3.5, box.width - 5, box.height - 7)
        scope { ctx in
            ctx.addPath(CGPath(roundedRect: plank, cornerWidth: 9, cornerHeight: 9, transform: nil))
            ctx.clip()
            ctx.drawLinearGradient(wood, start: plank.origin, end: CGPoint(x: plank.minX, y: box.minY + header),
                                   options: .drawsAfterEndLocation)
            for (x, y, length) in [(34, 7, 32), (103, 11, 30), (135, 10, 12), (164, 7, 65),
                                   (117, 22, 52), (173, 19, 19), (204, 24, 31), (58, 26, 38)] {
                let line = CGRect(box.minX + CGFloat(x), box.minY + CGFloat(y), CGFloat(length), 1)
                rounded(line, 0.5, 0x8a3f19, 0.19)
                rounded(line.offsetBy(dx: 3, dy: 1), 0.5, 0xffdb91, 0.45 - 0.35 * lighting.strength)
            }
            if let sky { drawSky(x: sky, y: centerY) }
            for x in [box.minX + 10, box.maxX - 10] {
                lighting.glow(x, centerY, 15, 14, 0xffad42, 0.45 * lighting.night)
            }
        }
        for x in [box.minX + 10, box.maxX - 10] {
            let bolt = CGRect(x - 3, centerY - 3, 6, 6)
            ellipse(bolt, walnut)
            ellipse(bolt.inset(1), lighting.tint(0xffcf6d, 0xffdf85, 0xffeca4))
            rounded(CGRect(x - 1.5, centerY - 0.5, 3, 1), 0.5, 0x93552b)
        }
        let paper = CGRect(box.minX + 5, box.minY + header - 2, box.width - 10, box.height - header - 3)
        rounded(paper, 7, 0xffc574)
        rounded(paper.offsetBy(dx: 0, dy: -1), 7, walnut)
        rounded(paper.inset(1.5), 5.5, lighting.tint(0xe4b67b, 0xe39160, 0x846166))
        rounded(paper.inset(2), 5, self.paper)
    }
}

func drawMonitorFrame(_ box: CGRect, lighting light: StudioLighting) {
    let frame = light.tint(0x40475a, 0x544253, 0x32344f)
    let highlight = light.tint(0x898a91, 0xc3856c, 0x64628c)
    let brass = light.tint(0xe5b568, 0xffaf63, 0xcd8748)
    rounded(box.offsetBy(dx: 0, dy: 3), 15, 0x26151e, 0.36)
    rounded(box, 15, 0x231821)
    rounded(box.inset(1.5), 13.5, 0x262535)
    let top = box.inset(2).offsetBy(dx: 0, dy: -0.5)
    rounded(top, 13, highlight)
    rounded(top.offsetBy(dx: 0, dy: 1.5), 13, frame)
    rounded(box.inset(7), 9, 0x1b1d29)
    rounded(box.inset(8), 8, brass)
    rounded(box.inset(9), 7, 0x08191f)
    for x in [box.minX + 9, box.maxX - 9] {
        for y in [box.minY + 9, box.maxY - 9] {
            let bolt = CGRect(x - 2.5, y - 2.5, 5, 5)
            ellipse(bolt, 0x271f24)
            ellipse(bolt.inset(0.8), brass)
            rounded(CGRect(x - 1.2, y - 0.5, 2.4, 1), 0, 0x6f442d)
        }
    }
    let glass = box.inset(11)
    scope { ctx in
        ctx.addPath(CGPath(roundedRect: glass, cornerWidth: 6, cornerHeight: 6, transform: nil))
        ctx.clip()
        let top = light.tint(0x224853, 0x34454f, 0x192f4a)
        let bottom = light.tint(0x11323a, 0x18303a, 0x101e32)
        let surface = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [color(top).cgColor, color(bottom).cgColor] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(surface, start: glass.origin, end: CGPoint(x: glass.minX, y: glass.maxY), options: [])
        for y in stride(from: glass.minY, to: glass.maxY, by: 3) {
            rounded(CGRect(glass.minX, y, glass.width, 1), 0, 0x071b21, 0.12)
        }
        rounded(CGRect(glass.minX, glass.minY, glass.width, 1), 0, 0xcfeae1, 0.4)
    }
}
