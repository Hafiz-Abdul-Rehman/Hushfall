import SpriteKit

/// A leaf at rest. It keeps the exact pose it landed in, so the leaf you watched fall is the leaf in the pile.
struct RestingLeaf {
    var x: CGFloat, y: CGFloat      // pile coordinates: y = 0 is the bare surface
    var tilt: CGFloat               // screen-plane angle of the leaf's plane
    var face: CGFloat               // foreshortening, negative when the underside shows
    var spin: CGFloat               // rotation within the leaf's own plane
    var size: CGFloat
    var art: Int
    var lane: CGFloat = 0           // how far back on the ground it lies: 0 = nearest, 1 = farthest
}

/// The leaves lying on one surface. Drawn in narrow strips, so a new leaf only repaints the ground around it.
final class LeafBed {
    let node = SKNode()
    /// The nearest leaves, in front of anyone standing here.
    let front = SKNode()
    private(set) var items: [RestingLeaf] = []
    private let art: LeafArt
    private let isFloor: Bool
    private var width: CGFloat
    private let height: CGFloat
    private var strips: [SKSpriteNode] = [], fronts: [SKSpriteNode] = []
    /// The bottom of the desktop is ground seen at a low angle, this deep.
    static let band: CGFloat = 40
    static let near: CGFloat = 0.2
    private var stale = Set<Int>(), staleFront = Set<Int>()
    static let strip: CGFloat = 128
    private static let below: CGFloat = 8

    init(season: Season, width: CGFloat, maxH: CGFloat, isFloor: Bool) {
        art = LeafArt.of(season)
        self.width = width
        self.isFloor = isFloor
        height = maxH * 1.25 + 34 + (isFloor ? LeafBed.band : 0)
        front.zPosition = 180
        node.addChild(front)
        layout()
        stale = Set(strips.indices)
        staleFront = stale
    }

    private func layout() {
        let n = max(1, Int(ceil(width / LeafBed.strip)))
        func fit(_ row: inout [SKSpriteNode], _ host: SKNode) {
            while row.count > n { row.removeLast().removeFromParent() }
            while row.count < n {
                let s = SKSpriteNode()
                s.anchorPoint = .zero
                s.position = CGPoint(x: CGFloat(row.count) * LeafBed.strip, y: -LeafBed.below)
                s.isHidden = true
                host.addChild(s)
                row.append(s)
            }
        }
        fit(&strips, node)
        fit(&fronts, front)
    }

    private func touch(_ leaf: RestingLeaf) {
        let x = leaf.x, r = leaf.size
        let lo = max(0, Int((x - r) / LeafBed.strip)), hi = min(strips.count - 1, Int((x + r) / LeafBed.strip))
        if lo <= hi { for i in lo...hi { if leaf.lane < LeafBed.near { staleFront.insert(i) } else { stale.insert(i) } } }
    }

    func add(_ leaf: RestingLeaf) {
        // far leaves are painted first; within a row, the newest lies on top
        let row = (leaf.lane * 8).rounded()
        let i = items.firstIndex { ($0.lane * 8).rounded() < row } ?? items.count
        items.insert(leaf, at: i)
        touch(leaf)
    }

    /// When a spot holds all it can, the leaf at the bottom of it gives way.
    func crowded(at x: CGFloat, limit: Int) -> RestingLeaf? {
        let near = items.indices.filter { abs(items[$0].x - x) < 22 }
        guard near.count > limit, let i = near.randomElement() else { return nil }
        let leaf = items.remove(at: i)
        touch(leaf)
        return leaf
    }

    /// Lifts loose leaves off the top, nearest the surface first.
    func take(near x: CGFloat, y: CGFloat? = nil, radius: CGFloat, limit: Int) -> [RestingLeaf] {
        var out: [RestingLeaf] = []
        var i = items.count - 1
        while i >= 0 && out.count < limit {
            if abs(items[i].x - x) < radius, y.map({ abs(items[i].y - $0) < radius }) ?? true {
                let leaf = items.remove(at: i)
                touch(leaf)
                out.append(leaf)
            }
            i -= 1
        }
        return out
    }

    func clear() {
        items.removeAll()
        stale = Set(strips.indices)
        staleFront = stale
    }

