import AppKit
import SpriteKit
import SwiftUI

/// The living scene at the top of the popover. The friends are the same 3D models that walk the desktop:
/// they watch the pointer, wave when you point at them and doze off when they are not out.
/// The kite sets the weather: sideways for wind, higher for more of it. Below the ground is a shelf with
/// one snow globe per season.
final class StageScene: SKScene {
    private let settings = SnowSettings.shared
    private var season: Season
    /// How far down the shelf reaches under the landscape.
    static let cellar: CGFloat = 156
    static let full = CGSize(width: SeasonLandscape.size.width, height: SeasonLandscape.size.height + cellar)
    /// Everything outdoors, in landscape coordinates.
    private let world = SKNode()
    private let backdrop = SKSpriteNode(), under = SKSpriteNode()
    private var globes: [Globe] = []
    private var held: Globe?, grabbedAt = CGPoint.zero
    private var trims: [SKNode] = []
    private var actors: [Actor] = []
    private let kite = Kite()
    private let sky = StormSky(size: SeasonLandscape.size, dark: 0.66, small: true)
    private var drops: [Drop] = []
    private var last: TimeInterval = 0
    private var t: CGFloat = 0
    private var pointer: CGPoint?
    private var dragging = false
    private var grabOffset = CGVector.zero

    private static let floor = SeasonLandscape.ground
    static let kiteX: ClosedRange<CGFloat> = 52...320
    static let kiteY: ClosedRange<CGFloat> = 164...244

    // MARK: Actors

    private final class Actor {
        let kind: Kind
        let puppet: Puppet
        let root = SKNode()
        let x: CGFloat
        var pose = Pose()
        var awake: CGFloat
        var hop: CGFloat = 0, hopV: CGFloat = 0
        var squash: CGFloat = 0, squashV: CGFloat = 0
        var wave: CGFloat = 0, grip: CGFloat = 0
        var headYaw: CGFloat = 0, headYawV: CGFloat = 0
        var lids: CGFloat = 1
        var blinkIn = CGFloat.random(in: 0.6...4), blinkT: CGFloat = -1
        let seed = CGFloat.random(in: 0...20)
        private let zs = (0..<3).map { _ in SKSpriteNode(texture: Actor.z, size: CGSize(width: 9, height: 9)) }
        private static let z = Paint.texture(Lettering.image("z", size: 16, weight: 700))
        static let scale: CGFloat = 0.98

        init(_ kind: Kind, x: CGFloat, awake: Bool) {
            self.kind = kind
            self.x = x
            self.awake = awake ? 1 : 0
            puppet = Puppet(kind: kind)
            pose.eyes = awake ? .open : .sleep
            let shade = CGSize(width: kind.halfWidth * 2.5, height: 9)
            root.addChild(SKSpriteNode(texture: Paint.texture(Art.shadow(shade)), size: shade))
            let model = puppet.makeNode(scale: Actor.scale)
            puppet.pose(pose)      // the first picture is ready before the popover ever opens
            model.zPosition = 1
            root.addChild(model)
            root.position = CGPoint(x: x, y: StageScene.floor)
        }

        /// Sleep drifts up from whoever is not out.
        func dream(_ t: CGFloat) {
            for (i, z) in zs.enumerated() {
                if z.parent == nil { z.zPosition = 3; root.addChild(z) }
                let u = (t * 0.28 + seed + CGFloat(i) / 3).truncatingRemainder(dividingBy: 1)
                z.position = CGPoint(x: 15 + u * 11 + sin(u * 7 + seed) * 2.5, y: kind.height * Actor.scale * 0.72 + u * 26)
                z.setScale(0.55 + u * 0.6)
                z.alpha = max(0, 1 - awake * 2) * sin(u * .pi) * 0.95
            }
        }

        var body: CGRect { CGRect(x: x - 31, y: StageScene.floor - 8, width: 62, height: kind.height * Actor.scale + 14) }
    }

    // MARK: The kite

    private final class Kite: SKNode {
        let sail: SKSpriteNode
        private let string = SKShapeNode(), ribbon = SKShapeNode()
        private var tail = (0..<9).map { _ in CGPoint.zero }
        private var bows: [SKSpriteNode] = []
        var at = CGPoint(x: 200, y: 200)
        private var v = CGVector.zero
        var lift: CGFloat = 1
        /// where the string ends: a friend's paw, or a peg in the grass when everyone is asleep
        var hand = CGPoint(x: 151, y: StageScene.floor)

