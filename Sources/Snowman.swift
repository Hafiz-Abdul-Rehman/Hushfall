import SpriteKit

/// Two or three snowballs set on top of each other. The coal and the carrot find their own way onto its face.
/// A tap undoes it: the snow lets go from the top down and runs out into a heap.
final class Snowman {
    struct Ball { let sprite: SKSpriteNode, r: CGFloat, turn: CGFloat, seed: CGFloat }

    static let least: CGFloat = 8, most = 3
    let node = SKNode()
    var surface: UInt32
    var lx: CGFloat
    private(set) var balls: [Ball] = []       // from the ground up
    private(set) var foot = CGPoint.zero
    private(set) var falling = false
    private(set) var done = false
    var settling: Bool { falling && fall < 2.6 || age < 1.4 }

    private var age: CGFloat = 0, squash: CGFloat = 0, squashV: CGFloat = 0, lean: CGFloat = 0, leanV: CGFloat = 0
    private var face: [Piece] = []
    private var fall: CGFloat = 0, side: CGFloat = 1, owed: CGFloat = 0
    private var mound: SnowField.Mound?

    private struct Piece {
        let node: SKSpriteNode, size: CGFloat, at: CGPoint, when: CGFloat
        var p = CGPoint.zero, v = CGVector.zero, spin: CGFloat = 0, loose = false, lying = false
    }

    init(surface: UInt32, lx: CGFloat) {
        self.surface = surface
        self.lx = lx
        node.zPosition = 32
    }

    // MARK: - Building

    /// The biggest goes to the bottom, whatever order they came in.
    func add(r: CGFloat, turn: CGFloat, seed: CGFloat, from offset: CGFloat) {
        let sprite = SKSpriteNode(color: .white, size: .zero)
        sprite.shader = SnowField.ball
        balls.append(Ball(sprite: sprite, r: r, turn: turn, seed: seed))
        node.addChild(sprite)
        stack()
        age = 0
        squashV += 2.4
        leanV += max(-1.6, min(1.6, offset * 0.09))
    }

    /// Takes the head off again.
    func lift() -> Ball {
        let b = balls.removeLast()
        b.sprite.removeFromParent()
        stack()
        age = 0
        squashV -= 1.2
        return b
    }

    private func stack() {
        balls.sort { $0.r > $1.r }
        for (i, b) in balls.enumerated() {
            let side = b.r * 2 * SnowField.ballRoom
            b.sprite.size = CGSize(width: side, height: side)
            b.sprite.position = CGPoint(x: 0, y: height(of: i))
            b.sprite.zPosition = CGFloat(i)
            show(b, i, gone: 0)
        }
        face.forEach { $0.node.removeFromParent() }
        face = balls.count > 1 ? Snowman.features(r: balls.last!.r) : []
        for f in face { f.node.setScale(0); f.node.zPosition = 6; node.addChild(f.node) }
    }

    private func show(_ b: Ball, _ i: Int, gone: CGFloat) {
        b.sprite.setValue(SKAttributeValue(vectorFloat4: vector_float4(Float(b.turn), Float(b.r), i == 0 ? 1 : 0, Float(gone))), forAttribute: "a_ball")
        // what sits on this one keeps the light off its top
        b.sprite.setValue(SKAttributeValue(vectorFloat2: vector_float2(Float(b.seed), i + 1 < balls.count ? Float(balls[i + 1].r / b.r * (1 - gone)) : 0)), forAttribute: "a_more")
    }

    /// Packed together, the balls flatten a little where they touch.
    private func height(of i: Int) -> CGFloat {
        var y = balls[0].r * 0.80
        for j in 0..<i { y += balls[j].r * 0.76 + balls[j + 1].r * 0.70 }
        return y
    }

    /// Where the middle of a ball this big would be if it were set on top.
    func seat(r: CGFloat) -> CGPoint { CGPoint(x: foot.x, y: foot.y + height(of: balls.count - 1) + balls.last!.r * 0.76 + r * 0.70) }

    func contains(_ p: CGPoint, slack: CGFloat = 4) -> Bool {
        balls.indices.contains { hypot(p.x - foot.x, p.y - foot.y - height(of: $0)) < balls[$0].r + slack }
    }

    // MARK: - Every frame

    func update(_ dt: CGFloat, foot: CGPoint, world: SnowScene) {
        self.foot = foot
        age += dt
        node.position = foot
        // it gives a little when something lands on it
        squashV += (-squash * 260 - squashV * 13) * dt
        squash += squashV * dt
        leanV += (-lean * 150 - leanV * 9) * dt
        lean += leanV * dt
        node.yScale = 1 - squash
        node.xScale = 1 + squash * 0.55
        node.zRotation = falling ? node.zRotation : lean
        if falling { crumble(dt, world); return }
        guard let head = balls.last else { return }
        for f in face {
            let k = (age - f.when) / 0.26
            f.node.position = CGPoint(x: f.at.x * head.r, y: height(of: balls.count - 1) + f.at.y * head.r)
            // pressed in: past its size, then home
            f.node.setScale(k <= 0 ? 0 : k >= 1 ? f.size : f.size * (1 + 2.4 * pow(k - 1, 3) + 1.4 * pow(k - 1, 2)))
        }
    }