    func resize(_ w: CGFloat) {
        let edge = Int(min(w, width) / LeafBed.strip)
        width = w
        items.removeAll { $0.x > w - 4 }
        layout()
        // only the end of the row changes, so a window can be resized without its leaves blinking
        stale.formUnion(strips.indices.filter { $0 >= edge - 1 })
        staleFront.formUnion(strips.indices.filter { $0 >= edge - 1 })
        stale = stale.filter { $0 < strips.count }
        staleFront = staleFront.filter { $0 < strips.count }
    }

    /// A leaf that has just settled stays on screen as itself until the ground has been painted with it.
    func seeOff(_ sprite: SKNode) { waiting.append(sprite) }
    private var waiting: [SKNode] = [], painting = false

    /// Repaints only the strips that changed, away from the main thread. False when it has to be asked again.
    func flush(surface: (CGFloat) -> CGFloat) -> Bool {
        guard !painting else { return false }
        struct Job { let sprite: SKSpriteNode, leaves: [(leaf: RestingLeaf, buried: CGFloat)], x0: CGFloat, w: CGFloat }
        var jobs: [Job] = []
        for i in stale.union(staleFront) {
            // the outermost strips reach past the edge, so a leaf can hang over it
            let spare: CGFloat = isFloor ? 0 : 26, left = CGFloat(i) * LeafBed.strip
            let x0 = i == 0 ? -spare : left, w = (i == strips.count - 1 ? width + spare : left + LeafBed.strip) - x0
            let here = items.filter { $0.x > x0 - $0.size && $0.x < x0 + w + $0.size }
            for isFront in [false, true] where (isFront ? staleFront : stale).contains(i) {
                let sprite = isFront ? fronts[i] : strips[i], mine = here.filter { ($0.lane < LeafBed.near) == isFront }
                guard !mine.isEmpty, w > 1 else { sprite.isHidden = true; continue }
                jobs.append(Job(sprite: sprite, leaves: mine.map { ($0, surface($0.x) - ($0.y - seat($0.lane))) }, x0: x0, w: w))
            }
        }
        stale.removeAll()
        staleFront.removeAll()
        let done = waiting
        waiting = []
        guard !jobs.isEmpty else { done.forEach { $0.removeFromParent() }; return true }
        painting = true
        let art = art, floor = isFloor, height = height
        Pile.brush.async { [weak self] in
            let textures = jobs.map { job in
                Paint.texture(Paint.image(CGSize(width: job.w, height: height), scale: 2) { ctx in
                    ctx.translateBy(x: -job.x0, y: LeafBed.below)
                    LeafBed.paint(job.leaves, art: art, floor: floor, in: ctx)
                })
            }
            SKTexture.preload(textures) {
                DispatchQueue.main.async {
                    for (job, texture) in zip(jobs, textures) {
                        job.sprite.texture = texture
                        job.sprite.position.x = job.x0
                        job.sprite.size = CGSize(width: job.w, height: height)
                        job.sprite.isHidden = false
                    }
                    done.forEach { $0.removeFromParent() }
                    self?.painting = false
                }
            }
        }
        return true
    }

    private static func paint(_ leaves: [(leaf: RestingLeaf, buried: CGFloat)], art: LeafArt, floor: Bool, in ctx: CGContext) {
        let soft = art.shadeAlpha
        for (leaf, buried) in leaves {
            let piece = art.pieces[leaf.art]
            func stamp(_ image: CGImage, dx: CGFloat, dy: CGFloat, alpha: CGFloat, grow: CGFloat = 1) {
                ctx.saveGState()
                ctx.setAlpha(alpha)
                ctx.translateBy(x: leaf.x + dx, y: leaf.y + dy)
                ctx.rotate(by: leaf.tilt)
                ctx.scaleBy(x: grow, y: leaf.face * grow)
                ctx.rotate(by: leaf.spin)
                ctx.draw(image, in: CGRect(x: -leaf.size / 2, y: -leaf.size / 2, width: leaf.size, height: leaf.size))
                ctx.restoreGState()
            }
            // a wide faint shadow and a tight dark one: that is what seats a leaf on whatever picture is behind it
            if floor { stamp(piece.shade, dx: 2.2, dy: -3, alpha: soft * 0.5, grow: 1.22) }
            stamp(piece.shade, dx: 1, dy: -1.5, alpha: soft * 1.15)
            stamp(leaf.face < 0 ? piece.back : piece.face, dx: 0, dy: 0, alpha: 1)
            // leaves low in a heap, and some on their own, get less light
            let dark = LeafBed.gloom(leaf, buried: buried)
            if dark > 0.04 { stamp(piece.night, dx: 0, dy: 0, alpha: dark) }
        }
    }