        override init() {
            sail = SKSpriteNode(texture: Paint.texture(Kite.cloth()), size: CGSize(width: 36, height: 46))
            super.init()
            string.strokeColor = NSColor(white: 1, alpha: 0.5)
            string.lineWidth = 0.8
            ribbon.strokeColor = Toy.color(0xf6e2c4)
            ribbon.lineWidth = 1.4
            ribbon.lineCap = .round
            string.zPosition = 20      // in front of whoever is holding it
            addChild(string); addChild(ribbon)
            for i in 0..<3 {
                let b = SKSpriteNode(texture: Paint.texture(Kite.bow(i)), size: CGSize(width: 11, height: 7))
                bows.append(b); addChild(b)
            }
            addChild(sail)
        }
        required init?(coder: NSCoder) { fatalError() }

        private static func cloth() -> CGImage {
            Paint.image(CGSize(width: 36, height: 46), scale: 3) { ctx in
                let top = CGPoint(x: 18, y: 45), left = CGPoint(x: 1, y: 29), right = CGPoint(x: 35, y: 29), foot = CGPoint(x: 18, y: 1), mid = CGPoint(x: 18, y: 29)
                for (a, b, c) in [(top, left, 0xf08a6a), (top, right, 0xf8d9a4), (foot, left, 0xf6e5c6), (foot, right, 0xdc6a55)] as [(CGPoint, CGPoint, UInt32)] {
                    ctx.move(to: a); ctx.addLine(to: b); ctx.addLine(to: mid); ctx.closePath()
                    ctx.setFillColor(Paint.c(c)); ctx.fillPath()
                }
                // the cloth bellies out between the spars
                for (x, y, a) in [(11.0, 34.0, 0.4), (12, 21, 0.45)] as [(CGFloat, CGFloat, CGFloat)] {
                    Paint.soft(ctx, CGRect(x: x - 7, y: y - 7, width: 14, height: 14), Paint.c(0xffffff, a))
                }
                ctx.setStrokeColor(Paint.c(0x7a4632)); ctx.setLineWidth(1)
                ctx.move(to: top); ctx.addLine(to: foot)
                ctx.move(to: left); ctx.addQuadCurve(to: right, control: CGPoint(x: 18, y: 32)); ctx.strokePath()
            }
        }

        private static func bow(_ i: Int) -> CGImage {
            Paint.image(CGSize(width: 11, height: 7), scale: 3) { ctx in
                ctx.setFillColor(Paint.c([0xf08a6a, 0xf8d9a4, 0xdc6a55][i]))
                ctx.move(to: CGPoint(x: 5.5, y: 3.5)); ctx.addLine(to: CGPoint(x: 0.5, y: 6.5)); ctx.addLine(to: CGPoint(x: 0.5, y: 0.5)); ctx.closePath()
                ctx.move(to: CGPoint(x: 5.5, y: 3.5)); ctx.addLine(to: CGPoint(x: 10.5, y: 6.5)); ctx.addLine(to: CGPoint(x: 10.5, y: 0.5)); ctx.closePath()
                ctx.fillPath()
            }
        }

        func place(_ p: CGPoint) {
            at = p
            for i in tail.indices { tail[i] = CGPoint(x: p.x, y: p.y - 22 - CGFloat(i) * 5) }
        }

