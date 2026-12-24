import AppKit
import CoreImage
import SpriteKit

/// Painted leaves and petals. Each one has a face, a paler underside and a soft contact shadow.
/// Everything airborne shares one sheet, so a whole flurry costs very few draw calls.
final class LeafArt {
    struct Piece {
        let face: CGImage, back: CGImage, shade: CGImage
        /// The leaf's outline in deep shadow, laid over it when little light gets there.
        let night: CGImage
        let faceTex: SKTexture, backTex: SKTexture, shadeTex: SKTexture
        /// Typical size on the desktop, in points.
        let size: ClosedRange<CGFloat>
        let weight: CGFloat
    }

    static let autumn = LeafArt(.autumn)
    static let spring = LeafArt(.spring)
    static func of(_ season: Season) -> LeafArt { season == .spring ? spring : autumn }

    let pieces: [Piece]
    /// How dark the contact shadow is: petals are thin and let light through.
    let shadeAlpha: CGFloat
    /// Out-of-focus pieces that drift past very close to the eye.
    let blurred: [SKTexture]
    private let totalWeight: CGFloat

    /// The canvas every piece is drawn on: the origin is the middle and the stem points down.
    private static let side: CGFloat = 48
    private static let density: CGFloat = 2

    func pick() -> Int {
        var r = CGFloat.random(in: 0..<totalWeight)
        for (i, p) in pieces.enumerated() {
            r -= p.weight
            if r < 0 { return i }
        }
        return pieces.count - 1
    }

    private enum Species { case maple, oak, beech, ginkgo, petal, blossom }

    /// Centre, body and edge colours of one piece.
    private struct Tint { let core: UInt32, body: UInt32, edge: UInt32, vein: UInt32 }

    private init(_ season: Season) {
        let crimson = Tint(core: 0xdc7a3c, body: 0xb83c2b, edge: 0x7c2023, vein: 0xf0b27c)
        let ember = Tint(core: 0xf2b551, body: 0xdd7629, edge: 0xa5421f, vein: 0xffdc9c)
        let gold = Tint(core: 0xf8de84, body: 0xe7b03c, edge: 0xb97a22, vein: 0xfff0b8)
        let russet = Tint(core: 0xc98d57, body: 0x9d5d34, edge: 0x653920, vein: 0xe2b98a)
        let olive = Tint(core: 0xe0cb6c, body: 0xb9983e, edge: 0x7b6b2e, vein: 0xf2e6a6)
        let blush = Tint(core: 0xf3a9bf, body: 0xfbd9e2, edge: 0xfff4f5, vein: 0xf0a0b8)
        let milk = Tint(core: 0xf6c3d0, body: 0xfdebee, edge: 0xffffff, vein: 0xf3b9c8)
        let rose = Tint(core: 0xe98aa8, body: 0xf6bfd0, edge: 0xfde4ea, vein: 0xe486a5)

        let recipe: [(Species, Tint, UInt64, ClosedRange<CGFloat>, CGFloat)] = season == .spring
            ? [(.petal, blush, 1, 15...22, 3), (.petal, milk, 2, 15...21, 2.4), (.petal, rose, 3, 14...20, 2),
               (.petal, blush, 4, 13...19, 2.2), (.petal, milk, 5, 14...19, 1.6), (.blossom, blush, 6, 21...27, 0.4)]
            : [(.maple, crimson, 1, 27...40, 2.2), (.maple, ember, 2, 27...40, 2.4), (.maple, gold, 3, 25...37, 1.7),
               (.maple, russet, 4, 24...34, 0.9), (.oak, russet, 5, 26...36, 1.1), (.oak, ember, 6, 24...34, 0.8),
               (.beech, gold, 7, 21...30, 1.5), (.beech, ember, 8, 21...29, 1.2), (.beech, olive, 9, 20...27, 0.9),
               (.beech, russet, 10, 20...26, 0.8), (.ginkgo, gold, 11, 21...29, 0.8)]

        let art = recipe.map { kind, tint, seed, _, _ in
            (face: LeafArt.paint(kind, tint, seed: seed, back: false),
             back: LeafArt.paint(kind, tint, seed: seed, back: true),
             shade: LeafArt.shadow(kind, seed: seed))
        }
        let soft = [0, 1, 2, art.count - 1].map { LeafArt.blur(art[$0].face, radius: 5) }

        // one sheet for everything in the air
        let cells = art.flatMap { [$0.face, $0.back, $0.shade] } + soft
        let columns = 8, rows = (cells.count + columns - 1) / columns
        let px = LeafArt.side * LeafArt.density, gap: CGFloat = 8
        let sheetSize = CGSize(width: CGFloat(columns) * (px + gap), height: CGFloat(rows) * (px + gap))
        func cell(_ i: Int) -> CGRect {
            CGRect(x: CGFloat(i % columns) * (px + gap) + gap / 2, y: CGFloat(i / columns) * (px + gap) + gap / 2, width: px, height: px)
        }
        let sheet = SKTexture(cgImage: Paint.image(sheetSize, scale: 1) { ctx in
            for (i, img) in cells.enumerated() { ctx.draw(img, in: cell(i)) }
        })
        sheet.filteringMode = .linear
        sheet.usesMipmaps = true
        func texture(_ i: Int) -> SKTexture {
            let r = cell(i)
            return SKTexture(rect: CGRect(x: r.minX / sheetSize.width, y: r.minY / sheetSize.height,
                                          width: r.width / sheetSize.width, height: r.height / sheetSize.height), in: sheet)
        }
        pieces = recipe.enumerated().map { i, r in
            Piece(face: art[i].face, back: art[i].back, shade: art[i].shade, night: LeafArt.silhouette(art[i].face, season == .spring ? 0xb0567c : 0x3a130c),
                  faceTex: texture(i * 3), backTex: texture(i * 3 + 1), shadeTex: texture(i * 3 + 2), size: r.3, weight: r.4)
        }
        blurred = soft.indices.map { texture(art.count * 3 + $0) }
        shadeAlpha = season == .spring ? 0.3 : 0.42
        totalWeight = recipe.reduce(0) { $0 + $1.4 }
    }