    static func gloom(_ leaf: RestingLeaf, buried: CGFloat) -> CGFloat {
        let grey = abs(leaf.spin * 7).truncatingRemainder(dividingBy: 1)
        return min(0.5, max(0, buried) * 0.045 + grey * 0.2)
    }

    /// Where a leaf of this lane rests above the bare surface.
    func seat(_ lane: CGFloat) -> CGFloat { isFloor ? 5 + lane * LeafBed.band : 1.5 + lane * 2.5 }
}

/// Leaves and petals in the air. Each is a thin plate: it slips sideways along its own tilt, stalls, swings back
/// and is carried by moving air, instead of following a drawn path.
final class LeafLayer: SKNode {
    private final class Leaf {
        let holder = SKNode()             // the leaf's plane as we see it
        let sprite: SKSpriteNode          // the leaf turning within that plane
        let art: Int
        let size: CGFloat
        let depth: CGFloat                // 1 = near the glass
        let blurred: Bool
        var p = CGPoint.zero, v = CGVector.zero
        var tilt: CGFloat, tiltV: CGFloat = 0
        var roll: CGFloat, rollV: CGFloat = 0
        var spin: CGFloat, spinV: CGFloat
        let terminal: CGFloat             // falling speed when flat to the air
        let slip: CGFloat                 // how freely it slides edge-on
        let swing: CGFloat                // how far it rocks, in radians
        let tumble: CGFloat               // 0 = flutters, otherwise it turns right over
        let rollRest: CGFloat
        let phase: CGFloat = .random(in: 0...6.28)
        var showsBack = false
        // touching down
        var surface: UInt32?
        var localX: CGFloat = 0, settleT: CGFloat = 0, hop: CGFloat = 0, hopV: CGFloat = 0
        var restTilt: CGFloat = 0, restRoll: CGFloat = 0
        var shade: SKSpriteNode?
        var ignore: UInt32 = .max, ignoreT: CGFloat = 0
        var flicked: CGFloat = 0
        var staying = false               // handed to the ground, which removes it once it is painted
        /// Small leaves are far away, so they come to rest farther back.
        var lane: CGFloat

        init(art: Int, piece: LeafArt.Piece, size: CGFloat, depth: CGFloat, blur: SKTexture?, petal: Bool) {
            self.art = art
            self.size = size
            self.depth = depth
            blurred = blur != nil
            lane = max(0, min(1, (1 - depth) / 0.42 + .random(in: -0.12...0.12)))
            sprite = SKSpriteNode(texture: blur ?? piece.faceTex, size: CGSize(width: size, height: size))
            sprite.color = NSColor(srgbRed: 0.17, green: 0.07, blue: 0.05, alpha: 1)
            tilt = .random(in: -0.7...0.7)
            roll = .random(in: 0.5...2.6)
            spin = .random(in: -3.14...3.14)
            spinV = .random(in: 0.12...0.5) * (Bool.random() ? 1 : -1)
            let heavy = petal ? 0.72 : 0.75 + size / 90
            terminal = .random(in: 40...58) * heavy * (0.55 + 0.45 * depth)
            slip = .random(in: 0.1...0.2)
            swing = petal ? .random(in: 0.5...0.95) : .random(in: 0.38...0.85)
            tumble = CGFloat.random(in: 0...1) < (petal ? 0.4 : 0.22) ? .random(in: 1.3...2.6) * (Bool.random() ? 1 : -1) : 0
            rollRest = .random(in: 0.75...1.15) * (Bool.random() ? 1 : -1) + (Bool.random() ? 0 : .pi)
            holder.addChild(sprite)
            holder.zPosition = depth
        }
    }