        func step(_ dt: CGFloat, to goal: CGPoint, wind: CGFloat, held: Bool, t: CGFloat) {
            let bob = held ? .zero : CGPoint(x: sin(t * 0.9) * 3 + sin(t * 2.1) * abs(wind) * 2.5, y: sin(t * 1.3 + 1) * 2.6)
            let k: CGFloat = held ? 380 : 46, c: CGFloat = held ? 34 : 9
            v.dx += ((goal.x + bob.x - at.x) * k - v.dx * c) * dt
            v.dy += ((goal.y + bob.y - at.y) * k - v.dy * c) * dt
            at.x += v.dx * dt; at.y += v.dy * dt
            sail.position = at
            let lean = -wind * 0.42 - max(-0.4, min(0.4, v.dx * 0.0016)) + sin(t * 1.7) * 0.035
            sail.zRotation += (lean - sail.zRotation) * min(1, dt * 9)
            sail.setScale(sail.xScale + (lift - sail.xScale) * min(1, dt * 14))
            // the tail is a loose chain that trails downwind
            let foot = CGPoint(x: at.x + sin(sail.zRotation) * 22, y: at.y - cos(sail.zRotation) * 22)
            tail[0] = foot
            for i in 1..<tail.count {
                let f = CGFloat(i)
                tail[i].x += (wind * 46 + sin(t * 4.2 - f * 0.8) * (5 + abs(wind) * 12)) * dt
                tail[i].y -= 44 * dt
                let dx = tail[i].x - tail[i - 1].x, dy = tail[i].y - tail[i - 1].y, d = max(0.01, hypot(dx, dy))
                tail[i] = CGPoint(x: tail[i - 1].x + dx / d * 5.4, y: tail[i - 1].y + dy / d * 5.4)
            }
            let line = CGMutablePath()
            line.move(to: foot)
            for i in 1..<(tail.count - 1) { line.addQuadCurve(to: CGPoint(x: (tail[i].x + tail[i + 1].x) / 2, y: (tail[i].y + tail[i + 1].y) / 2), control: tail[i]) }
            ribbon.path = line
            for (n, b) in bows.enumerated() {
                let i = 2 + n * 2 + (n == 2 ? 1 : 0)
                b.position = tail[i]
                b.zRotation = atan2(tail[i].y - tail[i - 1].y, tail[i].x - tail[i - 1].x) + .pi / 2
            }
            let s = CGMutablePath()
            s.move(to: at)
            s.addQuadCurve(to: hand, control: CGPoint(x: (at.x + hand.x) / 2 + wind * 16, y: (at.y + hand.y) / 2 - 20))
            string.path = s
        }
    }

    // MARK: Weather

    private struct Drop {
        let node: SKNode
        let sprite: SKSpriteNode
        var p: CGPoint
        let z: CGFloat, ph: CGFloat, spin: CGFloat
        var r: CGFloat
        var kick = CGVector.zero
    }

    private static let fluff = (0..<4).map { Paint.texture(Art.fluff(seed: UInt64($0 * 13 + 1))) }
    private static let fly = Paint.texture(SeasonArt.mote(.summer, color: 0xffda62))
    private static let streak = Paint.texture(SeasonArt.mote(.rain, color: 0xd6efff))

    private func drop(anywhere: Bool) -> Drop {
        let z = CGFloat.random(in: 0.5...1), node = SKNode()
        let texture: SKTexture, d: CGFloat
        switch season {
        case .winter: texture = StageScene.fluff.randomElement()!; d = 8 * z
        case .summer: texture = StageScene.fly; d = 20 * z
        case .rain: texture = StageScene.streak; d = 27 * z
        case .spring, .autumn:
            let art = LeafArt.of(season), piece = art.pieces[art.pick()]
            texture = piece.faceTex; d = CGFloat.random(in: piece.size) * 0.62 * z
        }
        let sprite = SKSpriteNode(texture: texture, size: CGSize(width: d, height: d))
        sprite.alpha = season == .rain ? 0.7 * z * z : 0.55 + 0.45 * z
        node.addChild(sprite)
        node.zPosition = z > 0.86 ? 60 : 5
        world.addChild(node)
        return Drop(node: node, sprite: sprite, p: CGPoint(x: .random(in: -10...382), y: anywhere ? .random(in: 56...326) : 336), z: z,
                    ph: .random(in: 0...6.28), spin: .random(in: -0.8...0.8), r: .random(in: -3...3))
    }

