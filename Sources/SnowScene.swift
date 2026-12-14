import AppKit
import Combine
import SpriteKit

private struct Flake {
    let node: SKSpriteNode
    var x: CGFloat, y: CGFloat
    var vy: CGFloat
    var sway: CGFloat, freq: CGFloat, ph: CGFloat, spin: CGFloat
    var ex: CGFloat = 0, ey: CGFloat = 0
    let layer: Int
    let tumble: Bool
}

private struct Bit {
    let node: SKSpriteNode
    var p: CGPoint
    var v: CGVector
    var life: CGFloat
    let maxLife: CGFloat
    let g: CGFloat
    let lands: Bool
    let drag: CGFloat
}

private final class Snowball {
    let node: SKSpriteNode
    var p: CGPoint
    var v: CGVector
    var age: CGFloat = 0
    weak var by: Critter?
    weak var target: Critter?
    let rally: Int
    let dest: CGPoint?
    let flight: CGFloat
    init(node: SKSpriteNode, p: CGPoint, v: CGVector, by: Critter?, target: Critter?, rally: Int, dest: CGPoint?, flight: CGFloat) {
        self.node = node; self.p = p; self.v = v; self.by = by; self.target = target; self.rally = rally; self.dest = dest; self.flight = flight
    }
}

/// The living desktop: snowfall, drifts on every window, the cast and their snowball fights.
final class SnowScene: SKScene {
    let settings = SnowSettings.shared
    weak var panel: NSWindow?
    var sound: WindSound?

    private var windows: [WinInfo] = []
    private var windowMap: [UInt32: WinInfo] = [:]
    private var piles: [UInt32: Pile] = [:]
    private var floorPile: Pile!
    private var flakes: [Flake] = []
    private var critters: [Kind: Critter] = [:]
    private var balls: [Snowball] = []
    private var bits: [Bit] = []

    private let dotTex = Paint.texture(Art.dot())
    private let bokehTex = Paint.texture(Art.bokeh())
    private var crystalTex: [SKTexture] = []
    private var smallCrystalTex: [SKTexture] = []
    private var ballTex: SKTexture!
    private var splatTex: SKTexture!
    private var zzzFont = "Helvetica-Bold"

    private var lastTime: TimeInterval = 0
    private var t: CGFloat = 0
    private(set) var windNow: CGFloat = 0
    private(set) var cursor = CGPoint.zero
    private var cursorVel = CGVector.zero
    private var pollIn: CGFloat = 0
    private var growIn: CGFloat = 0
    private var fightIn: CGFloat = ProcessInfo.processInfo.environment["HUSHFALL_NOSLEEP"] == nil ? 7 : 4
    private var idleCheckIn: CGFloat = 0
    private var hovered: Critter?
    private var needsCastSync = true
    private var bag = Set<AnyCancellable>()
    private let ownPID = ProcessInfo.processInfo.processIdentifier
    /// Window tops above this are under the menu bar: nothing can sit there.
    var ceiling: CGFloat = .greatestFiniteMagnitude

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        Paint.scale = 2
        for i in 0..<10 { crystalTex.append(Paint.texture(Art.crystal(seed: UInt64(i * 31 + 5), size: 30, glow: true))) }
        for i in 0..<8 { smallCrystalTex.append(Paint.texture(Art.crystal(seed: UInt64(i * 17 + 3), size: 14, glow: false))) }
        Paint.scale = 3
        ballTex = Paint.texture(Art.snowball(9))
        splatTex = Paint.texture(Art.splat(CGSize(width: 26, height: 20)))
        let desc = NSFont.systemFont(ofSize: 12, weight: .heavy).fontDescriptor.withDesign(.rounded)
        if let d = desc, let f = NSFont(descriptor: d, size: 12) { zzzFont = f.fontName }

        floorPile = Pile(id: 0, width: size.width, step: 6, maxH: 46, isFloor: true)
        floorPile.node.position = CGPoint(x: 0, y: -Pile.tuck)
        addChild(floorPile.node)