    private var leaves: [Leaf] = []
    private var season = Season.autumn
    private var art = LeafArt.autumn
    private var t: CGFloat = 0
    private var filled = false
    private var lastPointer: CGPoint?
    private var pointer = CGPoint.zero, pointerV = CGVector.zero
    private var rustleIn: CGFloat = 1
    private var kickIn: CGFloat = 0
    private var broom: CGFloat = 0, broomDir: CGFloat = 1
    private static let gravity: CGFloat = 165
    private static let most = 320

    var airborne: Int { leaves.count }
    private var tick = 0, slot: Int?
    private static let slots = 12

    func start(_ s: Season) {
        season = s
        art = LeafArt.of(s)
        leaves.removeAll()
        removeAllChildren()
        filled = false
        lastPointer = nil
        broom = 0
        alpha = 0
        run(.fadeIn(withDuration: 0.9))
    }

    // MARK: - Making leaves

    @discardableResult
    private func spawn(at p: CGPoint, art i: Int? = nil, size: CGFloat? = nil, depth: CGFloat? = nil, blur: Bool = false, scale: CGFloat = 1) -> Leaf {
        let i = i ?? art.pick(), piece = art.pieces[i]
        let far = pow(CGFloat.random(in: 0...1), 0.8) * 0.48 + 0.52
        let z: CGFloat = depth ?? (blur ? 1 : far)
        let s: CGFloat = size ?? (.random(in: piece.size) * z * scale * (blur ? 2.7 : 1))
        let leaf = Leaf(art: i, piece: piece, size: s, depth: z, blur: blur ? art.blurred.randomElement() : nil, petal: season == .spring)
        leaf.p = p
        leaf.v = CGVector(dx: 0, dy: -leaf.terminal)
        leaf.sprite.alpha = blur ? 0.5 : 0.72 + 0.28 * z
        if blur { leaf.holder.zPosition = 3 }
        addChild(leaf.holder)
        leaves.append(leaf)
        pose(leaf)
        return leaf
    }

    /// Sends a resting leaf back into the air, starting from the pose it was lying in.
    private func lift(_ r: RestingLeaf, origin: CGPoint, leaving id: UInt32 = .max, v: CGVector) {
        guard leaves.count < LeafLayer.most else { return }
        let leaf = spawn(at: CGPoint(x: origin.x + r.x, y: origin.y + r.y + 1), art: r.art, size: r.size, depth: 1)
        leaf.lane = r.lane
        leaf.tilt = r.tilt
        leaf.roll = asin(max(-1, min(1, r.face)))
        leaf.spin = r.spin
        leaf.v = v
        leaf.tiltV = .random(in: -3...3)
        leaf.rollV = .random(in: -4...4)
        leaf.spinV = .random(in: -2.4...2.4)
        leaf.ignore = id
        leaf.ignoreT = 2
        pose(leaf)
    }

    // MARK: - Frame

