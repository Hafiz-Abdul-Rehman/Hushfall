import AppKit

/// The view inside the popover: sky, light, three ridges and the ground the friends stand on.
/// Painted once per season.
enum SeasonLandscape {
    static let size = CGSize(width: 372, height: 326)
    /// Where the friends' feet go.
    static let ground: CGFloat = 50
    private static var scenes: [Season: CGImage] = [:]

    struct Palette {
        let sky: [UInt32]          // top to horizon
        let ridges: [UInt32]       // far to near
        let crest: UInt32          // lit edge of the ground
        let base: UInt32           // the ground at the bottom, and the panel under it
        let accent: UInt32
    }

    static func palette(_ s: Season) -> Palette {
        switch s {
        case .winter: return Palette(sky: [0x25335f, 0x5a6ba6, 0xd9b9c6], ridges: [0x8593c0, 0x5d6fa3, 0x3d4d80], crest: 0xe6eefb, base: 0x202c50, accent: 0xa9c6ff)
        case .spring: return Palette(sky: [0x6d86ae, 0xb9bfd3, 0xf8dcd3], ridges: [0xb7a9c0, 0x9a86a6, 0x74688a], crest: 0x9fb07e, base: 0x3b3350, accent: 0xffc2d2)
        case .summer: return Palette(sky: [0x14284e, 0x3b5c86, 0xf0a878], ridges: [0x5d6f8c, 0x3a5470, 0x233f55], crest: 0x44694f, base: 0x122a35, accent: 0xffd98a)
        case .autumn: return Palette(sky: [0x51618a, 0xc08f86, 0xffd296], ridges: [0xc58e76, 0x9f5f4d, 0x6f3f3d], crest: 0xb98247, base: 0x37211f, accent: 0xffc58a)
        case .rain: return Palette(sky: [0x33475a, 0x5f7686, 0x9fb2b8], ridges: [0x7d929c, 0x5a717e, 0x3d5360], crest: 0x54705f, base: 0x182a35, accent: 0xa6dbe6)
        }
    }

    static func image(for season: Season) -> CGImage {
        if let cached = scenes[season] { return cached }
        let p = palette(season), h = size.height
        let image = Paint.image(size, scale: 2) { ctx in
            var g = SeededRNG(UInt64(Season.allCases.firstIndex(of: season)!) * 311 + 41)
            ctx.drawLinearGradient(Paint.gradient(p.sky.map { Paint.c($0) }, [0, 0.55, 1]), start: CGPoint(x: 0, y: h),
                                   end: CGPoint(x: 0, y: 104), options: [.drawsAfterEndLocation])
            light(season, in: ctx, &g)
            for i in 0..<3 { ridge(i, season, p, in: ctx, &g) }
            foreground(season, p, in: ctx, &g)
        }
        scenes[season] = image
        return image
    }