    private func weather(_ dt: CGFloat) {
        let side: CGFloat = settings.wind < 0 ? -1 : 1
        let wind = CGFloat(settings.wind) + side * sky.strength * (0.75 + 0.35 * sin(t * 0.7)), fall = CGFloat(settings.fallSpeed)
        let most: CGFloat = season == .winter ? 90 : (season == .rain ? 130 : (season == .summer ? 26 : 44))
        let want = settings.paused ? 0 : Int(most * (CGFloat(settings.amount) + (1.5 - CGFloat(settings.amount)) * sky.strength)) + 2
        // rain is gone in half a second, so it has to keep coming faster
        let coming = dt * (season == .rain ? CGFloat(want) * 2.4 : 30)
        for _ in 0..<min(max(0, want - drops.count), Int(coming + .random(in: 0..<1))) { drops.append(drop(anywhere: season == .summer)) }
        var i = 0
        while i < drops.count {
            var d = drops[i]
            let s = sin(t * 1.5 + d.ph), c = cos(t * 1.5 + d.ph)
            d.p.x += d.kick.dx * dt; d.p.y += d.kick.dy * dt
            d.kick.dx *= exp(-2.6 * dt); d.kick.dy *= exp(-2.6 * dt)
            switch season {
            case .winter: d.p.x += (wind * 60 + s * 9) * d.z * dt; d.p.y -= 30 * fall * d.z * dt
            case .rain: d.p.x += wind * 190 * d.z * dt; d.p.y -= 760 * fall * d.z * dt; d.node.zRotation = atan2(wind * 190, 760 * fall)
            case .summer:
                d.p.x += (wind * 14 + s * 12) * dt; d.p.y += cos(t * 0.8 + d.ph * 2) * 9 * dt
                d.node.alpha = 0.45 + 0.55 * max(0, sin(t * 1.1 + d.ph * 3))
            case .spring, .autumn:
                // the tilt leads the slide, as it does outside
                d.p.x += (wind * 70 + c * 30) * d.z * dt
                d.p.y -= (30 - 13 * abs(c)) * fall * d.z * dt
                d.r += d.spin * dt
                d.node.zRotation = -c * 0.55
                d.node.yScale = 0.25 + 0.7 * abs(sin(t * 0.8 + d.ph))
                d.sprite.zRotation = d.r
            }
            d.node.position = d.p
            let out = d.p.y < 40 || d.p.y > 345
            if d.p.x < -20 { d.p.x = 388 } else if d.p.x > 392 { d.p.x = -16 }
            if out || (season == .summer && drops.count > want) {
                d.node.removeFromParent()
                drops.remove(at: i)
                continue
            }
            drops[i] = d
            i += 1
        }
    }

    // MARK: Life

    override init(size: CGSize) {
        season = settings.season
        super.init(size: size)
        scaleMode = .aspectFill
        backdrop.anchorPoint = .zero
        backdrop.size = SeasonLandscape.size
        backdrop.texture = Paint.texture(SeasonLandscape.image(for: season))
        world.position.y = StageScene.cellar
        addChild(world)
        world.addChild(backdrop)
        under.anchorPoint = .zero
        under.size = CGSize(width: SeasonLandscape.size.width, height: StageScene.cellar + 1)
        under.zPosition = -1
        under.texture = Paint.texture(StageScene.earth(season))
        addChild(under)
        let board = SKSpriteNode(texture: Paint.texture(Globe.shelf(348)), size: CGSize(width: 348, height: 34))
        board.position = CGPoint(x: 186, y: StageScene.shelfTop - 16)
        board.zPosition = 80
        addChild(board)
        for (i, x) in Season.allCases.enumerated() {
            let g = Globe(x)
            g.position = CGPoint(x: StageScene.column(i), y: StageScene.shelfTop + 7 + Globe.r)
            g.zPosition = 90
            globes.append(g)
            addChild(g)
        }
        dressShelf()
        for (i, k) in Kind.allCases.enumerated() {
            let a = Actor(k, x: StageScene.column(i), awake: settings.friendsOn && settings.shows(k))
            a.root.zPosition = 20 + CGFloat(i)
            world.addChild(a.root)
            actors.append(a)
        }
        sky.zPosition = 2
        world.addChild(sky)
        kite.zPosition = 12
        kite.place(kiteGoal)
        world.addChild(kite)
        for _ in 0..<20 { drops.append(drop(anywhere: true)) }
    }
    required init?(coder: NSCoder) { fatalError() }

    /// The centre of each friend's place, shared with the names under them.
    static func column(_ i: Int) -> CGFloat { 12 + 69.6 * (CGFloat(i) + 0.5) }

    private var kiteGoal: CGPoint {
        CGPoint(x: StageScene.kiteX.lowerBound + (CGFloat(settings.wind) + 1) / 2 * (StageScene.kiteX.upperBound - StageScene.kiteX.lowerBound),
                y: StageScene.kiteY.lowerBound + CGFloat(settings.amount) * (StageScene.kiteY.upperBound - StageScene.kiteY.lowerBound))
    }

