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
    var deposit: CGFloat = 0
    var spin: CGFloat = 0
    var crumble: CGFloat = -1
    var skip: UInt32 = .max
}

/// A snowball you roll through the snow with the cursor. It scoops up snow and grows as it goes.
private final class RollBall {
    let node = SKNode()
    let body: SKSpriteNode
    let shade: SKSpriteNode
    var surface: UInt32
    var lx: CGFloat
    var area: CGFloat
    var vx: CGFloat = 0
    var airborne = false
    var p = CGPoint.zero
    var vy: CGFloat = 0
    var untouched: CGFloat = 0
    var spin: CGFloat = 0
    var held = false
    var flightT: CGFloat = 0
    var r: CGFloat { sqrt(area / .pi) }
    init(body: SKTexture, shade: SKTexture, surface: UInt32, lx: CGFloat, r: CGFloat) {
        self.body = SKSpriteNode(texture: body)
        self.shade = SKSpriteNode(texture: shade)
        self.surface = surface
        self.lx = lx
        self.area = .pi * r * r
        node.addChild(self.body)
        node.addChild(self.shade)
        node.zPosition = 30
    }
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
    /// A second, see-through layer in front of every window: falling clumps and thrown snowballs live there.
    weak var fx: SKScene?
    private var front: SKNode { fx ?? self }
    /// The Dock shelf, when it is showing (snow piles on it like on a window).
    var dock: DockInfo?
    static let dockID: UInt32 = 1
    /// The layer above the Dock: the Dock's own snow is drawn there so it can drape over the edge.
    weak var dockHost: SKNode?
    /// Clear ice that slowly forms over the desktop icons.
    let ice = IceLayer()
    private var hoverBall: RollBall?
    private var overDock = false
    private var magnifyCheckIn: CGFloat = 0
    private var dockMagnifies = false
    private var heldBall: RollBall?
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
    private var fluffTex: [SKTexture] = []
    private var clumpTex: [SKTexture] = []
    private var rollBodyTex: SKTexture!
    private var rollShadeTex: SKTexture!
    private var rolls: [RollBall] = []
    private var rollCool: CGFloat = 0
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
    /// The floor drift sits on top of the Dock area, so it and the friends stay visible.
    var floorBase: CGFloat = 0 { didSet { floorPile?.node.position = CGPoint(x: 0, y: floorBase - Pile.tuck) } }
    private var shakes: [UInt32: (sign: CGFloat, flips: CGFloat)] = [:]

    static let fakeCursor = ProcessInfo.processInfo.environment["HUSHFALL_FAKECURSOR"] != nil

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        Paint.scale = 2
        for i in 0..<10 { crystalTex.append(Paint.texture(Art.crystal(seed: UInt64(i * 31 + 5), size: 30, glow: true))) }
        for i in 0..<8 { smallCrystalTex.append(Paint.texture(Art.crystal(seed: UInt64(i * 17 + 3), size: 14, glow: false))) }
        for i in 0..<8 { fluffTex.append(Paint.texture(Art.fluff(seed: UInt64(i * 13 + 1)))) }
        for i in 0..<6 { clumpTex.append(Paint.texture(Art.clump(seed: UInt64(i * 7 + 2)))) }
        rollBodyTex = Paint.texture(Art.rollBody())
        rollShadeTex = Paint.texture(Art.rollShade())
        Paint.scale = 3
        ballTex = Paint.texture(Art.snowball(9))
        splatTex = Paint.texture(Art.splat(CGSize(width: 26, height: 20)))
        let desc = NSFont.systemFont(ofSize: 12, weight: .heavy).fontDescriptor.withDesign(.rounded)
        if let d = desc, let f = NSFont(descriptor: d, size: 12) { zzzFont = f.fontName }

        ice.zPosition = 25
        addChild(ice)
        floorPile = Pile(id: 0, width: size.width, step: 4, maxH: 32, isFloor: true)
        floorPile.node.position = CGPoint(x: 0, y: floorBase - Pile.tuck)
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

    func floorY(at x: CGFloat) -> CGFloat { floorBase + floorPile.height(at: x) }

