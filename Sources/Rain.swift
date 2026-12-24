import SpriteKit

/// Rain, from the cloud to the ground. A drop falls as fast as its size lets it and is seen as the streak it leaves in one
/// frame. Where it hits, it throws up a small crown and a few droplets that fall back under their own weight. On a window it
/// joins the beads already lying there; a bead that grows too heavy runs to the edge and drips. The ground is
/// whatever picture lies behind, so no water is painted over it: it shows only by the rings that spread where drops fall.
final class Rain {
    private struct Drop {
        var p: CGPoint, v: CGVector
        var fall: CGFloat           // the speed at which air holds it up
        var size: CGFloat, near: CGFloat, lane: CGFloat, layer: Int
    }
    private struct Spray { var p: CGPoint, v: CGVector, size: CGFloat, base: CGFloat, from: CGFloat, to: CGFloat, alpha: CGFloat }
    private struct Ring { var p: CGPoint, reach: CGFloat, age: CGFloat, span: CGFloat, alpha: CGFloat, behind: Bool }
    private struct Crown { var p: CGPoint, size: CGFloat, age: CGFloat, behind: Bool }
    private struct Bead { var x: CGFloat, r: CGFloat, v: CGFloat = 0, jolt: CGFloat = 0 }
    private struct Drip { var p: CGPoint, v: CGVector, r: CGFloat, hang: CGFloat, skip: UInt32 }

    /// How deep the ground at the bottom of the screen looks, seen at a low angle.
    static let band: CGFloat = 32
    static let lane: CGFloat = 0.3
    static func ground(_ lane: CGFloat) -> CGFloat { 2 + lane * (band - 4) }
    private static let gravity: CGFloat = 980

    private var drops: [Drop] = [], sprays: [Spray] = [], rings: [Ring] = [], crowns: [Crown] = []
    private var beads: [UInt32: [Bead]] = [:], drips: [Drip] = []
    /// How soaked the ground is, 0 to 1. The wetter it is, the wider and slower its rings.
    private(set) var level: CGFloat = 0
    private var drying: CGFloat = 0, t: CGFloat = 0
    private var wake = CGPoint.zero, steps: [Kind: CGFloat] = [:]

    // MARK: - Pictures

    /// Where the rain's own tiles begin on the shared sheet.
    static let firstTile = 28
    private enum Tile: Int { case streak, blur, droplet, ring, crown, bead
        var at: Float { Float(Rain.firstTile + rawValue) }
    }