    private func change(to next: Season) {
        let old = SKSpriteNode(texture: backdrop.texture, size: backdrop.size)
        old.anchorPoint = .zero
        old.zPosition = 1
        world.addChild(old)
        let soil = SKSpriteNode(texture: under.texture, size: under.size)
        soil.anchorPoint = .zero
        soil.zPosition = -0.5
        addChild(soil)
        soil.run(.sequence([.fadeOut(withDuration: 0.6), .removeFromParent()]))
        old.run(.sequence([.fadeOut(withDuration: 0.6), .removeFromParent()]))
        season = next
        backdrop.texture = Paint.texture(SeasonLandscape.image(for: next))
        under.texture = Paint.texture(StageScene.earth(next))
        dressShelf()
        globes.first { $0.season == next }?.shake(0.8)
        for d in drops { d.node.run(.sequence([.fadeOut(withDuration: 0.4), .removeFromParent()])) }
        drops = (0..<Int(14 + settings.amount * 30)).map { _ in drop(anywhere: true) }
        for a in actors where a.awake > 0.5 { a.hopV = .random(in: 60...95) }
    }

    override func update(_ now: TimeInterval) {
        let dt = CGFloat(last == 0 ? 1 / 60 : min(1 / 20, now - last))
        last = now
        t += dt
        if settings.season != season { change(to: settings.season) }
        if let v = view, let w = v.window {
            let p = v.convert(w.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
            pointer = v.bounds.contains(p) ? convert(convertPoint(fromView: p), to: world) : nil
        }
        let low = pointer.map { world.convert($0, to: self) }
        for g in globes { g.step(dt, t: t, chosen: g.season == season, hovered: held == nil && low.map { g.contains(point: $0) } == true) }
        let over = overKite(pointer)
        let flyer = self.flyer, k = min(1, dt * 8)
        let grip = flyer.map { CGPoint(x: $0.x + $0.kind.halfWidth * 0.94, y: StageScene.floor + $0.hop + $0.kind.height * 0.46) } ?? CGPoint(x: 151, y: StageScene.floor)
        kite.hand.x += (grip.x - kite.hand.x) * k
        kite.hand.y += (grip.y - kite.hand.y) * k
        for a in actors { a.grip += ((a === flyer ? 1 : 0) - a.grip) * k }
        kite.lift = dragging ? 1.14 : (over ? 1.08 : 1)
        if dragging || over { (dragging ? NSCursor.closedHand : NSCursor.openHand).set() }
        kite.step(dt, to: kiteGoal, wind: CGFloat(settings.wind), held: dragging, t: t)
        Storm.shared.tick()
        sky.step(dt, on: Storm.on)
        weather(dt)
        for a in actors { act(a, dt) }
    }

    /// Whoever is awake and closest to the middle holds the string.
    private var flyer: Actor? {
        guard settings.friendsOn else { return nil }
        return [2, 3, 1, 4, 0].map { actors[$0] }.first { settings.shows($0.kind) }
    }

    private func act(_ a: Actor, _ dt: CGFloat) {
        let out = settings.friendsOn && settings.shows(a.kind)
        a.awake += ((out ? 1 : 0) - a.awake) * min(1, dt * 5)
        let hovered = !dragging && pointer.map { a.body.contains($0) } == true
        func spring(_ x: inout CGFloat, _ v: inout CGFloat, _ to: CGFloat, _ k: CGFloat, _ c: CGFloat) { v += ((to - x) * k - v * c) * dt; x += v * dt }

        if a.hop > 0 || a.hopV > 0 {
            a.hopV -= 520 * dt
            a.hop += a.hopV * dt
            if a.hop <= 0 { a.hop = 0; a.hopV = 0; a.squash = 0.13; a.squashV = 0 }
        }
        spring(&a.squash, &a.squashV, out ? 0 : 0.09, 240, 15)
        a.wave += ((hovered && out ? 1 : 0) - a.wave) * min(1, dt * 7)

        let watch = dragging ? kite.at : pointer
        var ex: CGFloat = 0, ey: CGFloat = 0
        if out, let p = watch {
            ex = max(-1, min(1, (p.x - a.x) / 90))
            ey = max(-1, min(1, (p.y - StageScene.floor - a.kind.height * 0.6) / 90))
        } else if out {
            ex = sin(t * 0.5 + a.seed) * 0.6
        }
        spring(&a.headYaw, &a.headYawV, ex * 0.5, 60, 13)
        let quick = min(1, dt * 15)
        a.pose.look += (ex - a.pose.look) * quick
        a.pose.lookY += (ey - a.pose.lookY) * quick
        a.pose.headPitch += ((out ? ey * 0.18 : -0.2) - a.pose.headPitch) * min(1, dt * 8)
        a.pose.headYaw = a.headYaw
        a.pose.yaw = ex * 0.12
        a.pose.head = sin(t * 0.8 + a.seed) * 0.04 + (1 - a.awake) * 0.16

        a.blinkIn -= dt
        if a.blinkIn <= 0 { a.blinkT = 0; a.blinkIn = .random(in: 2...5) }
        var lid: CGFloat = 1
        if a.blinkT >= 0 {
            a.blinkT += dt
            lid = max(0.08, abs(1 - 2 * min(1, a.blinkT / 0.16)))
            if a.blinkT > 0.16 { a.blinkT = -1 }
        }
        let want: Pose.Eyes = out ? .open : .sleep
        if a.pose.eyes != want {
            a.lids -= dt / 0.08
            if a.lids < 0.1 { a.pose.eyes = want; a.lids = 0.1 }
        } else { a.lids = min(1, a.lids + dt / 0.14) }
        a.pose.eyeSY = min(lid, a.lids)
        a.pose.mouth = a.wave > 0.4 || a.hop > 1 ? .grin : .smile
        let breath = sin(t * (out ? 2.2 : 1.3) + a.seed) * (out ? 0.013 : 0.026)
        a.pose.sy = 1 - a.squash + breath
        a.pose.sx = 1 + a.squash * 0.7 - breath * 0.5
        a.pose.armF = 0.1 + a.wave * (1.5 + sin(t * 12) * 0.32) + min(1, a.hop / 14) * 0.9
        a.pose.armB = -0.08 - a.grip * 1.5 - min(1, a.hop / 14) * 0.9
        a.pose.lean = sin(t * 0.9 + a.seed) * 0.018
        a.puppet.dusk(sky.strength * (1 - sky.flash) * 0.8)
        a.puppet.pose(a.pose)
        a.dream(t)
        a.root.position.y = StageScene.floor + a.hop
        a.root.alpha = 0.62 + 0.38 * a.awake
    }

    // MARK: Hands

    private func overKite(_ p: CGPoint?) -> Bool {
        guard let p else { return false }
        return hypot(p.x - kite.at.x, p.y - kite.at.y) < 30
    }

    override func mouseDown(with event: NSEvent) {
        let q = event.location(in: self), p = event.location(in: world)
        if let g = globes.first(where: { $0.contains(point: q) }) {
            held = g
            grabbedAt = q
            g.hand = .zero
            pick(g.season)
        } else if overKite(p) {
            dragging = true
            grabOffset = CGVector(dx: kite.at.x - p.x, dy: kite.at.y - p.y)
            SnowSettings.shared.kiteUsed = true
        } else if let a = actors.first(where: { $0.body.contains(p) }) {
            toggle(a.kind)
        } else if p.y > StageScene.floor { puff(at: p) }
    }

    /// Choosing a season gives its globe a good shake, even when it is the one already outside.
    func pick(_ s: Season) {
        globes.first { $0.season == s }?.shake(1)
        if settings.season != s { settings.season = s }
    }

    /// A poke at the sky scatters whatever is falling there.
    private func puff(at p: CGPoint) {
        guard !settings.paused else { return }
        for _ in 0..<7 where drops.count < 160 { var d = drop(anywhere: true); d.p = p; drops.append(d) }
        for i in drops.indices {
            let dx = drops[i].p.x - p.x, dy = drops[i].p.y - p.y, d = hypot(dx, dy)
            guard d < 80 else { continue }
            let a = d < 1 ? CGFloat.random(in: 0...6.28) : atan2(dy, dx), k = 210 * (1 - d / 90) * .random(in: 0.6...1.2)
            drops[i].kick.dx += cos(a) * k; drops[i].kick.dy += sin(a) * k + 30
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if let g = held {
            let q = event.location(in: self)
            g.hand = CGPoint(x: q.x - grabbedAt.x, y: q.y - grabbedAt.y)
            return
        }
        guard dragging else { return }
        let p = event.location(in: world), x = StageScene.kiteX, y = StageScene.kiteY
        let u = (p.x + grabOffset.dx - x.lowerBound) / (x.upperBound - x.lowerBound)
        let v = (p.y + grabOffset.dy - y.lowerBound) / (y.upperBound - y.lowerBound)
        let wind = Double(max(0, min(1, u))) * 2 - 1
        settings.wind = abs(wind) < 0.05 ? 0 : wind      // still air is easy to find
        settings.amount = Double(max(0, min(1, v)))
    }

    override func mouseUp(with event: NSEvent) { dragging = false; letGo() }

    private func letGo() { held?.hand = nil; held = nil }

    func toggle(_ k: Kind) {
        if !settings.friendsOn {
            // everyone was away: only the one you called comes out
            for other in Kind.allCases where other != k && settings.shows(other) { settings.toggle(other) }
            if !settings.shows(k) { settings.toggle(k) }
            settings.friendsOn = true
        } else { settings.toggle(k) }
        if settings.shows(k), let a = actors.first(where: { $0.kind == k }) { a.hopV = 125 }
    }

    func rest() { last = 0; dragging = false; letGo() }

    // MARK: Below ground

    static let shelfTop: CGFloat = 80

    /// The earth under the season, with a little warmth from the shelf.
    private static func earth(_ s: Season) -> CGImage {
        let base = SeasonLandscape.palette(s).base, size = CGSize(width: SeasonLandscape.size.width, height: cellar + 1)
        return Paint.image(size, scale: 1) { ctx in
            ctx.setFillColor(Paint.c(base)); ctx.fill(CGRect(origin: .zero, size: size))
            Paint.soft(ctx, CGRect(x: -40, y: 20, width: size.width + 80, height: 150), Paint.c(SeasonLandscape.palette(s).accent, 0.13))
        }
    }

    /// A little of the weather has blown in onto the shelf.
    private func dressShelf() {
        trims.forEach { $0.run(.sequence([.fadeOut(withDuration: 0.4), .removeFromParent()])) }
        trims = []
        func put(_ n: SKSpriteNode, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) {
            n.position = CGPoint(x: x, y: StageScene.shelfTop + y); n.zPosition = z; n.alpha = 0
            n.run(.fadeIn(withDuration: 0.6)); addChild(n); trims.append(n)
        }
        if season == .winter {
            let snow = Paint.image(CGSize(width: 348, height: 16), scale: 2) { ctx in
                var g = SeededRNG(9); let p = CGMutablePath(); p.move(to: CGPoint(x: 2, y: 5))
                var x: CGFloat = 2
                while x < 346 { let w = min(g.range(16, 40), 346 - x); p.addQuadCurve(to: CGPoint(x: x + w, y: g.range(7, 9)), control: CGPoint(x: x + w / 2, y: g.range(10, 15))); x += w }
                while x > 2 { let w = min(g.range(9, 24), x - 2); p.addQuadCurve(to: CGPoint(x: x - w, y: g.range(4, 5.5)), control: CGPoint(x: x - w / 2, y: g.range(-1, 4))); x -= w }
                p.closeSubpath()
                Paint.fill(ctx, p, Paint.Shade(light: Paint.c(0xffffff), mid: Paint.c(0xe9f0fc), dark: Paint.c(0xb4c4e4), occlusion: 0.05))
            }
            put(SKSpriteNode(texture: Paint.texture(snow), size: CGSize(width: 348, height: 16)), 186, 1, 85)
        } else if season.leafy {
            let art = LeafArt.of(season)
            for x in [20, 33, 80, 118, 153, 220, 254, 291, 326, 348] as [CGFloat] {
                let piece = art.pieces[art.pick()], d = CGFloat.random(in: piece.size) * 0.6
                let holder = SKSpriteNode(texture: piece.faceTex, size: CGSize(width: d, height: d))
                holder.zRotation = .random(in: -3...3)
                holder.yScale = .random(in: 0.5...0.8)
                put(holder, x + .random(in: -4...4), .random(in: -1...2), Bool.random() ? 85 : 95)
            }
        }
    }
}

/// Hosts the scene, and only runs it while the popover is open.
struct StageView: NSViewRepresentable {
    let scene: StageScene
    let running: Bool

    func makeNSView(context: Context) -> SKView {
        let v = SnowView(frame: CGRect(origin: .zero, size: StageScene.full))
        v.ignoresSiblingOrder = true
        v.preferredFramesPerSecond = 60
        v.presentScene(scene)
        v.isPaused = !running
        v.setAccessibilityElement(false)      // the names under the friends are the accessible controls
        return v
    }

    func updateNSView(_ v: SKView, context: Context) {
        guard v.isPaused == running else { return }
        if running { scene.rest() }
        v.isPaused = !running
    }
}
