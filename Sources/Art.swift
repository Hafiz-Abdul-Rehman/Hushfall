import AppKit

enum Kind: String, CaseIterable {
    case button, pebble, puff
    var title: String {
        switch self {
        case .button: return "Button"
        case .pebble: return "Pebble"
        case .puff: return "Puff"
        }
    }
}

enum Mouth: CaseIterable { case smile, grin, open, flat }

/// One painted piece of a character. `pos` is measured from the feet, in points.
struct PartSpec {
    var name: String
    var image: CGImage
    var size: CGSize
    var pos: CGPoint
    var anchor = CGPoint(x: 0.5, y: 0.5)
    var z: CGFloat = 0
    var rot: CGFloat = 0
    var onHead = false
    var hidden = false
}

struct Dangle { var name: String; var hanging: Bool; var stiffness: CGFloat }

/// Everything needed to puppet a character.
struct Rig {
    var kind: Kind
    var parts: [PartSpec] = []
    var headPivot = CGPoint.zero
    var height: CGFloat = 40
    var halfWidth: CGFloat = 15
    var face = CGPoint.zero
    var hand = CGPoint.zero
    var mouths: [Mouth: CGImage] = [:]
    var eyeOpen: CGImage
    var eyeHappy: CGImage
    var eyeSleep: CGImage
    var dangles: [Dangle] = []

    static func make(_ k: Kind) -> Rig {
        switch k {
        case .button: return Art.button()
        case .pebble: return Art.pebble()
        case .puff: return Art.puff()
        }
    }
}

enum Art {
    typealias P = Paint

    // MARK: - Materials

    static let snow = P.Shade(light: P.c(0xffffff), mid: P.c(0xf0f5fc), dark: P.c(0xa6b8d6), rim: P.c(0xc4e2ff))
    static let red = P.Shade(light: P.c(0xff8f88), mid: P.c(0xe2434f), dark: P.c(0x8a1c2e), rim: P.c(0xffb8a8))
    static let cream = P.Shade(light: P.c(0xfffbf3), mid: P.c(0xf3e4c8), dark: P.c(0xc2a37e), occlusion: 0.06)
    static let navy = P.Shade(light: P.c(0x6c8ac6), mid: P.c(0x2c3d6a), dark: P.c(0x111934), rim: P.c(0x9cc8ff))
    static let whiteFur = P.Shade(light: P.c(0xffffff), mid: P.c(0xf2f5fb), dark: P.c(0xb2bfd7), occlusion: 0.05)
    static let mint = P.Shade(light: P.c(0xbaf7ec), mid: P.c(0x4cc3b0), dark: P.c(0x1d7a70), rim: P.c(0xe0fff9))
    static let orange = P.Shade(light: P.c(0xffe08e), mid: P.c(0xffa933), dark: P.c(0xc4611a), occlusion: 0)
    static let peach = P.Shade(light: P.c(0xfffaf6), mid: P.c(0xf7e2d6), dark: P.c(0xcc9f92), rim: P.c(0xffd3e6))
    static let lilac = P.Shade(light: P.c(0xeadcff), mid: P.c(0xa985f5), dark: P.c(0x6343bb), rim: P.c(0xf3eaff))
    static let pinkSkin = P.Shade(light: P.c(0xffd6e0), mid: P.c(0xffa3b8), dark: P.c(0xdc7090), occlusion: 0)

    // MARK: - Shared pieces

    static func shadow(_ size: CGSize) -> CGImage {
        P.image(size) { ctx in P.soft(ctx, CGRect(origin: .zero, size: size), P.c(0x0b1430, 0.3), hard: 0.2) }
    }

    static func coal(_ ctx: CGContext, _ r: CGRect) {
        P.fill(ctx, P.ellipse(r), P.Shade(light: P.c(0x707889), mid: P.c(0x2a2e38), dark: P.c(0x0a0c11), rim: P.c(0x8fa6d8), occlusion: 0))
        P.soft(ctx, CGRect(x: r.minX + r.width * 0.18, y: r.minY + r.height * 0.52, width: r.width * 0.4, height: r.height * 0.32),
               P.c(0xffffff, 0.85), hard: 0.4)
    }

    static func glossyEye(_ size: CGSize, dark: UInt32, light: UInt32) -> CGImage {
        P.image(size) { ctx in
            let r = CGRect(origin: .zero, size: size).insetBy(dx: 0.15, dy: 0.15)
            P.fill(ctx, P.ellipse(r), P.Shade(light: P.c(light), mid: P.c(dark), dark: P.c(0x040407), rim: P.c(0x9db8ff, 0.8),
                                              key: CGPoint(x: 0.5, y: 0.12), occlusion: 0))
            P.soft(ctx, CGRect(x: r.minX + r.width * 0.12, y: r.minY + r.height * 0.48, width: r.width * 0.5, height: r.height * 0.42),
                   P.c(0xffffff, 0.98), hard: 0.6)
            P.soft(ctx, CGRect(x: r.minX + r.width * 0.6, y: r.minY + r.height * 0.18, width: r.width * 0.22, height: r.width * 0.22),
                   P.c(0xffffff, 0.85), hard: 0.5)
        }
    }

    static func scleraEye(_ size: CGSize, iris: UInt32, irisLight: UInt32) -> CGImage {
        P.image(size) { ctx in
            let r = CGRect(origin: .zero, size: size).insetBy(dx: 0.3, dy: 0.3)
            P.fill(ctx, P.ellipse(r), P.Shade(light: P.c(0xffffff), mid: P.c(0xf5f7fc), dark: P.c(0xbcc6da), key: CGPoint(x: 0.4, y: 0.4), occlusion: 0))
            ctx.saveGState()
            ctx.addPath(P.ellipse(r))
            ctx.clip()
            let d = r.width * 0.8
            let ir = CGRect(x: r.midX - d / 2 + r.width * 0.08, y: r.midY - d / 2 - r.height * 0.05, width: d, height: d)
            P.fill(ctx, P.ellipse(ir), P.Shade(light: P.c(irisLight), mid: P.c(iris), dark: P.c(0x07050a), key: CGPoint(x: 0.5, y: 0.15), occlusion: 0))
            let pd = d * 0.5
            ctx.setFillColor(P.c(0x040306))
            ctx.fillEllipse(in: CGRect(x: ir.midX - pd / 2, y: ir.midY - pd / 2 + d * 0.03, width: pd, height: pd))
            ctx.drawLinearGradient(P.gradient([P.c(0x4a5680, 0.42), P.c(0x4a5680, 0)], [0, 1]),
                                   start: CGPoint(x: 0, y: r.maxY), end: CGPoint(x: 0, y: r.maxY - r.height * 0.32), options: [])
            ctx.restoreGState()
            P.soft(ctx, CGRect(x: ir.minX + d * 0.12, y: ir.midY + d * 0.02, width: d * 0.46, height: d * 0.4), P.c(0xffffff, 0.97), hard: 0.6)
            P.soft(ctx, CGRect(x: ir.midX + d * 0.12, y: ir.minY + d * 0.16, width: d * 0.2, height: d * 0.2), P.c(0xffffff, 0.85), hard: 0.5)
            ctx.setStrokeColor(P.c(0x5c6688, 0.35))
            ctx.setLineWidth(0.3)
            ctx.strokeEllipse(in: r)
        }
    }

