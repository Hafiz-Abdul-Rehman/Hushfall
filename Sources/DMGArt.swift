import AppKit

/// The installer window's backdrop: a cozy dusk with the friends waving you in,
/// a hand-drawn arrow from the app to Applications, and the first-open tip.
enum DMGArt {
    static let size = CGSize(width: 660, height: 440)
    /// Icon centres in Finder's top-left coordinates (used by the DMG layout too).
    static let appSlot = CGPoint(x: 170, y: 222)
    static let appsSlot = CGPoint(x: 490, y: 222)

    static func render(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let friends: [Kind: NSImage] = [
            .button: Puppet(kind: .button).snapshot(side: 520, happy: true, yaw: 0.35, openEyes: true),
            .puff: Puppet(kind: .puff).snapshot(side: 380, happy: true, yaw: -0.45),
            .pebble: Puppet(kind: .pebble).snapshot(side: 340, happy: true, yaw: -0.2),
        ]
        for (name, k) in [("background.png", 1.0), ("background@2x.png", 2.0)] as [(String, CGFloat)] {
            let img = Paint.image(size, scale: k) { ctx in draw(ctx, friends) }
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name)"))
        }
    }

    private static func text(_ s: String, _ font: NSFont, _ color: NSColor, center: CGPoint, shadow: NSShadow? = nil, kern: CGFloat = 0) {
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .kern: kern]
        if let sh = shadow { attrs[.shadow] = sh }
        let a = NSAttributedString(string: s, attributes: attrs)
        let sz = a.size()
        a.draw(at: CGPoint(x: center.x - sz.width / 2, y: center.y - sz.height / 2))
    }

    private static func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let f = NSFont.systemFont(ofSize: size, weight: weight)
        if let d = f.fontDescriptor.withDesign(.rounded), let r = NSFont(descriptor: d, size: size) { return r }
        return f
    }

    private static func draw(_ ctx: CGContext, _ friends: [Kind: NSImage]) {
        let P = Paint.self
        let W = size.width, H = size.height
        // sky
        ctx.drawLinearGradient(P.gradient([P.c(0x1d2058), P.c(0x3c3a94), P.c(0x8270c9), P.c(0xeda5bf), P.c(0xffd2b6)], [0, 0.38, 0.66, 0.86, 1]),
                               start: CGPoint(x: 0, y: H), end: CGPoint(x: 0, y: 60), options: [.drawsAfterEndLocation])
        var g = SeededRNG(11)
        for _ in 0..<70 {
            let s = g.range(1.2, 3)
            P.soft(ctx, CGRect(x: g.range(0, W), y: g.range(200, H), width: s, height: s), P.c(0xffffff, g.range(0.4, 0.95)), hard: 0.5)
        }
        // moon
        let moon = CGPoint(x: 582, y: 372)
        P.soft(ctx, CGRect(x: moon.x - 120, y: moon.y - 120, width: 240, height: 240), P.c(0xffe9c8, 0.3), hard: 0)
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: moon.x - 30, y: moon.y - 30, width: 60, height: 60)); ctx.clip()
        ctx.drawRadialGradient(P.gradient([P.c(0xfffaf0), P.c(0xffe4b8)], [0, 1]), startCenter: CGPoint(x: moon.x - 10, y: moon.y + 10), startRadius: 0,
                               endCenter: moon, endRadius: 32, options: [.drawsAfterEndLocation])
        P.soft(ctx, CGRect(x: moon.x + 4, y: moon.y - 12, width: 12, height: 12), P.c(0xf0cc98, 0.5), hard: 0.4)
        P.soft(ctx, CGRect(x: moon.x - 14, y: moon.y - 4, width: 7, height: 7), P.c(0xf0cc98, 0.5), hard: 0.4)
        ctx.restoreGState()

        // title
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let glow = NSShadow(); glow.shadowColor = NSColor(calibratedRed: 0.75, green: 0.8, blue: 1, alpha: 0.8); glow.shadowBlurRadius = 14
        text("Hushfall", rounded(40, .heavy), .white, center: CGPoint(x: W / 2, y: 384), shadow: glow, kern: 0.5)
        text("cozy snow for your Mac", rounded(14, .medium), NSColor(white: 1, alpha: 0.82), center: CGPoint(x: W / 2, y: 350), kern: 1.2)
        NSGraphicsContext.restoreGraphicsState()

        // far snow hills
        let far = IconRenderer.drift([CGPoint(x: -10, y: 118), CGPoint(x: 140, y: 140), CGPoint(x: 300, y: 112), CGPoint(x: 470, y: 138), CGPoint(x: 670, y: 116)], down: -10)
        ctx.saveGState(); ctx.addPath(far); ctx.clip()
        ctx.drawLinearGradient(P.gradient([P.c(0xe8e3fb), P.c(0xbdb8e8)], [0, 1]), start: CGPoint(x: 0, y: 140), end: CGPoint(x: 0, y: 40), options: [])
        ctx.restoreGState()

        // frosted plates where the two icons sit (labels stay readable in light and dark mode)
        for slot in [appSlot, appsSlot] {
            let c = CGPoint(x: slot.x, y: H - slot.y - 8)
            let plate = CGPath(roundedRect: CGRect(x: c.x - 82, y: c.y - 84, width: 164, height: 164), cornerWidth: 34, cornerHeight: 34, transform: nil)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 18, color: P.c(0x1b1650, 0.35))
            ctx.addPath(plate); ctx.setFillColor(P.c(0x8d82cf, 0.55)); ctx.fillPath()
            ctx.restoreGState()
            ctx.addPath(plate); ctx.setStrokeColor(P.c(0xffffff, 0.35)); ctx.setLineWidth(1.2); ctx.strokePath()
            ctx.saveGState(); ctx.addPath(plate); ctx.clip()
            ctx.drawLinearGradient(P.gradient([P.c(0xffffff, 0.2), P.c(0xffffff, 0)], [0, 1]), start: CGPoint(x: 0, y: c.y + 84), end: CGPoint(x: 0, y: c.y), options: [])
            ctx.restoreGState()
        }

        // the hand-drawn arrow: drag me!
        let a0 = CGPoint(x: appSlot.x + 92, y: H - appSlot.y + 18), a1 = CGPoint(x: appsSlot.x - 94, y: H - appsSlot.y + 18)
        let arc = CGMutablePath()
        arc.move(to: a0)
        arc.addCurve(to: a1, control1: CGPoint(x: a0.x + 40, y: a0.y + 62), control2: CGPoint(x: a1.x - 40, y: a1.y + 62))
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 6, color: P.c(0x2a1f6e, 0.5))
        ctx.addPath(arc)
        ctx.setStrokeColor(P.c(0xffffff, 0.95))
        ctx.setLineWidth(3.2); ctx.setLineCap(.round)
        ctx.setLineDash(phase: 0, lengths: [0.1, 9])
        ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])
        let head = CGMutablePath()
        head.move(to: CGPoint(x: a1.x - 13, y: a1.y + 12)); head.addLine(to: a1); head.addLine(to: CGPoint(x: a1.x - 16, y: a1.y - 4))
        ctx.addPath(head); ctx.setLineWidth(3.6); ctx.setLineJoin(.round); ctx.strokePath()
        ctx.restoreGState()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let soft = NSShadow(); soft.shadowColor = NSColor(calibratedRed: 0.15, green: 0.1, blue: 0.4, alpha: 0.6); soft.shadowBlurRadius = 5
        text("drag me in ❄︎", rounded(15, .bold), .white, center: CGPoint(x: W / 2, y: H - appSlot.y + 76), shadow: soft)
        NSGraphicsContext.restoreGraphicsState()

        // falling flakes
        for _ in 0..<26 {
            let s = g.range(3, 8)
            P.soft(ctx, CGRect(x: g.range(0, W), y: g.range(90, H - 20), width: s, height: s), P.c(0xffffff, g.range(0.35, 0.85)), hard: 0.35)
        }

        // the friends waving from the snow
        func put(_ k: Kind, x: CGFloat, feet: CGFloat, side: CGFloat, frame: CGFloat) {
            guard let i = friends[k]?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            ctx.draw(i, in: CGRect(x: x - side / 2, y: feet - side * 4 / frame, width: side, height: side))
        }
        put(.button, x: 84, feet: 50, side: 175, frame: 72)
        put(.pebble, x: 606, feet: 52, side: 112, frame: 50)
        put(.puff, x: 540, feet: 48, side: 116, frame: 54)

        // front drift
        let front = IconRenderer.drift([CGPoint(x: -10, y: 48), CGPoint(x: 120, y: 66), CGPoint(x: 270, y: 50), CGPoint(x: 420, y: 68),
                                        CGPoint(x: 560, y: 50), CGPoint(x: 670, y: 62)], down: -10)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 10, color: P.c(0x5a50a8, 0.4))
        ctx.addPath(front); ctx.setFillColor(P.c(0xffffff)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState(); ctx.addPath(front); ctx.clip()
        ctx.drawLinearGradient(P.gradient([P.c(0xffffff), P.c(0xeceefd), P.c(0xd5d8f4)], [0, 0.45, 1]), start: CGPoint(x: 0, y: 68), end: CGPoint(x: 0, y: 0), options: [])
        ctx.restoreGState()
        for (x, y) in [(200.0, 52.0), (380.0, 58.0), (470.0, 40.0)] as [(CGFloat, CGFloat)] { IceArt.star(ctx, CGPoint(x: x, y: y), 3.2) }

        // first-open tip, written on the snow
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        text("First open: System Settings → Privacy & Security → Open Anyway", rounded(10.5, .semibold),
             NSColor(calibratedRed: 0.3, green: 0.27, blue: 0.55, alpha: 0.95), center: CGPoint(x: W / 2 + 10, y: 20))
        NSGraphicsContext.restoreGraphicsState()
    }
}
