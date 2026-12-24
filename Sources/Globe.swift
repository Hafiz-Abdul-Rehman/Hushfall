import AppKit
import SpriteKit

/// A snow globe on the shelf: a season small enough to pick up. Shake it and that weather is yours.
final class Globe: SKNode {
    let season: Season
    static let r: CGFloat = 26
    private let ball = SKNode(), glow: SKSpriteNode
    private var flakes: [(node: SKSpriteNode, p: CGPoint, v: CGVector, ph: CGFloat)] = []
    private var stir: CGFloat = 0
    private var rock: CGFloat = 0, rockV: CGFloat = 0
    private var off = CGPoint.zero, offV = CGVector.zero
    private var grown: CGFloat = 1
    var hand: CGPoint?            // where it is being held, relative to its place on the shelf

    init(_ s: Season) {
        season = s
        glow = SKSpriteNode(texture: Globe.light, size: CGSize(width: 104, height: 104))
        super.init()
        glow.color = Toy.color(SeasonLandscape.palette(s).accent)
        glow.colorBlendFactor = 1
        glow.alpha = 0
        glow.blendMode = .add
        addChild(glow)
        let d = Globe.r * 2
        ball.addChild(SKSpriteNode(texture: Paint.texture(Globe.world(s)), size: CGSize(width: d, height: d)))
        let bits: [SKTexture]
        switch s {
        case .winter: bits = [Paint.texture(Art.fluff(seed: 3)), Paint.texture(Art.fluff(seed: 9))]
        case .summer: bits = [Paint.texture(SeasonArt.mote(.summer, color: 0xffda62))]
        case .rain: bits = [Paint.texture(SeasonArt.mote(.rain, color: 0xd6efff))]
        case .spring, .autumn: bits = LeafArt.of(s).pieces.prefix(4).map { $0.faceTex }
        }
        let size: CGFloat = [.winter: 4, .summer: 8, .rain: 11, .spring: 7, .autumn: 9][s]!
        for i in 0..<(s == .summer ? 6 : 13) {
            let n = SKSpriteNode(texture: bits[i % bits.count], size: CGSize(width: size, height: size))
            n.zPosition = 1
            let a = CGFloat.random(in: 0...6.28), q = Globe.r * 0.8 * sqrt(.random(in: 0...1))
            flakes.append((n, CGPoint(x: cos(a) * q, y: sin(a) * q), .zero, .random(in: 0...6.28)))
            ball.addChild(n)
        }
        let glass = SKSpriteNode(texture: Globe.glass, size: CGSize(width: d + 4, height: d + 4))
        glass.zPosition = 2
        ball.addChild(glass)
        let foot = SKSpriteNode(texture: Globe.stand, size: CGSize(width: 40, height: 13))
        foot.position.y = -Globe.r - 1
        foot.zPosition = -0.5
        ball.addChild(foot)
        ball.zPosition = 1
        addChild(ball)
    }
    required init?(coder: NSCoder) { fatalError() }

    func contains(point p: CGPoint) -> Bool { hypot(p.x - position.x, p.y - position.y) < Globe.r + 5 }

    func shake(_ k: CGFloat) {
        stir = min(1, stir + k)
        rockV += k * 5 * (Bool.random() ? 1 : -1)
    }