    // MARK: - Letting go

    func collapse(toward dir: CGFloat) {
        guard !falling else { return }
        falling = true
        side = dir
        squashV += 1.6
        let volume = balls.reduce(0) { $0 + 4 / 3 * .pi * pow($1.r, 3) }
        mound = SnowField.Mound(x: lx + dir * balls[0].r * 0.35, volume: volume, seed: balls[0].seed)
    }

    private func crumble(_ dt: CGFloat, _ world: SnowScene) {
        fall += dt
        let n = balls.count
        for (i, b) in balls.enumerated() {
            // the top goes first and pulls the rest along
            let late = CGFloat(n - 1 - i) * 0.17, k = max(0, min(1, (fall - 0.05 - late) / 1.35)), gone = k * k * (3 - 2 * k)
            show(b, i, gone: gone)
            let up = height(of: i), sunk = up * (0.62 * gone * gone) + b.r * 0.25 * gone
            b.sprite.position = CGPoint(x: side * (0.20 + 0.34 * CGFloat(i)) * b.r * gone * gone, y: up - sunk)
            b.sprite.zRotation = -side * 0.28 * CGFloat(i) * gone
            guard k > 0, k < 0.96 else { continue }
            // loose snow runs off the edge that is letting go
            owed += dt * (30 + b.r * 3.0)
            while owed > 1 {
                owed -= 1
                let edge = max(-0.85, min(0.9, 1.9 - gone * 3.1)) + .random(in: -0.22...0.22)
                let half = sqrt(max(0.05, 1 - edge * edge)), x = CGFloat.random(in: -half...half)
                world.loosen(at: CGPoint(x: foot.x + b.sprite.position.x + x * b.r * 0.94, y: foot.y + b.sprite.position.y + edge * b.r * 0.94),
                             v: CGVector(dx: x * 62 + side * 26 + .random(in: -16...16), dy: .random(in: -30...26)), size: b.r)
            }
        }
        let k = max(0, min(1, (fall - 0.18) / 1.6))
        if mound != nil, mound!.grown < 1 { world.pour(&mound!, on: surface, to: k * k * (3 - 2 * k)) }

        for i in face.indices {
            if !face[i].loose {
                guard fall > 0.10 + CGFloat(i) * 0.035 else { continue }
                face[i].loose = true
                face[i].p = CGPoint(x: foot.x + face[i].node.position.x, y: foot.y + face[i].node.position.y)
                face[i].v = CGVector(dx: side * .random(in: 18...62) + face[i].at.x * 60, dy: .random(in: 10...50))
                face[i].spin = .random(in: -5...5)
                face[i].node.setScale(face[i].size)
            }
            if !face[i].lying {
                face[i].v.dy -= 620 * dt
                face[i].p.x += face[i].v.dx * dt
                face[i].p.y += face[i].v.dy * dt
                face[i].node.zRotation += face[i].spin * dt
            }
            // they come to rest on the heap, and ride up with it while it grows
            if let top = world.snow(on: surface, at: face[i].p.x, lane: 0.30), face[i].v.dy < 0 || face[i].lying, face[i].p.y < top + 1.5 {
                if !face[i].lying, face[i].v.dy < -120 {
                    face[i].v = CGVector(dx: face[i].v.dx * 0.4, dy: -face[i].v.dy * 0.16)
                    face[i].spin *= 0.4
                } else {
                    face[i].lying = true
                    // nothing long is left standing on its end
                    let a = face[i].node.zRotation, flat = (a / .pi).rounded() * .pi + side * 0.22
                    let over = SKAction.rotate(toAngle: flat, duration: 0.28, shortestUnitArc: true)
                    over.timingMode = .easeOut
                    face[i].node.run(over)
                }
                face[i].p.y = top + 1.5
            }
            face[i].node.position = CGPoint(x: (face[i].p.x - foot.x) / node.xScale, y: (face[i].p.y - foot.y) / node.yScale)
            face[i].node.alpha = max(0, min(1, (9 - fall) / 2))
        }
        if fall > 1.9 { balls.forEach { $0.sprite.isHidden = true } }
        if fall > 9 { done = true }
    }

    // MARK: - Its face