    func step(_ dt: CGFloat, world: SnowScene) {
        t += dt
        // settled leaves join the ground one stretch at a time, so no frame has much to paint
        tick += 1
        slot = tick % 5 == 0 ? tick / 5 % LeafLayer.slots : nil
        let s = world.settings, size = world.size, wind = world.windNow
        let scale = CGFloat(s.flakeSize)
        let count = (season == .spring ? 300 : 215) * CGFloat(s.amount) * size.width * size.height / 1_500_000
        let target = s.paused ? 0 : min(300, Int(count))

        // pointer: the air it stirs is the scene's business; here it brushes leaves it actually touches
        let mouse = world.cursor
        let last = lastPointer ?? mouse
        lastPointer = mouse
        pointer = mouse
        pointerV = .zero
        if s.cursorBreeze {
            let vx = (mouse.x - last.x) / dt, vy = (mouse.y - last.y) / dt, sp = hypot(vx, vy), k = min(1, 900 / max(1, sp))
            pointerV = CGVector(dx: vx * k, dy: vy * k)
            kickIn -= dt
            if sp > 110, kickIn <= 0, let hit = world.leavesUnder(mouse) {
                kickIn = 0.04
                kick(hit.pile, origin: hit.origin, x: mouse.x - hit.origin.x, radius: 22, limit: 3, y: hit.pile.isFloor ? mouse.y - hit.origin.y : nil) { _ in
                    CGVector(dx: max(-420, min(420, vx * 0.38)) + .random(in: -60...60), dy: .random(in: 70...190) + min(120, abs(vy) * 0.2))
                }
            }
        }
        broom = max(0, broom - dt * 0.7)

        if !filled && target > 0 {
            // already mid-fall when the season begins, never a curtain dropping from the top
            filled = true
            for _ in 0..<target { spawn(at: CGPoint(x: .random(in: 0...size.width), y: .random(in: 40...max(41, size.height))), scale: scale) }
        } else if leaves.count < target {
            // trees let go in flurries, when the wind reaches them
            let upwind: CGFloat = wind >= 0 ? -1 : 1
            let missing = CGFloat(target - leaves.count)
            var chance = min(14, missing * 0.55) * dt
            while chance > 0 {
                if CGFloat.random(in: 0...1) < chance {
                    let x = CGFloat.random(in: 0...size.width) + upwind * abs(wind) * 2.2
                    if CGFloat.random(in: 0...1) < 0.3 + 1.4 * world.air.gust(at: x) {
                        spawn(at: CGPoint(x: x, y: size.height + 30), blur: CGFloat.random(in: 0...1) < 0.035, scale: scale)
                    }
                }
                chance -= 1
            }
        }

        // resting leaves stir when a gust passes over them
        rustleIn -= dt
        if rustleIn <= 0 {
            rustleIn = .random(in: 0.5...1.3)
            if !s.paused, let spot = world.randomLeafSpot() {
                let g = world.air.gust(at: spot.origin.x + spot.x)
                if g > 0.42 {
                    let dir: CGFloat = wind >= 0 ? 1 : -1
                    kick(spot.pile, origin: spot.origin, x: spot.x, radius: 26, limit: Int.random(in: 1...3)) { _ in
                        CGVector(dx: dir * (.random(in: 50...130) + abs(wind)), dy: .random(in: 34...88))
                    }
                }
            }
        }

        let steps = dt > 1 / 45 ? 2 : 1
        var i = 0
        while i < leaves.count {
            let leaf = leaves[i]
            var gone = false
            for _ in 0..<steps where !gone {
                gone = leaf.surface == nil ? fly(leaf, dt / CGFloat(steps), wind, world) : settle(leaf, dt / CGFloat(steps), world)
            }
            if gone {
                if !leaf.staying { leaf.holder.removeFromParent() }
                leaves.swapAt(i, leaves.count - 1)
                leaves.removeLast()
                continue
            }
            pose(leaf)
            i += 1
        }
    }

