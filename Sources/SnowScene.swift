import AppKit
import Combine
import SpriteKit

private struct Flake {
    let tile: Int, size: CGFloat, alpha: CGFloat
    var x: CGFloat, y: CGFloat
    var turn: CGFloat
    var vy: CGFloat
    var sway: CGFloat, freq: CGFloat, ph: CGFloat, spin: CGFloat
    var vel = CGVector.zero
    let layer: Int
    let tumble: Bool
    let lane = CGFloat.random(in: 0.04...0.95)
}

/// A flake that has come down, resting for a moment before it melts into the rest.
private struct Rested { let x: CGFloat, y: CGFloat, size: CGFloat, alpha: CGFloat, tile: Int, span: CGFloat; var left: CGFloat }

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
    let body = SKSpriteNode(color: .white, size: .zero)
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
    /// How firmly the ball it is held over draws it in, 0 to 1.
    var pull: CGFloat = 0
    /// On its way up onto another ball, not thrown at anyone.
    var hopping = false
    var seed = CGFloat.random(in: 0...1)
    var r: CGFloat { sqrt(area / .pi) }
    init(surface: UInt32, lx: CGFloat, r: CGFloat) {
        body.shader = SnowField.ball
        self.surface = surface
        self.lx = lx
        self.area = .pi * r * r
        node.addChild(body)
        node.zPosition = 30
        show()
    }
    func show() {
        let side = r * 2 * SnowField.ballRoom
        body.size = CGSize(width: side, height: side)
        body.setValue(SKAttributeValue(vectorFloat4: vector_float4(Float(spin.truncatingRemainder(dividingBy: .pi * 2)), Float(r), airborne || held ? 0 : 1, 0)), forAttribute: "a_ball")
        body.setValue(SKAttributeValue(vectorFloat2: vector_float2(Float(seed), 0)), forAttribute: "a_more")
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
    var dock: DockInfo? { didSet { bankLeaves(was: oldValue?.bar) } }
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
    private var men: [Snowman] = [], hoverMan: Snowman?, manPress: (man: Snowman, at: CGPoint)?
    var sound: WindSound?
    /// Shared by everything that falls.
    let air = Air()
    private var wasDown = false, holdT: CGFloat?, holdDir: CGFloat = 1, liftIn: CGFloat = 0
    private var polling = false, movedUntil: CGFloat = 0, judgedAt: CGFloat = 0, judged: [UInt32: CGRect] = [:]

    private var windows: [WinInfo] = []
    private var windowMap: [UInt32: WinInfo] = [:]
    private var piles: [UInt32: Pile] = [:]
    private var floorPile: Pile!
    private var flakes: [Flake] = []
    private var critters: [Kind: Critter] = [:]
    private var balls: [Snowball] = []
    private var bits: [Bit] = []

    private let dotTex = Paint.texture(Art.dot())
    /// Set by whoever shows this scene: the falling snow is drawn there, all of it at once.
    var flurry: Flurry?
    private var rested: [Rested] = []
    /// The window in front of everything, while there is something in it.
    weak var frontPanel: NSWindow?
    /// How often this scene is shown. Something in the hand or in full flight deserves every frame; snow drifting down does not.
    var beat: CGFloat = 60
    private(set) var lively = true
    private var fluffTex: [SKTexture] = []
    private var clumpTex: [SKTexture] = []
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
    private var smoothUntil: CGFloat = 0
    private var pollIn: CGFloat = 0
    private var growIn: CGFloat = 0
    private var fightIn: CGFloat = ProcessInfo.processInfo.environment["HUSHFALL_NOSLEEP"] == nil ? 7 : 4
    private var idleCheckIn: CGFloat = 0
    private var hovered: Critter?
    private var press: FriendPress?
    private let weather = SeasonLayer()
    private let rain = Rain()
    private lazy var sky = StormSky(size: size, dark: 0.62)
    var stormy: CGFloat { sky.strength }
    var flash: CGFloat { sky.flash }
    /// How hard it rains. A storm brings its own rain, whatever the kite says.
    var pour: CGFloat { let a = CGFloat(settings.amount); return a + (max(a, 1.05) - a) * sky.strength }
    private var season = Season.winter
    private var winter: Bool { season == .winter }
    private var needsCastSync = true
    private var bag = Set<AnyCancellable>()
    private let ownPID = ProcessInfo.processInfo.processIdentifier
    /// Window tops above this are under the menu bar: nothing can sit there.
    var ceiling: CGFloat = .greatestFiniteMagnitude
    /// The floor drift sits on top of the Dock area, so it and the friends stay visible.
    var floorBase: CGFloat = 0 { didSet { floorPile?.node.position = CGPoint(x: 0, y: floorBase - Pile.tuck) } }
    private var shakes: [UInt32: (sign: CGFloat, flips: CGFloat)] = [:]

    /// Development aid: behave as if no window were open.
    static let bare = ProcessInfo.processInfo.environment["HUSHFALL_BARE"] != nil
    static let quiet = ProcessInfo.processInfo.environment["HUSHFALL_BARE"] == "quiet"
    static let fakeCursor = ProcessInfo.processInfo.environment["HUSHFALL_FAKECURSOR"] != nil

    /// The sheet the flurry draws from: a far dot, a blurred near flake, 8 soft clumps, 8 little crystals, 10 big ones.
    static func flakeArt() -> [CGImage] {
        let was = Paint.scale
        Paint.scale = 2
        defer { Paint.scale = was }
        return [Art.dot(), Art.bokeh()] + (0..<8).map { Art.fluff(seed: UInt64($0 * 13 + 1)) }
            + (0..<8).map { Art.crystal(seed: UInt64($0 * 17 + 3), size: 14, glow: false) } + (0..<10).map { Art.crystal(seed: UInt64($0 * 31 + 5), size: 30, glow: true) }
            + Rain.art()
    }

    override func didMove(to view: SKView) { begin() }

    func begin() {
        backgroundColor = .clear
        Paint.scale = 2
        for i in 0..<8 { fluffTex.append(Paint.texture(Art.fluff(seed: UInt64(i * 13 + 1)))) }
        for i in 0..<6 { clumpTex.append(Paint.texture(Art.clump(seed: UInt64(i * 7 + 2)))) }
        Paint.scale = 3
        ballTex = Paint.texture(Art.snowball(9))
        splatTex = Paint.texture(Art.splat(CGSize(width: 26, height: 20)))
        let desc = NSFont.systemFont(ofSize: 12, weight: .heavy).fontDescriptor.withDesign(.rounded)
        if let d = desc, let f = NSFont(descriptor: d, size: 12) { zzzFont = f.fontName }

        ice.zPosition = 25
        addChild(ice)
        floorPile = Pile(id: 0, width: size.width, step: 4, maxH: 25, isFloor: true)
        floorPile.node.position = CGPoint(x: 0, y: floorBase - Pile.tuck)
        addChild(floorPile.node)

        weather.zPosition = 13
        addChild(weather)
        sky.zPosition = -10
        sky.struck = { [weak self] in self?.struck($0) }
        addChild(sky)
        syncWeather()
        for _ in 0..<desiredFlakes() { flakes.append(makeFlake(top: false)) }

        settings.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.needsCastSync = true }
        }.store(in: &bag)
        settings.sweep.sink { [weak self] in self?.sweepAll() }.store(in: &bag)
    }

    override func didChangeSize(_ oldSize: CGSize) {
        floorPile?.resize(size.width)
        sky.fit(size)
    }

    // MARK: - World queries (used by the characters)

    func window(_ id: UInt32) -> WinInfo? { windowMap[id] }

    /// Leaves are strewn over ground with some depth, so friends stand a step back from the edge of the screen.
    func floorY(at x: CGFloat) -> CGFloat {
        if season == .rain { return floorBase + Rain.ground(Rain.lane) }
        return floorPile.snow.map { floorBase + $0.surface(at: x, lane: SnowField.lane) } ?? floorBase + floorPile.height(at: x) * (season.leafy ? 0.6 : 1) + (season.leafy ? 11 : 0)
    }

    func groundY(onWindow w: WinInfo, at x: CGFloat) -> CGFloat {
        w.frame.maxY + (piles[w.id].map { $0.snow?.surface(at: x - w.frame.minX, lane: 0.5) ?? $0.height(at: x - w.frame.minX) } ?? 0)
    }

    func landing(from y0: CGFloat, to y1: CGFloat, x: CGFloat, skip: UInt32 = .max, lane: CGFloat? = nil) -> (id: UInt32, y: CGFloat)? {
        for (i, w) in windows.enumerated() {
            guard w.id != skip, x >= w.frame.minX, x <= w.frame.maxX else { continue }
            let top = groundY(onWindow: w, at: x)
            if y0 >= top - 0.5 && y1 <= top {
                let probe = CGPoint(x: x, y: top + 1)
                if windows[..<i].contains(where: { $0.frame.contains(probe) }) { continue }
                return (w.id, top)
            }
        }
        let fy = lane.map { floorBase + (season == .rain ? Rain.ground($0) : floorPile.top(at: x, lane: $0)) } ?? floorY(at: x)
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

    private func syncWeather() {
        guard season != settings.season else { return }
        season = settings.season
        weather.change(to: season)
        if season == .rain { rain.start(wet: settings.accumulate) } else { rain.stop() }
        pollIn = 0
        growIn = 0
        flakes.removeAll()
        rested.removeAll()
        flurry?.begin()
        bits.forEach { $0.node.removeFromParent() }
        bits.removeAll()
        balls.forEach { $0.node.removeFromParent() }
        balls.removeAll()
        rolls.forEach { $0.node.removeFromParent() }
        rolls.removeAll()
        men.forEach { $0.node.removeFromParent() }
        men.removeAll()
        hoverMan = nil
        manPress = nil
        heldBall = nil
        hoverBall = nil
        floorPile.node.removeAllActions()
        floorPile.node.alpha = 1
        floorPile.maxH = winter ? 25 : 27
        floorPile.scale(0)
        floorPile.dropLeaves()
        if season.leafy { floorPile.layLeaves(season, scattered: settings.accumulate) }
        floorPile.render()
        for pile in piles.values { pile.node.removeFromParent() }
        piles.removeAll()
        shakes.removeAll()
        ice.clear()
        critters.values.forEach { $0.weatherChanged() }
    }

    // MARK: - Leaves (autumn and spring)

    /// Leaves on the ground gather at both ends of the Dock.
    private func bankLeaves(was old: CGRect?) {
        guard let floorPile, dock?.bar != old else { return }
        floorPile.bank(against: dock.map { [$0.bar.minX - 14, $0.bar.maxX + 14] } ?? [])
        if season.leafy, old == nil { floorPile.layLeaves(season, scattered: settings.accumulate) }
    }

    func leafPile(_ id: UInt32) -> Pile? {
        guard let p = pile(of: id), p.bed != nil else { return nil }
        return p
    }

    func leafOrigin(_ id: UInt32) -> CGPoint {
        guard id != 0 else { return CGPoint(x: 0, y: floorBase) }
        guard let f = windowMap[id]?.frame else { return .zero }
        return CGPoint(x: f.minX, y: f.maxY)
    }

    /// The leaves lying under a point, if it is touching a pile that is in plain view.
    func leavesUnder(_ p: CGPoint, reach: CGFloat = 0) -> (pile: Pile, origin: CGPoint)? {
        if windows.contains(where: { $0.frame.insetBy(dx: 0, dy: 1).contains(p) }) { return nil }
        for id in windows.map({ $0.id }) + [0] {
            guard let pile = leafPile(id) else { continue }
            let o = leafOrigin(id)
            guard p.x > o.x, p.x < o.x + pile.width, p.y > o.y - 6, p.y < o.y + pile.height(at: p.x - o.x) + (pile.isFloor ? 14 + LeafBed.band : 16) + reach else { continue }
            return (pile, o)
        }
        return nil
    }

    func randomLeafSpot() -> (pile: Pile, origin: CGPoint, x: CGFloat)? {
        let ids = windows.map { $0.id }.filter { leafPile($0) != nil } + [0, 0]
        guard let id = ids.randomElement(), let pile = leafPile(id), let leaf = pile.bed?.items.randomElement() else { return nil }
        return (pile, leafOrigin(id), leaf.x)
    }

    // MARK: - Frame

    override func update(_ currentTime: TimeInterval) {
        var dt = CGFloat(lastTime == 0 ? 1.0 / 60 : min(1.0 / 20, currentTime - lastTime))
        lastTime = currentTime
        // frames are shown on an even beat even when the clock wobbles a little: move by the beat
        let beats = (dt * beat).rounded()
        if beats >= 1, abs(dt * beat - beats) < 0.12 { dt = beats / beat }
        guard dt > 0 else { return }
        syncWeather()
        t += dt

        // gusty wind
        let gust = sin(t * 0.13) * sin(t * 0.41 + 1.3) * 28 + sin(t * 1.1) * 4
        var windT = CGFloat(settings.wind) * 90 + gust * (0.4 + abs(CGFloat(settings.wind)))
        Storm.shared.tick()
        sky.step(dt, on: Storm.on)
        if stormy > 0 {
            // squalls: long pushes with short hard ones on top of them
            let squall = 0.5 + 0.5 * sin(t * 0.31) * sin(t * 0.117 + 2), hard = max(0, sin(t * 0.83 + 1.7 * sin(t * 0.29)))
            windT += (windT >= 0 ? 1 : -1) * stormy * (42 + 70 * squall + 42 * squall * hard)
        }
        windNow += (windT - windNow) * min(1, dt * (0.8 + stormy))
        sound?.gust = Float(min(1, abs(windNow) / 90 * 0.7 + 0.3 + abs(gust) / 60))

        // cursor
        let m = NSEvent.mouseLocation
        let frameOrigin = panel?.frame.origin ?? .zero
        var c = CGPoint(x: m.x - frameOrigin.x, y: m.y - frameOrigin.y)
        if SnowScene.quiet { c = CGPoint(x: -999, y: -999) }
        if SnowScene.fakeCursor, t > 20 {
            // development aid: sweep a pretend cursor through the bottom drift
            let u = (t - 20).truncatingRemainder(dividingBy: 16)
            c = CGPoint(x: 300 + u * 90, y: floorBase + 6)
        }
        let raw = CGVector(dx: (c.x - cursor.x) / dt, dy: (c.y - cursor.y) / dt)
        cursorVel = CGVector(dx: cursorVel.dx * 0.6 + raw.dx * 0.4, dy: cursorVel.dy * 0.6 + raw.dy * 0.4)
        let from = cursor
        cursor = c
        air.fit(size)
        updateTouch(from: from, dt)
        air.step(dt)

        pollIn -= dt
        if pollIn <= 0, !polling { pollWindows() }
        if needsCastSync { needsCastSync = false; syncCast() }

        if winter {
            updateFlakes(dt)
            updateBalls(dt)
            updateRolls(dt)
            updateMen(dt)
            updateDockTouch(dt)
            ice.update(dt, cursor: cursor, enabled: settings.frost && !settings.paused)
        } else if season == .rain {
            rain.step(dt, world: self)
        } else {
            weather.step(dt, world: self)
        }
        if winter || season.leafy {
            updateAccumulation(dt)
            renderPiles(dt)
        }
        updateCritters(dt)
        updateBits(dt)
        adjustFrameRate()
    }

    // MARK: - Playing with the air

    /// Moving the pointer stirs the air. A click on the bare desktop is a puff; holding it winds up a swirl to let go.
    private func updateTouch(from: CGPoint, _ dt: CGFloat) {
        guard settings.cursorBreeze, !settings.paused else { holdT = nil; return }
        let vx = (cursor.x - from.x) / dt, vy = (cursor.y - from.y) / dt, sp = hypot(vx, vy)
        // over a window nobody would see it
        if sp > 30, sp < 12_000, !windows.contains(where: { $0.id != SnowScene.dockID && $0.frame.contains(cursor) }) {
            let k = min(1, 820 / sp)
            air.stir(from: from, to: cursor, v: CGVector(dx: vx * k, dy: vy * k))
            smoothUntil = t + 0.7
        }
        if winter, sp > 12, sp < 12_000 { brushSnow(from: from, speed: vx) }
        guard panel != nil else { return }
        let down = NSEvent.pressedMouseButtons & 1 == 1
        if down != wasDown {
            wasDown = down
            if down {
                if openAir(at: cursor) { holdT = 0; liftIn = 0; holdDir = Bool.random() ? 1 : -1 }
            } else if let held = holdT {
                holdT = nil
                if held > 0.4, stormy > 0.6 { _ = Storm.shared.call(at: cursor, x: cursor.x / max(1, size.width)) }
                puff(at: cursor, strength: 0.75 + min(1, max(0, held - 0.22)) * 0.75)
            }
        }
        if let held = holdT {
            holdT = held + dt
            smoothUntil = t + 1
            if held > 0.22 {
                air.swirl(at: cursor, strength: min(1, (held - 0.22) / 0.7), turning: holdDir)
                liftIn -= dt
                if liftIn <= 0, season.leafy { liftIn = 0.09; weather.leaves.scatter(at: cursor, world: self, limit: 2, radius: 60, speed: 130) }
            }
        }
    }

    private var printed: [Kind: CGPoint] = [:], leftFoot = false, dustIn: CGFloat = 0

    /// The pointer draws in the snow like a fingertip.
    private func brushSnow(from: CGPoint, speed: CGFloat) {
        guard press == nil, heldBall == nil, let hit = snowUnderCursor(), let field = pile(of: hit.id)?.snow else { return }
        let ox = surfaceOrigin(hit.id), oy = hit.id == 0 ? floorBase : (windowMap[hit.id]?.frame.maxY ?? 0)
        let n = max(1, min(40, Int(hypot(cursor.x - from.x, cursor.y - from.y) / 4)))
        for s in 1...n {
            let k = CGFloat(s) / CGFloat(n), x = from.x + (cursor.x - from.x) * k - ox, y = from.y + (cursor.y - from.y) * k - oy
            guard let z = field.lane(at: x, y: y) else { continue }
            field.press(at: x, lane: z, radius: hit.id == 0 ? 8 : 6, depth: 8, push: speed)
        }
        dustIn -= min(1, abs(speed) / 500)
        if dustIn < 0 {
            dustIn = 1.4
            powder(at: CGPoint(x: cursor.x + .random(in: -5...5), y: cursor.y + 3), drift: max(-160, min(160, speed * 0.2)), inFront: hit.id != 0)
        }
    }

    /// Friends leave a line of footprints behind them.
    private func leavePrints(_ cast: [Critter]) {
        guard winter else { return }
        for c in cast where c.onGround && !c.root.isHidden {
            guard let field = pile(of: c.surface)?.snow else { continue }
            let here = CGPoint(x: c.x, y: CGFloat(c.surface)), last = printed[c.kind]
            if let last, last.y == here.y, abs(last.x - here.x) < 10 * c.scaleK { continue }
            printed[c.kind] = here
            leftFoot.toggle()
            field.press(at: c.x - surfaceOrigin(c.surface), lane: SnowField.lane + (leftFoot ? 0.07 : -0.07), radius: 5.5 * c.scaleK, depth: 4.5)
        }
    }

    private func openAir(at p: CGPoint) -> Bool {
        !NSApp.isActive && p.y < ceiling && press == nil && hovered == nil && hoverBall == nil && heldBall == nil && hoverMan == nil && manPress == nil
            && !windows.contains { $0.frame.contains(p) } && dock?.bar.contains(p) != true
    }

    func puff(at p: CGPoint, strength k: CGFloat) {
        air.puff(at: p, strength: k)
        if season.leafy {
            weather.leaves.scatter(at: p, world: self, limit: Int(14 * k), radius: 54, speed: 210 * k)
            return
        }
        if season == .rain, p.y < floorBase + Rain.band + 6 { rain.burst(at: p, count: Int(14 * k), floor: floorBase) }
        guard winter else { return }
        // snow lying there flies up as powder and a few soft lumps
        for (id, base) in windows.map({ ($0.id, $0.frame.maxY) }) + [(UInt32(0), floorBase)] {
            let lx = p.x - surfaceOrigin(id)
            guard let pile = pile(of: id), lx > 0, lx < pile.width, p.y > base - 4, p.y < base + pile.top(at: lx, lane: 1) + 30 else { continue }
            let got = pile.take(at: lx, radius: 34 * k, depth: 9 * k)
            pile.renderIn = 0
            let top = max(base, p.y - 4)
            for _ in 0..<min(26, Int(got / 7)) {
                let a = CGFloat.random(in: -1.2...1.2), s = CGFloat.random(in: 60...210) * k, lump = Int.random(in: 0..<4) == 0
                spawnBit(tex: (lump ? clumpTex : fluffTex).randomElement()!, at: CGPoint(x: p.x + sin(a) * 18, y: top + .random(in: 0...5)),
                         size: lump ? .random(in: 6...10) : .random(in: 3...6), v: CGVector(dx: sin(a) * s, dy: cos(a) * s + 40),
                         life: lump ? 4 : .random(in: 0.9...1.7), g: lump ? 420 : 120, lands: lump, alpha: .random(in: 0.7...1), drag: lump ? 0.7 : 1.9,
                         deposit: lump ? got / 14 : 0)
            }
            return
        }
    }

    private func adjustFrameRate() {
        let busy = press != nil || heldBall != nil || manPress != nil || !balls.isEmpty || men.contains { $0.settling } || t < movedUntil
            || rolls.contains { $0.airborne || abs($0.vx) > 25 } || critters.values.contains { $0.mode != .placed && !$0.isGone && ($0.inFront || !$0.onGround) }
        if busy { smoothUntil = max(smoothUntil, t + 0.4) }
        lively = t < smoothUntil && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    // MARK: - Snowfall

    private func desiredFlakes() -> Int {
        if !winter || settings.paused { return 0 }
        let area = size.width * size.height / (1512 * 982)
        return Int(pow(CGFloat(settings.amount), 1.2) * 1700 * area)
    }

    private func makeFlake(top: Bool) -> Flake {
        let r = CGFloat.random(in: 0...1)
        let layer = r < 0.42 ? 0 : (r < 0.93 ? 1 : 2)
        let k = CGFloat(settings.flakeSize)
        let size: CGFloat, tile: Int, alpha: CGFloat
        var tumble = false
        switch layer {
        case 0:   // far away: tiny, dim, slow
            size = .random(in: 2.2...3.6) * k; tile = 0; alpha = .random(in: 0.3...0.55)
        case 1:   // the main snowfall: soft fluffy clumps, a rare tiny crystal
            let crystal = CGFloat.random(in: 0...1) < 0.08
            size = crystal ? .random(in: 7...10) * k : .random(in: 4.5...8.5) * k
            tile = crystal ? .random(in: 10..<18) : .random(in: 2..<10)
            alpha = .random(in: 0.72...0.95)
        default:  // very close to the eye: big, out of focus, drifting past
            if CGFloat.random(in: 0...1) < 0.85 {
                size = .random(in: 14...28) * k; tile = 1; alpha = .random(in: 0.12...0.3)
            } else {
                size = .random(in: 11...17) * k; tile = .random(in: 18..<28); alpha = .random(in: 0.55...0.75)
                tumble = true
            }
        }
        let speedK: [CGFloat] = [0.38, 0.62, 1.0]
        let swayK: [CGFloat] = [6, 13, 24]
        return Flake(tile: tile, size: size, alpha: alpha, x: .random(in: -80...(self.size.width + 80)),
                     y: top ? self.size.height + size + .random(in: 0...40) : .random(in: 0...self.size.height),
                     turn: .random(in: 0...(.pi * 2)), vy: -CGFloat.random(in: 38...60) * speedK[layer],
                     sway: swayK[layer] * .random(in: 0.6...1.2), freq: .random(in: 0.5...1.3), ph: .random(in: 0...(.pi * 2)),
                     spin: .random(in: -0.6...0.6), vel: CGVector(dx: windNow, dy: -30 * speedK[layer]), layer: layer, tumble: tumble)
    }

    private func updateFlakes(_ dt: CGFloat) {
        let want = desiredFlakes()
        if want == 0 {
            if !flakes.isEmpty {
                flakes.removeAll(keepingCapacity: true)
            }
            showFlakes(dt)
            return
        }
        let fall = CGFloat(settings.fallSpeed)
        // far flakes move less than near ones, and big ones take longer to change their minds
        let depthK: [CGFloat] = [0.5, 0.8, 1.2], follow: [CGFloat] = [3.4, 5, 3]
        var spawnBudget = 25
        var i = 0
        while i < flakes.count {
            var f = flakes[i]
            let prevY = f.y
            f.ph += dt * f.freq
            let here = CGPoint(x: f.x, y: f.y), k = depthK[f.layer]
            var flow = air.breeze(at: here, wind: windNow, gust: air.gust(at: f.x))
            let stirred = air.flow(at: here)
            flow.dx += stirred.dx; flow.dy = flow.dy * 0.6 + stirred.dy
            // strong air carries a flake with it instead of flinging it out
            let hold = 1 - exp(-follow[f.layer] * (1 + hypot(stirred.dx, stirred.dy) / 70) * dt)
            // each flake wavers a little on its own, but the air decides where it goes
            let waver = (cos(f.ph) * 0.75 + sin(f.ph * 0.37 + f.spin * 9) * 0.45) * f.sway * 0.55
            f.vel.dx += (flow.dx * k + waver - f.vel.dx) * hold
            f.vel.dy += (f.vy * fall * (1 + sin(f.ph * 0.8) * 0.12) + flow.dy * k - f.vel.dy) * hold
            f.x += f.vel.dx * dt
            f.y += f.vel.dy * dt
            var recycle = f.y < -30 || f.x < -160 || f.x > size.width + 160 || f.y > size.height + 200
            if f.layer == 1 && f.y < prevY, let land = landing(from: prevY, to: f.y, x: f.x, lane: f.lane) {
                if settings.accumulate {
                    if land.id == 0 { floorPile.add(at: f.x, 1.6, spread: 16); floorPile.snow?.dab(at: f.x, lane: f.lane, 0.9) }
                    else if let w = windowMap[land.id] { piles[w.id]?.add(at: f.x - w.frame.minX, 1.6, spread: 12) }
                    // the flake rests on the snow for a moment before melting into it
                    if rested.count < 300 {
                        let span = CGFloat.random(in: 1.0...1.8)
                        rested.append(Rested(x: f.x, y: land.y + f.size * 0.2, size: f.size, alpha: f.alpha, tile: f.tile, span: span, left: span))
                    }
                }
                recycle = true
            }
            if recycle {
                if flakes.count > want || spawnBudget <= 0 {
                    flakes.swapAt(i, flakes.count - 1)
                    flakes.removeLast()
                    continue
                }
                spawnBudget -= 1
                f = makeFlake(top: true)
            } else {
                if f.layer > 0 { f.turn += (f.spin - f.vel.dx * 0.006) * dt }
            }
            flakes[i] = f
            i += 1
        }
        var add = min(spawnBudget, want - flakes.count)
        while add > 0 { flakes.append(makeFlake(top: true)); add -= 1 }
        showFlakes(dt)
    }

    private func showFlakes(_ dt: CGFloat) {
        for i in rested.indices { rested[i].left -= dt }
        rested.removeAll { $0.left <= 0 }
        guard let flurry else { return }
        flurry.begin()
        for f in flakes {
            let half = Float(f.size / 2), flat = f.tumble ? Float(0.72 + 0.28 * cos(f.ph * 1.3)) : 1
            let turn = f.layer == 0 ? SIMD2<Float>(1, 0) : SIMD2(Float(cos(f.turn)), Float(sin(f.turn)))
            // snow that will come down nearer than the friends stand passes in front of them
            flurry.add(.init(at: SIMD2(Float(f.x), Float(f.y)), half: SIMD2(half * flat, half), turn: turn, alpha: Float(f.alpha), tile: Float(f.tile)),
                       f.layer == 2 || f.layer == 1 && f.lane < SnowField.lane ? .before : .behind)
        }
        for r in rested {
            let half = Float(r.size / 2)
            flurry.add(.init(at: SIMD2(Float(r.x), Float(r.y)), half: SIMD2(half, half), turn: SIMD2(1, 0), alpha: Float(r.alpha * min(1, r.left / (r.span * 0.5))), tile: Float(r.tile)), .before)
        }
    }

    // MARK: - Windows and drifts

    /// Asking for the window list can take longer than a frame, so it happens elsewhere.
    /// While something is being dragged, it is asked for every frame.
    private func pollWindows() {
        polling = true
        pollIn = t < movedUntil ? 0 : (NSEvent.pressedMouseButtons & 1 == 1 ? 0.05 : 0.3)
        let height = size.height, pid = ownPID
        WindowTracker.queue.async { [weak self] in
            let list = WindowTracker.visible(screenHeight: height, ownPID: pid)
            DispatchQueue.main.async {
                guard let self else { return }
                self.polling = false
                if self.pollIn < 1 { self.place(list) }
            }
        }
    }

    /// Whether windows leave none of the desktop to be seen.
    private(set) var buried = false { didSet { if buried != oldValue { coverChanged?() } } }
    var coverChanged: (() -> Void)?
    func glance() { if !polling { pollWindows() } }

    private func judgeCover(_ all: [WinInfo]) {
        let step = CGSize(width: size.width / 24, height: ceiling.isFinite ? min(ceiling, size.height) / 16 : size.height / 16)
        buried = !(0..<24).contains { i in (0..<16).contains { j in
            let p = CGPoint(x: (CGFloat(i) + 0.5) * step.width, y: (CGFloat(j) + 0.5) * step.height)
            return dock?.bar.contains(p) != true && !all.contains { $0.frame.contains(p) }
        } }
    }

    private func place(_ found: [WinInfo]) {
        let found = SnowScene.bare ? [] : found
        judgeCover(found)
        var list = found.filter { $0.frame.maxY < ceiling - 6 }
        if let d = dock { list.insert(WinInfo(id: SnowScene.dockID, frame: d.bar), at: 0) }
        // snow and leaves come loose by how far a window went since the last look, a few times a second
        let interval = t - judgedAt, judging = interval > 0.06
        if judging { judgedAt = t }
        defer { if judging { judged = windowMap.mapValues { $0.frame } } }
        var newMap: [UInt32: WinInfo] = [:]
        for w in list {
            newMap[w.id] = w
            if let old = windowMap[w.id]?.frame, old.size == w.frame.size, w.id != SnowScene.dockID, old.origin != w.frame.origin {
                movedUntil = t + 0.4
                if settings.cursorBreeze, let since = judged[w.id], judging {
                    let k = 0.55 / max(0.016, interval)
                    air.shove(w.frame, v: CGVector(dx: max(-520, min(520, (w.frame.minX - since.minX) * k)), dy: max(-520, min(520, (w.frame.minY - since.minY) * k))))
                }
            }
            guard season.collects else { continue }
            let pile: Pile
            if let p = piles[w.id] { pile = p }
            else {
                let isDock = w.id == SnowScene.dockID
                let cap: CGFloat = winter ? 22 : 17
                pile = Pile(id: w.id, width: w.frame.width, step: 3, maxH: isDock ? min(13, cap) : cap, isFloor: false)
                piles[w.id] = pile
                if winter, isDock, let host = dockHost {
                    pile.inset = 20
                    pile.lip = true
                    host.addChild(pile.node)
                } else {
                    if season.leafy { pile.layLeaves(season, scattered: false) }
                    addChild(pile.node)
                }
            }
            if judging, let old = judged[w.id] {
                let d = CGVector(dx: w.frame.minX - old.minX, dy: w.frame.maxY - old.maxY)
                var sh = shakes[w.id] ?? (0, 0)
                sh.flips = max(0, sh.flips - interval * 2.5)
                if hypot(d.dx, d.dy) > 1.5 {
                    // a back-and-forth wiggle is a shake: everything comes off
                    let sign: CGFloat = abs(d.dx) >= abs(d.dy) ? (d.dx > 0 ? 1 : -1) : (d.dy > 0 ? 2 : -2)
                    if sh.sign != 0 && sign == -sh.sign { sh.flips += 1 }
                    sh.sign = sign
                    shed(pile, frame: w.frame, vel: CGVector(dx: d.dx / interval, dy: d.dy / interval), shaking: sh.flips >= 1.5)
                }
                shakes[w.id] = sh
            }
            if abs(w.frame.width - pile.width) > 0.5 { pile.resize(w.frame.width) }
            pile.node.position = CGPoint(x: w.frame.minX, y: w.frame.maxY - Pile.tuck)
        }
        for (id, p) in piles where newMap[id] == nil {
            if let old = windowMap[id], id != SnowScene.dockID { weather.leaves.release(p, frame: old.frame, vel: .zero, share: 0.5) }
            p.node.removeFromParent()
            piles[id] = nil
            shakes[id] = nil
            judged[id] = nil
        }
        windows = list
        windowMap = newMap
    }

    /// Moving a window knocks its snow loose: soft lumps slide off, crumble apart in the air,
    /// trail a little powder, and settle on whatever is below.
    private func shed(_ pile: Pile, frame: CGRect, vel: CGVector, shaking: Bool = false) {
        if pile.bed != nil {
            let speed = hypot(vel.dx, vel.dy)
            if shaking || speed > 90 { weather.leaves.release(pile, frame: frame, vel: vel, share: shaking ? 1 : min(0.3, speed / 4000)) }
            return
        }
        if season == .rain { rain.toss(pile.id, frame: frame, vel: vel, all: shaking) }
        guard winter else { return }
        guard pile.total > 12 else { pile.scale(0.3); return }
        for b in rolls where !b.airborne && b.surface == pile.id { launch(b, vel: vel) }
        let speed = hypot(vel.dx, vel.dy)
        if shaking || speed > 700 { for m in men where m.surface == pile.id && !m.falling { comeApart(m, vel: vel) } }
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

    func collect(at x: CGFloat, on id: UInt32) {
        guard let target = pile(of: id) else { return }
        if target.bed != nil {
            let lx = x - surfaceOrigin(id), art = LeafArt.of(season), i = art.pick()
            target.receive(RestingLeaf(x: lx, y: target.height(at: lx) + target.seat(0.3), tilt: .random(in: -0.3...0.3), face: .random(in: 0.45...0.9),
                                       spin: .random(in: -3...3), size: .random(in: art.pieces[i].size), art: i), build: settings.buildUp)
            return
        }
        target.add(at: x - surfaceOrigin(id), 3.2 * (0.35 + settings.buildUp), spread: 11)
    }

    private func updateAccumulation(_ dt: CGFloat) {
        growIn -= dt
        guard growIn <= 0 else { return }
        let step: CGFloat = 1.0
        growIn = step
        if season.leafy {
            // leaf piles only ever grow by the leaves that land on them
            if !settings.accumulate {
                for p in Array(piles.values) + [floorPile!] { _ = p.loosen(at: p.width / 2, radius: p.width, limit: 1 + (p.bed?.items.count ?? 0) / 12) }
            }
            return
        }
        if settings.accumulate && !settings.paused {
            // tuned so a cushion is clearly visible within half a minute at default settings
            let rate: CGFloat = winter ? 0.55 : 1.5
            let amt = CGFloat(settings.amount) * (0.2 + CGFloat(settings.buildUp) * 1.2) * rate * step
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
        if winter {
            SnowField.tick(t, pointer: cursor.x)
            for p in piles.values { p.snow?.advance(dt) }
            floorPile.snow?.advance(dt)
        }
        if season.leafy {
            // a leaf is painted into its pile in the same frame it stops being a sprite
            for p in piles.values where p.dirty { p.render(season: season) }
            if floorPile.dirty { floorPile.render(season: season) }
            return
        }
        for p in piles.values where p.dirty {
            p.renderIn -= dt
            if p.renderIn <= 0 { p.renderIn = winter ? (rolls.isEmpty ? 0.3 : 0.1) : 0.65; p.relax(passes: 1, blur: false); p.render(season: season) }
        }
        if floorPile.dirty {
            floorPile.renderIn -= dt
            if floorPile.renderIn <= 0 { floorPile.renderIn = winter ? (rolls.isEmpty ? 0.35 : 0.1) : 0.6; floorPile.relax(passes: 1, blur: false); floorPile.render(season: season) }
        }
    }

    private func sweepAll() {
        if season.leafy {
            let floor = (pile: floorPile!, frame: CGRect(x: 0, y: floorBase - 1, width: size.width, height: 1))
            weather.leaves.sweep(windows.compactMap { w in piles[w.id].map { ($0, w.frame) } } + [floor], wind: windNow)
            for p in Array(piles.values) + [floorPile!] { p.sweepLeaves(season, toward: windNow >= 0 ? 1 : -1) }
            for c in critters.values where c.onGround { c.giggle() }
            return
        }
        for w in windows { if let p = piles[w.id] { shed(p, frame: w.frame, vel: CGVector(dx: .random(in: -120...120), dy: 200)) } }
        if season == .rain {
            for w in windows { rain.toss(w.id, frame: w.frame, vel: CGVector(dx: windNow, dy: 60), all: true) }
            rain.dry()
            for c in critters.values where c.onGround { c.giggle() }
            return
        }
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
                let c = Critter(kind: kind, z: 40 + CGFloat(Kind.allCases.firstIndex(of: kind)!) * 20)
                c.scaleK = k
                addChild(c.root)
                critters[kind] = c
                c.root.isHidden = true
                run(.sequence([.wait(forDuration: Double.random(in: 0.2...2.5)), .run { [weak self, weak c] in
                    if let s = self, let c = c { s.dropIn(c) }
                }]))
            } else if !want, let c = critters[kind] {
                if press?.friend === c { press = nil }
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

    /// Reserve visible space in a stable order. A held friend follows the pointer exactly.
    /// For a crowded shelf we choose the closest free edge and let gravity take over.
    private func separateFriends(_ cast: [Critter]) {
        func priority(_ c: Critter) -> Int {
            if c.mode == .held { return 0 }
            if c.mode == .placed { return 1 }
            if c.onGround { return c.mode == .walk || c.mode == .slide ? 3 : 2 }
            return 4
        }
        let visible = cast.filter { !$0.root.isHidden }.sorted {
            (priority($0), $0.root.zPosition) < (priority($1), $1.root.zPosition)
        }
        for (index, c) in visible.enumerated() where index > 0 {
            let rect = c.hitRect
            let neighbors = visible[..<index].filter {
                let other = $0.hitRect
                return rect.minY < other.maxY + 3 && rect.maxY + 3 > other.minY
            }
            guard !neighbors.isEmpty else { continue }
            let radius = c.clearance
            let blocked = neighbors.map { other -> ClosedRange<CGFloat> in
                let gap = radius + other.clearance + 4
                return (other.x - gap)...(other.x + gap)
            }
            func free(_ x: CGFloat) -> Bool {
                !blocked.contains { x > $0.lowerBound && x < $0.upperBound }
            }
            guard !free(c.x) else { continue }
            let options = blocked.flatMap { [$0.lowerBound, $0.upperBound] }.filter {
                $0 >= radius && $0 <= size.width - radius && free($0)
            }
            let shelf = c.onGround ? windowMap[c.surface]?.frame : nil
            let onShelf = options.filter { x in
                guard let shelf else { return true }
                return x >= shelf.minX + 5 && x <= shelf.maxX - 5
            }
            let candidates = onShelf.isEmpty ? options : onShelf
            if let best = candidates.min(by: { abs($0 - c.x) < abs($1 - c.x) }) {
                c.avoidOverlap(at: best, in: self)
            }
        }
    }

    private func updateCritters(_ dt: CGFloat) {
        let cast = Array(critters.values)
        for c in cast where !c.root.isHidden || c.isGone {
            c.update(dt, self)
            let host = c.inFront ? front : self
            if c.root.parent !== host { c.root.removeFromParent(); host.addChild(c.root) }
        }

        separateFriends(cast)
        leavePrints(cast)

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
        let h = cast.filter { !$0.root.isHidden && ($0.inFront || !overWindow) && $0.hitRect.contains(cursor) }
            .max { a, b in a.inFront == b.inFront ? a.root.zPosition < b.root.zPosition : b.inFront }
        hoverBall = overWindow ? nil : rolls.first { !$0.airborne && hypot($0.p.x - cursor.x, $0.p.y - cursor.y) < $0.r + 5 }
        hoverMan = overWindow || h != nil ? nil : men.first { !$0.falling && $0.contains(cursor) }
        if h !== hovered {
            hovered = h
            h?.perk()
        }
        if press == nil, heldBall == nil, settings.cursorBreeze { h?.rub(speed: hypot(cursorVel.dx, cursorVel.dy), at: cursor, dt: dt) }
        let frontCatches = press?.startedInFront ?? (h?.inFront == true && heldBall == nil)
        let catches = !frontCatches && (press != nil || h != nil || hoverBall != nil || heldBall != nil || hoverMan != nil || manPress != nil)
        if let press, panel != nil, NSEvent.pressedMouseButtons & 1 == 0, press.releaseOverdue {
            if press.dragging { press.friend.letGo(velocity: .zero, in: self) }
            self.press = nil
        }
        if frontPanel?.ignoresMouseEvents == frontCatches { frontPanel?.ignoresMouseEvents = !frontCatches }
        if panel?.ignoresMouseEvents == catches { panel?.ignoresMouseEvents = !catches }
        let rolling = rolls.first { abs($0.vx) > 40 || $0.airborne }
        for c in cast {
            let d = hypot(c.x - cursor.x, c.y - cursor.y)
            if let b = rolling, hypot(c.x - b.p.x, c.y - b.p.y) < 360 { c.lookAt = b.p; c.notice(b.p, size: b.r) }
            else { c.lookAt = d < 380 && !overWindow ? cursor : nil }
        }

        fightIn -= dt
        if fightIn <= 0 {
            fightIn = .random(in: 18...40)
            if winter && settings.fights { startFight(cast) }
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
            guard SnowSettings.shared.season == .winter, let j = joiner, let t = thrower, j.available, !t.isGone else { return }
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

    func stars(above friend: Critter) {
        for i in 0..<3 {
            let star = SKSpriteNode(texture: SeasonArt.star, size: CGSize(width: 11, height: 11))
            star.zPosition = 3
            friend.root.addChild(star)
            let orbit = SKAction.customAction(withDuration: 1.5) { [weak friend] node, elapsed in
                guard let friend else { return }
                let angle = CGFloat(i) * 2 * .pi / 3 + elapsed * 5
                let height = friend.kind.height * friend.scaleK
                node.position = CGPoint(x: cos(angle) * 19 * friend.scaleK, y: height + 7 + 5 * sin(angle))
                node.zRotation = angle
                node.alpha = min(1, (1.5 - elapsed) * 3)
            }
            star.run(.sequence([orbit, .removeFromParent()]))
        }
    }

    func poof(at p: CGPoint, count: Int) {
        if !winter {
            guard !settings.paused else { return }
            if season == .rain { rain.burst(at: p, count: count, floor: floorBase) } else { weather.burst(at: p, count: count, world: self) }
            return
        }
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

    private func struck(_ s: Storm.Strike) {
        smoothUntil = max(smoothUntil, t + 0.9)
        if let p = s.at {
            // where it came down the water jumps
            rain.burst(at: CGPoint(x: p.x, y: max(p.y, floorBase + 6)), count: 26, floor: floorBase)
            air.puff(at: p, strength: 1.4)
        }
        guard s.distance < 0.5 else { return }
        for c in critters.values {
            run(.sequence([.wait(forDuration: s.delay + .random(in: 0.02...0.16)), .run { [weak self, weak c] in
                if let self { c?.startle(from: s.x * self.size.width) }
            }]))
        }
    }

    /// Everyone the rain can fall on.
    func wetCast() -> [WetFriend] {
        critters.values.filter { !$0.isGone && !$0.root.isHidden }.map {
            WetFriend(kind: $0.kind, x: $0.x, half: $0.kind.halfWidth * $0.scaleK * 0.85, top: $0.y + ($0.kind.height - 4) * $0.scaleK, feet: $0.y,
                      wading: $0.onGround && $0.surface == 0)
        }
    }

    // MARK: - Leaves on heads, and affection

    func headUnder(_ p: CGPoint, from oldY: CGFloat) -> Critter? {
        critters.values.first { abs(p.x - $0.x) < 30 * $0.scaleK && !$0.isGone && $0.canWear(p, from: oldY) }
    }

    func shakeOff(_ leaf: RestingLeaf, at p: CGPoint, v: CGVector) { weather.leaves.toss(leaf, at: p, v: v) }

    private static let heartTex = Paint.texture(Paint.image(CGSize(width: 24, height: 24), scale: 3) { ctx in
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 12, y: 3.4))
        p.addCurve(to: CGPoint(x: 12, y: 17.4), control1: CGPoint(x: -4.5, y: 13), control2: CGPoint(x: 5, y: 25.5))
        p.addCurve(to: CGPoint(x: 12, y: 3.4), control1: CGPoint(x: 19, y: 25.5), control2: CGPoint(x: 28.5, y: 13))
        p.closeSubpath()
        Paint.fill(ctx, p, Paint.Shade(light: Paint.c(0xffc2bd), mid: Paint.c(0xf5877f), dark: Paint.c(0xd95d63), occlusion: 0.04))
        Paint.soft(ctx, CGRect(x: 5.4, y: 13.4, width: 5.4, height: 4), Paint.c(0xffffff, 0.7))
    })

    func heart(at p: CGPoint) {
        let n = SKSpriteNode(texture: SnowScene.heartTex, size: CGSize(width: 13, height: 13))
        n.position = p
        n.zPosition = 170
        n.alpha = 0
        n.setScale(0.3)
        n.zRotation = .random(in: -0.25...0.25)
        addChild(n)
        let rise = SKAction.moveBy(x: 0, y: .random(in: 34...46), duration: 1.5)
        rise.timingMode = .easeOut
        let side = CGFloat.random(in: 5...9) * (Bool.random() ? 1 : -1)
        let sway = SKAction.sequence([.moveBy(x: side, y: 0, duration: 0.75), .moveBy(x: -side * 1.4, y: 0, duration: 0.75)])
        sway.timingMode = .easeInEaseOut
        let grow = SKAction.scale(to: .random(in: 0.85...1.15), duration: 0.35)
        grow.timingMode = .easeOut
        n.run(.sequence([.group([rise, sway, grow, .sequence([.fadeIn(withDuration: 0.18), .wait(forDuration: 0.7), .fadeOut(withDuration: 0.62)])]), .removeFromParent()]))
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

    // MARK: - Snowmen

    /// Where a ball held or falling here would sit, if there is something to set it on.
    private func seat(for b: RollBall, at p: CGPoint) -> (at: CGPoint, ball: RollBall?, man: Snowman?)? {
        guard b.r >= Snowman.least else { return nil }
        var best: (at: CGPoint, ball: RollBall?, man: Snowman?)?, near = CGFloat.infinity
        func weigh(_ at: CGPoint, _ size: CGFloat, _ ball: RollBall?, _ man: Snowman?) {
            let d = hypot(p.x - at.x, p.y - at.y)
            if d < max(20, b.r * 0.6 + size * 0.6), d < near { near = d; best = (at, ball, man) }
        }
        for o in rolls where o !== b && !o.airborne && !o.held && o.r >= Snowman.least {
            weigh(CGPoint(x: o.p.x, y: o.p.y + o.r * 0.76 + b.r * 0.70), o.r, o, nil)
        }
        for m in men where !m.falling && m.balls.count < Snowman.most { weigh(m.seat(r: b.r), m.balls.last!.r, nil, m) }
        return best
    }

    /// One ball on another is a snowman.
    private func set(_ b: RollBall, on seat: (at: CGPoint, ball: RollBall?, man: Snowman?)) {
        let man: Snowman
        if let m = seat.man { man = m } else if let o = seat.ball {
            man = Snowman(surface: o.surface, lx: o.lx)
            man.add(r: o.r, turn: o.spin, seed: o.seed, from: 0)
            men.append(man)
            addChild(man.node)
            drop(o)
        } else { return }
        man.add(r: b.r, turn: b.spin, seed: b.seed, from: seat.at.x - b.p.x)
        drop(b)
        for _ in 0..<7 {
            let x = CGFloat.random(in: -1...1)
            powder(at: CGPoint(x: seat.at.x + x * b.r * 0.8, y: seat.at.y - b.r * 0.7), drift: x * 46)
        }
        critters.values.filter { !$0.isGone && abs($0.x - seat.at.x) < 260 }.min { abs($0.x - seat.at.x) < abs($1.x - seat.at.x) }?.laugh()
        if men.count > 6 { men.first { !$0.falling }?.collapse(toward: 1) }
    }

    private func drop(_ b: RollBall) {
        b.node.removeFromParent()
        rolls.removeAll { $0 === b }
        if heldBall === b { heldBall = nil }
        if hoverBall === b { hoverBall = nil }
    }

    private func loose(_ part: Snowman.Ball, from m: Snowman, at p: CGPoint) -> RollBall {
        let b = RollBall(surface: m.surface, lx: m.lx, r: part.r)
        b.seed = part.seed
        b.spin = part.turn
        b.p = p
        rolls.append(b)
        return b
    }

    /// What it stood on went away: the balls fall one by one.
    private func comeApart(_ m: Snowman, vel: CGVector) {
        while !m.balls.isEmpty {
            let y = m.balls.count > 1 ? m.seat(r: 0).y - m.balls.last!.r * 0.76 : m.foot.y + m.balls[0].r
            let b = loose(m.lift(), from: m, at: CGPoint(x: m.foot.x, y: y))
            b.vx = .random(in: -50...50)
            addChild(b.node)
            launch(b, vel: vel)
        }
        remove(m)
    }

    private func remove(_ m: Snowman) {
        m.node.removeFromParent()
        men.removeAll { $0 === m }
        if hoverMan === m { hoverMan = nil }
        if manPress?.man === m { manPress = nil }
    }

    private func updateMen(_ dt: CGFloat) {
        for m in men {
            let wide = m.surface == 0 ? size.width : windowMap[m.surface]?.frame.width
            guard let wide, m.lx > 0, m.lx < wide, let top = snowTop(m.surface, m.lx) else {
                if m.falling { remove(m) } else { comeApart(m, vel: .zero) }
                continue
            }
            // once it lets go the heap grows around it, so its feet stay where they were
            m.update(dt, foot: CGPoint(x: surfaceOrigin(m.surface) + m.lx, y: m.falling ? m.foot.y : top), world: self)
            if m.done { remove(m) }
        }
    }

    /// A bit of a snowman runs down its side.
    func loosen(at p: CGPoint, v: CGVector, size: CGFloat) {
        let lump = Int.random(in: 0..<4) == 0
        if Int.random(in: 0..<5) == 0 { powder(at: p, drift: v.dx) }
        spawnBit(tex: (lump ? clumpTex : fluffTex).randomElement()!, at: p, size: lump ? .random(in: 0.16...0.30) * size + 1.5 : .random(in: 2.4...4.6), v: v,
                 life: 4, g: 640, lands: true, alpha: .random(in: 0.85...1), drag: lump ? 0.3 : 1.1, deposit: 0.2, spin: lump ? .random(in: -5...5) : 0)
    }

    func pour(_ m: inout SnowField.Mound, on id: UInt32, to grown: CGFloat) { pile(of: id)?.snow?.pour(&m, to: grown) }

    func snow(on id: UInt32, at x: CGFloat, lane: CGFloat) -> CGFloat? {
        guard let base = id == 0 ? floorBase : windowMap[id]?.frame.maxY else { return nil }
        return base + (pile(of: id)?.top(at: x - surfaceOrigin(id), lane: lane) ?? 0)
    }

    private func pile(of id: UInt32) -> Pile? { id == 0 ? floorPile : piles[id] }

    /// Scene height of the snow surface on a given surface at local x.
    private func snowTop(_ id: UInt32, _ lx: CGFloat) -> CGFloat? {
        if id == 0 { return floorY(at: lx) }
        guard let w = windowMap[id] else { return nil }
        return w.frame.maxY + (piles[id]?.top(at: lx, lane: 0.5) ?? 0)
    }

    private func surfaceOrigin(_ id: UInt32) -> CGFloat { id == 0 ? 0 : (windowMap[id]?.frame.minX ?? 0) }

    /// Which snow (if any) the cursor is brushing through right now.
    private func snowUnderCursor() -> (id: UInt32, lx: CGFloat, depth: CGFloat)? {
        if windows.contains(where: { $0.frame.contains(cursor) }) { return nil }
        for (i, w) in windows.enumerated() where cursor.x > w.frame.minX && cursor.x < w.frame.maxX {
            guard let p = piles[w.id] else { continue }
            let lx = cursor.x - w.frame.minX
            let hh = p.height(at: lx)
            let top = w.frame.maxY + (p.snow?.surface(at: lx, lane: 1) ?? hh)
            if cursor.y >= w.frame.maxY - 2 && cursor.y <= top + 4 {
                if windows[..<i].contains(where: { $0.frame.contains(CGPoint(x: cursor.x, y: w.frame.maxY + 1)) }) { continue }
                return (w.id, lx, hh)
            }
        }
        let fh = floorPile.height(at: cursor.x)
        if let snow = floorPile.snow { return snow.lane(at: cursor.x, y: cursor.y - floorBase) == nil ? nil : (0, cursor.x, fh) }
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
                let b = RollBall(surface: hit.id, lx: hit.lx + dir * 6, r: 4)
                b.vx = cvx * 0.5
                if let pl = pile(of: hit.id) { b.area += pl.take(at: b.lx, radius: 6, depth: 3) * 0.8 }
                addChild(b.node)
                rolls.append(b)
                rollCool = 0.5
            }
        }
        // two good ones that meet make a snowman: the smaller hops up. A little one just packs into the other
        for small in rolls where !small.airborne && !small.held && small.r >= Snowman.least {
            let on: (x: CGFloat, r: CGFloat, top: CGPoint)?
            if let o = rolls.first(where: { $0 !== small && !$0.airborne && !$0.held && $0.surface == small.surface && $0.r >= max(small.r, Snowman.least)
                && abs($0.lx - small.lx) < ($0.r + small.r) * 0.9 }) {
                on = (o.lx, o.r, CGPoint(x: o.p.x, y: o.p.y + o.r * 0.76 + small.r * 0.70))
                o.vx = 0
                o.untouched = 0
            } else if let m = men.first(where: { !$0.falling && $0.balls.count < Snowman.most && $0.surface == small.surface && abs($0.lx - small.lx) < ($0.balls[0].r + small.r) * 0.9 }) {
                on = (m.lx, m.balls[0].r, m.seat(r: small.r))
            } else { on = nil }
            guard let on else { continue }
            let time: CGFloat = 0.46
            launch(small, vel: .zero)
            small.vx = (on.top.x - small.p.x) / time
            small.vy = (on.top.y - small.p.y) / time + 450 * time
            small.hopping = true
        }
        // two that meet pack into one
        for (a, b) in zip(rolls, rolls.indices).flatMap({ a, i in rolls[(i + 1)...].map { (a, $0) } })
        where !a.airborne && !b.airborne && !a.held && !b.held && min(a.r, b.r) < Snowman.least && a.surface == b.surface && a.area > 0 && b.area > 0 && abs(a.lx - b.lx) < (a.r + b.r) * 0.75 {
            let (big, small) = a.area >= b.area ? (a, b) : (b, a)
            big.vx = (big.vx * big.area + small.vx * small.area) / (big.area + small.area)
            big.area = min(.pi * 34 * 34, big.area + small.area)
            big.untouched = 0
            small.area = 0
            small.node.removeFromParent()
        }
        rolls.removeAll { $0.area <= 0 }
        var i = 0
        while i < rolls.count {
            let b = rolls[i]
            var r = b.r
            var remove = false
            if b.held {
                // held over another ball it is drawn to its place on top
                let place = seat(for: b, at: cursor)
                b.pull += ((place == nil ? 0 : 1) - b.pull) * (1 - exp(-14 * dt))
                if let place { b.p = CGPoint(x: cursor.x + (place.at.x - cursor.x) * b.pull * 0.9, y: cursor.y + (place.at.y - cursor.y) * b.pull * 0.9) }
                else { b.p = cursor }
                b.spin += cursorVel.dx / max(3, r) * dt * 0.5
                b.node.position = b.p
                b.show()
                i += 1
                continue
            }
            if b.airborne {
                b.flightT += dt
                // a thrown snowball can hit a friend
                if b.flightT > 0.05, !b.hopping, let c = critters.values.first(where: { !$0.isGone && hypot($0.x - b.p.x, $0.y + $0.kind.height * 0.5 * $0.scaleK - b.p.y) < r + $0.kind.halfWidth * $0.scaleK }) {
                    c.hit(by: nil, rally: 0, from: CGPoint(x: b.p.x - b.vx * 0.05, y: b.p.y), world: self)
                    burst(at: b.p, count: Int(10 + r), speed: 180)
                    remove = true
                }
                if let m = men.first(where: { !$0.falling && $0.contains(b.p, slack: r * 0.6) }), hypot(b.vx, b.vy) > 620 {
                    m.collapse(toward: b.vx >= 0 ? 1 : -1)
                    burst(at: b.p, count: Int(10 + r), speed: 170)
                    remove = true
                } else if b.vy < 0, b.flightT > 0.05, hypot(b.vx, b.vy) < 620, let place = seat(for: b, at: b.p), b.p.y < place.at.y + 4 {
                    set(b, on: place)
                    i = 0
                    continue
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
                        b.hopping = false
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
            b.node.position = b.p
            b.show()
            i += 1
        }
    }

    // MARK: - Clicks

    func beginPress(at p: CGPoint, time: TimeInterval, inFront: Bool) {
        if !inFront, let b = rolls.first(where: { !$0.airborne && hypot($0.p.x - p.x, $0.p.y - p.y) < $0.r + 6 }) {
            // pick the snowball up: it lifts in front of everything and follows the cursor
            b.held = true
            b.airborne = true
            b.hopping = false
            heldBall = b
            b.node.removeFromParent()
            b.node.zPosition = 60
            front.addChild(b.node)
            burst(at: CGPoint(x: b.p.x, y: b.p.y - b.r), count: 6, speed: 70)
            return
        }
        if !inFront, hovered == nil, let m = men.first(where: { !$0.falling && $0.contains(p) }) { manPress = (m, p); return }
        let candidate = critters.values.filter {
            !$0.root.isHidden && $0.inFront == inFront && $0.hitRect.insetBy(dx: -3, dy: -3).contains(p)
        }.max { $0.root.zPosition < $1.root.zPosition }
        if let c = candidate { press = FriendPress(friend: c, point: p, time: time, startedInFront: inFront) }
    }

    func drag(to point: CGPoint, time: TimeInterval) {
        if let (m, start) = manPress, hypot(point.x - start.x, point.y - start.y) > 7 {
            // pulled rather than tapped: the head comes off in the hand
            manPress = nil
            let b = loose(m.lift(), from: m, at: point)
            b.held = true
            b.airborne = true
            b.node.zPosition = 60
            front.addChild(b.node)
            heldBall = b
            if m.balls.count == 1 {
                let foot = m.foot, rest = loose(m.lift(), from: m, at: foot)
                addChild(rest.node)
                remove(m)
            }
        }
        guard let press else { return }
        press.sample(point, at: time)
        if press.dragging {
            press.friend.moveHeld(to: CGPoint(x: point.x - press.offset.x, y: point.y - press.offset.y), in: self)
        }
    }

    func endPress(at p: CGPoint, time: TimeInterval, trick: Bool = false) {
        if let press {
            drag(to: p, time: time)
            let c = press.friend
            if press.dragging {
                c.letGo(velocity: press.velocity, in: self)
            } else if winter && !trick && c.mode != .placed {
                c.hit(by: nil, rally: 0, from: CGPoint(x: p.x + (p.x >= c.x ? 30 : -30), y: p.y), world: self)
            } else {
                c.play(in: self)
            }
            self.press = nil
            return
        }
        if let m = manPress?.man {
            manPress = nil
            m.collapse(toward: p.x > m.foot.x ? -1 : 1)
            return
        }
        guard let b = heldBall else { return }
        if hypot(cursorVel.dx, cursorVel.dy) < 700, let place = seat(for: b, at: p) { set(b, on: place); return }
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
        guard let b = rolls.first(where: { !$0.airborne && $0.surface == c.surface && abs($0.p.x - c.x) < $0.r + c.kind.halfWidth * c.scaleK + 18 }) else { return false }
        let dir: CGFloat = b.p.x >= c.x ? 1 : -1
        b.vx = dir * .random(in: 180...280)
        b.untouched = 0
        poof(at: CGPoint(x: b.p.x - dir * b.r, y: b.p.y - b.r * 0.8), count: 4)
        return true
    }
}