    /// Everything is drawn for a head 30 points in radius.
    private static func features(r: CGFloat) -> [Piece] {
        let k = r / 30
        var out = [Piece]()
        func put(_ t: SKTexture, _ size: CGSize, _ x: CGFloat, _ y: CGFloat, _ when: CGFloat, turn: CGFloat = 0) {
            let n = SKSpriteNode(texture: t, size: size)
            n.zRotation = turn
            out.append(Piece(node: n, size: k, at: CGPoint(x: x, y: y), when: when))
        }
        let coal = CGSize(width: 11.5, height: 11.5)
        put(coals[0], coal, -0.26, 0.25, 0.30)
        put(coals[1], coal, 0.36, 0.25, 0.40, turn: 1.1)
        for (i, m) in [(-0.25, -0.33), (-0.11, -0.435), (0.05, -0.475), (0.21, -0.435), (0.34, -0.33)].enumerated() {
            put(coals[i % 3], CGSize(width: 5.8, height: 5.8), m.0, m.1, 0.74 + CGFloat(i) * 0.05, turn: CGFloat(i))
        }
        put(carrot, CGSize(width: 28, height: 16.8), 0.35, -0.08, 0.56, turn: -0.10)
        return out
    }

    private static func sharp(_ i: CGImage) -> SKTexture { let t = SKTexture(cgImage: i); t.usesMipmaps = true; return t }

    private static let coals: [SKTexture] = (0..<3).map { i in
        sharp(Paint.image(CGSize(width: 14, height: 14), scale: 6) { ctx in
            var g = SeededRNG(UInt64(i * 37 + 5))
            let p = CGMutablePath(), n = 9
            // a chipped lump, not a button
            let pts = (0..<n).map { j -> CGPoint in
                let a = CGFloat(j) / CGFloat(n) * .pi * 2, d = g.range(4.5, 5.5)
                return CGPoint(x: 7 + cos(a) * d, y: 7.3 + sin(a) * d)
            }
            p.move(to: CGPoint(x: (pts[n - 1].x + pts[0].x) / 2, y: (pts[n - 1].y + pts[0].y) / 2))
            for j in 0..<n { let q = pts[(j + 1) % n]; p.addQuadCurve(to: CGPoint(x: (pts[j].x + q.x) / 2, y: (pts[j].y + q.y) / 2), control: pts[j]) }
            Paint.soft(ctx, CGRect(x: 1.2, y: 0.2, width: 12, height: 11), Paint.c(0x5a74ad, 0.55))
            Paint.fill(ctx, p, Paint.Shade(light: Paint.c(0x565766), mid: Paint.c(0x2a2a35), dark: Paint.c(0x14141b), occlusion: 0.1))
            ctx.saveGState()
            ctx.addPath(p); ctx.clip()
            Paint.soft(ctx, CGRect(x: 3.2, y: 8.2, width: 4.4, height: 3.2), Paint.c(0xc4cfee, 0.42))
            Paint.soft(ctx, CGRect(x: 7.6, y: 3.0, width: 4, height: 2.2), Paint.c(0x9fb4e6, 0.35))
            ctx.restoreGState()
        })
    }

    private static let carrot = sharp(Paint.image(CGSize(width: 40, height: 22), scale: 5) { ctx in
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 8.4, y: 18.2))
        p.addCurve(to: CGPoint(x: 37.4, y: 8.3), control1: CGPoint(x: 17, y: 18.4), control2: CGPoint(x: 28.5, y: 12.6))
        p.addCurve(to: CGPoint(x: 36.6, y: 6.7), control1: CGPoint(x: 38.6, y: 7.7), control2: CGPoint(x: 38.1, y: 6.5))
        p.addCurve(to: CGPoint(x: 8.0, y: 6.2), control1: CGPoint(x: 27, y: 6.9), control2: CGPoint(x: 16.5, y: 4.4))
        p.addCurve(to: CGPoint(x: 8.4, y: 18.2), control1: CGPoint(x: 2.6, y: 7.6), control2: CGPoint(x: 2.8, y: 17.4))
        p.closeSubpath()
        Paint.soft(ctx, CGRect(x: 2.5, y: 0.4, width: 25, height: 13), Paint.c(0x5a74ad, 0.5))
        Paint.fill(ctx, p, Paint.Shade(light: Paint.c(0xffb25e), mid: Paint.c(0xf2802c), dark: Paint.c(0xb94d14), occlusion: 0.08))
        ctx.saveGState()
        ctx.addPath(p); ctx.clip()
        ctx.setLineCap(.round)
        for (x, y, h) in [(12.5, 17.8, 3.6), (18.0, 6.0, 3.2), (22.5, 14.4, 2.4), (28.0, 7.0, 1.7)] as [(CGFloat, CGFloat, CGFloat)] {
            let down: CGFloat = y > 11 ? -1 : 1
            ctx.move(to: CGPoint(x: x, y: y)); ctx.addQuadCurve(to: CGPoint(x: x + 0.9, y: y + down * h), control: CGPoint(x: x + 1.5, y: y + down * h * 0.5))
            ctx.setStrokeColor(Paint.c(0x9e3f10, 0.55)); ctx.setLineWidth(0.7); ctx.strokePath()
        }
        Paint.soft(ctx, CGRect(x: 7, y: 12.6, width: 19, height: 4), Paint.c(0xffe3b8, 0.7))
        ctx.restoreGState()
    })
}