    private func fly(_ l: Leaf, _ dt: CGFloat, _ wind: CGFloat, _ world: SnowScene) -> Bool {
        var flow = world.air.breeze(at: l.p, wind: wind, gust: world.air.gust(at: l.p.x))
        let stirred = world.air.flow(at: l.p)
        flow.dx += stirred.dx; flow.dy += stirred.dy
        if broom > 0 {
            let push = min(1, broom)
            flow.dx += broomDir * 620 * push
            flow.dy += 70 * push * (0.6 + 0.4 * sin(l.p.x * 0.02 + t * 5))
        }
        // a direct hit from the pointer bats it away, turning
        l.flicked -= dt
        if l.flicked <= 0, l.depth > 0.6 {
            let sp = hypot(pointerV.dx, pointerV.dy), dx = l.p.x - pointer.x, dy = l.p.y - pointer.y, reach = l.size * 0.5 + 9
            if sp > 130, dx * dx + dy * dy < reach * reach {
                l.flicked = 0.25
                l.v.dx += pointerV.dx * 0.4 + dx * 4
                l.v.dy += pointerV.dy * 0.4 + dy * 4 + 30
                let side: CGFloat = pointerV.dx * dy - pointerV.dy * dx > 0 ? -1 : 1
                l.spinV += side * min(9, sp / 90)
                l.rollV += side * min(8, sp / 110)
                l.tiltV += side * min(4, sp / 220)
            }
        }
        let rate = CGFloat(world.settings.fallSpeed)
        let fall = l.terminal * rate
        let weight = LeafLayer.gravity * rate
        let c = cos(l.tilt), s = sin(l.tilt)
        // velocity through the air, split along the leaf's edge and across its face
        let rx = l.v.dx - flow.dx * (0.6 + 0.4 * l.depth), ry = l.v.dy - flow.dy
        var along = rx * c + ry * s
        var across = -rx * s + ry * c
        along -= weight * s * dt
        across -= weight * c * dt
        let drag = weight / (fall * fall)
        across /= 1 + drag * abs(across) * dt
        along /= 1 + drag * l.slip * abs(along) * dt
        l.v.dx = along * c - across * s + flow.dx * (0.6 + 0.4 * l.depth)
        l.v.dy = along * s + across * c + flow.dy

        // air presses hardest near the leading edge, so a slipping leaf noses up, stalls and slides back
        let lead = max(-3, min(3, along * -across / (fall * fall)))
        var spinUp = 3.1 * lead - 0.9 * l.tiltV
        spinUp += 1.5 * l.tiltV * (1 - (l.tilt / l.swing) * (l.tilt / l.swing))
        spinUp += 0.8 * sin(t * 1.3 + l.phase) - 1.1 * l.tilt
        if abs(l.tilt) > 1.2 { spinUp -= 16 * (l.tilt - (l.tilt > 0 ? 1.2 : -1.2)) }
        l.tiltV = max(-5, min(5, l.tiltV + spinUp * dt))
        l.tilt += l.tiltV * dt

        let busy = min(2.6, hypot(along, across) / fall)
        if l.tumble != 0 {
            l.rollV += (l.tumble * busy - l.rollV) * min(1, dt * 1.6)
        } else {
            l.rollV += (-3.2 * (l.roll - l.rollRest) - 1.1 * l.rollV + 1.7 * sin(t * 0.9 + l.phase * 2) * busy) * dt
        }
        l.roll += l.rollV * dt
        l.spinV += ((l.spinV < 0 ? -0.3 : 0.3) - l.spinV) * min(1, dt * 0.7)
        l.spin += (l.spinV + l.tiltV * 0.16) * dt

        let oldY = l.p.y
        l.p.x += l.v.dx * dt
        l.p.y += l.v.dy * dt
        if l.p.x < -60 { l.p.x = world.size.width + 50 } else if l.p.x > world.size.width + 60 { l.p.x = -50 }
        l.ignoreT -= dt
        if l.ignoreT <= 0 { l.ignore = .max }
        if l.p.y < -70 { return true }
        if !l.blurred, l.depth > 0.6, l.p.y < oldY, let friend = world.headUnder(l.p, from: oldY) {
            // now and then one lands on somebody's head
            friend.wear(RestingLeaf(x: 0, y: 0, tilt: .random(in: -0.35...0.35), face: visible(l.roll), spin: l.spin, size: l.size, art: l.art),
                        texture: visible(l.roll) < 0 ? art.pieces[l.art].backTex : art.pieces[l.art].faceTex)
            return true
        }
        if !l.blurred, l.p.y < oldY, let land = world.landing(from: oldY, to: l.p.y, x: l.p.x, skip: l.ignore, lane: l.lane) {
            l.surface = land.id
            l.localX = l.p.x - world.leafOrigin(land.id).x
            l.settleT = 0
            l.hop = 0
            l.hopV = min(15, -l.v.dy * 0.2)
            l.restTilt = .random(in: -0.3...0.3)
            // lie down on whichever side is closer
            let turns = floor(l.roll / .pi), side = l.roll - turns * .pi
            // on the ground it lies flat and we see it at a low angle; on a ledge it leans every way
            let lie: CGFloat = land.id == 0 ? .random(in: 0.42...0.78) : .random(in: 0.45...0.95)
            l.restRoll = turns * .pi + (side < .pi / 2 ? lie : .pi - lie)
        }
        return false
    }