    func step(_ dt: CGFloat, t: CGFloat, chosen: Bool, hovered: Bool) {
        // in the hand it follows the pointer on a short leash; let go, it rocks back onto the shelf
        let goal = hand.map { p -> CGPoint in let d = max(1, hypot(p.x, p.y)), k = min(d, 13) / d; return CGPoint(x: p.x * k, y: max(-1, p.y * k)) } ?? .zero
        let before = off
        offV.dx += ((goal.x - off.x) * 420 - offV.dx * 24) * dt; offV.dy += ((goal.y - off.y) * 420 - offV.dy * 24) * dt
        off.x += offV.dx * dt; off.y = max(-1, off.y + offV.dy * dt)
        if hand != nil { stir = min(1, stir + hypot(off.x - before.x, off.y - before.y) * 0.02) }
        rockV += (-rock * 150 - offV.dx * 0.35 - rockV * 6.5) * dt
        rock += rockV * dt
        ball.position = off
        ball.zRotation = rock * 0.5
        grown += ((chosen ? 1.09 : (hovered ? 1.05 : 0.96)) - grown) * min(1, dt * 10)
        ball.setScale(grown)
        glow.position = off
        glow.alpha += ((chosen ? 0.5 : (hovered ? 0.2 : 0)) - glow.alpha) * min(1, dt * 6)
        if hovered { stir = max(stir, 0.16) }
        stir *= exp(-0.75 * dt)

        let fall: CGFloat = [.winter: 7, .summer: 0, .rain: 95, .spring: 6, .autumn: 9][season]!
        for i in flakes.indices {
            var f = flakes[i]
            // shaken water keeps turning for a while, and everything rides on it
            let turn = stir * 130
            let wx = -f.p.y / Globe.r * turn + sin(t * 1.3 + f.ph) * (4 + stir * 40)
            let wy = f.p.x / Globe.r * turn + cos(t * 1.7 + f.ph * 2) * (season == .summer ? 4 : stir * 50) - fall
            f.v.dx += (wx - f.v.dx) * min(1, dt * 5); f.v.dy += (wy - f.v.dy) * min(1, dt * 5)
            f.p.x += f.v.dx * dt; f.p.y += f.v.dy * dt
            let d = hypot(f.p.x, f.p.y), edge = Globe.r * 0.86
            if d > edge {
                if f.p.y < 0, stir < 0.2, season != .summer {
                    let x = CGFloat.random(in: -0.75...0.75) * edge
                    f.p = CGPoint(x: x, y: sqrt(edge * edge - x * x) - 1)
                } else { f.p.x *= edge / d; f.p.y *= edge / d }
            }
            f.node.position = f.p
            f.node.alpha = min(1, (Globe.r * 0.9 - hypot(f.p.x, f.p.y)) / 5) * (season == .summer ? 0.4 + 0.6 * max(0, sin(t * 1.2 + f.ph * 3)) : 0.95)
            if season.leafy { f.node.zRotation = f.ph + t * 0.6 + stir * sin(t * 6 + f.ph) } else if season == .rain { f.node.zRotation = atan2(f.v.dx, max(30, -f.v.dy)) }
            flakes[i] = f
        }
    }

    // MARK: - Painting

    /// The season's own landscape, seen through curved glass.
    private static func world(_ s: Season) -> CGImage {
        let d = r * 2, full = SeasonLandscape.image(for: s)
        // a square of the scene with sky, trees and ground in it
        let from: CGRect = [.winter: CGRect(x: 214, y: 28, width: 158, height: 158), .spring: CGRect(x: 228, y: 26, width: 140, height: 140),
                            .summer: CGRect(x: 40, y: 26, width: 150, height: 150), .autumn: CGRect(x: 140, y: 26, width: 150, height: 150),
                            .rain: CGRect(x: 180, y: 28, width: 150, height: 150)][s]!
        let k = CGFloat(full.width) / SeasonLandscape.size.width
        let cut = full.cropping(to: CGRect(x: from.minX * k, y: (SeasonLandscape.size.height - from.maxY) * k, width: from.width * k, height: from.height * k))!
        return Paint.image(CGSize(width: d, height: d), scale: 3) { ctx in
            let c = CGRect(x: 0, y: 0, width: d, height: d)
            ctx.addEllipse(in: c); ctx.clip()
            ctx.interpolationQuality = .high
            ctx.draw(cut, in: c)
            if s == .winter {   // the moon that belongs to this sky
                Paint.soft(ctx, CGRect(x: 28, y: 30, width: 20, height: 20), Paint.c(0xfff2cf, 0.35))
                ctx.setFillColor(Paint.c(0xfff4d8)); ctx.fillEllipse(in: CGRect(x: 34.5, y: 36.5, width: 7, height: 7))
            }
            // glass darkens toward its edge
            ctx.drawRadialGradient(Paint.gradient([Paint.c(0x0b1430, 0), Paint.c(0x0b1430, 0), Paint.c(0x0b1430, 0.42)], [0, 0.66, 1]),
                                   startCenter: CGPoint(x: r - 2, y: r + 3), startRadius: 0, endCenter: CGPoint(x: r, y: r), endRadius: r, options: [])
        }
    }

