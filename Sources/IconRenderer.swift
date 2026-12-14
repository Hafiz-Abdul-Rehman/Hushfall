import AppKit

/// Paints the app icon from the same artwork as the characters.
enum IconRenderer {
    static func master() -> CGImage {
        let P = Paint.self
        let S: CGFloat = 1024
        let old = Paint.scale
        Paint.scale = 14
        let rig = Art.button()
        let flakes = (0..<6).map { Art.crystal(seed: UInt64($0 * 31 + 5), size: 30, glow: true) }
        Paint.scale = old
        return P.image(CGSize(width: S, height: S), scale: 1) { ctx in
            let r = CGRect(x: 100, y: 100, width: 824, height: 824)
            let sq = P.rounded(r, 185)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: P.c(0x000000, 0.35))
            ctx.addPath(sq); ctx.setFillColor(P.c(0x1d2b57)); ctx.fillPath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(sq); ctx.clip()
            ctx.drawLinearGradient(P.gradient([P.c(0x8fb0f0), P.c(0x4a63b4), P.c(0x1a2452)], [0, 0.5, 1]),
                                   start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: [])
            P.soft(ctx, CGRect(x: 560, y: 600, width: 460, height: 420), P.c(0xfff0d0, 0.35), hard: 0.1)
            var g = SeededRNG(42)
            for i in 0..<16 {
                let s = g.range(26, 74)
                let x = g.range(120, 900), y = g.range(420, 900)
                ctx.saveGState()
                ctx.setAlpha(g.range(0.55, 0.95))
                ctx.translateBy(x: x, y: y); ctx.rotate(by: g.range(0, 1))
                ctx.draw(flakes[i % flakes.count], in: CGRect(x: -s / 2, y: -s / 2, width: s, height: s))
                ctx.restoreGState()
            }
            for _ in 0..<40 {
                let s = g.range(6, 14)
                P.soft(ctx, CGRect(x: g.range(110, 910), y: g.range(320, 910), width: s, height: s), P.c(0xffffff, 0.8), hard: 0.4)
            }
            let hill = CGMutablePath()
            hill.move(to: CGPoint(x: 80, y: 80))
            hill.addLine(to: CGPoint(x: 80, y: 300))
            hill.addCurve(to: CGPoint(x: 950, y: 250), control1: CGPoint(x: 340, y: 390), control2: CGPoint(x: 700, y: 210))
            hill.addLine(to: CGPoint(x: 950, y: 80))
            hill.closeSubpath()
            P.fill(ctx, hill, P.Shade(light: P.c(0xffffff), mid: P.c(0xeef3fc), dark: P.c(0xb9c9e6), key: CGPoint(x: 0.3, y: 1), occlusion: 0.1))
            Compose.draw(rig, in: ctx, feet: CGPoint(x: 500, y: 285), scale: 9.0, mouth: .grin)
            ctx.restoreGState()
            ctx.addPath(sq)
            ctx.setStrokeColor(P.c(0xffffff, 0.14)); ctx.setLineWidth(3); ctx.strokePath()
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