    /// Touchdown: a small skip, a slide that friction eats, and a rock or two until it lies still.
    private func settle(_ l: Leaf, _ dt: CGFloat, _ world: SnowScene) -> Bool {
        guard let id = l.surface, let pile = world.leafPile(id) else {
            l.surface = nil
            l.shade?.removeFromParent(); l.shade = nil
            return false
        }
        let origin = world.leafOrigin(id)
        l.settleT += dt
        l.localX += l.v.dx * dt
        l.v.dx *= exp((l.hop > 0.5 ? -1.6 : -5.5) * dt)
        l.hopV -= LeafLayer.gravity * 1.4 * dt
        l.hop = max(0, l.hop + l.hopV * dt)
        // near a ledge there is nothing to hold it: it tips over the side
        if id != 0, l.localX < 9 || l.localX > pile.width - 9 {
            l.v = CGVector(dx: (l.localX < 9 ? -1 : 1) * .random(in: 26...46), dy: -6)
            l.p.x = origin.x + l.localX
            l.ignore = id
            l.ignoreT = 0.8
            l.surface = nil
            l.shade?.removeFromParent(); l.shade = nil
            return false
        }
        // slide toward the lower side of a drift
        let slope = (pile.height(at: l.localX + 7) - pile.height(at: l.localX - 7)) / 14
        l.v.dx -= slope * 90 * dt
        l.tiltV += (-(l.tilt - l.restTilt - atan(slope)) * 46 - l.tiltV * 8) * dt
        l.tilt += l.tiltV * dt
        l.rollV += (-(l.roll - l.restRoll) * 34 - l.rollV * 9) * dt
        l.roll += l.rollV * dt
        l.spin += l.spinV * 0.4 * exp(-5 * l.settleT) * dt
        l.p = CGPoint(x: origin.x + l.localX, y: origin.y + pile.height(at: l.localX) + pile.seat(l.lane) + l.hop)

        if l.shade == nil {
            let shade = SKSpriteNode(texture: art.pieces[l.art].shadeTex, size: l.sprite.size)
            shade.alpha = 0
            shade.zPosition = -0.01
            l.holder.addChild(shade)
            l.shade = shade
        }
        l.shade?.alpha = min(1, l.settleT / 0.5) * art.shadeAlpha
        guard l.settleT > 1.1 else { return false }
        guard !world.settings.accumulate || Int(l.localX / LeafBed.strip) % LeafLayer.slots == slot else { return false }
        guard world.settings.accumulate else {
            // nothing gathers: rest a moment, then fade
            let a = max(0, 1 - (l.settleT - 2.4) / 1.2)
            l.holder.alpha = min(1, a)
            return a <= 0
        }
        rest(l, on: pile, world)
        return true
    }

    private func rest(_ l: Leaf, on pile: Pile, _ world: SnowScene) {
        pile.receive(RestingLeaf(x: l.localX, y: pile.height(at: l.localX) + pile.seat(l.lane), tilt: l.tilt, face: visible(l.roll),
                                 spin: l.spin, size: l.size, art: l.art, lane: l.lane), build: CGFloat(world.settings.buildUp))
        l.staying = true
        pile.bed?.seeOff(l.holder)
        // where wind keeps the ground clear, an older leaf moves on
        if let old = pile.giveWay(at: l.localX, build: CGFloat(world.settings.buildUp)) {
            lift(old, origin: world.leafOrigin(pile.id), leaving: pile.id == 0 ? .max : pile.id,
                 v: CGVector(dx: (world.windNow >= 0 ? 1 : -1) * .random(in: 60...150), dy: .random(in: 40...95)))
        }
    }

    private func visible(_ roll: CGFloat) -> CGFloat {
        let f = sin(roll)
        return f < 0 ? min(-0.13, f) : max(0.13, f)
    }

    private func pose(_ l: Leaf) {
        let f = visible(l.roll)
        l.holder.position = l.p
        l.holder.zRotation = l.tilt
        l.holder.yScale = f
        l.sprite.zRotation = l.spin
        if let shade = l.shade {
            shade.zRotation = l.spin
            shade.position = CGPoint(x: 0.9, y: -1.3 / f)
        }
        guard !l.blurred else { return }
        if (f < 0) != l.showsBack {
            l.showsBack = f < 0
            l.sprite.texture = l.showsBack ? art.pieces[l.art].backTex : art.pieces[l.art].faceTex
        }
        // turning away from the light darkens it; lying down returns it to its painted colour
        let turn = 0.34 * (1 - abs(f)) + 0.2 * max(0, sin(l.tilt) * f)
        l.sprite.colorBlendFactor = (season == .spring ? 0.4 : 1) * turn * (l.surface == nil ? 1 : max(0, 1 - l.settleT))
    }