    private static let glass: SKTexture = Paint.texture(Paint.image(CGSize(width: 56, height: 56), scale: 3) { ctx in
        let c = CGRect(x: 2, y: 2, width: 52, height: 52)
        ctx.setStrokeColor(Paint.c(0xffffff, 0.5)); ctx.setLineWidth(1.1); ctx.strokeEllipse(in: c.insetBy(dx: 0.6, dy: 0.6))
        // a window reflected at the upper left, and light pooling low on the other side
        let hi = CGMutablePath()
        hi.addArc(center: CGPoint(x: 28, y: 28), radius: 21.5, startAngle: 2.0, endAngle: 2.95, clockwise: false)
        ctx.addPath(hi); ctx.setLineCap(.round); ctx.setLineWidth(3.6); ctx.setStrokeColor(Paint.c(0xffffff, 0.78)); ctx.strokePath()
        ctx.setFillColor(Paint.c(0xffffff, 0.75)); ctx.fillEllipse(in: CGRect(x: 7.6, y: 24.4, width: 3.2, height: 3.2))
        let lo = CGMutablePath()
        lo.addArc(center: CGPoint(x: 28, y: 28), radius: 22.5, startAngle: -1.15, endAngle: -0.3, clockwise: false)
        ctx.addPath(lo); ctx.setLineWidth(1.8); ctx.setStrokeColor(Paint.c(0xffffff, 0.34)); ctx.strokePath()
    })

    private static let light: SKTexture = Paint.texture(Paint.image(CGSize(width: 104, height: 104), scale: 1) { ctx in
        Paint.soft(ctx, CGRect(x: 0, y: 0, width: 104, height: 104), Paint.c(0xffffff))
    })

    private static let stand: SKTexture = Paint.texture(Paint.image(CGSize(width: 40, height: 13), scale: 3) { ctx in
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 2, y: 0.5))
        p.addLine(to: CGPoint(x: 38, y: 0.5))
        p.addQuadCurve(to: CGPoint(x: 34, y: 9), control: CGPoint(x: 38, y: 5))
        p.addQuadCurve(to: CGPoint(x: 6, y: 9), control: CGPoint(x: 20, y: 14))
        p.addQuadCurve(to: CGPoint(x: 2, y: 0.5), control: CGPoint(x: 2, y: 5))
        Paint.fill(ctx, p, Paint.Shade(light: Paint.c(0xe0a878), mid: Paint.c(0xa8683f), dark: Paint.c(0x5e3420), occlusion: 0.15))
        ctx.setFillColor(Paint.c(0xf7cf84, 0.9)); ctx.fill(CGRect(x: 4.6, y: 3.4, width: 30.8, height: 1.1))
    })

    /// The board they stand on.
    static func shelf(_ width: CGFloat) -> CGImage {
        Paint.image(CGSize(width: width, height: 34), scale: 2) { ctx in
            var g = SeededRNG(77)
            Paint.soft(ctx, CGRect(x: 0, y: -6, width: width, height: 20), Paint.c(0x000000, 0.4))
            let front = CGRect(x: 0, y: 7, width: width, height: 21), top = CGRect(x: 0, y: 26, width: width, height: 7)
            ctx.saveGState()
            ctx.addPath(Paint.rounded(CGRect(x: 0, y: 7, width: width, height: 26), 8)); ctx.clip()
            ctx.drawLinearGradient(Paint.gradient([Paint.c(0x70412a), Paint.c(0x8f5738)], [0, 1]), start: CGPoint(x: 0, y: front.minY), end: CGPoint(x: 0, y: front.maxY), options: [])
            for _ in 0..<26 {
                let y = g.range(front.minY + 1, front.maxY - 2), x = g.range(-30, width), w = g.range(40, 150)
                ctx.move(to: CGPoint(x: x, y: y)); ctx.addQuadCurve(to: CGPoint(x: x + w, y: y + g.range(-1, 1)), control: CGPoint(x: x + w / 2, y: y + g.range(-2, 2)))
                ctx.setStrokeColor(Paint.c(0x4a2616, g.range(0.12, 0.34))); ctx.setLineWidth(g.range(0.4, 1.1)); ctx.strokePath()
            }
            ctx.setFillColor(Paint.c(0xc48a5c)); ctx.fill(top)
            ctx.setFillColor(Paint.c(0xeab98a, 0.7)); ctx.fill(CGRect(x: 0, y: 31.8, width: width, height: 1.2))
            ctx.setFillColor(Paint.c(0x2d140a, 0.35)); ctx.fill(CGRect(x: 0, y: 24.6, width: width, height: 1.4))
            ctx.restoreGState()
        }
    }
}