    static func art() -> [CGImage] {
        let n: CGFloat = 32, box = CGSize(width: n, height: n)
        func pixels(_ f: (CGFloat, CGFloat) -> (light: CGFloat, dark: CGFloat)) -> CGImage {
            let side = 64
            var px = [UInt8](repeating: 0, count: side * side * 4)
            for y in 0..<side { for x in 0..<side {
                let (l, d) = f((CGFloat(x) + 0.5) / CGFloat(side) * 2 - 1, 1 - (CGFloat(y) + 0.5) / CGFloat(side) * 2)
                let light = max(0, min(1, l)), dark = max(0, min(1, d)) * (1 - light), o = (y * side + x) * 4
                // pale light over a trace of shade, so a drop shows on a bright picture as well as on a dark one
                px[o] = UInt8(255 * (light * 0.9 + dark * 0.10)); px[o + 1] = UInt8(255 * (light * 0.95 + dark * 0.15))
                px[o + 2] = UInt8(255 * (light + dark * 0.22)); px[o + 3] = UInt8(255 * (light + dark))
            } }
            let data = CGDataProvider(data: Data(px) as CFData)!
            return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        }
        func bump(_ x: CGFloat, _ w: CGFloat) -> CGFloat { exp(-x * x / (w * w)) }
        func ease(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat { let k = max(0, min(1, (x - a) / (b - a))); return k * k * (3 - 2 * k) }
        // a streak is an even exposure of a moving drop: soft at both ends, a little stronger where the drop is now
        let streak = pixels { x, y in
            let along = ease(-1, -0.86, y) * (1 - ease(-0.5, 1, y) * 0.94)
            return (bump(x, 0.42) * along, bump(x - 0.5, 0.4) * along * 0.5)
        }
        let blur = pixels { x, y in (bump(x, 0.5) * (1 - ease(0.35, 1, abs(y))) * 0.8, 0) }
        let droplet = pixels { x, y in
            let r = hypot(x, y), body = 1 - ease(0.7, 0.95, r)
            return (body * (0.5 + 0.5 * bump(hypot(x + 0.25, y - 0.3), 0.42) + 0.3 * ease(0.2, 0.9, -y)), body * 0.6)
        }
        // one ripple: its lit side, and the shade it carries inside
        let ring = pixels { x, y in
            let r = hypot(x, y), facing = 0.72 + 0.28 * y / max(0.01, r)
            return (bump(r - 0.87, 0.075) * facing, bump(r - 0.72, 0.1) * 0.6)
        }
        let crown = pixels { x, y in
            // a thin wall of water leaning outwards, torn along its rim
            let h = (y + 1) / 2, wall = 0.42 + 0.42 * h, rim = 0.58 + 0.2 * sin(x * 13) + 0.14 * sin(x * 29 + 1)
            let sheet = bump(abs(x) - wall, 0.13) + (abs(x) < wall ? 0.3 : 0)
            return (sheet * (1 - ease(rim - 0.1, rim + 0.12, h)) * ease(0, 0.12, h), sheet * 0.18 * (1 - ease(rim - 0.1, rim + 0.12, h)))
        }
        // water lying on something bends the picture upside down: bright low down, dark near the top, one small clear light
        let bead = pixels { x, y in
            let h = (y + 1) / 2, r = hypot(x, max(0, h - 0.12) / 0.88), body = (1 - ease(0.88, 0.99, r)) * ease(0, 0.06, h)
            let low = ease(0.75, 0.05, h) * (1 - ease(0.55, 0.95, abs(x)))
            return (body * (0.2 + 0.5 * low) + body * bump(hypot((x + 0.36) * 1.0, (h - 0.7) * 2.1), 0.2) * 0.95, body * (0.16 + 0.5 * ease(0.62, 0.95, r)))
        }
        _ = box
        return [streak, blur, droplet, ring, crown, bead]
    }

    // MARK: - Coming and going

    func start(wet: Bool) { stop(); level = wet ? 0.45 : 0 }

    func stop() {
        drops.removeAll(); sprays.removeAll(); rings.removeAll(); crowns.removeAll(); beads.removeAll(); drips.removeAll()
        level = 0; drying = 0
    }

    /// Everything lying about drains away.
    func dry() { drying = 1.4 }

    // MARK: - Falling

    private func want(_ world: SnowScene) -> Int {
        let s = world.settings
        guard !s.paused else { return 0 }
        return min(2400, Int(pow(world.pour, 1.15) * 1700 * world.size.width * world.size.height / 1_485_000))
    }

    private func makeDrop(_ world: SnowScene, anywhere: Bool) -> Drop {
        let s = world.settings, pick = CGFloat.random(in: 0...1), layer = pick < 0.62 ? 0 : (pick < 0.95 ? 1 : 2)
        let near: CGFloat = layer == 0 ? .random(in: 0.34...0.62) : (layer == 1 ? .random(in: 0.88...1.06) : .random(in: 1.5...2.1))
        // many small drops, few big ones; heavier rain has bigger drops, and big drops fall faster
        let size = min(1.7, 0.55 - log(CGFloat.random(in: 0.04...1)) * (0.16 + 0.2 * world.pour))
        let fall = 1180 * sqrt(size) * near * (0.55 + 0.45 * CGFloat(s.fallSpeed))
        let wind = drift(world, x: 0).dx * near
        let high = world.size.height, lean = wind / fall * high
        var x = CGFloat.random(in: min(0, -lean) - 20...max(world.size.width, world.size.width - lean) + 20)
        // a gust brings its own shower
        if CGFloat.random(in: 0...1) > 0.5 + 0.7 * world.air.gust(at: x) { x = .random(in: min(0, -lean) - 20...max(world.size.width, world.size.width - lean) + 20) }
        return Drop(p: CGPoint(x: x, y: anywhere ? .random(in: 0...high) : high + .random(in: 10...(10 + fall * 0.22))), v: CGVector(dx: wind, dy: -fall),
                    fall: fall, size: size, near: near, lane: .random(in: 0...1), layer: layer)
    }

    private func drift(_ world: SnowScene, x: CGFloat) -> CGVector {
        let w = world.windNow, side: CGFloat = w >= 0 ? 1 : -1
        return CGVector(dx: w * 3.2 + side * world.air.gust(at: x) * (70 + abs(w) * 1.1), dy: 0)
    }

    func step(_ dt: CGFloat, world: SnowScene) {
        t += dt
        let goal = want(world), cast = world.wetCast()
        if drops.isEmpty, goal > 0 { for _ in 0..<goal { drops.append(makeDrop(world, anywhere: true)) } }
        for _ in 0..<min(24, max(0, goal - drops.count)) { drops.append(makeDrop(world, anywhere: false)) }

        let hand = world.cursor, solid = world.settings.cursorBreeze
        var i = 0
        while i < drops.count {
            var d = drops[i]
            let was = d.p, stirred = world.air.flow(at: d.p)
            // small drops give in to the air at once, big ones carry on for a while
            let give = 1 - exp(-4.2 / d.size * (1 + hypot(stirred.dx, stirred.dy) / 160) * dt)
            d.v.dx += (drift(world, x: d.p.x).dx * d.near + stirred.dx * 1.5 - d.v.dx) * give
            d.v.dy += (stirred.dy * 1.2 - d.fall - d.v.dy) * give
            d.p.x += d.v.dx * dt
            d.p.y += d.v.dy * dt
            var gone = false
            if d.layer == 1, d.v.dy < 0 {
                func at(_ y: CGFloat) -> CGPoint { CGPoint(x: d.p.x - d.v.dx * (y - d.p.y) / d.v.dy * -1, y: y) }
                if solid, abs(d.p.x - hand.x) < 9, was.y > hand.y + 2, d.p.y <= hand.y + 2 {
                    splash(at: CGPoint(x: d.p.x, y: hand.y), size: d.size, slant: d.v.dx, base: hand.y - 60, from: hand.x - 5, to: hand.x + 5)
                    gone = true
                } else if let friend = cast.first(where: { abs(d.p.x - $0.x) < $0.half && was.y >= $0.head(d.p.x) && d.p.y <= $0.head(d.p.x) }) {
                    let y = friend.head(d.p.x)
                    splash(at: CGPoint(x: d.p.x, y: y), size: d.size * 0.85, slant: d.v.dx + (d.p.x - friend.x) * 6, base: y - 7, from: -1e4, to: 1e4, crown: false)
                    gone = true
                } else if let land = world.landing(from: was.y, to: d.p.y, x: d.p.x, lane: d.lane) {
                    let p = at(land.y)
                    if land.id == 0 { hitGround(CGPoint(x: p.x, y: land.y), d, world, cast) } else { hitWindow(land.id, x: d.p.x, top: land.y, d, world) }
                    gone = true
                }
            } else if d.layer == 0, d.p.y < world.floorBase + Rain.band * (1.15 - d.near * 0.5) {
                gone = true
                if Int.random(in: 0..<3) == 0, rings.count < 160 {
                    let y = world.floorBase + Rain.ground(.random(in: 0.7...1))
                    ring(at: CGPoint(x: d.p.x, y: y), reach: 2.5 + 3 * level, alpha: 0.35, behind: true)
                }
            }
            if gone || d.p.y < -80 || d.p.y > world.size.height + 700 {
                if drops.count > goal { drops.swapAt(i, drops.count - 1); drops.removeLast(); continue }
                d = makeDrop(world, anywhere: false)
            }
            drops[i] = d
            i += 1
        }
        settle(dt, world)
        runBeads(dt, world)
        wade(world, cast)
        fill(dt, world)
        show(world)
    }

    // MARK: - Landing

    private func splash(at p: CGPoint, size: CGFloat, slant: CGFloat, base: CGFloat, from: CGFloat, to: CGFloat, crown: Bool = true, scale: CGFloat = 1, behind: Bool = false) {
        if crown, crowns.count < 80 { crowns.append(Crown(p: p, size: (3.6 + 3.4 * size) * scale, age: 0, behind: behind)) }
        guard sprays.count < 420 else { return }
        for _ in 0..<Int((1.6 + size * 2.2 + .random(in: 0...1.4))) {
            // most of a splash goes low and wide; now and then one droplet jumps
            let jump: CGFloat = .random(in: 0...1) < 0.1 ? 1.45 : 1, side = CGFloat.random(in: -1...1)
            sprays.append(Spray(p: CGPoint(x: p.x + side * 2 * scale, y: p.y + 1), v: CGVector(dx: (side * (46 + 40 * size) + slant * 0.12) * scale, dy: .random(in: 40...118) * sqrt(size) * jump * scale),
                                size: .random(in: 1.0...2.0) * (0.75 + 0.35 * size) * scale, base: base, from: from, to: to, alpha: .random(in: 0.65...1)))
        }
    }

    private func ring(at p: CGPoint, reach: CGFloat, alpha: CGFloat, behind: Bool, span: CGFloat = 0.62) {
        guard rings.count < 260 else { return }
        rings.append(Ring(p: p, reach: reach, age: 0, span: span * .random(in: 0.85...1.2), alpha: alpha, behind: behind))
    }

    /// Something moved here. Wet ground answers with rings, one after another; dry ground with next to nothing.
    private func stir(_ p: CGPoint, reach: CGFloat, alpha: CGFloat, behind: Bool, count: Int = 2) {
        for i in 0..<count {
            let k = pow(0.72, CGFloat(i))
            rings.append(Ring(p: p, reach: (4 + (reach - 4) * level) * k, age: -0.17 * CGFloat(i), span: 0.4 + 0.9 * level, alpha: alpha * k * (0.35 + 0.65 * level), behind: behind))
        }
    }

    private func hitGround(_ p: CGPoint, _ d: Drop, _ world: SnowScene, _ cast: [WetFriend]) {
        let far = 1 - d.lane * 0.42
        let behind = d.lane > Rain.lane && cast.contains { abs($0.x - p.x) < $0.half + 14 && $0.feet < world.floorBase + Rain.band }
        splash(at: p, size: d.size * 0.9, slant: d.v.dx, base: p.y, from: -1e4, to: 1e4, scale: far, behind: behind)
        // only the bigger drops send out rings you can follow; if every drop did, the ground would never be calm
        if d.size > 0.8, CGFloat.random(in: 0...1) < 0.5, rings.count < 150 { stir(p, reach: (13 + 11 * d.size) * far, alpha: 1, behind: behind) }
        else { ring(at: p, reach: 3.6 * far, alpha: 0.4, behind: behind, span: 0.3) }
        if world.settings.accumulate, drying <= 0 { level += max(0, 0.4 + 0.6 * CGFloat(world.settings.buildUp) - level) * 0.0003 * d.size }
    }

    /// Window tops are flat with round corners, so near its ends the edge is a little lower.
    private func rim(_ x: CGFloat, _ f: CGRect, _ r: CGFloat) -> CGFloat {
        let e = min(x - f.minX, f.maxX - x)
        guard e < r else { return f.maxY }
        let k = r - max(0, e)
        return f.maxY - (r - sqrt(max(0, r * r - k * k)))
    }
    private func corner(_ id: UInt32) -> CGFloat { id == SnowScene.dockID ? 20 : 11 }

    private func hitWindow(_ id: UInt32, x: CGFloat, top: CGFloat, _ d: Drop, _ world: SnowScene) {
        guard let f = world.window(id)?.frame else { return }
        let y = rim(x, f, corner(id))
        splash(at: CGPoint(x: x, y: y), size: d.size, slant: d.v.dx, base: y, from: f.minX, to: f.maxX)
        guard world.settings.accumulate, drying <= 0 else { return }
        soak(id, x - f.minX, r: .random(in: 0.7...1.15) + 0.35 * d.size, width: f.width)
    }

    /// Water joins the bead it touches, or starts one of its own.
    private func soak(_ id: UInt32, _ x: CGFloat, r: CGFloat, width: CGFloat) {
        var row = beads[id] ?? []
        if let i = row.indices.min(by: { abs(row[$0].x - x) < abs(row[$1].x - x) }), abs(row[i].x - x) < row[i].r + r + 1.2 || row.count > Int(width / 4.5) {
            let whole = pow(row[i].r, 3) + r * r * r
            row[i].x += (x - row[i].x) * min(0.5, r * r * r / whole) * (abs(row[i].x - x) < 12 ? 1 : 0)
            row[i].r = pow(whole, 1 / 3)
            row[i].jolt = 1
        } else {
            row.append(Bead(x: x, r: r, jolt: 1))
        }
        beads[id] = row
    }

    private func runBeads(_ dt: CGFloat, _ world: SnowScene) {
        let fade = drying > 0 ? 6 : (world.settings.accumulate ? (world.settings.paused ? 0.05 : 0.012) : 1.2)
        for (id, was) in beads {
            guard let f = world.window(id)?.frame else { beads[id] = nil; continue }
            var row = was, i = 0
            while i < row.count {
                row[i].jolt *= exp(-7 * dt)
                row[i].r -= fade * dt
                // surface tension holds a bead still until it is heavy enough to let go
                if row[i].r > 3.5 {
                    let wind = world.windNow, mid = f.width / 2, dir: CGFloat = abs(wind) > 22 ? (wind > 0 ? 1 : -1) : (row[i].x < mid ? -1 : 1)
                    row[i].v += (dir * min(90, 16 + (row[i].r - 3.5) * 60) - row[i].v) * min(1, 3 * dt)
                } else {
                    row[i].v *= exp(-5 * dt)
                }
                if abs(row[i].v) > 2 {
                    row[i].x += row[i].v * dt
                    // it picks up what lies in its way, and leaves a little of itself behind
                    if let j = row.indices.first(where: { $0 != i && abs(row[$0].x - row[i].x) < row[$0].r * 0.8 + row[i].r }) {
                        row[i].r = pow(pow(row[i].r, 3) + pow(row[j].r, 3), 1 / 3)
                        row[i].jolt = 1
                        row.remove(at: j)
                        if j < i { i -= 1 }
                    } else if CGFloat.random(in: 0...1) < dt * 2.2 {
                        row.append(Bead(x: row[i].x - (row[i].v > 0 ? 1 : -1) * (row[i].r + 2.4), r: 1.1))
                        row[i].r = pow(max(1, pow(row[i].r, 3) - 1.3), 1 / 3)
                    }
                }
                if row[i].x < 1.5 || row[i].x > f.width - 1.5 {
                    let left = row[i].x < f.width / 2
                    drips.append(Drip(p: CGPoint(x: left ? f.minX - 1.5 : f.maxX + 1.5, y: f.maxY - corner(id) * 0.9), v: .zero, r: min(4, row[i].r), hang: .random(in: 0.3...0.55), skip: id))
                    row.remove(at: i)
                    continue
                }
                if row[i].r < 0.5 { row.remove(at: i); continue }
                i += 1
            }
            beads[id] = row
        }
    }

    /// Water that was lying on a window when it was pulled away.
    func toss(_ id: UInt32, frame f: CGRect, vel: CGVector, all: Bool) {
        guard let row = beads[id] else { return }
        var kept: [Bead] = []
        for b in row {
            guard all || CGFloat.random(in: 0...1) < min(0.85, hypot(vel.dx, vel.dy) / 1100) else { kept.append(b); continue }
            for _ in 0..<(b.r > 2.4 ? 3 : 2) where drips.count < 160 {
                drips.append(Drip(p: CGPoint(x: f.minX + b.x + .random(in: -2...2), y: f.maxY + b.r * 0.6), v: CGVector(dx: vel.dx * 0.4 + .random(in: -50...50), dy: max(-80, vel.dy * 0.35) + .random(in: 30...170)),
                                  r: b.r * .random(in: 0.45...0.7), hang: 0, skip: id))
            }
        }
        beads[id] = kept
    }

    func burst(at p: CGPoint, count: Int, floor: CGFloat) {
        for _ in 0..<min(26, count) where drips.count < 180 {
            let a = CGFloat.random(in: -1.25...1.25), s = CGFloat.random(in: 70...250)
            drips.append(Drip(p: p, v: CGVector(dx: sin(a) * s, dy: cos(a) * s), r: .random(in: 0.8...1.9), hang: 0, skip: .max))
        }
        if p.y < floor + Rain.band + 14 { stir(CGPoint(x: p.x, y: max(floor + 4, min(floor + Rain.band - 4, p.y))), reach: 42, alpha: 0.95, behind: false, count: 3) }
    }

    private func settle(_ dt: CGFloat, _ world: SnowScene) {
        var i = 0
        while i < sprays.count {
            sprays[i].v.dy -= Rain.gravity * dt
            sprays[i].p.x += sprays[i].v.dx * dt
            sprays[i].p.y += sprays[i].v.dy * dt
            let s = sprays[i], over = s.p.x > s.from && s.p.x < s.to
            if s.v.dy < 0, s.p.y < (over ? s.base : min(s.base, world.floorBase + Rain.ground(0.5))) || s.v.dy < -620 { sprays.swapAt(i, sprays.count - 1); sprays.removeLast(); continue }
            i += 1
        }
        for i in rings.indices { rings[i].age += dt }
        rings.removeAll { $0.age > $0.span }
        for i in crowns.indices { crowns[i].age += dt }
        crowns.removeAll { $0.age > 0.13 }
        i = 0
        while i < drips.count {
            var d = drips[i]
            if d.hang > 0 {
                d.hang -= dt
                d.p.y -= 5 * dt
            } else {
                let was = d.p.y
                d.v.dy = max(-900, d.v.dy - Rain.gravity * dt)
                d.v.dx += (world.windNow - d.v.dx) * min(1, 0.5 * dt)
                d.p.x += d.v.dx * dt
                d.p.y += d.v.dy * dt
                if d.v.dy < 0, let land = world.landing(from: was, to: d.p.y, x: d.p.x, skip: d.skip, lane: Rain.lane) {
                    let hit = CGPoint(x: d.p.x, y: land.y), hard = min(1.5, d.r / 2.6 * min(1, -d.v.dy / 420))
                    if land.id == 0 {
                        ring(at: hit, reach: 6 + 12 * hard, alpha: 0.85, behind: false, span: 0.75)
                        if hard > 0.3 { splash(at: hit, size: hard, slant: 0, base: hit.y, from: -1e4, to: 1e4) }
                    } else if let f = world.window(land.id)?.frame {
                        if hard > 0.3 { splash(at: hit, size: hard, slant: 0, base: hit.y, from: f.minX, to: f.maxX) }
                        if world.settings.accumulate { soak(land.id, d.p.x - f.minX, r: d.r, width: f.width) }
                    }
                    drips.swapAt(i, drips.count - 1); drips.removeLast(); continue
                }
                if d.p.y < -30 { drips.swapAt(i, drips.count - 1); drips.removeLast(); continue }
            }
            drips[i] = d
            i += 1
        }
    }

    // MARK: - The wet ground

    /// The pointer and the friends leave rings where they move through the water.
    private func wade(_ world: SnowScene, _ cast: [WetFriend]) {
        guard level > 0.02 else { return }        // dry ground does not splash
        let c = world.cursor, y = c.y - world.floorBase
        if world.settings.cursorBreeze, y > 0, y < Rain.band, hypot(c.x - wake.x, c.y - wake.y) > 19 {
            let fast = min(1, abs(c.x - wake.x) / 60)
            stir(c, reach: 20 + 14 * fast, alpha: 0.85, behind: false)
            if fast > 0.3 { splash(at: c, size: 0.6 + fast * 0.6, slant: (c.x - wake.x) * 14, base: c.y - 2, from: -1e4, to: 1e4, crown: false) }
            wake = c
        }
        for f in cast where f.wading {
            guard let last = steps[f.kind], abs(last - f.x) < 120 else { steps[f.kind] = f.x; continue }
            guard abs(last - f.x) > 27 else { continue }
            steps[f.kind] = f.x
            stir(CGPoint(x: f.x, y: f.feet), reach: 24, alpha: 0.6, behind: true)
            splash(at: CGPoint(x: f.x + (f.x > last ? 5 : -5), y: f.feet), size: 0.5, slant: 0, base: f.feet - 1, from: -1e4, to: 1e4, crown: false)
        }
    }

    private func fill(_ dt: CGFloat, _ world: SnowScene) {
        if drying > 0 { drying -= dt; level = max(0, level - dt) }
        else if !world.settings.accumulate { level = max(0, level - dt * 0.08) }
        else if world.settings.paused { level = max(0, level - dt * 0.0012) }
    }

    // MARK: - Showing it

    private func show(_ world: SnowScene) {
        guard let flurry = world.flurry else { return }
        // lightning is behind the rain, so for that moment every drop is lit
        let k = CGFloat(world.settings.flakeSize), lit = 1 + 0.9 * world.flash, dim = 1 + 0.5 * world.stormy
        flurry.begin()
        func put(_ p: CGPoint, _ half: CGSize, _ turn: SIMD2<Float> = SIMD2(1, 0), _ alpha: CGFloat, _ tile: Tile, _ depth: Flurry.Depth) {
            flurry.add(.init(at: SIMD2(Float(p.x), Float(p.y)), half: SIMD2(Float(half.width), Float(half.height)), turn: turn, alpha: Float(alpha), tile: tile.at), depth)
        }
        /// A moving drop, drawn from where it is back along the way it came.
        func trail(_ p: CGPoint, _ v: CGVector, width: CGFloat, length: CGFloat, _ alpha: CGFloat, _ tile: Tile, _ depth: Flurry.Depth) {
            let speed = max(1, hypot(v.dx, v.dy)), ux = v.dx / speed, uy = v.dy / speed
            put(CGPoint(x: p.x - ux * length / 2, y: p.y - uy * length / 2), CGSize(width: width / 2, height: length / 2), SIMD2(Float(-uy), Float(ux)), alpha, tile, depth)
        }
        for d in drops {
            let speed = hypot(d.v.dx, d.v.dy)
            switch d.layer {
            case 0: trail(d.p, d.v, width: 1.5 * d.near * (0.7 + 0.5 * d.size) * k + 0.4, length: speed * 0.031, min(1, (0.26 + 0.46 * d.near * d.size) * lit * dim), .streak, .behind)
            case 1: trail(d.p, d.v, width: (1.3 + 1.05 * d.size) * k, length: speed * 0.031, min(1, (0.40 + 0.34 * d.size) * lit), .streak, d.lane < Rain.lane ? .before : .behind)
            default: trail(d.p, d.v, width: (2.6 + 1.9 * d.size) * d.near * 0.7 * k, length: speed * 0.030, (0.10 + 0.07 * d.size) * lit, .blur, .before)
            }
        }
        for r in rings where r.age > 0 {
            // a ripple slows as it spreads, and flattens out
            let u = r.age / r.span, grown = r.reach * (1 - (1 - u) * (1 - u)) + 0.8
            put(r.p, CGSize(width: grown, height: grown * 0.3), SIMD2(1, 0), r.alpha * pow(1 - u, 1.15) * min(1, u * 9 + 0.4), .ring, r.behind ? .behind : .before)
        }
        for c in crowns {
            let u = c.age / 0.13, w = c.size * (0.55 + 0.6 * u), h = c.size * 0.62 * sin(.pi * min(1, u * 0.75 + 0.2))
            put(CGPoint(x: c.p.x, y: c.p.y + h / 2), CGSize(width: w / 2, height: h / 2), SIMD2(1, 0), 0.75 * (1 - u * u), .crown, c.behind ? .behind : .before)
        }
        for s in sprays {
            let speed = hypot(s.v.dx, s.v.dy)
            trail(s.p, s.v, width: s.size, length: max(s.size, min(7, speed * 0.018)), s.alpha, .droplet, .before)
        }
        for (id, row) in beads {
            guard let f = world.window(id)?.frame else { continue }
            for b in row {
                let x = f.minX + b.x, wobble = 1 + 0.22 * b.jolt * sin(b.jolt * 16), w = b.r * 1.18 / wobble, h = b.r * (0.98 - 0.05 * b.r) * wobble
                put(CGPoint(x: x, y: rim(x, f, corner(id)) + h / 2 - 0.3), CGSize(width: w, height: h / 2), SIMD2(1, 0), min(1, 0.12 + b.r * 0.3), .bead, .behind)
            }
        }
        for d in drips {
            if d.hang > 0 { put(d.p, CGSize(width: d.r * 0.72, height: d.r * (1.15 - 0.4 * d.hang)), SIMD2(1, 0), 0.95, .droplet, .before) }
            else { trail(d.p, d.v, width: d.r * 1.25, length: max(d.r * 1.5, hypot(d.v.dx, d.v.dy) * 0.024), 0.8, .droplet, .before) }
        }
    }

    /// Development aid: how much is going on.
    var census: (drops: Int, sprays: Int, rings: Int, beads: Int, drips: Int) {
        (drops.count, sprays.count, rings.count, beads.values.reduce(0) { $0 + $1.count }, drips.count)
    }
}

/// A friend standing in the rain, as far as the rain is concerned.
struct WetFriend {
    let kind: Kind, x: CGFloat, half: CGFloat, top: CGFloat, feet: CGFloat, wading: Bool
    /// Heads are round.
    func head(_ px: CGFloat) -> CGFloat { let u = min(1, abs(px - x) / half); return top - half * 0.8 * (1 - sqrt(1 - u * u)) }
}