    private static func light(_ s: Season, in ctx: CGContext, _ g: inout SeededRNG) {
        func glow(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: UInt32, _ a: CGFloat) {
            Paint.soft(ctx, CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2), Paint.c(c, a))
        }
        func cloud(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ c: UInt32, _ a: CGFloat) {
            for i in 0..<7 {
                let t = CGFloat(i) / 6, r = w * (0.13 + 0.13 * sin(.pi * t)) * g.range(0.85, 1.15)
                Paint.soft(ctx, CGRect(x: x + (t - 0.5) * w - r, y: y - r * 0.55 + g.range(-2, 3), width: r * 2, height: r * 1.1), Paint.c(c, a), hard: 0.2)
            }
        }
        switch s {
        case .winter:
            for _ in 0..<46 {
                let d = g.range(0.5, 1.5)
                ctx.setFillColor(Paint.c(0xffffff, g.range(0.2, 0.75)))
                ctx.fillEllipse(in: CGRect(x: g.range(0, 372), y: g.range(176, 326), width: d, height: d))
            }
            glow(300, 262, 62, 0xdfe6ff, 0.34)
            // a thin moon
            ctx.saveGState()
            let moon = CGMutablePath()
            moon.addEllipse(in: CGRect(x: 289, y: 251, width: 22, height: 22))
            ctx.addPath(moon); ctx.clip()
            ctx.addRect(CGRect(x: 280, y: 240, width: 50, height: 50))
            ctx.addEllipse(in: CGRect(x: 281, y: 254, width: 22, height: 22))
            ctx.clip(using: .evenOdd)
            ctx.setFillColor(Paint.c(0xfdf6e4)); ctx.fill(CGRect(x: 280, y: 240, width: 50, height: 50))
            ctx.restoreGState()
        case .spring:
            glow(286, 214, 130, 0xfff1dc, 0.75)
            cloud(86, 226, 120, 0xffffff, 0.34); cloud(238, 262, 90, 0xffffff, 0.26); cloud(334, 206, 80, 0xffffff, 0.3)
        case .summer:
            glow(96, 118, 170, 0xffb27a, 0.6); glow(96, 118, 70, 0xffe0a8, 0.7)
            for _ in 0..<16 {
                let d = g.range(0.6, 1.4)
                ctx.setFillColor(Paint.c(0xffffff, g.range(0.2, 0.6)))
                ctx.fillEllipse(in: CGRect(x: g.range(0, 372), y: g.range(236, 326), width: d, height: d))
            }
            cloud(270, 176, 130, 0xf2a58c, 0.24)
        case .autumn:
            glow(262, 146, 160, 0xffe2ad, 0.75); glow(262, 146, 34, 0xfff6da, 0.95)
            cloud(92, 214, 130, 0xffe3c4, 0.24); cloud(300, 236, 100, 0xffd9c0, 0.2)
        case .rain:
            for (x, y, w, a) in [(60.0, 292.0, 190.0, 0.5), (210, 306, 230, 0.55), (340, 284, 170, 0.5), (140, 262, 160, 0.3), (290, 252, 150, 0.26)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                cloud(x, y, w, 0x25333f, a)
            }
            glow(186, 150, 170, 0xdbe7e8, 0.34)
        }
    }

    private static func ridge(_ i: Int, _ s: Season, _ p: Palette, in ctx: CGContext, _ g: inout SeededRNG) {
        let k = CGFloat(i), a = g.range(0, 6), b = g.range(0, 6)
        let level: CGFloat = 126 - k * 20, swell: CGFloat = 17 - k * 3
        func y(_ x: CGFloat) -> CGFloat { level + sin(x / (74 + k * 16) + a) * swell + sin(x / 31 + b) * 3.4 }
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -2, y: 0))
        for x in stride(from: CGFloat(-2), through: 376, by: 2) { path.addLine(to: CGPoint(x: x, y: y(x))) }
        path.addLine(to: CGPoint(x: 376, y: 0))
        path.closeSubpath()
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        // haze settles in the valleys
        ctx.drawLinearGradient(Paint.gradient([Paint.c(p.ridges[i]), Paint.c(p.ridges[max(0, i - 1)])], [0, 1]),
                               start: CGPoint(x: 0, y: level + swell), end: CGPoint(x: 0, y: level - 42), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
        guard i > 0 else { return }
        var x = g.range(-6, 4)
        while x < 378 {
            // trees stand in groups with clearings between them
            let group = sin(x / 41 + a * 2) + sin(x / 17 + b) * 0.5
            defer { x += g.range(3.5, 8) * (0.8 + k * 0.35) }
            guard group > -0.15 else { continue }
            let h = g.range(10, 19) * (0.7 + k * 0.42), at = CGPoint(x: x, y: y(x) - 2)
            switch s {
            case .winter, .rain: conifer(at, h * 1.25, Paint.c(p.ridges[i]), snow: s == .winter, ctx)
            case .spring, .autumn, .summer: broadleaf(at, h, s, p.ridges[i], k, ctx, &g)
            }
        }
    }

    private static func conifer(_ p: CGPoint, _ h: CGFloat, _ c: CGColor, snow: Bool, _ ctx: CGContext) {
        for j in 0..<4 {
            let t = CGFloat(j) / 4, w = h * 0.27 * (1 - t * 0.72), y = p.y + h * (0.1 + t * 0.62)
            ctx.move(to: CGPoint(x: p.x - w, y: y))
            ctx.addQuadCurve(to: CGPoint(x: p.x, y: y + h * 0.36), control: CGPoint(x: p.x - w * 0.24, y: y + h * 0.09))
            ctx.addQuadCurve(to: CGPoint(x: p.x + w, y: y), control: CGPoint(x: p.x + w * 0.24, y: y + h * 0.09))
            ctx.addQuadCurve(to: CGPoint(x: p.x - w, y: y), control: CGPoint(x: p.x, y: y - h * 0.05))
            ctx.setFillColor(c); ctx.fillPath()
            guard snow else { continue }
            ctx.move(to: CGPoint(x: p.x - w * 0.8, y: y + h * 0.03))
            ctx.addQuadCurve(to: CGPoint(x: p.x, y: y + h * 0.33), control: CGPoint(x: p.x - w * 0.2, y: y + h * 0.1))
            ctx.setStrokeColor(Paint.c(0xffffff, 0.34)); ctx.setLineWidth(0.9); ctx.strokePath()
        }
    }

    private static func broadleaf(_ p: CGPoint, _ h: CGFloat, _ s: Season, _ ridge: UInt32, _ k: CGFloat, _ ctx: CGContext, _ g: inout SeededRNG) {
        let tones: [UInt32]
        switch s {
        case .spring: tones = [0xe9b9c8, 0xd79fb6, 0xf4d3da]
        case .summer: tones = [0x2f5358, 0x274a52, 0x3b6060]
        default: tones = [0xc9743c, 0xb4532f, 0xd99a45, 0x9c4331]
        }
        let tone = tones[Int(g.next() % UInt64(tones.count))]
        ctx.setFillColor(Paint.c(ridge)); ctx.fill(CGRect(x: p.x - 0.7, y: p.y, width: 1.4, height: h * 0.5))
        for _ in 0..<9 {
            let r = h * g.range(0.15, 0.27), x = p.x + g.range(-0.3, 0.3) * h, y = p.y + h * g.range(0.46, 0.96)
            ctx.setFillColor(Paint.c(tone, s == .summer ? 0.9 : 0.5 + k * 0.16)); ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            Paint.soft(ctx, CGRect(x: x - r, y: y - r * 0.3, width: r * 1.6, height: r * 1.4), Paint.c(0xfff0d8, 0.16))
        }
    }

    private static func foreground(_ s: Season, _ p: Palette, in ctx: CGContext, _ g: inout SeededRNG) {
        func y(_ x: CGFloat) -> CGFloat { ground + 13 + sin(x / 61 + 0.8) * 4.5 + sin(x / 23) * 1.2 }
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -2, y: -2))
        for x in stride(from: CGFloat(-2), through: 376, by: 2) { path.addLine(to: CGPoint(x: x, y: y(x))) }
        path.addLine(to: CGPoint(x: 376, y: -2))
        path.closeSubpath()
        if s != .winter {
            // grass along the rise
            ctx.setLineCap(.round)
            for _ in 0..<230 {
                let x = g.range(-2, 374), h = g.range(3, 8), lean = g.range(-2.4, 2.8)
                ctx.move(to: CGPoint(x: x, y: y(x) - 2))
                ctx.addQuadCurve(to: CGPoint(x: x + lean, y: y(x) + h), control: CGPoint(x: x, y: y(x) + h * 0.5))
                ctx.setStrokeColor(Paint.c(p.crest, g.range(0.5, 1))); ctx.setLineWidth(g.range(0.7, 1.3)); ctx.strokePath()
            }
        }
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        ctx.drawLinearGradient(Paint.gradient([Paint.c(p.crest), Paint.c(p.crest).blend(Paint.c(p.base), 0.5), Paint.c(p.base)], [0, 0.45, 1]),
                               start: CGPoint(x: 0, y: ground + 17), end: CGPoint(x: 0, y: 4), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
        guard s.leafy else { return }
        let art = LeafArt.of(s)
        for _ in 0..<(s == .autumn ? 120 : 90) {
            let x = g.range(0, 372), t = g.unit(), at = CGPoint(x: x, y: y(x) - 1 - t * 40)
            let piece = art.pieces[Int(g.next() % UInt64(art.pieces.count))], d = (s == .autumn ? 13 : 9) * (0.75 + t * 0.5)
            ctx.saveGState()
            ctx.translateBy(x: at.x, y: at.y); ctx.scaleBy(x: 1, y: g.range(0.35, 0.6)); ctx.rotate(by: g.range(-3, 3))
            ctx.setAlpha(1 - t * 0.72)
            ctx.draw(piece.face, in: CGRect(x: -d / 2, y: -d / 2, width: d, height: d))
            ctx.restoreGState()
        }
    }
}

private extension CGColor {
    func blend(_ o: CGColor, _ t: CGFloat) -> CGColor {
        NSColor(cgColor: self)!.blended(withFraction: t, of: NSColor(cgColor: o)!)!.cgColor
    }
}