        for _ in 0..<desiredFlakes() { flakes.append(makeFlake(top: false)) }

        settings.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.needsCastSync = true }
        }.store(in: &bag)
        settings.sweep.sink { [weak self] in self?.sweepAll() }.store(in: &bag)
    }

    override func didChangeSize(_ oldSize: CGSize) {
        floorPile?.resize(size.width)
    }

    // MARK: - World queries (used by the characters)

    func window(_ id: UInt32) -> WinInfo? { windowMap[id] }

    func floorY(at x: CGFloat) -> CGFloat { floorPile.height(at: x) }

    func groundY(onWindow w: WinInfo, at x: CGFloat) -> CGFloat {
        w.frame.maxY + (piles[w.id]?.height(at: x - w.frame.minX) ?? 0)
    }

    func landing(from y0: CGFloat, to y1: CGFloat, x: CGFloat) -> (id: UInt32, y: CGFloat)? {
        for (i, w) in windows.enumerated() {
            guard x >= w.frame.minX, x <= w.frame.maxX else { continue }
            let top = groundY(onWindow: w, at: x)
            if y0 >= top - 0.5 && y1 <= top {
                let probe = CGPoint(x: x, y: top + 1)
                if windows[..<i].contains(where: { $0.frame.contains(probe) }) { continue }
                return (w.id, top)
            }
        }
        let fy = floorY(at: x)
        if y1 <= fy { return (0, fy) }
        return nil
    }

    func windowToJump(from p: CGPoint, reach: CGFloat) -> CGPoint? {
        let options = windows.enumerated().filter { (i, w) in
            let dy = w.frame.maxY - p.y
            guard dy > 30, dy < reach, w.frame.width > 140 else { return false }
            let x = min(max(p.x, w.frame.minX + 30), w.frame.maxX - 30)
            guard abs(x - p.x) < 260 else { return false }
            return !windows[..<i].contains(where: { $0.frame.contains(CGPoint(x: x, y: w.frame.maxY + 4)) })
        }
        guard let pick = options.randomElement()?.element else { return nil }
        let x = min(max(p.x + .random(in: -60...60), pick.frame.minX + 30), pick.frame.maxX - 30)
        return CGPoint(x: x, y: groundY(onWindow: pick, at: x))
    }

    // MARK: - Frame

    override func update(_ currentTime: TimeInterval) {
        let dt = CGFloat(lastTime == 0 ? 1.0 / 60 : min(1.0 / 20, currentTime - lastTime))
        lastTime = currentTime
        t += dt

        // gusty wind
        let gust = sin(t * 0.13) * sin(t * 0.41 + 1.3) * 28 + sin(t * 1.1) * 4
        let windT = CGFloat(settings.wind) * 90 + gust * (0.4 + abs(CGFloat(settings.wind)))
        windNow += (windT - windNow) * min(1, dt * 0.8)
        sound?.gust = Float(min(1, abs(windNow) / 90 * 0.7 + 0.3 + abs(gust) / 60))

        // cursor
        let m = NSEvent.mouseLocation
        let frameOrigin = panel?.frame.origin ?? .zero
        let c = CGPoint(x: m.x - frameOrigin.x, y: m.y - frameOrigin.y)
        let raw = CGVector(dx: (c.x - cursor.x) / dt, dy: (c.y - cursor.y) / dt)
        cursorVel = CGVector(dx: cursorVel.dx * 0.6 + raw.dx * 0.4, dy: cursorVel.dy * 0.6 + raw.dy * 0.4)
        cursor = c

        pollIn -= dt
        if pollIn <= 0 { pollIn = 0.066; pollWindows(0.066) }
        if needsCastSync { needsCastSync = false; syncCast() }

        updateFlakes(dt)
        updateAccumulation(dt)
        updateCritters(dt)
        updateBalls(dt)
        updateBits(dt)
        renderPiles(dt)
    }

    // MARK: - Snowfall

    private func desiredFlakes() -> Int {
        if settings.paused { return 0 }
        let area = size.width * size.height / (1512 * 982)
        return Int(pow(CGFloat(settings.amount), 1.2) * 1700 * area)
    }

    private func makeFlake(top: Bool) -> Flake {
        let r = CGFloat.random(in: 0...1)
        let layer = r < 0.45 ? 0 : (r < 0.87 ? 1 : 2)
        let k = CGFloat(settings.flakeSize)
        let node: SKSpriteNode
        var size: CGFloat
        var tumble = false
        switch layer {
        case 0:
            size = .random(in: 2.0...3.6) * k
            node = SKSpriteNode(texture: dotTex)
            node.alpha = .random(in: 0.4...0.65)
            node.zPosition = 1
        case 1:
            size = .random(in: 3.4...7.0) * k
            let crystal = CGFloat.random(in: 0...1) < 0.35
            node = SKSpriteNode(texture: crystal ? smallCrystalTex.randomElement()! : dotTex)
            if crystal { size *= 1.7 }
            node.alpha = .random(in: 0.75...0.95)
            node.zPosition = 15
        default:
            if CGFloat.random(in: 0...1) < 0.35 {
                size = .random(in: 14...26) * k
                node = SKSpriteNode(texture: bokehTex)
                node.alpha = .random(in: 0.14...0.28)
            } else {
                size = .random(in: 11...20) * k
                node = SKSpriteNode(texture: crystalTex.randomElement()!)
                node.alpha = .random(in: 0.8...0.95)
                tumble = true
            }
            node.zPosition = 200
        }
        node.size = CGSize(width: size, height: size)
        let speedK: [CGFloat] = [0.42, 0.72, 1.15]
        let swayK: [CGFloat] = [5, 11, 22]
        let x = CGFloat.random(in: -80...(self.size.width + 80))
        let y = top ? self.size.height + size + .random(in: 0...40) : .random(in: 0...self.size.height)
        node.position = CGPoint(x: x, y: y)
        node.zRotation = .random(in: 0...(.pi * 2))
        addChild(node)
        return Flake(node: node, x: x, y: y, vy: -CGFloat.random(in: 38...60) * speedK[layer],
                     sway: swayK[layer] * .random(in: 0.6...1.2), freq: .random(in: 0.5...1.3), ph: .random(in: 0...(.pi * 2)),
                     spin: .random(in: -0.6...0.6), layer: layer, tumble: tumble)
    }

    private func updateFlakes(_ dt: CGFloat) {
        let want = desiredFlakes()
        let fall = CGFloat(settings.fallSpeed)
        let breeze = settings.cursorBreeze
        let decay = exp(-1.5 * dt)
        let cvx = cursorVel.dx, cvy = cursorVel.dy
        let cSpeed = min(1400, hypot(cvx, cvy))
        let depthK: [CGFloat] = [0.5, 0.8, 1.25]
        var spawnBudget = 25
        var i = 0
        while i < flakes.count {
            var f = flakes[i]
            let prevY = f.y
            f.ph += dt * f.freq
            f.x += (windNow * depthK[f.layer] + cos(f.ph) * f.sway + f.ex) * dt
            f.y += (f.vy * fall + f.ey) * dt
            f.ex *= decay; f.ey *= decay
            if breeze && cSpeed > 30 {
                let dx = f.x - cursor.x, dy = f.y - cursor.y
                let d2 = dx * dx + dy * dy
                if d2 < 140 * 140 {
                    let d = sqrt(d2) + 1
                    let fo = (1 - d / 140) * (f.layer == 1 ? 1 : 0.6)
                    f.ex += (cvx * 0.5 + dx / d * cSpeed * 0.6) * fo * dt * 5
                    f.ey += (cvy * 0.5 + dy / d * cSpeed * 0.6) * fo * dt * 5
                    f.ex = max(-500, min(500, f.ex)); f.ey = max(-400, min(400, f.ey))
                }
            }
            var recycle = f.y < -30 || f.x < -140 || f.x > size.width + 140 || f.y > size.height + 200
            if f.layer == 1 && f.y < prevY, let land = landing(from: prevY, to: f.y, x: f.x) {
                if settings.accumulate {
                    if land.id == 0 { floorPile.add(at: f.x, 0.25) }
                    else if let w = windowMap[land.id] { piles[w.id]?.add(at: f.x - w.frame.minX, 0.35) }
                }
                recycle = true
            }
            if recycle {
                if flakes.count > want || spawnBudget <= 0 {
                    f.node.removeFromParent()
                    flakes.swapAt(i, flakes.count - 1)
                    flakes.removeLast()
                    continue
                }
                spawnBudget -= 1
                f.node.removeFromParent()
                f = makeFlake(top: true)
            } else {
                f.node.position = CGPoint(x: f.x, y: f.y)
                if f.layer > 0 { f.node.zRotation += f.spin * dt }
                if f.tumble { f.node.xScale = 0.72 + 0.28 * cos(f.ph * 1.3) }
            }
            flakes[i] = f
            i += 1
        }
        var add = min(spawnBudget, want - flakes.count)
        while add > 0 { flakes.append(makeFlake(top: true)); add -= 1 }
    }

    // MARK: - Windows and drifts

    private func pollWindows(_ interval: CGFloat) {
        let list = WindowTracker.visible(screenHeight: size.height, ownPID: ownPID).filter { $0.frame.maxY < ceiling - 6 }
        var newMap: [UInt32: WinInfo] = [:]
        for w in list {
            newMap[w.id] = w
            let pile: Pile
            if let p = piles[w.id] { pile = p }
            else {
                pile = Pile(id: w.id, width: w.frame.width, step: 3, maxH: 24, isFloor: false)
                piles[w.id] = pile
                addChild(pile.node)
            }
            if let old = windowMap[w.id] {
                let d = CGVector(dx: w.frame.minX - old.frame.minX, dy: w.frame.maxY - old.frame.maxY)
                if hypot(d.dx, d.dy) > 1.5 {
                    shed(pile, frame: old.frame, vel: CGVector(dx: d.dx / interval, dy: d.dy / interval))
                }
                if abs(w.frame.width - old.frame.width) > 0.5 { pile.resize(w.frame.width) }
            }
            pile.node.position = CGPoint(x: w.frame.minX, y: w.frame.maxY - Pile.tuck)
        }
        for (id, p) in piles where newMap[id] == nil {
            p.node.removeFromParent()
            piles[id] = nil
        }
        windows = list
        windowMap = newMap
    }

    private func shed(_ pile: Pile, frame: CGRect, vel: CGVector) {
        guard pile.total > 20 else { pile.scale(0.2); return }
        let speed = hypot(vel.dx, vel.dy)
        let keep: CGFloat = speed > 900 ? 0.0 : (speed > 250 ? 0.25 : 0.6)
        var i = 0
        while i < pile.h.count {
            let hh = pile.h[i] * (1 - keep)
            if hh > 1.2 && bits.count < 500 {
                let x = frame.minX + CGFloat(i) * pile.step
                let size = min(10, 2.5 + hh * 0.45)
                spawnBit(tex: ballTex, at: CGPoint(x: x, y: frame.maxY + pile.h[i] * 0.5), size: size,
                         v: CGVector(dx: vel.dx * 0.3 + .random(in: -40...40), dy: max(0, vel.dy * 0.25) + .random(in: 10...90)),
                         life: 4, g: 760, lands: true, alpha: 1)
            }
            i += 4
        }
        pile.scale(keep)
    }

    private func updateAccumulation(_ dt: CGFloat) {
        growIn -= dt
        guard growIn <= 0 else { return }
        let step: CGFloat = 1.0
        growIn = step
        if settings.accumulate && !settings.paused {
            let amt = CGFloat(settings.amount) * CGFloat(settings.buildUp) * 0.32 * step
            for p in piles.values { p.grow(amt) }
            floorPile.grow(amt * 1.3)
        } else if !settings.accumulate {
            for p in piles.values where p.total > 0 { p.scale(0.97) }
            if floorPile.total > 0 { floorPile.scale(0.97) }
        }
    }

    private func renderPiles(_ dt: CGFloat) {
        for p in piles.values where p.dirty {
            p.renderIn -= dt
            if p.renderIn <= 0 { p.renderIn = 0.35; p.render() }
        }
        if floorPile.dirty {
            floorPile.renderIn -= dt
            if floorPile.renderIn <= 0 { floorPile.renderIn = 0.4; floorPile.render() }
        }
    }

    private func sweepAll() {
        for w in windows { if let p = piles[w.id] { shed(p, frame: w.frame, vel: CGVector(dx: .random(in: -120...120), dy: 200)) } }
        floorPile.scale(0)
        for (k, c) in critters where c.onGround && c.surface != 0 { _ = k; c.giggle() }
    }

    // MARK: - Cast

    private func syncCast() {
        let k = CGFloat(settings.friendSize)
        for kind in Kind.allCases {
            let want = settings.friendsOn && settings.shows(kind)
            if want, critters[kind] == nil {
                let c = Critter(rig: Rig.make(kind), z: 40 + CGFloat(Kind.allCases.firstIndex(of: kind)!) * 20)
                c.scaleK = k
                addChild(c.root)
                critters[kind] = c
                c.root.isHidden = true
                run(.sequence([.wait(forDuration: Double.random(in: 0.2...2.5)), .run { [weak self, weak c] in
                    if let s = self, let c = c { s.dropIn(c) }
                }]))
            } else if !want, let c = critters[kind] {
                c.leave()
                critters[kind] = nil
            }
            critters[kind]?.scaleK = k
        }
    }

    func dropIn(_ c: Critter) {
        let wide = windows.filter { $0.frame.width > 200 && $0.frame.maxY < size.height - 30 }
        let x: CGFloat
        if let w = wide.randomElement(), Bool.random() || wide.count > 0 {
            x = .random(in: (w.frame.minX + 40)...(w.frame.maxX - 40))
        } else {
            x = .random(in: 80...max(81, size.width - 80))
        }
        c.dropIn(x: x, top: size.height)
    }

    private func updateCritters(_ dt: CGFloat) {
        let cast = Array(critters.values)
        for c in cast { c.update(dt, self) }

        // idle → sleep, activity → wake
        idleCheckIn -= dt
        if idleCheckIn <= 0 {
            idleCheckIn = 1
            let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            if idle > 75 && ProcessInfo.processInfo.environment["HUSHFALL_NOSLEEP"] == nil { cast.forEach { $0.sleep() } }
            else if idle < 2 { cast.forEach { $0.wake() } }
        }

        // hover: giggles, and the window catches clicks only over a character
        let overWindow = windows.contains { $0.frame.contains(cursor) }
        let h = overWindow ? nil : cast.first { !$0.isGone && $0.hitRect.contains(cursor) }
        if h !== hovered {
            hovered = h
            h?.giggle()
            panel?.ignoresMouseEvents = h == nil
        }
        for c in cast {
            let d = hypot(c.x - cursor.x, c.y - cursor.y)
            c.lookAt = d < 280 && !overWindow ? cursor : nil
        }

        fightIn -= dt
        if fightIn <= 0 {
            fightIn = .random(in: 6...13)
            if settings.fights { startFight(cast) }
        }
    }

    private func startFight(_ cast: [Critter]) {
        let ready = cast.filter { $0.available }
        var pairs: [(Critter, Critter)] = []
        for a in ready {
            for b in ready where a !== b {
                let dx = abs(a.x - b.x), dy = abs(a.y - b.y)
                if dx > 50 && dx < 720 && dy < 330 { pairs.append((a, b)) }
            }
        }
        guard let (a, b) = pairs.randomElement() else { return }
        let limit = Int.random(in: 2...4)
        a.rallyLimit = limit; b.rallyLimit = limit
        a.startThrow(at: b, rally: 1)
    }

    func maybeJoin(against thrower: Critter, except: Critter) {
        guard settings.fights, CGFloat.random(in: 0...1) < 0.3 else { return }
        guard let joiner = critters.values.first(where: { $0 !== thrower && $0 !== except && $0.available && abs($0.x - thrower.x) < 760 && abs($0.y - thrower.y) < 340 }) else { return }
        run(.sequence([.wait(forDuration: 0.5), .run { [weak joiner, weak thrower] in
            guard let j = joiner, let t = thrower, j.available, !t.isGone else { return }
            j.rallyLimit = t.rallyLimit
            j.startThrow(at: t, rally: t.rallyLimit)
        }]))
    }

    // MARK: - Snowballs

    func throwSnowball(from: CGPoint, to: CGPoint, by: Critter, at target: Critter?, rally: Int, toPoint: Bool) {
        let g: CGFloat = 620
        let dist = hypot(to.x - from.x, to.y - from.y)
        let T = max(0.42, min(1.1, dist / 540))
        let v = CGVector(dx: (to.x - from.x) / T, dy: (to.y - from.y) / T + 0.5 * g * T)
        let node = SKSpriteNode(texture: ballTex, size: CGSize(width: 9 * by.scaleK, height: 9 * by.scaleK))
        node.position = from
        node.zPosition = 150
        addChild(node)
        balls.append(Snowball(node: node, p: from, v: v, by: by, target: target, rally: rally, dest: toPoint ? to : nil, flight: T))
    }

    private func updateBalls(_ dt: CGFloat) {
        let g: CGFloat = 620
        var i = 0
        while i < balls.count {
            let b = balls[i]
            let prevY = b.p.y
            b.age += dt
            b.v.dy -= g * dt
            b.p = CGPoint(x: b.p.x + b.v.dx * dt, y: b.p.y + b.v.dy * dt)
            b.node.position = b.p
            b.node.zRotation += 9 * dt
            var done = false
            if let dest = b.dest {
                if b.age >= b.flight {
                    bigSplat(at: dest)
                    b.by?.laugh()
                    done = true
                }
            } else {
                for c in critters.values where !c.isGone && (c !== b.by || b.age > 0.25) {
                    if hypot(c.facePoint.x - b.p.x, c.facePoint.y - b.p.y) < 14 * c.scaleK {
                        c.hit(by: b.by, rally: b.rally, from: CGPoint(x: b.p.x - b.v.dx * 0.05, y: b.p.y), world: self)
                        done = true
                        break
                    }
                }
                if !done, b.v.dy < 0, landing(from: prevY, to: b.p.y, x: b.p.x) != nil {
                    burst(at: b.p, count: 10, speed: 110)
                    b.by?.missed()
                    done = true
                }
                if !done && (b.p.y < -40 || b.p.x < -60 || b.p.x > size.width + 60) { done = true; b.by?.missed() }
            }
            if done {
                b.node.removeFromParent()
                balls.remove(at: i)
            } else {
                i += 1
            }
        }
    }

    // MARK: - Little particles

    private func spawnBit(tex: SKTexture, at p: CGPoint, size: CGFloat, v: CGVector, life: CGFloat, g: CGFloat, lands: Bool, alpha: CGFloat, drag: CGFloat = 0) {
        guard bits.count < 600 else { return }
        let n = SKSpriteNode(texture: tex, size: CGSize(width: size, height: size))
        n.position = p
        n.alpha = alpha
        n.zPosition = 160
        addChild(n)
        bits.append(Bit(node: n, p: p, v: v, life: life, maxLife: life, g: g, lands: lands, drag: drag))
    }

    func burst(at p: CGPoint, count: Int, speed: CGFloat) {
        for _ in 0..<count {
            let a = CGFloat.random(in: 0...(.pi * 2))
            let s = speed * .random(in: 0.3...1)
            let big = CGFloat.random(in: 0...1) < 0.4
            spawnBit(tex: big ? ballTex : dotTex, at: p, size: big ? .random(in: 2.5...4.5) : .random(in: 2...4),
                     v: CGVector(dx: cos(a) * s, dy: sin(a) * s + 60), life: .random(in: 0.5...0.9), g: 520, lands: false, alpha: 1, drag: 1.5)
        }
    }

    func poof(at p: CGPoint, count: Int) {
        for _ in 0..<count {
            let dir: CGFloat = Bool.random() ? 1 : -1
            spawnBit(tex: dotTex, at: CGPoint(x: p.x + dir * .random(in: 2...8), y: p.y + 1), size: .random(in: 3...6),
                     v: CGVector(dx: dir * .random(in: 30...90), dy: .random(in: 15...55)), life: .random(in: 0.4...0.7), g: 120, lands: false, alpha: 0.85, drag: 3)
        }
    }

    func shedFace(of c: Critter) {
        let f = c.facePoint
        for _ in 0..<9 {
            spawnBit(tex: ballTex, at: CGPoint(x: f.x + .random(in: -6...6), y: f.y + .random(in: -4...4)), size: .random(in: 2.5...4.5) * c.scaleK,
                     v: CGVector(dx: .random(in: -110...110), dy: .random(in: 20...120)), life: 1.6, g: 700, lands: true, alpha: 1)
        }
    }

    private func bigSplat(at p: CGPoint) {
        burst(at: p, count: 26, speed: 230)
        let s = SKSpriteNode(texture: splatTex, size: CGSize(width: 34, height: 26))
        s.position = p
        s.zPosition = 170
        s.setScale(0.3)
        s.zRotation = .random(in: -0.4...0.4)
        addChild(s)
        s.run(.sequence([.scale(to: 1, duration: 0.08), .wait(forDuration: 1.1),
                         .group([.moveBy(x: 0, y: -14, duration: 0.6), .fadeOut(withDuration: 0.6)]), .removeFromParent()]))
    }

    func zzz(at p: CGPoint) {
        let l = SKLabelNode(fontNamed: zzzFont)
        l.text = Bool.random() ? "z" : "Z"
        l.fontSize = .random(in: 9...13)
        l.fontColor = NSColor(calibratedRed: 0.88, green: 0.9, blue: 1, alpha: 1)
        l.position = p
        l.zPosition = 170
        l.alpha = 0
        addChild(l)
        let drift = SKAction.moveBy(x: .random(in: 6...16), y: 30, duration: 2.2)
        drift.timingMode = .easeOut
        l.run(.sequence([.group([drift, .sequence([.fadeAlpha(to: 0.9, duration: 0.4), .wait(forDuration: 1.0), .fadeOut(withDuration: 0.8)]),
                                 .scale(to: 1.5, duration: 2.2)]), .removeFromParent()]))
    }

    private func updateBits(_ dt: CGFloat) {
        var i = 0
        while i < bits.count {
            var b = bits[i]
            let prevY = b.p.y
            b.v.dy -= b.g * dt
            if b.drag > 0 { let k = exp(-b.drag * dt); b.v.dx *= k; b.v.dy *= k }
            b.p = CGPoint(x: b.p.x + b.v.dx * dt, y: b.p.y + b.v.dy * dt)
            b.life -= dt
            var done = b.life <= 0 || b.p.y < -20
            if !done && b.lands && b.v.dy < 0, let land = landing(from: prevY, to: b.p.y, x: b.p.x) {
                if land.id == 0 { floorPile.add(at: b.p.x, b.node.size.width * 0.3) }
                else if let w = windowMap[land.id] { piles[w.id]?.add(at: b.p.x - w.frame.minX, b.node.size.width * 0.25) }
                done = true
            }
            if done {
                b.node.removeFromParent()
                bits.swapAt(i, bits.count - 1)
                bits.removeLast()
                continue
            }
            b.node.position = b.p
            if !b.lands { b.node.alpha = min(1, b.life / (b.maxLife * 0.5)) }
            bits[i] = b
            i += 1
        }
    }

    // MARK: - Clicks

    override func mouseDown(with event: NSEvent) {
        let p = event.location(in: self)
        if let c = critters.values.first(where: { !$0.isGone && $0.hitRect.insetBy(dx: -4, dy: -4).contains(p) }) {
            c.hit(by: nil, rally: 0, from: CGPoint(x: p.x + (p.x >= c.x ? 30 : -30), y: p.y), world: self)
        }
    }
}