    func groundY(onWindow w: WinInfo, at x: CGFloat) -> CGFloat {
        w.frame.maxY + (piles[w.id]?.height(at: x - w.frame.minX) ?? 0)
    }

    func landing(from y0: CGFloat, to y1: CGFloat, x: CGFloat, skip: UInt32 = .max) -> (id: UInt32, y: CGFloat)? {
        for (i, w) in windows.enumerated() {
            guard w.id != skip, x >= w.frame.minX, x <= w.frame.maxX else { continue }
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
        var c = CGPoint(x: m.x - frameOrigin.x, y: m.y - frameOrigin.y)
        if SnowScene.fakeCursor, t > 20 {
            // development aid: sweep a pretend cursor through the bottom drift
            let u = (t - 20).truncatingRemainder(dividingBy: 16)
            c = CGPoint(x: 300 + u * 90, y: floorBase + 6)
        }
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
        updateRolls(dt)
        updateDockTouch(dt)
        ice.update(dt, cursor: cursor, enabled: settings.frost && !settings.paused)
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
        let layer = r < 0.42 ? 0 : (r < 0.93 ? 1 : 2)
        let k = CGFloat(settings.flakeSize)
        let node: SKSpriteNode
        var size: CGFloat
        var tumble = false
        switch layer {
        case 0:   // far away: tiny, dim, slow
            size = .random(in: 2.2...3.6) * k
            node = SKSpriteNode(texture: dotTex)
            node.alpha = .random(in: 0.3...0.55)
            node.zPosition = 1
        case 1:   // the main snowfall: soft fluffy clumps, a rare tiny crystal
            let crystal = CGFloat.random(in: 0...1) < 0.08
            size = crystal ? .random(in: 7...10) * k : .random(in: 4.5...8.5) * k
            node = SKSpriteNode(texture: crystal ? smallCrystalTex.randomElement()! : fluffTex.randomElement()!)
            node.alpha = .random(in: 0.72...0.95)
            node.zPosition = 15
        default:  // very close to the eye: big, out of focus, drifting past
            if CGFloat.random(in: 0...1) < 0.85 {
                size = .random(in: 14...28) * k
                node = SKSpriteNode(texture: bokehTex)
                node.alpha = .random(in: 0.12...0.3)
            } else {
                size = .random(in: 11...17) * k
                node = SKSpriteNode(texture: crystalTex.randomElement()!)
                node.alpha = .random(in: 0.55...0.75)
                tumble = true
            }
            node.zPosition = 200
        }
        node.size = CGSize(width: size, height: size)
        let speedK: [CGFloat] = [0.38, 0.62, 1.0]
        let swayK: [CGFloat] = [6, 13, 24]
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
            f.x += (windNow * depthK[f.layer] + (cos(f.ph) * 0.75 + sin(f.ph * 0.37 + f.spin * 9) * 0.45) * f.sway + f.ex) * dt
            f.y += (f.vy * fall * (1 + sin(f.ph * 0.8) * 0.12) + f.ey) * dt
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
                    if land.id == 0 { floorPile.add(at: f.x, 1.6, spread: 16) }
                    else if let w = windowMap[land.id] { piles[w.id]?.add(at: f.x - w.frame.minX, 1.6, spread: 12) }
                    // the flake rests on the snow for a moment before melting into it
                    if let tex = f.node.texture, bits.count < 450 {
                        spawnBit(tex: tex, at: CGPoint(x: f.x, y: land.y + f.node.size.height * 0.2), size: f.node.size.width,
                                 v: .zero, life: .random(in: 1.0...1.8), g: 0, lands: false, alpha: f.node.alpha)
                    }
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
        var list = WindowTracker.visible(screenHeight: size.height, ownPID: ownPID).filter { $0.frame.maxY < ceiling - 6 }
        if let d = dock { list.insert(WinInfo(id: SnowScene.dockID, frame: d.bar), at: 0) }
        var newMap: [UInt32: WinInfo] = [:]
        for w in list {
            newMap[w.id] = w
            let pile: Pile
            if let p = piles[w.id] { pile = p }
            else {
                let isDock = w.id == SnowScene.dockID
                pile = Pile(id: w.id, width: w.frame.width, step: 3, maxH: isDock ? 13 : 22, isFloor: false)
                piles[w.id] = pile
                if isDock, let host = dockHost {
                    pile.inset = 20
                    pile.lip = true
                    host.addChild(pile.node)
                } else {
                    addChild(pile.node)
                }
            }
            if let old = windowMap[w.id] {
                let d = CGVector(dx: w.frame.minX - old.frame.minX, dy: w.frame.maxY - old.frame.maxY)
                var sh = shakes[w.id] ?? (0, 0)
                sh.flips = max(0, sh.flips - interval * 2.5)
                if hypot(d.dx, d.dy) > 1.5 {
                    // a back-and-forth wiggle is a shake: everything comes off
                    let sign: CGFloat = abs(d.dx) >= abs(d.dy) ? (d.dx > 0 ? 1 : -1) : (d.dy > 0 ? 2 : -2)
                    if sh.sign != 0 && sign == -sh.sign { sh.flips += 1 }
                    sh.sign = sign
                    shed(pile, frame: old.frame, vel: CGVector(dx: d.dx / interval, dy: d.dy / interval), shaking: sh.flips >= 1.5)
                }
                shakes[w.id] = sh
                if abs(w.frame.width - old.frame.width) > 0.5 { pile.resize(w.frame.width) }
            }
            pile.node.position = CGPoint(x: w.frame.minX, y: w.frame.maxY - Pile.tuck)
        }
        for (id, p) in piles where newMap[id] == nil {
            p.node.removeFromParent()
            piles[id] = nil
            shakes[id] = nil
        }
        windows = list
        windowMap = newMap
    }

    /// Moving a window knocks its snow loose: soft lumps slide off, crumble apart in the air,
    /// trail a little powder, and settle on whatever is below.
    private func shed(_ pile: Pile, frame: CGRect, vel: CGVector, shaking: Bool = false) {
        guard pile.total > 12 else { pile.scale(0.3); return }
        for b in rolls where !b.airborne && b.surface == pile.id { launch(b, vel: vel) }
        let speed = hypot(vel.dx, vel.dy)
        let keep: CGFloat = shaking || speed > 700 ? 0 : (speed > 160 ? 0.3 : 0.62)
        var i = 0
        while i < pile.h.count {
            let n = min(Int.random(in: 2...6), pile.h.count - i)
            var hh: CGFloat = 0
            for j in i..<(i + n) { hh += pile.h[j] * (1 - keep) }
            hh /= CGFloat(n)
            if hh > 0.6 {
                let x = frame.minX + (CGFloat(i) + CGFloat(n) / 2) * pile.step + .random(in: -2...2)
                let mass = hh * pile.step * CGFloat(n)
                let size = min(16, 4 + sqrt(mass) * 1.1) * CGFloat.random(in: 0.85...1.15)
                // snow spills over the edges: pieces near an end slide off that side
                let side = (x - frame.midX) / max(1, frame.width / 2)
                let push = CGVector(dx: vel.dx * 0.45 + side * 90 + .random(in: -30...30), dy: max(-160, vel.dy * 0.35) + .random(in: 20...110))
                spawnBit(tex: clumpTex.randomElement()!, at: CGPoint(x: x, y: frame.maxY + pile.h[i] * 0.6), size: size, v: push,
                         life: 8, g: 640, lands: true, alpha: 1, drag: 0.7, deposit: mass * 0.9, spin: .random(in: -3...3),
                         crumble: size > 7 ? .random(in: 0.12...0.45) : -1, inFront: true, skip: pile.id)
                for _ in 0..<Int.random(in: 1...3) { powder(at: CGPoint(x: x + .random(in: -5...5), y: frame.maxY + pile.h[i]), drift: push.dx * 0.5, inFront: true) }
            }
            i += n
        }
        pile.scale(keep)
    }

    /// Fine powder that hangs in the air for a moment.
    private func powder(at p: CGPoint, drift: CGFloat, inFront: Bool = false) {
        spawnBit(tex: fluffTex.randomElement() ?? dotTex, at: p, size: .random(in: 2.5...5),
                 v: CGVector(dx: drift + .random(in: -25...25), dy: .random(in: -10...45)),
                 life: .random(in: 0.7...1.4), g: 40, lands: false, alpha: .random(in: 0.5...0.85), drag: 2.2, inFront: inFront)
    }

    private func updateAccumulation(_ dt: CGFloat) {
        growIn -= dt
        guard growIn <= 0 else { return }
        let step: CGFloat = 1.0
        growIn = step
        if settings.accumulate && !settings.paused {
            // tuned so a cushion is clearly visible within half a minute at default settings
            let amt = CGFloat(settings.amount) * (0.2 + CGFloat(settings.buildUp) * 1.2) * 0.55 * step
            for p in piles.values { p.grow(amt) }
            floorPile.grow(amt * 1.15)
        } else if !settings.accumulate {
            for p in piles.values where p.total > 0 { p.scale(0.97) }
            if floorPile.total > 0 { floorPile.scale(0.97) }
        } else {
            for p in piles.values where p.dirty { p.relax(passes: 1) }
            if floorPile.dirty { floorPile.relax(passes: 1) }
        }
    }

    private func renderPiles(_ dt: CGFloat) {
        for p in piles.values where p.dirty {
            p.renderIn -= dt
            if p.renderIn <= 0 { p.renderIn = rolls.isEmpty ? 0.3 : 0.1; p.relax(passes: 1, blur: false); p.render() }
        }
        if floorPile.dirty {
            floorPile.renderIn -= dt
            if floorPile.renderIn <= 0 { floorPile.renderIn = rolls.isEmpty ? 0.35 : 0.1; floorPile.relax(passes: 1, blur: false); floorPile.render() }
        }
    }

    private func sweepAll() {
        for w in windows { if let p = piles[w.id] { shed(p, frame: w.frame, vel: CGVector(dx: .random(in: -120...120), dy: 200)) } }
        let floor = floorPile!
        floor.node.run(.sequence([.fadeOut(withDuration: 0.5), .run { floor.scale(0); floor.render() }, .fadeIn(withDuration: 0)]))
        for (k, c) in critters where c.onGround && c.surface != 0 { _ = k; c.giggle() }
        for b in rolls { b.untouched = 999 }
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
        // friends keep a little personal space instead of clipping through each other
        for (i, a) in cast.enumerated() {
            for b in cast[(i + 1)...] where a.onGround && b.onGround && a.surface == b.surface && !a.isGone && !b.isGone {
                let gap = (a.rig.halfWidth * a.scaleK + b.rig.halfWidth * b.scaleK) * 0.92
                let dx = b.x - a.x
                if abs(dx) < gap {
                    let push = (gap - abs(dx)) * min(1, dt * 6) * 0.5 * (dx >= 0 ? 1 : -1)
                    a.nudge -= push
                    b.nudge += push
                }
            }
        }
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
        let overWindow = windows.contains { $0.frame.contains(cursor) && $0.id != SnowScene.dockID }
        let h = overWindow ? nil : cast.first { !$0.isGone && $0.hitRect.contains(cursor) }
        hoverBall = overWindow ? nil : rolls.first { !$0.airborne && hypot($0.p.x - cursor.x, $0.p.y - cursor.y) < $0.r + 5 }
        if h !== hovered {
            hovered = h
            h?.giggle()
        }
        let catches = h != nil || hoverBall != nil || heldBall != nil
        if panel?.ignoresMouseEvents == catches { panel?.ignoresMouseEvents = !catches }
        let rolling = rolls.first { abs($0.vx) > 40 || $0.airborne }
        for c in cast {
            let d = hypot(c.x - cursor.x, c.y - cursor.y)
            if let b = rolling, hypot(c.x - b.p.x, c.y - b.p.y) < 360 { c.lookAt = b.p; c.notice(b.p, size: b.r) }
            else { c.lookAt = d < 280 && !overWindow ? cursor : nil }
        }

        fightIn -= dt
        if fightIn <= 0 {
            fightIn = .random(in: 18...40)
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

    func nearestFriend(to c: Critter) -> Critter? {
        critters.values.filter { $0 !== c && !$0.isGone && $0.onGround && $0.surface == c.surface }
            .min { abs($0.x - c.x) < abs($1.x - c.x) }
    }

    /// The Dock's span along the bottom, when it is showing: friends hop onto it rather than walk behind it.
    var dockSpan: ClosedRange<CGFloat>? {
        guard let d = dock else { return nil }
        return (d.bar.minX - 6)...(d.bar.maxX + 6)
    }

    /// A spot on top of the Dock to leap to.
    func dockSpot(near x: CGFloat) -> CGPoint? {
        guard let d = dock, let w = windowMap[SnowScene.dockID] else { return nil }
        let tx = min(max(x, d.bar.minX + 30), d.bar.maxX - 30)
        return CGPoint(x: tx, y: groundY(onWindow: w, at: tx))
    }

    func surfaceBounds(_ id: UInt32) -> ClosedRange<CGFloat> {
        if id == 0 { return 30...max(31, size.width - 30) }
        guard let w = windowMap[id] else { return 30...max(31, size.width - 30) }
        return (w.frame.minX + 16)...max(w.frame.minX + 17, w.frame.maxX - 16)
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

    private func spawnBit(tex: SKTexture, at p: CGPoint, size: CGFloat, v: CGVector, life: CGFloat, g: CGFloat, lands: Bool, alpha: CGFloat, drag: CGFloat = 0,
                          deposit: CGFloat = 0, spin: CGFloat = 0, crumble: CGFloat = -1, inFront: Bool = false, skip: UInt32 = .max) {
        guard bits.count < 600 else { return }
        let n = SKSpriteNode(texture: tex, size: CGSize(width: size, height: size))
        n.position = p
        n.alpha = alpha
        n.zPosition = 160
        (inFront ? front : self).addChild(n)
        bits.append(Bit(node: n, p: p, v: v, life: life, maxLife: life, g: g, lands: lands, drag: drag, deposit: deposit, spin: spin, crumble: crumble, skip: skip))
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
            if b.crumble > 0 {
                b.crumble -= dt
                if b.crumble <= 0 && bits.count < 560 {
                    // break into a few smaller lumps and a puff of powder
                    let s = b.node.size.width
                    let parts = Int.random(in: 2...3)
                    for _ in 0..<parts {
                        let cs = s * .random(in: 0.5...0.68)
                        spawnBit(tex: clumpTex.randomElement()!, at: CGPoint(x: b.p.x + .random(in: -s / 3...s / 3), y: b.p.y + .random(in: -2...2)), size: cs,
                                 v: CGVector(dx: b.v.dx + .random(in: -45...45), dy: b.v.dy + .random(in: -10...40)),
                                 life: 7, g: b.g, lands: true, alpha: 1, drag: b.drag, deposit: b.deposit / CGFloat(parts),
                                 spin: .random(in: -4...4), crumble: cs > 8 ? .random(in: 0.2...0.5) : -1,
                                 inFront: b.node.parent !== self, skip: b.skip)
                    }
                    for _ in 0..<3 { powder(at: b.p, drift: b.v.dx * 0.4, inFront: b.node.parent !== self) }
                    b.node.removeFromParent()
                    bits.swapAt(i, bits.count - 1)
                    bits.removeLast()
                    continue
                }
            }
            var done = b.life <= 0 || b.p.y < -20
            if !done && b.lands && b.v.dy < 0, let land = landing(from: prevY, to: b.p.y, x: b.p.x, skip: b.skip) {
                let amount = b.deposit > 0 ? b.deposit : b.node.size.width * 0.6
                let spread = max(5, b.node.size.width * 1.1)
                if land.id == 0 { floorPile.add(at: b.p.x, amount * 0.8, spread: spread * 1.4) }
                else if let w = windowMap[land.id] { piles[w.id]?.add(at: b.p.x - w.frame.minX, amount, spread: spread) }
                if b.node.size.width > 5 { for _ in 0..<2 { powder(at: CGPoint(x: b.p.x, y: land.y + 1), drift: b.v.dx * 0.2, inFront: b.node.parent !== self) } }
                done = true
            }
            if done {
                b.node.removeFromParent()
                bits.swapAt(i, bits.count - 1)
                bits.removeLast()
                continue
            }
            b.node.position = b.p
            if b.spin != 0 { b.node.zRotation += b.spin * dt }
            if !b.lands { b.node.alpha = min(1, b.life / (b.maxLife * 0.5)) }
            bits[i] = b
            i += 1
        }
    }

    // MARK: - The Dock

    /// With magnification on, the icons swell up through the snow: so it puffs off the moment the cursor arrives,
    /// and settles back slowly after.
    private func updateDockTouch(_ dt: CGFloat) {
        magnifyCheckIn -= dt
        if magnifyCheckIn <= 0 {
            magnifyCheckIn = 3
            dockMagnifies = UserDefaults(suiteName: "com.apple.dock")?.bool(forKey: "magnification") ?? false
        }
        guard let d = dock, let w = windowMap[SnowScene.dockID], let p = piles[SnowScene.dockID] else { overDock = false; return }
        let now = d.bar.insetBy(dx: -4, dy: -4).contains(cursor)
        if now && !overDock && dockMagnifies {
            shed(p, frame: w.frame, vel: CGVector(dx: cursorVel.dx * 0.3, dy: 260), shaking: true)
            // friends on top get bounced off too
            for c in critters.values where c.onGround && c.surface == SnowScene.dockID { c.bump() }
        }
        if now && dockMagnifies { p.scale(max(0, 1 - dt * 6)) }
        overDock = now
    }

    // MARK: - Rolling snowballs

    private func pile(of id: UInt32) -> Pile? { id == 0 ? floorPile : piles[id] }

    /// Scene height of the snow surface on a given surface at local x.
    private func snowTop(_ id: UInt32, _ lx: CGFloat) -> CGFloat? {
        if id == 0 { return floorBase + floorPile.height(at: lx) }
        guard let w = windowMap[id] else { return nil }
        return w.frame.maxY + (piles[id]?.height(at: lx) ?? 0)
    }

    private func surfaceOrigin(_ id: UInt32) -> CGFloat { id == 0 ? 0 : (windowMap[id]?.frame.minX ?? 0) }

    /// Which snow (if any) the cursor is brushing through right now.
    private func snowUnderCursor() -> (id: UInt32, lx: CGFloat, depth: CGFloat)? {
        if windows.contains(where: { $0.frame.contains(cursor) }) { return nil }
        for (i, w) in windows.enumerated() where cursor.x > w.frame.minX && cursor.x < w.frame.maxX {
            guard let p = piles[w.id] else { continue }
            let lx = cursor.x - w.frame.minX
            let hh = p.height(at: lx)
            let top = w.frame.maxY + hh
            if cursor.y >= w.frame.maxY - 2 && cursor.y <= top + 4 {
                if windows[..<i].contains(where: { $0.frame.contains(CGPoint(x: cursor.x, y: w.frame.maxY + 1)) }) { continue }
                return (w.id, lx, hh)
            }
        }
        let fh = floorPile.height(at: cursor.x)
        if cursor.y >= floorBase - 2 && cursor.y <= floorBase + fh + 4 { return (0, cursor.x, fh) }
        return nil
    }

    private func launch(_ b: RollBall, vel: CGVector) {
        guard !b.airborne else { return }
        b.airborne = true
        b.flightT = 0
        if b.node.parent === self { b.node.removeFromParent(); b.node.zPosition = 60; front.addChild(b.node) }
        b.vx = b.vx + vel.dx * 0.4
        b.vy = max(0, vel.dy * 0.3) + 60
    }

    private func updateRolls(_ dt: CGFloat) {
        rollCool -= dt
        let cvx = max(-900, min(900, cursorVel.dx))
        // brushing the cursor through snow starts a little snowball
        if settings.accumulate, rollCool <= 0, abs(cvx) > 70, rolls.count < 6, let hit = snowUnderCursor(), hit.depth > 2.5 {
            let near = rolls.contains { !$0.airborne && $0.surface == hit.id && abs(($0.lx + surfaceOrigin(hit.id)) - cursor.x) < $0.r + 40 }
            if !near {
                let dir: CGFloat = cvx > 0 ? 1 : -1
                let b = RollBall(body: rollBodyTex, shade: rollShadeTex, surface: hit.id, lx: hit.lx + dir * 6, r: 4)
                b.vx = cvx * 0.5
                if let pl = pile(of: hit.id) { b.area += pl.take(at: b.lx, radius: 6, depth: 3) * 0.8 }
                addChild(b.node)
                rolls.append(b)
                rollCool = 0.5
            }
        }
        var i = 0
        while i < rolls.count {
            let b = rolls[i]
            var r = b.r
            var remove = false
            if b.held {
                b.p = cursor
                b.spin += cursorVel.dx / max(3, r) * dt * 0.5
                b.node.position = b.p
                b.body.zRotation = b.spin
                i += 1
                continue
            }
            if b.airborne {
                b.flightT += dt
                // a thrown snowball can hit a friend
                if b.flightT > 0.05, let c = critters.values.first(where: { !$0.isGone && hypot($0.x - b.p.x, $0.y + $0.rig.height * 0.5 * $0.scaleK - b.p.y) < r + $0.rig.halfWidth * $0.scaleK }) {
                    c.hit(by: nil, rally: 0, from: CGPoint(x: b.p.x - b.vx * 0.05, y: b.p.y), world: self)
                    burst(at: b.p, count: Int(10 + r), speed: 180)
                    remove = true
                }
                let prevY = b.p.y
                b.vy -= 900 * dt
                b.p.x += b.vx * dt
                b.p.y += b.vy * dt
                b.spin += b.vx / max(3, r) * dt
                if b.vy < 0, let land = landing(from: prevY - r, to: b.p.y - r, x: b.p.x) {
                    if b.vy < -620 && r > 7 {
                        // a hard landing breaks it apart
                        burst(at: CGPoint(x: b.p.x, y: land.y + r * 0.5), count: Int(8 + r), speed: 150)
                        pile(of: land.id)?.add(at: b.p.x - surfaceOrigin(land.id), b.area * 0.7, spread: r * 1.3)
                        for _ in 0..<Int(r / 2) { powder(at: CGPoint(x: b.p.x + .random(in: -r...r), y: land.y + 2), drift: b.vx * 0.3) }
                        remove = true
                    } else {
                        b.airborne = false
                        b.surface = land.id
                        b.lx = b.p.x - surfaceOrigin(land.id)
                        b.vx *= 0.6
                        poof(at: CGPoint(x: b.p.x, y: land.y), count: 3)
                        if b.node.parent !== self { b.node.removeFromParent(); b.node.zPosition = 30; addChild(b.node) }
                    }
                }
                if !remove && b.vy < 0 && b.p.y < -60 || b.p.x < -80 || b.p.x > size.width + 80 { remove = true }
            } else {
                guard snowTop(b.surface, b.lx) != nil else { launch(b, vel: .zero); i += 1; continue }
                let origin = surfaceOrigin(b.surface)
                var cx = origin + b.lx
                // the cursor pushes the ball from whichever side it touches
                let cy = (snowTop(b.surface, b.lx) ?? 0) + r * 0.86
                let dx = cx - cursor.x
                let base = cy - r * 0.86 - (pile(of: b.surface)?.height(at: b.lx) ?? 0)
                // only a quick sideways sweep through the lower half pushes it; hovering on it lets you pick it up
                let touching = abs(dx) < r + 6 && cursor.y > base - 4 && cursor.y < cy - r * 0.15 && abs(cvx) > 90 && heldBall == nil
                if touching {
                    let side: CGFloat = abs(cvx) > 30 ? (cvx > 0 ? 1 : -1) : (dx >= 0 ? 1 : -1)
                    cx = cursor.x + side * (r + 6)
                    b.vx = side * max(abs(b.vx) * 0.6, min(700, abs(cvx)))
                    b.untouched = 0
                } else {
                    b.untouched += dt
                }
                let moved = (cx - (origin + b.lx)) + b.vx * dt
                b.vx *= exp(-2.4 * dt)
                b.lx += moved
                // scoop snow from under it as it rolls
                if let pl = pile(of: b.surface), abs(moved) > 0.01, r < 34 {
                    let got = pl.take(at: b.lx, radius: max(4, r * 0.9), depth: min(2.2, abs(moved) * 0.09 * (1 + r * 0.04)))
                    b.area += got * 1.35
                    r = b.r
                }
                b.spin -= moved / max(3, r)
                // off the edge of a window: tumble down
                if b.surface != 0, let w = windowMap[b.surface], b.lx < -r * 0.3 || b.lx > w.frame.width + r * 0.3 {
                    b.p = CGPoint(x: origin + b.lx, y: (snowTop(b.surface, max(0, min(w.frame.width, b.lx))) ?? 0) + r)
                    launch(b, vel: .zero)
                } else if b.surface == 0 {
                    if b.lx < r || b.lx > size.width - r { b.lx = max(r, min(size.width - r, b.lx)); b.vx = -b.vx * 0.3 }
                }
                if !b.airborne {
                    b.p = CGPoint(x: origin + b.lx, y: (snowTop(b.surface, b.lx) ?? 0) + r * 0.86)
                }
                // left alone long enough, it slowly slumps back into the drift
                if b.untouched > 50 {
                    let melt = min(b.area, 20 * dt)
                    b.area -= melt
                    pile(of: b.surface)?.add(at: b.lx, melt * 0.9 / max(1, pile(of: b.surface)!.step), spread: r)
                    if b.r < 2.5 { remove = true }
                }
            }
            if remove {
                b.node.removeFromParent()
                rolls.remove(at: i)
                continue
            }
            let d = b.r * 2
            b.node.position = b.p
            b.body.size = CGSize(width: d, height: d)
            b.shade.size = CGSize(width: d, height: d)
            b.body.zRotation = b.spin
            i += 1
        }
    }

    // MARK: - Clicks

    override func mouseDown(with event: NSEvent) {
        let p = event.location(in: self)
        if let b = rolls.first(where: { !$0.airborne && hypot($0.p.x - p.x, $0.p.y - p.y) < $0.r + 6 }) {
            // pick the snowball up: it lifts in front of everything and follows the cursor
            b.held = true
            b.airborne = true
            heldBall = b
            b.node.removeFromParent()
            b.node.zPosition = 60
            front.addChild(b.node)
            burst(at: CGPoint(x: b.p.x, y: b.p.y - b.r), count: 6, speed: 70)
            return
        }
        if let c = critters.values.first(where: { !$0.isGone && $0.hitRect.insetBy(dx: -4, dy: -4).contains(p) }) {
            c.hit(by: nil, rally: 0, from: CGPoint(x: p.x + (p.x >= c.x ? 30 : -30), y: p.y), world: self)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard let b = heldBall else { return }
        // let go: it flies off with the cursor's swing
        b.held = false
        b.flightT = 0
        b.vx = max(-1500, min(1500, cursorVel.dx * 0.9))
        b.vy = max(-1200, min(1500, cursorVel.dy * 0.9))
        heldBall = nil
    }

    // MARK: - Friends and snowballs

    func ballNear(_ c: Critter) -> (x: CGFloat, r: CGFloat)? {
        rolls.filter { !$0.airborne && $0.surface == c.surface && abs($0.p.x - c.x) < 420 && abs($0.vx) < 20 && $0.r > 5 }
            .min { abs($0.p.x - c.x) < abs($1.p.x - c.x) }.map { ($0.p.x, $0.r) }
    }

    /// A friend gives a snowball a happy shove.
    @discardableResult
    func kickBall(from c: Critter) -> Bool {
        guard let b = rolls.first(where: { !$0.airborne && $0.surface == c.surface && abs($0.p.x - c.x) < $0.r + c.rig.halfWidth * c.scaleK + 18 }) else { return false }
        let dir: CGFloat = b.p.x >= c.x ? 1 : -1
        b.vx = dir * .random(in: 180...280)
        b.untouched = 0
        poof(at: CGPoint(x: b.p.x - dir * b.r, y: b.p.y - b.r * 0.8), count: 4)
        return true
    }
}