    // MARK: - Things that disturb the leaves

    private func kick(_ pile: Pile, origin: CGPoint, x: CGFloat, radius: CGFloat, limit: Int, y: CGFloat? = nil, leaving: Bool = false, _ v: (RestingLeaf) -> CGVector) {
        for leaf in pile.loosen(at: x, y: y, radius: radius, limit: limit) { lift(leaf, origin: origin, leaving: leaving ? pile.id : .max, v: v(leaf)) }
    }

    /// A leaf shaken off somebody's head.
    func toss(_ leaf: RestingLeaf, at p: CGPoint, v: CGVector) {
        guard season.leafy, parent != nil else { return }
        lift(leaf, origin: p, v: v)
    }

    /// Friends landing, hopping and doing tricks throw up the leaves they are standing in.
    func burst(at p: CGPoint, count: Int, world: SnowScene?) {
        var left = min(14, count)
        if let world, let hit = world.leavesUnder(p) {
            let before = leaves.count
            kick(hit.pile, origin: hit.origin, x: p.x - hit.origin.x, radius: 24, limit: left) { leaf in
                let side = (leaf.x - (p.x - hit.origin.x)) / 24
                return CGVector(dx: side * 90 + .random(in: -36...36), dy: .random(in: 60...150))
            }
            left -= leaves.count - before
        }
        guard count >= 5, leaves.count < LeafLayer.most else { return }
        for _ in 0..<max(0, left) {
            let a = CGFloat.random(in: -1.1...1.1), speed = CGFloat.random(in: 80...190)
            let leaf = spawn(at: CGPoint(x: p.x + .random(in: -12...12), y: p.y + .random(in: 2...10)), depth: .random(in: 0.7...0.95))
            leaf.v = CGVector(dx: sin(a) * speed, dy: cos(a) * speed)
            leaf.tiltV = .random(in: -3...3)
        }
    }

    /// The leaves lying around a point fly outward, or up into a swirl.
    func scatter(at p: CGPoint, world: SnowScene, limit: Int, radius: CGFloat, speed: CGFloat) {
        guard let hit = world.leavesUnder(p, reach: radius * 0.6) else { return }
        let x = p.x - hit.origin.x
        kick(hit.pile, origin: hit.origin, x: x, radius: radius, limit: limit) { leaf in
            CGVector(dx: (leaf.x - x) / radius * speed + .random(in: -30...30), dy: speed * .random(in: 0.35...0.95))
        }
    }

    /// A window slid out from under its leaves, or closed: they are left hanging and fall for real.
    func release(_ pile: Pile, frame: CGRect, vel: CGVector, share: CGFloat) {
        guard let bed = pile.bed, !bed.items.isEmpty else { return }
        let n = min(70, Int(ceil(CGFloat(bed.items.count) * share)))
        let origin = CGPoint(x: frame.minX, y: frame.maxY)
        for _ in 0..<n {
            guard let x = bed.items.randomElement()?.x else { break }
            // what a window shakes off falls past it, not straight back on
            kick(pile, origin: origin, x: x, radius: 2, limit: 1, leaving: pile.id != 0) { _ in
                CGVector(dx: max(-260, min(260, vel.dx * 0.25)) + .random(in: -40...40), dy: max(-60, min(150, vel.dy * 0.25)) + .random(in: 8...74))
            }
        }
    }

    /// "Clear": one strong gust carries the leaves off to the side.
    func sweep(_ surfaces: [(pile: Pile, frame: CGRect)], wind: CGFloat) {
        broom = 1.9
        broomDir = wind >= 0 ? 1 : -1
        for s in surfaces { release(s.pile, frame: s.frame, vel: CGVector(dx: broomDir * 500, dy: 260), share: 1) }
    }
}