    static func arcEye(_ size: CGSize, happy: Bool, color: UInt32) -> CGImage {
        P.image(size) { ctx in
            let w = size.width, h = size.height
            ctx.setStrokeColor(P.c(color))
            ctx.setLineWidth(max(0.85, w * 0.2))
            ctx.setLineCap(.round)
            if happy {
                ctx.move(to: CGPoint(x: w * 0.14, y: h * 0.32))
                ctx.addQuadCurve(to: CGPoint(x: w * 0.86, y: h * 0.32), control: CGPoint(x: w * 0.5, y: h * 0.95))
            } else {
                ctx.move(to: CGPoint(x: w * 0.12, y: h * 0.56))
                ctx.addQuadCurve(to: CGPoint(x: w * 0.88, y: h * 0.56), control: CGPoint(x: w * 0.5, y: h * 0.12))
            }
            ctx.strokePath()
        }
    }

    /// smileStyle: 0 line, 1 coal dots, 2 bunny "w".
    static func mouths(_ size: CGSize, smileStyle: Int, lip: UInt32 = 0x3a2230) -> [Mouth: CGImage] {
        let w = size.width, h = size.height
        let inside = P.Shade(light: P.c(0x9a3a4e), mid: P.c(0x5a1c2c), dark: P.c(0x260812), key: CGPoint(x: 0.5, y: 0.9), occlusion: 0)
        func tongue(_ ctx: CGContext, _ r: CGRect) { P.soft(ctx, r, P.c(0xff7d92), hard: 0.6) }
        var m: [Mouth: CGImage] = [:]
        m[.smile] = P.image(size) { ctx in
            switch smileStyle {
            case 1:
                for i in 0..<5 {
                    let t = CGFloat(i) / 4
                    let x = w * 0.12 + t * w * 0.76
                    let y = h * 0.66 - sin(t * .pi) * h * 0.4
                    let s: CGFloat = i == 2 ? 1.9 : 1.6
                    coal(ctx, CGRect(x: x - s / 2, y: y - s / 2, width: s, height: s * 0.92))
                }
            case 2:
                ctx.setStrokeColor(P.c(lip)); ctx.setLineWidth(0.75); ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: w * 0.14, y: h * 0.66))
                ctx.addQuadCurve(to: CGPoint(x: w * 0.5, y: h * 0.62), control: CGPoint(x: w * 0.3, y: h * 0.12))
                ctx.addQuadCurve(to: CGPoint(x: w * 0.86, y: h * 0.66), control: CGPoint(x: w * 0.7, y: h * 0.12))
                ctx.strokePath()
            default:
                ctx.setStrokeColor(P.c(lip)); ctx.setLineWidth(0.85); ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: w * 0.2, y: h * 0.64))
                ctx.addQuadCurve(to: CGPoint(x: w * 0.8, y: h * 0.64), control: CGPoint(x: w * 0.5, y: h * 0.06))
                ctx.strokePath()
            }
        }
        m[.grin] = P.image(size) { ctx in
            let p = CGMutablePath()
            p.move(to: CGPoint(x: w * 0.08, y: h * 0.8))
            p.addQuadCurve(to: CGPoint(x: w * 0.92, y: h * 0.8), control: CGPoint(x: w * 0.5, y: h * 0.9))
            p.addCurve(to: CGPoint(x: w * 0.08, y: h * 0.8), control1: CGPoint(x: w * 0.86, y: h * 0.0), control2: CGPoint(x: w * 0.14, y: h * 0.0))
            P.fill(ctx, p, inside)
            ctx.saveGState()
            ctx.addPath(p); ctx.clip()
            tongue(ctx, CGRect(x: w * 0.24, y: -h * 0.12, width: w * 0.52, height: h * 0.52))
            ctx.setFillColor(P.c(0xffffff, 0.95))
            ctx.fill(CGRect(x: w * 0.18, y: h * 0.68, width: w * 0.64, height: h * 0.16))
            ctx.restoreGState()
        }
        m[.open] = P.image(size) { ctx in
            let r = CGRect(x: w * 0.3, y: h * 0.06, width: w * 0.4, height: h * 0.84)
            P.fill(ctx, P.ellipse(r), inside)
            ctx.saveGState()
            ctx.addEllipse(in: r); ctx.clip()
            tongue(ctx, CGRect(x: w * 0.3, y: -h * 0.02, width: w * 0.4, height: h * 0.42))
            ctx.restoreGState()
        }
        m[.flat] = P.image(size) { ctx in
            ctx.setStrokeColor(P.c(lip)); ctx.setLineWidth(0.85); ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: w * 0.3, y: h * 0.48))
            ctx.addQuadCurve(to: CGPoint(x: w * 0.7, y: h * 0.44), control: CGPoint(x: w * 0.5, y: h * 0.58))
            ctx.strokePath()
        }
        return m
    }

    static func brow(_ color: UInt32) -> CGImage {
        P.image(CGSize(width: 5, height: 2)) { ctx in
            ctx.setFillColor(P.c(color))
            ctx.addPath(P.rounded(CGRect(x: 0.3, y: 0.3, width: 4.4, height: 1.4), 0.7))
            ctx.fillPath()
        }
    }

    static func cheek() -> CGImage {
        P.image(CGSize(width: 5.6, height: 3.6)) { ctx in
            P.soft(ctx, CGRect(x: 0, y: 0, width: 5.6, height: 3.6), P.c(0xff8aa3, 0.6), hard: 0.15)
        }
    }

    static func splat(_ size: CGSize) -> CGImage {
        P.image(size) { ctx in
            let r = CGRect(origin: .zero, size: size)
            let p = CGMutablePath()
            var g = SeededRNG(77)
            p.addEllipse(in: r.insetBy(dx: r.width * 0.2, dy: r.height * 0.22))
            for i in 0..<12 {
                let a = CGFloat(i) / 12 * .pi * 2
                let d = g.range(0.2, 0.34)
                let rad = g.range(1.5, 3.0)
                let cx = r.midX + cos(a) * r.width * d, cy = r.midY + sin(a) * r.height * d
                p.addEllipse(in: CGRect(x: cx - rad, y: cy - rad, width: rad * 2, height: rad * 2))
            }
            p.addEllipse(in: CGRect(x: r.midX - 4.2, y: 0.4, width: 2.6, height: 3.6))
            p.addEllipse(in: CGRect(x: r.midX + 2.4, y: 1.2, width: 2.1, height: 2.8))
            P.fill(ctx, p, P.Shade(light: P.c(0xffffff), mid: P.c(0xf2f6fd), dark: P.c(0xb0c1de), occlusion: 0.08))
            P.grain(ctx, in: p, color: P.c(0x9fb6da, 0.35), count: 40, seed: 4)
            P.soft(ctx, CGRect(x: r.width * 0.3, y: r.height * 0.56, width: r.width * 0.26, height: r.height * 0.18), P.c(0xffffff, 0.95), hard: 0.3)
        }
    }

    static func snowball(_ d: CGFloat) -> CGImage {
        P.image(CGSize(width: d, height: d)) { ctx in
            let r = CGRect(x: 0.3, y: 0.3, width: d - 0.6, height: d - 0.6)
            let p = P.fuzzy(r, bumps: 9, depth: d * 0.1, seed: 12)
            P.fill(ctx, p, snow, rimPath: P.ellipse(r.insetBy(dx: d * 0.08, dy: d * 0.08)))
            P.soft(ctx, CGRect(x: d * 0.22, y: d * 0.55, width: d * 0.3, height: d * 0.22), P.c(0xffffff, 0.95), hard: 0.3)
        }
    }

    // MARK: - Button, the snowman

    static func button() -> Rig {
        var parts: [PartSpec] = []
        func add(_ name: String, _ size: CGSize, _ pos: CGPoint, anchor: CGPoint = CGPoint(x: 0.5, y: 0.5), z: CGFloat,
                 rot: CGFloat = 0, head: Bool = false, hidden: Bool = false, _ draw: (CGContext) -> Void) {
            parts.append(PartSpec(name: name, image: P.image(size, draw), size: size, pos: pos, anchor: anchor, z: z, rot: rot, onHead: head, hidden: hidden))
        }
        parts.append(PartSpec(name: "shadow", image: shadow(CGSize(width: 40, height: 9)), size: CGSize(width: 40, height: 9), pos: CGPoint(x: 0, y: 1.5), z: -5))

        let twig: (CGContext) -> Void = { ctx in
            let t = CGMutablePath()
            t.move(to: CGPoint(x: 0.6, y: 3.4))
            t.addQuadCurve(to: CGPoint(x: 12, y: 3.9), control: CGPoint(x: 6, y: 2.5))
            t.move(to: CGPoint(x: 7.2, y: 3.3))
            t.addQuadCurve(to: CGPoint(x: 9.6, y: 6.2), control: CGPoint(x: 8.8, y: 4.0))
            ctx.setLineCap(.round)
            ctx.addPath(t); ctx.setStrokeColor(P.c(0x55361f)); ctx.setLineWidth(1.55); ctx.strokePath()
            ctx.saveGState(); ctx.translateBy(x: 0, y: 0.35)
            ctx.addPath(t); ctx.setStrokeColor(P.c(0xb08a62, 0.65)); ctx.setLineWidth(0.45); ctx.strokePath()
            ctx.restoreGState()
            // a little knitted mitten
            P.fill(ctx, P.ellipse(CGRect(x: 13.1, y: 4.1, width: 2.7, height: 2.7)), red)
            let hand = P.ellipse(CGRect(x: 11.4, y: 1.0, width: 6.0, height: 5.0))
            P.fill(ctx, hand, red)
            ctx.saveGState(); ctx.addPath(hand); ctx.clip()
            P.knit(ctx, in: CGRect(x: 11, y: 0.5, width: 7, height: 6), color: P.c(0x7a1424, 0.35), stitch: 1.5)
            ctx.restoreGState()
            P.fill(ctx, P.rounded(CGRect(x: 10.8, y: 1.3, width: 1.9, height: 4.4), 0.9), cream)
        }
        add("armB", CGSize(width: 18, height: 7), CGPoint(x: -12.5, y: 20.5), anchor: CGPoint(x: 0.04, y: 0.48), z: -1, rot: .pi - 0.38, twig)

        add("torso", CGSize(width: 33, height: 30), CGPoint(x: 0, y: 15), z: 0) { ctx in
            let r = CGRect(x: 0.5, y: 0.5, width: 32, height: 29)
            P.fill(ctx, P.ellipse(r), snow)
            P.grain(ctx, in: P.ellipse(r), color: P.c(0x9fb6da, 0.22), count: 60, seed: 1)
            P.soft(ctx, CGRect(x: 5, y: 17, width: 11, height: 8), P.c(0xffffff, 0.85), hard: 0.2)
            coal(ctx, CGRect(x: 17.2, y: 17.6, width: 3.4, height: 3.2))
            coal(ctx, CGRect(x: 17.5, y: 9.8, width: 3.8, height: 3.5))
        }
        add("head", CGSize(width: 25, height: 23), CGPoint(x: 0.5, y: 39.5), z: 2, head: true) { ctx in
            let r = CGRect(x: 0.5, y: 0.5, width: 24, height: 22)
            P.fill(ctx, P.ellipse(r), snow)
            P.grain(ctx, in: P.ellipse(r), color: P.c(0x9fb6da, 0.2), count: 40, seed: 2)
            P.soft(ctx, CGRect(x: 4, y: 13, width: 8, height: 6), P.c(0xffffff, 0.9), hard: 0.2)
        }
        add("scarf", CGSize(width: 27, height: 8), CGPoint(x: 0.5, y: 29), z: 3) { ctx in
            let band = P.rounded(CGRect(x: 0.5, y: 0.8, width: 26, height: 6.4), 3.2)
            P.fill(ctx, band, red)
            ctx.saveGState(); ctx.addPath(band); ctx.clip()
            P.knit(ctx, in: CGRect(x: 0, y: 0, width: 27, height: 8), color: P.c(0x7a1424, 0.4), stitch: 1.9)
            ctx.setStrokeColor(P.c(0x6a1020, 0.45)); ctx.setLineWidth(0.7)
            ctx.move(to: CGPoint(x: 15.5, y: 0.6)); ctx.addQuadCurve(to: CGPoint(x: 18.5, y: 7.4), control: CGPoint(x: 15.6, y: 4.5))
            ctx.strokePath()
            ctx.restoreGState()
        }
        add("scarfTail", CGSize(width: 7, height: 15), CGPoint(x: 7.5, y: 29.5), anchor: CGPoint(x: 0.5, y: 0.92), z: 3.5) { ctx in
            let p = P.rounded(CGRect(x: 0.6, y: 2.2, width: 5.8, height: 12.4), 2)
            P.fill(ctx, p, red)
            ctx.saveGState(); ctx.addPath(p); ctx.clip()
            ctx.setFillColor(P.c(0xfff3e0, 0.95))
            ctx.fill(CGRect(x: 0, y: 4.6, width: 7, height: 1.5))
            ctx.fill(CGRect(x: 0, y: 7.6, width: 7, height: 1.5))
            P.knit(ctx, in: CGRect(x: 0, y: 2, width: 7, height: 13), color: P.c(0x7a1424, 0.3), stitch: 1.6)
            ctx.restoreGState()
            ctx.setStrokeColor(P.c(0xb02a3a)); ctx.setLineWidth(0.8); ctx.setLineCap(.round)
            for x in stride(from: CGFloat(1.4), through: 5.8, by: 1.1) {
                ctx.move(to: CGPoint(x: x, y: 2.6)); ctx.addLine(to: CGPoint(x: x + 0.2, y: 0.5))
            }
            ctx.strokePath()
        }
        add("pom", CGSize(width: 9.5, height: 9.5), CGPoint(x: 2.2, y: 60), anchor: CGPoint(x: 0.5, y: 0.18), z: 3.8, head: true) { ctx in
            let r = CGRect(x: 0.5, y: 0.5, width: 8.5, height: 8.5)
            let p = P.fuzzy(r, bumps: 16, depth: 1.1, seed: 5)
            P.fill(ctx, p, cream)
            P.fur(ctx, in: p, color: P.c(0xa88660, 0.35), count: 30, seed: 6)
        }
        add("hat", CGSize(width: 25, height: 15), CGPoint(x: 0.6, y: 46.6), anchor: CGPoint(x: 0.5, y: 0), z: 4, rot: -0.1, head: true) { ctx in
            let dome = CGMutablePath()
            dome.move(to: CGPoint(x: 1.8, y: 3))
            dome.addCurve(to: CGPoint(x: 12.5, y: 14.6), control1: CGPoint(x: 1.6, y: 10.5), control2: CGPoint(x: 6.2, y: 14.6))
            dome.addCurve(to: CGPoint(x: 23.2, y: 3), control1: CGPoint(x: 18.8, y: 14.6), control2: CGPoint(x: 23.4, y: 10.5))
            dome.closeSubpath()
            P.fill(ctx, dome, red)
            ctx.saveGState(); ctx.addPath(dome); ctx.clip()
            P.knit(ctx, in: CGRect(x: 0, y: 4, width: 25, height: 11), color: P.c(0x7a1424, 0.38), stitch: 2.1)
            ctx.setFillColor(P.c(0xfff3e0, 0.9)); ctx.fill(CGRect(x: 0, y: 8.2, width: 25, height: 1.4))
            ctx.restoreGState()
            let cuff = P.rounded(CGRect(x: 0.4, y: 0.4, width: 24.2, height: 5.8), 2.8)
            P.fill(ctx, cuff, cream)
            ctx.saveGState(); ctx.addPath(cuff); ctx.clip()
            ctx.setStrokeColor(P.c(0x9c7b55, 0.35)); ctx.setLineWidth(0.45)
            for x in stride(from: CGFloat(1.2), to: 24, by: 1.5) { ctx.move(to: CGPoint(x: x, y: 0)); ctx.addLine(to: CGPoint(x: x, y: 7)) }
            ctx.strokePath()
            ctx.restoreGState()
        }
        let eye = glossyEye(CGSize(width: 5, height: 6.2), dark: 0x0d0f15, light: 0x56617a)
        for (n, x) in [("eyeL", -3.2), ("eyeR", 5.6)] {
            parts.append(PartSpec(name: n, image: eye, size: CGSize(width: 5, height: 6.2), pos: CGPoint(x: x, y: 41.6), z: 5, onHead: true))
        }
        for (n, x) in [("browL", -3.2), ("browR", 5.6)] {
            parts.append(PartSpec(name: n, image: brow(0x22252e), size: CGSize(width: 5, height: 2), pos: CGPoint(x: x, y: 46.0), z: 5.5, onHead: true, hidden: true))
        }
        for (n, x) in [("cheekL", -6.6), ("cheekR", 9.9)] {
            parts.append(PartSpec(name: n, image: cheek(), size: CGSize(width: 5.6, height: 3.6), pos: CGPoint(x: x, y: 37.2), z: 4.5, onHead: true))
        }
        add("nose", CGSize(width: 12, height: 6), CGPoint(x: 2.4, y: 38.6), anchor: CGPoint(x: 0.08, y: 0.5), z: 6, rot: -0.14, head: true) { ctx in
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0.6, y: 0.9))
            p.addCurve(to: CGPoint(x: 11.6, y: 2.8), control1: CGPoint(x: 4, y: 0.6), control2: CGPoint(x: 9, y: 1.8))
            p.addCurve(to: CGPoint(x: 0.6, y: 5.3), control1: CGPoint(x: 9, y: 4.0), control2: CGPoint(x: 4, y: 5.6))
            p.addQuadCurve(to: CGPoint(x: 0.6, y: 0.9), control: CGPoint(x: -0.4, y: 3.1))
            P.fill(ctx, p, P.Shade(light: P.c(0xffc27a), mid: P.c(0xff8a2a), dark: P.c(0xc2501a), rim: P.c(0xffe0b0), key: CGPoint(x: 0.3, y: 0.85), occlusion: 0.05))
            ctx.saveGState(); ctx.addPath(p); ctx.clip()
            ctx.setStrokeColor(P.c(0xa4400f, 0.45)); ctx.setLineWidth(0.4); ctx.setLineCap(.round)
            for x in [3.0, 5.6, 8.0] as [CGFloat] {
                ctx.move(to: CGPoint(x: x, y: 1.2)); ctx.addQuadCurve(to: CGPoint(x: x + 0.4, y: 2.6), control: CGPoint(x: x + 0.5, y: 1.8))
            }
            ctx.strokePath()
            ctx.restoreGState()
            P.soft(ctx, CGRect(x: 1.5, y: 3.3, width: 6, height: 1.4), P.c(0xffffff, 0.55), hard: 0.3)
        }
        let mouthSet = mouths(CGSize(width: 9, height: 6), smileStyle: 1)
        parts.append(PartSpec(name: "mouth", image: mouthSet[.smile]!, size: CGSize(width: 9, height: 6), pos: CGPoint(x: 2.6, y: 34.4), z: 5, onHead: true))
        parts.append(PartSpec(name: "splat", image: splat(CGSize(width: 20, height: 15)), size: CGSize(width: 20, height: 15), pos: CGPoint(x: 2.5, y: 40), z: 7, onHead: true, hidden: true))
        add("armF", CGSize(width: 18, height: 7), CGPoint(x: 12.5, y: 20.5), anchor: CGPoint(x: 0.04, y: 0.48), z: 6, rot: 0.38, twig)

        var rig = Rig(kind: .button, parts: parts, eyeOpen: eye,
                      eyeHappy: arcEye(CGSize(width: 5, height: 4), happy: true, color: 0x15171d),
                      eyeSleep: arcEye(CGSize(width: 5, height: 4), happy: false, color: 0x15171d))
        rig.headPivot = CGPoint(x: 0.5, y: 30)
        rig.height = 62
        rig.halfWidth = 17
        rig.face = CGPoint(x: 2.5, y: 40)
        rig.hand = CGPoint(x: 22, y: 26)
        rig.mouths = mouthSet
        rig.dangles = [Dangle(name: "pom", hanging: false, stiffness: 70), Dangle(name: "scarfTail", hanging: true, stiffness: 42)]
        return rig
    }

    // MARK: - Pebble, the penguin

    static func egg(_ r: CGRect) -> CGPath {
        let p = CGMutablePath()
        let cx = r.midX, w = r.width / 2
        p.move(to: CGPoint(x: cx, y: r.minY))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.42), control1: CGPoint(x: cx + w * 0.95, y: r.minY), control2: CGPoint(x: r.maxX, y: r.minY + r.height * 0.18))
        p.addCurve(to: CGPoint(x: cx, y: r.maxY), control1: CGPoint(x: r.maxX, y: r.minY + r.height * 0.8), control2: CGPoint(x: cx + w * 0.62, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.42), control1: CGPoint(x: cx - w * 0.62, y: r.maxY), control2: CGPoint(x: r.minX, y: r.minY + r.height * 0.8))
        p.addCurve(to: CGPoint(x: cx, y: r.minY), control1: CGPoint(x: r.minX, y: r.minY + r.height * 0.18), control2: CGPoint(x: cx - w * 0.95, y: r.minY))
        p.closeSubpath()
        return p
    }

    static func pebble() -> Rig {
        var parts: [PartSpec] = []
        func add(_ name: String, _ size: CGSize, _ pos: CGPoint, anchor: CGPoint = CGPoint(x: 0.5, y: 0.5), z: CGFloat,
                 rot: CGFloat = 0, head: Bool = false, _ draw: (CGContext) -> Void) {
            parts.append(PartSpec(name: name, image: P.image(size, draw), size: size, pos: pos, anchor: anchor, z: z, rot: rot, onHead: head))
        }
        parts.append(PartSpec(name: "shadow", image: shadow(CGSize(width: 34, height: 8)), size: CGSize(width: 34, height: 8), pos: CGPoint(x: 0, y: 1.5), z: -5))
        let flipper: (CGContext) -> Void = { ctx in
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 3.5, y: 0.4))
            p.addCurve(to: CGPoint(x: 6.6, y: 10), control1: CGPoint(x: 5.8, y: 2.5), control2: CGPoint(x: 6.8, y: 6.5))
            p.addCurve(to: CGPoint(x: 0.4, y: 10), control1: CGPoint(x: 6.4, y: 14.6), control2: CGPoint(x: 0.6, y: 14.6))
            p.addCurve(to: CGPoint(x: 3.5, y: 0.4), control1: CGPoint(x: 0.2, y: 6.5), control2: CGPoint(x: 1.2, y: 2.5))
            P.fill(ctx, p, navy)
        }
        add("armB", CGSize(width: 7, height: 14), CGPoint(x: -12, y: 21), anchor: CGPoint(x: 0.5, y: 0.9), z: -1, rot: -0.3, flipper)
        add("torso", CGSize(width: 28, height: 34), CGPoint(x: 0, y: 17), z: 0) { ctx in
            let r = CGRect(x: 0.5, y: 0.5, width: 27, height: 33)
            let e = egg(r)
            P.fill(ctx, e, navy)
            ctx.saveGState(); ctx.addPath(e); ctx.clip()
            let belly = P.ellipse(CGRect(x: 5.6, y: 0.2, width: 19, height: 23))
            P.fill(ctx, belly, whiteFur)
            let face = CGMutablePath()
            face.addEllipse(in: CGRect(x: 6.6, y: 15.4, width: 9.6, height: 11.2))
            face.addEllipse(in: CGRect(x: 13.2, y: 15.4, width: 9.6, height: 11.2))
            face.addEllipse(in: CGRect(x: 8.8, y: 12.6, width: 12, height: 9))
            P.fill(ctx, face, whiteFur)
            P.fur(ctx, in: belly, color: P.c(0x9fb0cc, 0.35), count: 40, seed: 3)
            ctx.restoreGState()
            P.soft(ctx, CGRect(x: 5, y: 25.5, width: 8, height: 5), P.c(0xffffff, 0.4), hard: 0.2)
        }
        let foot: (CGContext) -> Void = { ctx in
            let p = CGMutablePath()
            p.addEllipse(in: CGRect(x: 0.4, y: 0.4, width: 8.6, height: 3.6))
            P.fill(ctx, p, orange)
            ctx.setStrokeColor(P.c(0xb0561a, 0.5)); ctx.setLineWidth(0.35)
            for x in [3.4, 6.0] as [CGFloat] { ctx.move(to: CGPoint(x: x, y: 0.6)); ctx.addLine(to: CGPoint(x: x + 0.3, y: 2.0)) }
            ctx.strokePath()
        }
        add("footL", CGSize(width: 9.4, height: 4.4), CGPoint(x: -4.6, y: 1.6), z: 1, foot)
        add("footR", CGSize(width: 9.4, height: 4.4), CGPoint(x: 5.2, y: 1.6), z: 1, foot)
        add("scarf", CGSize(width: 25, height: 6.4), CGPoint(x: 0.6, y: 12.6), z: 2) { ctx in
            let band = P.rounded(CGRect(x: 0.5, y: 0.6, width: 24, height: 5.2), 2.6)
            P.fill(ctx, band, mint)
            ctx.saveGState(); ctx.addPath(band); ctx.clip()
            P.knit(ctx, in: CGRect(x: 0, y: 0, width: 25, height: 7), color: P.c(0x15665c, 0.4), stitch: 1.7)
            ctx.restoreGState()
        }
        add("scarfTail", CGSize(width: 6, height: 12), CGPoint(x: -7, y: 13), anchor: CGPoint(x: 0.5, y: 0.92), z: 2.5) { ctx in
            let p = P.rounded(CGRect(x: 0.6, y: 1.8, width: 4.8, height: 9.8), 1.8)
            P.fill(ctx, p, mint)
            ctx.saveGState(); ctx.addPath(p); ctx.clip()
            ctx.setFillColor(P.c(0xffffff, 0.9)); ctx.fill(CGRect(x: 0, y: 4.4, width: 6, height: 1.3))
            P.knit(ctx, in: CGRect(x: 0, y: 1.5, width: 6, height: 11), color: P.c(0x15665c, 0.32), stitch: 1.5)
            ctx.restoreGState()
            ctx.setStrokeColor(P.c(0x2a9d8c)); ctx.setLineWidth(0.7); ctx.setLineCap(.round)
            for x in stride(from: CGFloat(1.3), through: 4.9, by: 1.2) { ctx.move(to: CGPoint(x: x, y: 2.2)); ctx.addLine(to: CGPoint(x: x, y: 0.4)) }
            ctx.strokePath()
        }
        let eye = scleraEye(CGSize(width: 6.6, height: 7.8), iris: 0x2b1d33, irisLight: 0x8a6aa0)
        for (n, x) in [("eyeL", -1.9), ("eyeR", 5.3)] {
            parts.append(PartSpec(name: n, image: eye, size: CGSize(width: 6.6, height: 7.8), pos: CGPoint(x: x, y: 22.6), z: 4, onHead: true))
        }
        for (n, x) in [("browL", -1.9), ("browR", 5.3)] {
            parts.append(PartSpec(name: n, image: brow(0x1b2340), size: CGSize(width: 5, height: 2), pos: CGPoint(x: x, y: 27.6), z: 4.5, onHead: true, hidden: true))
        }
        for (n, x) in [("cheekL", -5.2), ("cheekR", 9.4)] {
            parts.append(PartSpec(name: n, image: cheek(), size: CGSize(width: 5.6, height: 3.6), pos: CGPoint(x: x, y: 18.6), z: 3.5, onHead: true))
        }
        add("beak", CGSize(width: 8, height: 4.8), CGPoint(x: 2.0, y: 19.5), anchor: CGPoint(x: 0.1, y: 0.5), z: 5, head: true) { ctx in
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0.5, y: 0.8))
            p.addQuadCurve(to: CGPoint(x: 7.6, y: 2.0), control: CGPoint(x: 5.0, y: 0.4))
            p.addQuadCurve(to: CGPoint(x: 0.5, y: 4.2), control: CGPoint(x: 5.0, y: 4.6))
            p.addQuadCurve(to: CGPoint(x: 0.5, y: 0.8), control: CGPoint(x: -0.3, y: 2.5))
            P.fill(ctx, p, orange)
            ctx.setStrokeColor(P.c(0xa8501a, 0.55)); ctx.setLineWidth(0.4); ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: 1.2, y: 2.2)); ctx.addQuadCurve(to: CGPoint(x: 7.0, y: 2.0), control: CGPoint(x: 4.0, y: 1.8)); ctx.strokePath()
            P.soft(ctx, CGRect(x: 1.4, y: 2.8, width: 3.6, height: 1.0), P.c(0xffffff, 0.6), hard: 0.3)
        }
        let mouthSet = mouths(CGSize(width: 7, height: 4.6), smileStyle: 0, lip: 0x1b2340)
        parts.append(PartSpec(name: "mouth", image: mouthSet[.smile]!, size: CGSize(width: 7, height: 4.6), pos: CGPoint(x: 3.4, y: 16.4), z: 4.6, onHead: true))
        parts.append(PartSpec(name: "splat", image: splat(CGSize(width: 18, height: 14)), size: CGSize(width: 18, height: 14), pos: CGPoint(x: 2, y: 22), z: 7, onHead: true, hidden: true))
        add("armF", CGSize(width: 7, height: 14), CGPoint(x: 12, y: 21), anchor: CGPoint(x: 0.5, y: 0.9), z: 3, rot: 0.3, flipper)

        var rig = Rig(kind: .pebble, parts: parts, eyeOpen: eye,
                      eyeHappy: arcEye(CGSize(width: 5.6, height: 4.4), happy: true, color: 0x1b2340),
                      eyeSleep: arcEye(CGSize(width: 5.6, height: 4.4), happy: false, color: 0x1b2340))
        rig.headPivot = CGPoint(x: 1, y: 14)
        rig.height = 35
        rig.halfWidth = 15
        rig.face = CGPoint(x: 2, y: 21)
        rig.hand = CGPoint(x: 15, y: 22)
        rig.mouths = mouthSet
        rig.dangles = [Dangle(name: "scarfTail", hanging: true, stiffness: 45)]
        return rig
    }

    // MARK: - Puff, the snow bunny

    static func puff() -> Rig {
        var parts: [PartSpec] = []
        func add(_ name: String, _ size: CGSize, _ pos: CGPoint, anchor: CGPoint = CGPoint(x: 0.5, y: 0.5), z: CGFloat,
                 rot: CGFloat = 0, head: Bool = false, _ draw: (CGContext) -> Void) {
            parts.append(PartSpec(name: name, image: P.image(size, draw), size: size, pos: pos, anchor: anchor, z: z, rot: rot, onHead: head))
        }
        parts.append(PartSpec(name: "shadow", image: shadow(CGSize(width: 34, height: 8)), size: CGSize(width: 34, height: 8), pos: CGPoint(x: 0, y: 1.5), z: -5))
        add("tail", CGSize(width: 10, height: 10), CGPoint(x: -13, y: 8), z: -2) { ctx in
            let r = CGRect(x: 0.5, y: 0.5, width: 9, height: 9)
            let p = P.fuzzy(r, bumps: 15, depth: 1.2, seed: 21)
            P.fill(ctx, p, P.Shade(light: P.c(0xffffff), mid: P.c(0xfbf1ec), dark: P.c(0xd5b6ad)))
        }
        func ear(bow: Bool) -> (CGContext) -> Void {
            return { ctx in
                let r = CGRect(x: 0.6, y: 0.3, width: 7.3, height: 17.4)
                let outer = P.ellipse(r)
                P.fill(ctx, outer, peach)
                P.fur(ctx, in: outer, color: P.c(0xc0928a, 0.3), count: 18, seed: bow ? 31 : 32)
                P.fill(ctx, P.ellipse(CGRect(x: 2.5, y: 2.4, width: 3.6, height: 12.6)), pinkSkin)
                if bow {
                    P.fill(ctx, P.ellipse(CGRect(x: -0.2, y: 8.4, width: 4.4, height: 3.6)), lilac)
                    P.fill(ctx, P.ellipse(CGRect(x: 4.4, y: 8.4, width: 4.4, height: 3.6)), lilac)
                    P.fill(ctx, P.ellipse(CGRect(x: 3.0, y: 9.0, width: 2.6, height: 2.5)), P.Shade(light: P.c(0xd8c4ff), mid: P.c(0x8a63e0), dark: P.c(0x52329e)))
                }
            }
        }
        add("earL", CGSize(width: 8.6, height: 18), CGPoint(x: -5, y: 21), anchor: CGPoint(x: 0.5, y: 0.06), z: -1, rot: 0.24, head: true, ear(bow: false))
        add("earR", CGSize(width: 8.6, height: 18), CGPoint(x: 5.2, y: 21), anchor: CGPoint(x: 0.5, y: 0.06), z: -1, rot: -0.2, head: true, ear(bow: true))
        add("torso", CGSize(width: 30, height: 27), CGPoint(x: 0, y: 13.5), z: 0) { ctx in
            let r = CGRect(x: 0.6, y: 0.6, width: 28.8, height: 25.8)
            let p = P.fuzzy(r, bumps: 28, depth: 1.4, seed: 9)
            P.fill(ctx, p, peach, rimPath: P.ellipse(r.insetBy(dx: 1, dy: 1)))
            P.soft(ctx, CGRect(x: 8, y: 1.5, width: 15, height: 11), P.c(0xffffff, 0.55), hard: 0.25)
            P.fur(ctx, in: p, color: P.c(0xc0928a, 0.32), count: 110, seed: 10)
            P.soft(ctx, CGRect(x: 5, y: 15, width: 9, height: 6), P.c(0xffffff, 0.75), hard: 0.2)
        }
        let foot: (CGContext) -> Void = { ctx in
            let r = CGRect(x: 0.4, y: 0.4, width: 7.6, height: 4.2)
            P.fill(ctx, P.fuzzy(r, bumps: 10, depth: 0.7, seed: 40), peach, rimPath: P.ellipse(r))
        }
        add("footL", CGSize(width: 8.4, height: 5), CGPoint(x: -6, y: 1.8), z: 1, foot)
        add("footR", CGSize(width: 8.4, height: 5), CGPoint(x: 6.6, y: 1.8), z: 1, foot)
        let eye = glossyEye(CGSize(width: 5.4, height: 6.4), dark: 0x24161c, light: 0x8a5d68)
        for (n, x) in [("eyeL", -3.4), ("eyeR", 5.9)] {
            parts.append(PartSpec(name: n, image: eye, size: CGSize(width: 5.4, height: 6.4), pos: CGPoint(x: x, y: 15.8), z: 4, onHead: true))
        }
        for (n, x) in [("browL", -3.4), ("browR", 5.9)] {
            parts.append(PartSpec(name: n, image: brow(0x8a6262), size: CGSize(width: 5, height: 2), pos: CGPoint(x: x, y: 20.2), z: 4.5, onHead: true, hidden: true))
        }
        for (n, x) in [("cheekL", -7.2), ("cheekR", 10.4)] {
            parts.append(PartSpec(name: n, image: cheek(), size: CGSize(width: 5.6, height: 3.6), pos: CGPoint(x: x, y: 11.6), z: 3.5, onHead: true))
        }
        add("nose", CGSize(width: 3.4, height: 2.6), CGPoint(x: 1.3, y: 12.6), z: 5, head: true) { ctx in
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0.3, y: 2.2))
            p.addQuadCurve(to: CGPoint(x: 3.1, y: 2.2), control: CGPoint(x: 1.7, y: 2.6))
            p.addQuadCurve(to: CGPoint(x: 0.3, y: 2.2), control: CGPoint(x: 1.7, y: -1.0))
            P.fill(ctx, p, P.Shade(light: P.c(0xffc4d2), mid: P.c(0xff8aa6), dark: P.c(0xd65a7c), occlusion: 0))
        }
        let mouthSet = mouths(CGSize(width: 8, height: 5), smileStyle: 2, lip: 0x7a4450)
        parts.append(PartSpec(name: "mouth", image: mouthSet[.smile]!, size: CGSize(width: 8, height: 5), pos: CGPoint(x: 1.3, y: 10), z: 4.6, onHead: true))
        parts.append(PartSpec(name: "splat", image: splat(CGSize(width: 18, height: 14)), size: CGSize(width: 18, height: 14), pos: CGPoint(x: 1.5, y: 14.5), z: 7, onHead: true, hidden: true))
        let paw: (CGContext) -> Void = { ctx in
            let r = CGRect(x: 0.3, y: 0.3, width: 5.4, height: 4.4)
            P.fill(ctx, P.fuzzy(r, bumps: 9, depth: 0.6, seed: 41), peach, rimPath: P.ellipse(r))
        }
        add("armF", CGSize(width: 6, height: 5), CGPoint(x: 9.6, y: 7.6), anchor: CGPoint(x: 0.2, y: 0.5), z: 3, rot: 0.2, paw)
        add("armB", CGSize(width: 6, height: 5), CGPoint(x: -9.6, y: 7.6), anchor: CGPoint(x: 0.2, y: 0.5), z: 3, rot: .pi - 0.2, paw)

        var rig = Rig(kind: .puff, parts: parts, eyeOpen: eye,
                      eyeHappy: arcEye(CGSize(width: 5.4, height: 4.2), happy: true, color: 0x3a2228),
                      eyeSleep: arcEye(CGSize(width: 5.4, height: 4.2), happy: false, color: 0x3a2228))
        rig.headPivot = CGPoint(x: 0.5, y: 5)
        rig.height = 40
        rig.halfWidth = 15
        rig.face = CGPoint(x: 1.5, y: 14)
        rig.hand = CGPoint(x: 14, y: 10)
        rig.mouths = mouthSet
        rig.dangles = [Dangle(name: "earL", hanging: false, stiffness: 36), Dangle(name: "earR", hanging: false, stiffness: 40)]
        return rig
    }

    // MARK: - Snowflakes

    static func crystal(seed: UInt64, size: CGFloat, glow: Bool) -> CGImage {
        P.image(CGSize(width: size, height: size)) { ctx in
            var g = SeededRNG(seed)
            let c = CGPoint(x: size / 2, y: size / 2)
            let R = size * (glow ? 0.4 : 0.46)
            let p = CGMutablePath()
            let count = Int(g.range(2, 4.99))
            var specs: [(t: CGFloat, len: CGFloat)] = []
            for i in 0..<count {
                specs.append((t: 0.28 + CGFloat(i) * 0.55 / CGFloat(count) + g.range(-0.04, 0.04), len: g.range(0.16, 0.36)))
            }
            let spread = g.range(0.75, 1.0)
            let plate = g.unit() < 0.3
            for k in 0..<6 {
                let a = CGFloat(k) * .pi / 3 + .pi / 2
                p.move(to: c)
                p.addLine(to: CGPoint(x: c.x + cos(a) * R, y: c.y + sin(a) * R))
                for s in specs {
                    let base = CGPoint(x: c.x + cos(a) * R * s.t, y: c.y + sin(a) * R * s.t)
                    let L = R * s.len * (1.2 - s.t * 0.6)
                    for side in [-1.0, 1.0] as [CGFloat] {
                        let b = a + side * spread
                        p.move(to: base)
                        p.addLine(to: CGPoint(x: base.x + cos(b) * L, y: base.y + sin(b) * L))
                    }
                }
            }
            let hex = CGMutablePath()
            let hr = R * (plate ? 0.34 : 0.15)
            for k in 0..<6 {
                let a = CGFloat(k) * .pi / 3 + .pi / 2
                let pt = CGPoint(x: c.x + cos(a) * hr, y: c.y + sin(a) * hr)
                if k == 0 { hex.move(to: pt) } else { hex.addLine(to: pt) }
            }
            hex.closeSubpath()
            if glow { ctx.setShadow(offset: .zero, blur: size * 0.1, color: P.c(0xcfe6ff, 0.95)) }
            ctx.setStrokeColor(P.c(0xffffff, 0.96))
            ctx.setLineWidth(size * (glow ? 0.04 : 0.07))
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.addPath(p)
            ctx.strokePath()
            ctx.addPath(hex)
            ctx.setFillColor(P.c(0xf2f8ff, plate ? 0.55 : 0.95))
            ctx.fillPath()
            if plate {
                ctx.addPath(hex)
                ctx.setLineWidth(size * 0.025)
                ctx.strokePath()
            }
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            P.soft(ctx, CGRect(x: c.x - R * 0.2, y: c.y - R * 0.2, width: R * 0.4, height: R * 0.4), P.c(0xffffff, 0.9), hard: 0.3)
        }
    }

    static func dot() -> CGImage {
        P.image(CGSize(width: 12, height: 12), scale: 2) { ctx in
            P.soft(ctx, CGRect(x: 0, y: 0, width: 12, height: 12), P.c(0xffffff, 1), hard: 0.42)
        }
    }

    /// A real-looking snowflake at desktop distance: a soft, fluffy clump of ice, not a perfect dot.
    static func fluff(seed: UInt64) -> CGImage {
        P.image(CGSize(width: 18, height: 18), scale: 2) { ctx in
            var g = SeededRNG(seed)
            P.soft(ctx, CGRect(x: 0, y: 0, width: 18, height: 18), P.c(0xdcebff, 0.28), hard: 0)
            for _ in 0..<Int(g.range(3, 6.9)) {
                let r = g.range(2.0, 3.4)
                let cx = 9 + g.range(-2.6, 2.6), cy = 9 + g.range(-2.6, 2.6)
                P.soft(ctx, CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2), P.c(0xffffff, g.range(0.7, 0.95)), hard: 0.4)
            }
            P.soft(ctx, CGRect(x: 6.3, y: 6.3, width: 5.4, height: 5.4), P.c(0xffffff, 1), hard: 0.55)
        }
    }

    /// An irregular, lumpy chunk of packed snow, for snow knocked off a window.
    static func clump(seed: UInt64) -> CGImage {
        P.image(CGSize(width: 20, height: 20), scale: 3) { ctx in
            var g = SeededRNG(seed)
            let body = CGMutablePath()
            for _ in 0..<Int(g.range(4, 7.9)) {
                let r = g.range(3.2, 5.4)
                let cx = 10 + g.range(-3.6, 3.6), cy = 9.4 + g.range(-2.8, 2.8)
                body.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
            }
            ctx.saveGState()
            ctx.addPath(body)
            ctx.clip()
            ctx.drawRadialGradient(P.gradient([P.c(0xffffff), P.c(0xf1f6ff), P.c(0xbccde9)], [0, 0.5, 1]),
                                   startCenter: CGPoint(x: 8, y: 12.5), startRadius: 0, endCenter: CGPoint(x: 10, y: 10), endRadius: 9.5,
                                   options: [.drawsAfterEndLocation])
            ctx.restoreGState()
            P.soft(ctx, CGRect(x: 5.5, y: 10.5, width: 5, height: 3.6), P.c(0xffffff, 0.9), hard: 0.3)
        }
    }

    /// The rolling snowball's body: soft white with little blue dimples that show it turning.
    static func rollBody() -> CGImage {
        P.image(CGSize(width: 64, height: 64), scale: 2) { ctx in
            let r = CGRect(x: 1, y: 1, width: 62, height: 62)
            let p = P.fuzzy(r, bumps: 14, depth: 2.2, seed: 41)
            ctx.addPath(p)
            ctx.setFillColor(P.c(0xf7faff))
            ctx.fillPath()
            var g = SeededRNG(77)
            ctx.saveGState()
            ctx.addPath(p)
            ctx.clip()
            for _ in 0..<26 {
                let a = g.range(0, 6.28), d = sqrt(g.unit()) * 26
                let s = g.range(2.5, 6.5)
                P.soft(ctx, CGRect(x: 32 + cos(a) * d - s, y: 32 + sin(a) * d - s, width: s * 2, height: s * 1.6),
                       P.c(0xb9cbea, g.range(0.25, 0.5)), hard: 0.2)
            }
            for _ in 0..<14 {
                let a = g.range(0, 6.28), d = sqrt(g.unit()) * 26
                let s = g.range(1.5, 3.5)
                P.soft(ctx, CGRect(x: 32 + cos(a) * d - s, y: 32 + sin(a) * d - s, width: s * 2, height: s * 2), P.c(0xffffff, 0.9), hard: 0.4)
            }
            ctx.restoreGState()
        }
    }

    /// Light that stays put while the snowball turns underneath: shading, rim light and a soft highlight.
    static func rollShade() -> CGImage {
        P.image(CGSize(width: 64, height: 64), scale: 2) { ctx in
            ctx.saveGState()
            ctx.addEllipse(in: CGRect(x: 1, y: 1, width: 62, height: 62))
            ctx.clip()
            ctx.drawRadialGradient(P.gradient([P.c(0xffffff, 0), P.c(0xdce6f8, 0.15), P.c(0x8ea6d2, 0.7)], [0, 0.55, 1]),
                                   startCenter: CGPoint(x: 24, y: 42), startRadius: 0, endCenter: CGPoint(x: 30, y: 34), endRadius: 36,
                                   options: [.drawsAfterEndLocation])
            ctx.restoreGState()
            // cool bounce light along the bottom edge
            ctx.saveGState()
            ctx.addEllipse(in: CGRect(x: 1, y: 1, width: 62, height: 62))
            ctx.addEllipse(in: CGRect(x: 5, y: 6, width: 54, height: 58))
            ctx.clip(using: .evenOdd)
            ctx.setFillColor(P.c(0xc4e2ff, 0.55))
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 26))
            ctx.restoreGState()
            P.soft(ctx, CGRect(x: 13, y: 36, width: 20, height: 15), P.c(0xffffff, 0.85), hard: 0.25)
        }
    }

    static func bokeh() -> CGImage {
        P.image(CGSize(width: 24, height: 24), scale: 2) { ctx in
            P.soft(ctx, CGRect(x: 0, y: 0, width: 24, height: 24), P.c(0xf4f9ff, 0.8), hard: 0.35)
        }
    }
}
