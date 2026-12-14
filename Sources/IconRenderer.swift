import AppKit

/// Paints the app icon from the same artwork as the characters.
enum IconRenderer {
    /// The modern macOS icon shape: a squircle with continuous corners.
    private static func squircle(_ r: CGRect) -> CGPath {
        let p = CGMutablePath()
        let n: CGFloat = 5
        let a = r.width / 2, b = r.height / 2
        for i in 0...360 {
            let t = CGFloat(i) / 360 * .pi * 2
            let c = cos(t), s = sin(t)
            let x = r.midX + a * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n)
            let y = r.midY + b * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n)
            if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
        }
        p.closeSubpath()
        return p
    }

    private static func drift(_ pts: [CGPoint], down to: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: pts[0].x, y: to))
        p.addLine(to: pts[0])
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i]
            let m = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            p.addQuadCurve(to: m, control: a)
        }
        p.addLine(to: pts[pts.count - 1])
        p.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: to))
        p.closeSubpath()
        return p
    }

    /// A cozy winter dusk: indigo sky melting into a warm peach glow, a big soft moon,
    /// rolling snow, and Button and Puff up close, beaming.
    static func master() -> CGImage {
        let P = Paint.self
        let S: CGFloat = 1024
        let old = Paint.scale
        Paint.scale = 10
        let flakes = (0..<6).map { Art.crystal(seed: UInt64($0 * 31 + 5), size: 30, glow: true) }
        Paint.scale = old
        let button = Puppet(kind: .button).snapshot(side: 700, happy: true, yaw: 0.3, openEyes: true).cgImage(forProposedRect: nil, context: nil, hints: nil)
        let puff = Puppet(kind: .puff).snapshot(side: 440, happy: true, yaw: -0.42).cgImage(forProposedRect: nil, context: nil, hints: nil)
        return P.image(CGSize(width: S, height: S), scale: 1) { ctx in
            let r = CGRect(x: 100, y: 100, width: 824, height: 824)
            let sq = squircle(r)
            // soft drop shadow under the tile
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: P.c(0x140f3a, 0.28))
            ctx.addPath(sq); ctx.setFillColor(P.c(0x2a2a6e)); ctx.fillPath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(sq); ctx.clip()
            // sky: deep indigo to lavender to a warm peach horizon
            ctx.drawLinearGradient(P.gradient([P.c(0x1c1f55), P.c(0x3d3b97), P.c(0x8a74cf), P.c(0xf2a9c0), P.c(0xffd3b4)], [0, 0.35, 0.62, 0.82, 1]),
                                   start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 260), options: [.drawsAfterEndLocation])
            var g = SeededRNG(7)
            // tiny stars
            for _ in 0..<36 {
                let s = g.range(2, 5)
                P.soft(ctx, CGRect(x: g.range(120, 900), y: g.range(640, 910), width: s, height: s), P.c(0xffffff, g.range(0.5, 0.95)), hard: 0.5)
            }
            // a big soft moon
            let moon = CGPoint(x: 735, y: 750)
            P.soft(ctx, CGRect(x: moon.x - 230, y: moon.y - 230, width: 460, height: 460), P.c(0xffe9c8, 0.35), hard: 0)
            P.soft(ctx, CGRect(x: moon.x - 120, y: moon.y - 120, width: 240, height: 240), P.c(0xfff2d8, 0.5), hard: 0.1)
            let disc = CGRect(x: moon.x - 66, y: moon.y - 66, width: 132, height: 132)
            ctx.saveGState()
            ctx.addEllipse(in: disc); ctx.clip()
            ctx.drawRadialGradient(P.gradient([P.c(0xfffaf0), P.c(0xffe7bf)], [0, 1]), startCenter: CGPoint(x: moon.x - 22, y: moon.y + 24), startRadius: 0,
                                   endCenter: moon, endRadius: 70, options: [.drawsAfterEndLocation])
            for (dx, dy, rr) in [(20.0, -18.0, 14.0), (-24.0, -30.0, 9.0), (28.0, 26.0, 8.0)] as [(CGFloat, CGFloat, CGFloat)] {
                P.soft(ctx, CGRect(x: moon.x + dx - rr, y: moon.y + dy - rr, width: rr * 2, height: rr * 2), P.c(0xf1cf9e, 0.55), hard: 0.4)
            }
            ctx.restoreGState()

            // far hills: soft lavender snow
            let far = drift([CGPoint(x: 60, y: 430), CGPoint(x: 240, y: 470), CGPoint(x: 420, y: 420), CGPoint(x: 640, y: 455),
                             CGPoint(x: 820, y: 410), CGPoint(x: 980, y: 445)], down: 60)
            ctx.saveGState(); ctx.addPath(far); ctx.clip()
            ctx.drawLinearGradient(P.gradient([P.c(0xe9e4fb), P.c(0xc3bfea)], [0, 1]), start: CGPoint(x: 0, y: 470), end: CGPoint(x: 0, y: 280), options: [])
            ctx.restoreGState()
            // falling snow behind the friends
            for _ in 0..<22 {
                let s = g.range(8, 22)
                P.soft(ctx, CGRect(x: g.range(110, 910), y: g.range(330, 900), width: s, height: s), P.c(0xffffff, g.range(0.35, 0.8)), hard: 0.35)
            }
            // middle drift
            let mid = drift([CGPoint(x: 60, y: 300), CGPoint(x: 280, y: 345), CGPoint(x: 520, y: 310), CGPoint(x: 760, y: 350), CGPoint(x: 980, y: 315)], down: 60)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 18, color: P.c(0x6d5fb0, 0.35))
            ctx.addPath(mid); ctx.setFillColor(P.c(0xf6f4ff)); ctx.fillPath()
            ctx.restoreGState()
            ctx.saveGState(); ctx.addPath(mid); ctx.clip()
            ctx.drawLinearGradient(P.gradient([P.c(0xffffff), P.c(0xe4e3f8), P.c(0xc8cbee)], [0, 0.45, 1]), start: CGPoint(x: 0, y: 350), end: CGPoint(x: 0, y: 100), options: [])
            ctx.restoreGState()

            // the friends, up close (each snapshot is a square; feet sit near its bottom)
            if let b = button {
                let side: CGFloat = 700
                ctx.draw(b, in: CGRect(x: 405 - side / 2, y: 178 - side * 4 / 72, width: side, height: side))
            }
            if let p = puff {
                let side: CGFloat = 440
                ctx.draw(p, in: CGRect(x: 740 - side / 2, y: 190 - side * 4 / 54, width: side, height: side))
            }
            // a soft front drift tucks their feet into the snow
            let front = drift([CGPoint(x: 60, y: 170), CGPoint(x: 220, y: 215), CGPoint(x: 430, y: 182), CGPoint(x: 640, y: 222),
                               CGPoint(x: 830, y: 190), CGPoint(x: 980, y: 215)], down: 60)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 5), blur: 14, color: P.c(0x5c58a8, 0.4))
            ctx.addPath(front); ctx.setFillColor(P.c(0xffffff)); ctx.fillPath()
            ctx.restoreGState()
            ctx.saveGState(); ctx.addPath(front); ctx.clip()
            ctx.drawLinearGradient(P.gradient([P.c(0xffffff), P.c(0xeef0ff), P.c(0xd2d6f3)], [0, 0.4, 1]), start: CGPoint(x: 0, y: 225), end: CGPoint(x: 0, y: 90), options: [])
            ctx.restoreGState()
            for (x, y, k) in [(300.0, 175.0, 1.0), (560.0, 190.0, 0.8), (860.0, 180.0, 0.9), (180.0, 150.0, 0.7)] as [(CGFloat, CGFloat, CGFloat)] {
                IceArt.star(ctx, CGPoint(x: x, y: y), 9 * k)
                P.soft(ctx, CGRect(x: x - 14 * k, y: y - 14 * k, width: 28 * k, height: 28 * k), P.c(0xd9ecff, 0.5), hard: 0.1)
            }
            // a few crisp crystals drifting in front
            for (i, (x, y, sz)) in [(190.0, 700.0, 70.0), (560.0, 850.0, 48.0), (880.0, 540.0, 56.0), (150.0, 430.0, 40.0)].enumerated() as EnumeratedSequence<[(CGFloat, CGFloat, CGFloat)]> {
                ctx.saveGState()
                ctx.setAlpha(0.9)
                ctx.translateBy(x: x, y: y); ctx.rotate(by: CGFloat(i) * 0.4)
                ctx.draw(flakes[i % flakes.count], in: CGRect(x: -sz / 2, y: -sz / 2, width: sz, height: sz))
                ctx.restoreGState()
            }
            // glassy top sheen
            ctx.drawLinearGradient(P.gradient([P.c(0xffffff, 0.16), P.c(0xffffff, 0)], [0, 1]), start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 640), options: [])
            ctx.restoreGState()
            // fine inner rim
            ctx.addPath(sq)
            ctx.setStrokeColor(P.c(0xffffff, 0.22)); ctx.setLineWidth(3); ctx.strokePath()
        }
    }

    static func render(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let big = master()
        let sizes: [(String, Int)] = [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                                      ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)]
        for (name, px) in sizes {
            let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: Paint.space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.interpolationQuality = .high
            ctx.draw(big, in: CGRect(x: 0, y: 0, width: px, height: px))
            let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/icon_\(name).png"))
        }
    }
}