    private static func silhouette(_ img: CGImage, _ hex: UInt32) -> CGImage {
        Paint.image(CGSize(width: img.width, height: img.height), scale: 1) { ctx in
            let r = CGRect(x: 0, y: 0, width: img.width, height: img.height)
            ctx.draw(img, in: r)
            ctx.setBlendMode(.sourceIn)
            ctx.setFillColor(Paint.c(hex))
            ctx.fill(r)
        }
    }

    // MARK: - Outlines

    /// Mirrors a right-hand outline, nudging every point so no leaf is perfectly symmetrical.
    private static func mirrored(_ half: [(CGFloat, CGFloat)], seed: UInt64, wobble: CGFloat) -> [CGPoint] {
        var g = SeededRNG(seed &* 53)
        func nudge(_ p: (CGFloat, CGFloat), _ s: CGFloat) -> CGPoint {
            guard p.0 != 0 else { return CGPoint(x: g.range(-0.4, 0.4), y: p.1) }
            return CGPoint(x: s * p.0 + g.range(-wobble, wobble), y: p.1 + g.range(-wobble, wobble))
        }
        return half.map { nudge($0, 1) } + half.reversed().filter { $0.0 != 0 }.map { nudge($0, -1) }
    }

    /// Points joined by shallow inward curves: the crisp, toothed edge of a maple.
    private static func toothed(_ pts: [CGPoint], pull: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: pts[0])
        for i in 1...pts.count {
            let a = pts[i - 1], b = pts[i % pts.count]
            p.addQuadCurve(to: b, control: CGPoint(x: (a.x + b.x) / 2 * (1 - pull), y: (a.y + b.y) / 2 * (1 - pull)))
        }
        p.closeSubpath()
        return p
    }

    /// A closed smooth curve through every point: rounded lobes and petals.
    private static func rounded(_ pts: [CGPoint]) -> CGPath {
        let p = CGMutablePath(), n = pts.count
        p.move(to: pts[0])
        for i in 0..<n {
            let a = pts[(i + n - 1) % n], b = pts[i], c = pts[(i + 1) % n], d = pts[(i + 2) % n]
            p.addCurve(to: c, control1: CGPoint(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6),
                       control2: CGPoint(x: c.x - (d.x - b.x) / 6, y: c.y - (d.y - b.y) / 6))
        }
        p.closeSubpath()
        return p
    }

    private static func outline(_ s: Species, seed: UInt64) -> CGPath {
        switch s {
        case .maple:
            return toothed(mirrored([(0, 21), (2.5, 15.2), (5.9, 15.6), (4.7, 11), (4.3, 7.2), (9.3, 11.4), (10.4, 8.7), (17.8, 11.2),
                                     (14.2, 6.9), (16, 4), (10.8, 2.7), (7.6, 0.6), (13.4, -4), (9.2, -4.6), (7.8, -7.9), (1.1, -5.6)],
                                    seed: seed, wobble: 0.75), pull: 0.1)
        case .oak:
            return rounded(mirrored([(0, 20.5), (3.3, 18.7), (3.1, 15.4), (7.6, 14), (7.6, 10.6), (4, 8.6), (9.7, 6.2), (9.6, 2.4),
                                     (4.4, 0.8), (8.4, -2.4), (7.4, -6), (3.2, -6.8), (4, -10.4), (0.9, -13)], seed: seed, wobble: 0.6))
        case .beech:
            var half: [(CGFloat, CGFloat)] = [(0, 20)]
            for i in 1..<13 {
                let t = CGFloat(i) / 13
                let w = 9.6 * pow(sin(.pi * pow(t, 0.8)), 0.82)
                half.append((w + (i % 2 == 0 ? 0.55 : -0.2), 20 - t * 32))
            }
            return toothed(mirrored(half, seed: seed, wobble: 0.25), pull: -0.015)
        case .ginkgo:
            return rounded(mirrored([(0, 8.6), (1.4, 12.6), (5.6, 14.4), (9.6, 12.8), (13.4, 10.6), (16.4, 6), (14.2, 3.4),
                                     (8, 0.2), (3, -4.4), (0.8, -8)], seed: seed, wobble: 0.55))
        case .petal, .blossom:
            var g = SeededRNG(seed &* 91)
            let k = g.range(0.86, 1.06)
            return rounded(mirrored([(0, 13.2), (2.7, 16.8), (6.6 * k, 15.4), (10.2 * k, 9.4), (10.6 * k, 2), (7.8 * k, -6),
                                     (3.6, -12.8), (1.2, -15.6)], seed: seed, wobble: 0.5))
        }
    }

    /// Main veins and their branches, in the same space as the outline.
    private static func veins(_ s: Species) -> [(CGPoint, CGPoint, CGFloat)] {
        func v(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ w: CGFloat) -> (CGPoint, CGPoint, CGFloat) {
            (CGPoint(x: x0, y: y0), CGPoint(x: x1, y: y1), w)
        }
        switch s {
        case .maple:
            return [v(0, -5, 0, 19, 0.9)] + [-1, 1].flatMap { (k: CGFloat) in
                [v(0, -5, 16.4 * k, 10.3, 0.75), v(0, -5, 12 * k, -3.9, 0.55), v(0, 6, 4.9 * k, 14, 0.4),
                 v(6 * k, 0.6, 9 * k, 10, 0.4), v(9 * k, 3.4, 14.8 * k, 4, 0.35), v(0, 1.4, 3.6 * k, 6.6, 0.3), v(5 * k, -4.5, 7.4 * k, -7, 0.3)]
            }
        case .oak:
            return [v(0, -13, 0, 18.6, 0.9)] + [-1, 1].flatMap { (k: CGFloat) in
                [v(0, 8.4, 6.8 * k, 12.6, 0.5), v(0, 0.6, 8.6 * k, 4.8, 0.5), v(0, -7, 7.2 * k, -3.6, 0.45), v(0, 14, 2.6 * k, 17.6, 0.3)]
            }
        case .beech:
            return [v(0, -12, 0, 19, 0.75)] + [-1, 1].flatMap { (k: CGFloat) in
                (0..<6).map { i in
                    let y = -9 + CGFloat(i) * 4.4
                    let t = pow(max(0.02, min(1, (20 - (y + 4.4)) / 32)), 0.8)
                    return v(0, y, k * 8.6 * pow(sin(.pi * t), 0.82), y + 4.4, 0.34)
                }
            }
        case .ginkgo:
            return (-6...6).map { i in
                let a = CGFloat(i) * 0.17
                return v(0, -7.6, sin(a) * 19.5, -7.6 + cos(a) * 19.5, 0.24)
            }
        case .petal, .blossom:
            return (-2...2).map { i in v(CGFloat(i) * 0.3, -14, CGFloat(i) * 3.4, 10 - abs(CGFloat(i)) * 1.6, 0.35) }
        }
    }

    private static func stem(_ s: Species, seed: UInt64) -> CGPath? {
        let from: CGFloat, to: CGFloat
        switch s {
        case .maple: from = -5; to = -20
        case .oak: from = -12.4; to = -20
        case .beech: from = -8; to = -19
        case .ginkgo: from = -7; to = -21.5
        case .petal, .blossom: return nil
        }
        let p = CGMutablePath(), bend: CGFloat = seed % 2 == 0 ? 2.8 : -2.4
        p.move(to: CGPoint(x: 0, y: from))
        p.addQuadCurve(to: CGPoint(x: bend, y: to), control: CGPoint(x: 0, y: (from + to) / 2))
        return p
    }

    // MARK: - Painting

    private static func canvas(_ draw: (CGContext) -> Void) -> CGImage {
        Paint.image(CGSize(width: side, height: side), scale: density) { ctx in
            ctx.translateBy(x: side / 2, y: side / 2)
            draw(ctx)
        }
    }

    private static func paint(_ s: Species, _ t: Tint, seed: UInt64, back: Bool) -> CGImage {
        canvas { ctx in
            guard s == .blossom else { return one(s, t, seed: seed, back: back, in: ctx) }
            for i in 0..<5 {
                ctx.saveGState()
                ctx.rotate(by: CGFloat(i) * .pi * 2 / 5 + 0.2)
                ctx.scaleBy(x: 0.7, y: 0.64)
                ctx.translateBy(x: 0, y: 16)
                ctx.setShadow(offset: .zero, blur: 2, color: Paint.c(0xb85a7c, 0.35))
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                one(.petal, t, seed: seed + UInt64(i), back: back, in: ctx)
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            }
            guard !back else { return }
            var g = SeededRNG(seed)
            for i in 0..<9 {
                let a = CGFloat(i) * .pi * 2 / 9 + g.range(-0.15, 0.15), r = g.range(4.4, 6.8)
                let tip = CGPoint(x: cos(a) * r, y: sin(a) * r)
                ctx.move(to: .zero); ctx.addLine(to: tip)
                ctx.setStrokeColor(Paint.c(0xfdf0d8, 0.9)); ctx.setLineWidth(0.45); ctx.strokePath()
                ctx.setFillColor(Paint.c(0xe3a23c)); ctx.fillEllipse(in: CGRect(x: tip.x - 0.8, y: tip.y - 0.8, width: 1.6, height: 1.6))
            }
        }
    }

    private static func one(_ s: Species, _ t: Tint, seed: UInt64, back: Bool, in ctx: CGContext) {
        let shape = outline(s, seed: seed), petal = s == .petal
        var g = SeededRNG(seed &* 17 &+ 3)
        if let stem = stem(s, seed: seed) {
            ctx.addPath(stem); ctx.setLineCap(.round)
            ctx.setLineWidth(1.3); ctx.setStrokeColor(Paint.c(t.edge)); ctx.strokePath()
        }
        ctx.saveGState()
        ctx.addPath(shape); ctx.clip()
        // colour runs outward from where the veins meet
        let heart = CGPoint(x: 0, y: petal ? -15 : (s == .maple ? 0 : 2))
        ctx.drawRadialGradient(Paint.gradient([Paint.c(t.core), Paint.c(t.body), Paint.c(t.edge)], petal ? [0, 0.38, 1] : [0, 0.5, 1]),
                               startCenter: heart, startRadius: 0, endCenter: heart, endRadius: petal ? 33 : 23, options: [.drawsAfterEndLocation])
        if !petal {
            // sun-faded patches and brown spots where the leaf has started to dry
            for _ in 0..<7 {
                let r = g.range(3, 8), x = g.range(-13, 13), y = g.range(-9, 17)
                let tint = g.unit() < 0.55 ? Paint.c(t.core, g.range(0.16, 0.4)) : Paint.c(t.edge, g.range(0.14, 0.34))
                Paint.soft(ctx, CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2), tint)
            }
            for _ in 0..<9 {
                let r = g.range(0.3, 0.85), x = g.range(-13, 13), y = g.range(-8, 16)
                Paint.soft(ctx, CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2), Paint.c(0x4a2414, 0.4), hard: 0.3)
            }
        }
        // creased along the middle: one half faces the light, the other turns away
        let dark = petal ? Paint.c(0xc25f85, 0.13) : Paint.c(0x35120c, 0.2)
        ctx.drawLinearGradient(Paint.gradient([dark.copy(alpha: 0)!, dark, dark.copy(alpha: 0.05)!], [0, petal ? 0.5 : 0.08, 1]),
                               start: .zero, end: CGPoint(x: 15, y: -2), options: [.drawsAfterEndLocation])
        ctx.drawLinearGradient(Paint.gradient([Paint.c(0xffffff, 0), Paint.c(0xfff6df, petal ? 0.5 : 0.24), Paint.c(0xffffff, 0)], [0, 0.45, 1]),
                               start: .zero, end: CGPoint(x: -15, y: 7), options: [])
        // each vein is a thin ridge: dark on one side, pale on top
        ctx.setLineCap(.round)
        for (a, b, w) in veins(s) {
            let mid = CGPoint(x: (a.x + b.x) / 2 + (b.y - a.y) * 0.05 * (b.x < 0 ? 1 : -1), y: (a.y + b.y) / 2 + abs(b.x - a.x) * 0.05)
            if !petal {
                ctx.move(to: CGPoint(x: a.x + 0.4, y: a.y - 0.4))
                ctx.addQuadCurve(to: CGPoint(x: b.x + 0.3, y: b.y - 0.3), control: CGPoint(x: mid.x + 0.4, y: mid.y - 0.4))
                ctx.setLineWidth(w * 1.5); ctx.setStrokeColor(Paint.c(t.edge, 0.4)); ctx.strokePath()
            }
            ctx.move(to: a); ctx.addQuadCurve(to: b, control: mid)
            ctx.setLineWidth(w); ctx.setStrokeColor(Paint.c(t.vein, petal ? 0.3 : (back ? 0.95 : 0.7))); ctx.strokePath()
        }
        if back {
            // the underside is paler and chalky
            ctx.setFillColor(petal ? Paint.c(0xf5b3c7, 0.22) : Paint.c(0xe9cfa2, 0.34))
            ctx.fill(CGRect(x: -side / 2, y: -side / 2, width: side, height: side))
        }
        ctx.addPath(shape)
        ctx.setLineWidth(petal ? 0.7 : 1.1); ctx.setStrokeColor(petal ? Paint.c(0xe79ab3, 0.35) : Paint.c(0x4d1d12, 0.34)); ctx.strokePath()
        ctx.restoreGState()
    }

    private static func shadow(_ s: Species, seed: UInt64) -> CGImage {
        let flat = canvas { ctx in
            ctx.setFillColor(s == .petal || s == .blossom ? Paint.c(0x8c4a68) : Paint.c(0x24100c))
            if s == .blossom { ctx.fillEllipse(in: CGRect(x: -17, y: -17, width: 34, height: 34)); return }
            ctx.addPath(outline(s, seed: seed)); ctx.fillPath()
        }
        return blur(flat, radius: 3)
    }

    private static let ci = CIContext()
    private static func blur(_ img: CGImage, radius: CGFloat) -> CGImage {
        let src = CIImage(cgImage: img)
        let out = src.applyingGaussianBlur(sigma: Double(radius))
        return ci.createCGImage(out, from: src.extent, format: .RGBA8, colorSpace: Paint.space) ?? img
    }
}
