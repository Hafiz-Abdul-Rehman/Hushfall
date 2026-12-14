import SpriteKit

enum Mode { case idle, walk, windup, recover, hit, shake, angry, laugh, cheer, sleep, wake, wave, giggle, gone }
enum Expression { case normal, happy, shocked, angry, sneaky, sleep, whee, oops }

/// A living character: physics, behaviour and Pixar-style secondary motion
/// (squash and stretch, anticipation, follow-through, blinking, breathing).
final class Critter {
    let rig: Rig
    let root = SKNode()
    private let flip = SKNode(), body = SKNode(), head = SKNode()
    private var parts: [String: SKSpriteNode] = [:]
    private let eyeTex, happyTex, sleepTex: SKTexture
    private var mouthTex: [Mouth: SKTexture] = [:]
    private var eyeBase: [String: CGPoint] = [:]
    private var eyeSize: CGSize = .zero
    private var arcSize: CGSize = .zero

    var x: CGFloat = 0, y: CGFloat = 0, vx: CGFloat = 0, vy: CGFloat = 0
    var onGround = false
    var surface: UInt32 = 0
    private var surfaceOffset: CGFloat = 0
    private var lastTop: CGFloat = 0
    var facing: CGFloat = 1
    private var flipS: CGFloat = 1
    private(set) var mode: Mode = .idle
    private var modeT: CGFloat = 0, modeLen: CGFloat = 2
    private var targetX: CGFloat?
    private var hopCool: CGFloat = 0
    private var phase: CGFloat = 0
    private var squash: CGFloat = 0, squashV: CGFloat = 0
    private var lean: CGFloat = 0
    private var blinkIn: CGFloat = 2, blinkT: CGFloat = -1
    private(set) var airT: CGFloat = 0
    var scaleK: CGFloat = 1
    var lookAt: CGPoint?
    private var flash: (Expression, CGFloat)?
    private var lastX: CGFloat = 0
    private var velX: CGFloat = 0
    private let seed = CGFloat.random(in: 0...100)

    // snowball fights
    private weak var foe: Critter?
    private var aimPoint: CGPoint?
    var rally = 0
    var rallyLimit = 3
    private weak var revengeOn: Critter?
    private var revengeAtCursor = false
    var lockT: CGFloat = 0
    private var giggleCool: CGFloat = 0
    private var zzzT: CGFloat = 0
    private var goneT: CGFloat = 0
    var leaving = false

    private var armF: CGFloat = 0, armFV: CGFloat = 0, armB: CGFloat = 0, armBV: CGFloat = 0
    private var armRestF: CGFloat = 0, armRestB: CGFloat = 0
    private struct DangleState { let node: SKSpriteNode; let rest: CGFloat; var a: CGFloat; var v: CGFloat; let sign: CGFloat; let k: CGFloat }
    private var dangles: [DangleState] = []
    private var feetBase: [String: CGPoint] = [:]

    init(rig: Rig, z: CGFloat) {
        self.rig = rig
        eyeTex = Paint.texture(rig.eyeOpen)
        happyTex = Paint.texture(rig.eyeHappy)
        sleepTex = Paint.texture(rig.eyeSleep)
        for (k, v) in rig.mouths { mouthTex[k] = Paint.texture(v) }
        root.zPosition = z
        root.addChild(flip)
        flip.addChild(body)
        head.position = rig.headPivot
        body.addChild(head)
        for p in rig.parts {
            let s = SKSpriteNode(texture: Paint.texture(p.image), size: p.size)
            s.anchorPoint = p.anchor
            s.zRotation = p.rot
            s.zPosition = p.z
            if p.hidden { s.alpha = 0 }
            if p.name == "shadow" {
                s.position = p.pos
                root.addChild(s)
            } else if p.onHead {
                s.position = CGPoint(x: p.pos.x - rig.headPivot.x, y: p.pos.y - rig.headPivot.y)
                head.addChild(s)
            } else {
                s.position = p.pos
                body.addChild(s)
            }
            parts[p.name] = s
        }
        armRestF = parts["armF"]?.zRotation ?? 0
        armRestB = parts["armB"]?.zRotation ?? 0
        armF = armRestF; armB = armRestB
        for d in rig.dangles {
            if let n = parts[d.name] { dangles.append(DangleState(node: n, rest: n.zRotation, a: n.zRotation, v: 0, sign: d.hanging ? 1 : -1, k: d.stiffness)) }
        }
        for n in ["eyeL", "eyeR", "browL", "browR"] { if let s = parts[n] { eyeBase[n] = s.position } }
        for n in ["footL", "footR"] { if let s = parts[n] { feetBase[n] = s.position } }
        eyeSize = parts["eyeL"]?.size ?? .zero
        arcSize = CGSize(width: CGFloat(rig.eyeHappy.width) / Paint.scale, height: CGFloat(rig.eyeHappy.height) / Paint.scale)
        blinkIn = .random(in: 1...4)
    }

    // MARK: - Geometry

    var hitRect: CGRect {
        CGRect(x: x - rig.halfWidth * scaleK, y: y, width: rig.halfWidth * 2 * scaleK, height: rig.height * scaleK * 0.92)
    }
    var facePoint: CGPoint { CGPoint(x: x + rig.face.x * facing * scaleK, y: y + rig.face.y * scaleK) }
    private var handPoint: CGPoint { CGPoint(x: x + rig.hand.x * 0.6 * facing * scaleK, y: y + rig.height * 0.78 * scaleK) }
    var isGone: Bool { mode == .gone }
    var available: Bool { onGround && (mode == .idle || mode == .walk) && lockT <= 0 && !leaving }
    var isSleeping: Bool { mode == .sleep }

    private func set(_ m: Mode, for len: CGFloat = 0) { mode = m; modeT = 0; modeLen = len }
    private func flashFace(_ e: Expression, _ t: CGFloat) { flash = (e, t) }

    // MARK: - Commands from the world

    func dropIn(x: CGFloat, top: CGFloat) {
        self.x = x; y = top + 40; lastX = x
        vx = .random(in: -30...30); vy = -40
        onGround = false; airT = 0
        root.isHidden = false
        set(.idle, for: .random(in: 1...2))
    }

    func startThrow(at f: Critter, rally r: Int) {
        foe = f; aimPoint = nil; rally = r
        facing = f.x >= x ? 1 : -1
        targetX = nil
        set(.windup)
        f.lockT = 1.8
    }

    func startThrow(atPoint p: CGPoint) {
        foe = nil; aimPoint = p
        facing = p.x >= x ? 1 : -1
        targetX = nil
        set(.windup)
    }

    func hit(by t: Critter?, rally r: Int, from p: CGPoint, world w: SnowScene) {
        guard mode != .gone else { return }
        facing = p.x >= x ? 1 : -1
        set(.hit)
        squash = 0.24
        lean = 0.32
        if let s = parts["splat"] {
            s.removeAllActions()
            s.alpha = 1
            s.setScale(0.35)
            s.run(.scale(to: 1, duration: 0.09))
        }
        w.burst(at: facePoint, count: 16, speed: 170)
        if let t = t {
            if r < t.rallyLimit {
                revengeOn = t; revengeAtCursor = false; rally = r + 1
                t.cheer()
            } else {
                revengeOn = nil; revengeAtCursor = false
                t.laugh()
            }
            w.maybeJoin(against: t, except: self)
        } else {
            revengeOn = nil
            revengeAtCursor = true
        }
    }

    func cheer() { if mode == .recover || mode == .idle { set(.cheer, for: 0.9); squash = -0.18 } }
    func laugh() { if mode != .gone && mode != .hit && mode != .shake { set(.laugh, for: 2.4) } }
    func missed() { if mode == .recover { flashFace(.oops, 0.9) } }

    func sleep() { if available { set(.sleep); zzzT = 0.6; targetX = nil } }
    func wake() { if mode == .sleep { set(.wake); squash = -0.22 } }
    func giggle() {
        if mode == .sleep { wake(); return }
        guard onGround, mode == .idle || mode == .walk, giggleCool <= 0 else { return }
        giggleCool = 2.2
        targetX = nil
        set(.giggle, for: 1.1)
        squash = -0.14
    }

    func leave() {
        leaving = true
        if mode == .gone { root.removeFromParent() }
        else { root.run(.sequence([.group([.fadeOut(withDuration: 0.4), .scale(to: 0.6, duration: 0.4)]), .removeFromParent()])) }
    }

    private func vanish() {
        set(.gone)
        goneT = .random(in: 2...6)
        root.isHidden = true
        onGround = false
    }

    // MARK: - Update

    func update(_ dt: CGFloat, _ w: SnowScene) {
        modeT += dt; hopCool -= dt; lockT -= dt; giggleCool -= dt
        phase += dt
        if let f = flash { flash = f.1 - dt > 0 ? (f.0, f.1 - dt) : nil }
        if mode == .gone {
            goneT -= dt
            if goneT <= 0 && !leaving { w.dropIn(self) }
            return
        }
        physics(dt, w)
        if mode == .gone { return }
        behave(dt, w)
        if onGround, surface != 0, let win = w.window(surface) { surfaceOffset = x - win.frame.minX }
        velX = velX * 0.8 + ((x - lastX) / max(dt, 0.001)) * 0.2
        lastX = x
        animate(dt, w)
    }

    private func physics(_ dt: CGFloat, _ w: SnowScene) {
        if onGround {
            if surface == 0 {
                y = w.floorY(at: x)
                if x < -40 || x > w.size.width + 40 { vanish(); return }
            } else if let win = w.window(surface) {
                let wantX = win.frame.minX + surfaceOffset
                let dx = wantX - x, dy = win.frame.maxY - lastTop
                if hypot(dx, dy) > 9 {
                    onGround = false
                    let inv = 1 / max(dt, 1.0 / 120)
                    vx = max(-420, min(420, dx * inv * 0.35))
                    vy = min(520, max(0, dy * inv * 0.4) + 120)
                    flashFace(.shocked, 0.9)
                } else {
                    x = wantX
                    y = w.groundY(onWindow: win, at: x)
                }
                lastTop = win.frame.maxY
                if onGround && (x < win.frame.minX - 1 || x > win.frame.maxX + 1) {
                    onGround = false; vy = 30; vx = facing * 40
                }
            } else {
                onGround = false
            }
        }
        if !onGround {
            airT += dt
            let prevY = y
            vy = max(vy - 980 * dt, -900)
            x += vx * dt
            y += vy * dt
            if vy <= 0, let land = w.landing(from: prevY, to: y, x: x) {
                y = land.y
                surface = land.id
                if land.id != 0, let win = w.window(land.id) { surfaceOffset = x - win.frame.minX; lastTop = win.frame.maxY }
                onGround = true
                let impact = min(0.34, -vy / 1500)
                squash = max(squash, impact)
                squashV = 0
                if airT > 0.4 { w.poof(at: CGPoint(x: x, y: y), count: Int(6 + impact * 30)) }
                for i in dangles.indices { dangles[i].v += CGFloat.random(in: -3...3) - 4 * dangles[i].sign }
                airT = 0; vx = 0; vy = 0
            }
            if y < -150 || x < -150 || x > w.size.width + 150 { vanish() }
        }
    }

    private func pickTarget(_ w: SnowScene) {
        if surface == 0 {
            // from the ground: sometimes leap up onto a window, sometimes wander off-screen
            if CGFloat.random(in: 0...1) < 0.35, let jump = w.windowToJump(from: CGPoint(x: x, y: y), reach: 170 * scaleK) {
                let g: CGFloat = 980
                let dy = jump.y - y + 26 * scaleK
                let v0 = sqrt(2 * g * max(dy, 20))
                let tUp = v0 / g
                let tDown = sqrt(2 * (v0 * v0 / (2 * g) - (jump.y - y)) / g)
                vx = (jump.x - x) / max(0.2, tUp + tDown)
                vy = v0
                facing = vx >= 0 ? 1 : -1
                onGround = false
                squash = -0.2
                set(.idle, for: .random(in: 1.5...3))
                return
            }
            let r = CGFloat.random(in: 0...1)
            if r < 0.12 { targetX = Bool.random() ? -80 : w.size.width + 80 }
            else { targetX = .random(in: 40...max(41, w.size.width - 40)) }
        } else if let win = w.window(surface) {
            let r = CGFloat.random(in: 0...1)
            if r < 0.18 { targetX = Bool.random() ? win.frame.minX - 30 : win.frame.maxX + 30 }
            else { targetX = .random(in: (win.frame.minX + 14)...max(win.frame.minX + 15, win.frame.maxX - 14)) }
        }
    }

    private func hop(_ up: CGFloat, _ side: CGFloat) {
        vy = up * sqrt(scaleK)
        vx = side * scaleK
        onGround = false
        squash = -0.13
    }

    private func behave(_ dt: CGFloat, _ w: SnowScene) {
        switch mode {
        case .idle:
            if lockT > 0 { break }
            if modeT > modeLen && onGround { pickTarget(w); if targetX != nil { set(.walk) } }
            else if onGround && CGFloat.random(in: 0...1) < dt * 0.2 { facing *= -1 }
        case .walk:
            if lockT > 0 { targetX = nil; set(.idle, for: 1); break }
            guard let tx = targetX else { set(.idle, for: .random(in: 1.5...4)); break }
            guard onGround else { break }
            let dir: CGFloat = tx > x ? 1 : -1
            facing = dir
            if abs(tx - x) < 5 { targetX = nil; set(.idle, for: .random(in: 2...6)); break }
            switch rig.kind {
            case .pebble: x += dir * 38 * scaleK * dt
            case .button: if hopCool <= 0 { hop(200, dir * 72); hopCool = 0.14 }
            case .puff: if hopCool <= 0 { hop(250, dir * 100); hopCool = 0.3 }
            }
        case .windup:
            if let f = foe { facing = f.x >= x ? 1 : -1 }
            if modeT >= 0.55 { release(w) }
        case .recover:
            if modeT >= 0.8 { set(.idle, for: .random(in: 1...3)) }
        case .hit:
            if modeT >= 0.8 {
                set(.shake)
                w.shedFace(of: self)
            }
        case .shake:
            if modeT >= 0.6 {
                if revengeOn != nil || revengeAtCursor { set(.angry) } else { set(.laugh, for: 2.4) }
            }
        case .angry:
            if modeT >= 0.5 {
                if revengeAtCursor { startThrow(atPoint: w.cursor) }
                else if let f = revengeOn, !f.isGone { startThrow(at: f, rally: rally) }
                else { set(.idle, for: 1) }
                revengeOn = nil; revengeAtCursor = false
            }
        case .laugh, .cheer, .giggle, .wave:
            if modeT >= modeLen { set(.idle, for: .random(in: 1...3)) }
        case .sleep:
            zzzT -= dt
            if zzzT <= 0 {
                zzzT = 1.8
                w.zzz(at: CGPoint(x: x + facing * 8 * scaleK, y: y + rig.height * 0.92 * scaleK))
            }
        case .wake:
            if modeT > 0.6 { set(.wave, for: 1.5) }
        case .gone:
            break
        }
    }

    private func release(_ w: SnowScene) {
        let target: CGPoint
        if let f = foe, !f.isGone { target = f.facePoint }
        else if let p = aimPoint { target = p }
        else { set(.idle, for: 1); return }
        w.throwSnowball(from: handPoint, to: target, by: self, at: foe, rally: rally, toPoint: foe == nil)
        squash = -0.16
        armF = armRestF - 0.4
        set(.recover)
    }

    // MARK: - Animation

    private func spring(_ v: inout CGFloat, _ vel: inout CGFloat, to t: CGFloat, k: CGFloat, c: CGFloat, dt: CGFloat) {
        vel += (-(v - t) * k - vel * c) * dt
        v += vel * dt
    }

    private func animate(_ dt: CGFloat, _ w: SnowScene) {
        let k = scaleK
        root.position = CGPoint(x: x, y: y)
        // a quick turn: the body narrows a little as it swings round, never to a sliver
        flipS += (facing - flipS) * min(1, dt * 24)
        if abs(flipS - facing) < 0.02 { flipS = facing }
        let turnSide: CGFloat = flipS == 0 ? facing : (flipS < 0 ? -1 : 1)
        flip.xScale = turnSide * max(0.55, abs(flipS)) * k
        flip.yScale = k
        if let sh = parts["shadow"] {
            sh.setScale(k)
            sh.alpha += ((onGround ? 1 : 0.15) - sh.alpha) * min(1, dt * 10)
        }

        // squash & stretch with springy overshoot
        var sqT: CGFloat = 0
        if mode == .sleep { sqT = 0.07 }
        if mode == .windup { sqT = 0.13 * min(1, modeT / 0.35) }
        if mode == .angry { sqT = 0.06 + abs(sin(modeT * 18)) * 0.04 }
        squashV += (-(squash - sqT) * 280 - squashV * 12) * dt
        squash += squashV * dt
        var breathe = sin(phase * (mode == .sleep ? 1.5 : 2.4) + seed) * (mode == .sleep ? 0.035 : 0.014)
        if mode == .laugh || mode == .cheer { breathe += abs(sin(modeT * 15)) * 0.07 }
        if !onGround { breathe -= min(0.08, abs(vy) / 6000) }
        body.yScale = 1 - squash + breathe
        body.xScale = 1 + squash * 0.7 - breathe * 0.5

        // lean
        var leanT: CGFloat = 0
        switch mode {
        case .windup: leanT = 0.2 * min(1, modeT / 0.35)
        case .recover: leanT = -0.14 * max(0, 1 - modeT / 0.3)
        case .hit: leanT = 0.24
        case .giggle: leanT = sin(modeT * 26) * 0.11
        case .laugh: leanT = 0.06 + sin(modeT * 9) * 0.12
        case .cheer: leanT = sin(modeT * 20) * 0.06
        case .angry: leanT = -0.07
        case .sleep: leanT = 0.05
        default:
            if rig.kind == .pebble && mode == .walk && onGround { leanT = sin(phase * 10) * 0.14 }
            if !onGround { leanT = max(-0.25, min(0.25, -velX * facing * 0.0006)) }
        }
        lean += (leanT - lean) * min(1, dt * 14)
        body.zRotation = lean

        // head
        if mode == .shake {
            head.zRotation = sin(modeT * 44) * 0.27 * max(0, 1 - modeT / 0.6)
        } else {
            var hT: CGFloat = 0
            if mode == .sleep { hT = 0.14 + sin(phase * 1.5) * 0.03 }
            else if mode == .idle { hT = sin(phase * 0.7 + seed) * 0.05 }
            else if mode == .laugh { hT = 0.1 + sin(modeT * 15) * 0.05 }
            head.zRotation += (hT - head.zRotation) * min(1, dt * 10)
        }

        // arms (anticipation → snap → follow-through)
        var fT = armRestF, bT = armRestB
        switch mode {
        case .windup: fT = armRestF + 2.3 * min(1, modeT / 0.3); bT = armRestB - 0.45
        case .recover: fT = armRestF - 0.45
        case .wave: fT = armRestF + 1.6 + sin(modeT * 14) * 0.45
        case .cheer, .laugh: fT = armRestF + 1.3 + sin(modeT * 12) * 0.25; bT = armRestB - 1.3 - sin(modeT * 12) * 0.25
        case .hit: fT = armRestF + 1.0; bT = armRestB - 1.0
        case .giggle: fT = armRestF + 0.5; bT = armRestB - 0.5
        case .sleep: fT = armRestF - 0.2; bT = armRestB + 0.2
        case .angry: fT = armRestF - 0.3 + sin(modeT * 30) * 0.1; bT = armRestB + 0.3
        default:
            if !onGround && airT > 0.15 { fT = armRestF + 1.4; bT = armRestB - 1.4 }
            else if mode == .walk {
                let s = sin(phase * 10) * 0.3
                fT += s; bT += s
            }
        }
        let armK: CGFloat = mode == .recover ? 520 : 260
        spring(&armF, &armFV, to: fT, k: armK, c: 16, dt: dt)
        spring(&armB, &armBV, to: bT, k: 260, c: 16, dt: dt)
        parts["armF"]?.zRotation = armF
        parts["armB"]?.zRotation = armB

        // feet
        for (n, base) in feetBase {
            guard let f = parts[n] else { continue }
            var lift: CGFloat = 0
            if mode == .walk && onGround && rig.kind == .pebble {
                lift = max(0, sin(phase * 10 + (n == "footL" ? 0 : .pi))) * 2.2
            }
            if !onGround { lift = -0.8 }
            f.position = CGPoint(x: base.x, y: base.y + lift)
        }

        // follow-through on scarves, ears and pom-poms
        let windLocal = w.windNow * facing
        let vLocal = velX * facing
        for i in dangles.indices {
            let d = dangles[i]
            let drive = max(-0.9, min(0.9, d.sign * (windLocal * 0.005 - vLocal * 0.004) + (onGround ? 0 : d.sign * vy * 0.0006)))
            let flutter = sin(phase * 7 + CGFloat(i)) * min(0.12, abs(w.windNow) * 0.0012)
            var a = d.a, v = d.v
            spring(&a, &v, to: d.rest + drive + flutter, k: d.k, c: 5, dt: dt)
            dangles[i].a = a; dangles[i].v = v
            d.node.zRotation = a
        }

        applyFace(dt)
    }

    private func applyFace(_ dt: CGFloat) {
        var e: Expression = .normal
        switch mode {
        case .windup, .recover: e = .sneaky
        case .hit: e = .shocked
        case .angry: e = .angry
        case .laugh, .cheer, .giggle, .wave: e = .happy
        case .sleep: e = .sleep
        case .wake: e = .shocked
        default: if !onGround && airT > 0.35 { e = .whee }
        }
        if let f = flash, mode == .idle || mode == .walk || mode == .recover { e = f.0 }

        blinkIn -= dt
        if blinkIn <= 0 {
            blinkT = 0
            blinkIn = CGFloat.random(in: 0...1) < 0.2 ? 0.3 : .random(in: 2...5.5)
        }
        var lid: CGFloat = 1
        if blinkT >= 0 {
            blinkT += dt
            let b = blinkT / 0.15
            lid = b < 1 ? max(0.08, abs(1 - 2 * b)) : 1
            if b >= 1 { blinkT = -1 }
        }
        var look: CGFloat = 0
        if let p = lookAt { look = max(-1, min(1, (p.x - x) * facing / 160)) * 0.7 }

        let open = e != .happy && e != .sleep
        for n in ["eyeL", "eyeR"] {
            guard let s = parts[n], let base = eyeBase[n] else { continue }
            if open {
                if s.texture !== eyeTex { s.texture = eyeTex; s.size = eyeSize }
                var sx: CGFloat = 1, sy: CGFloat = 1
                switch e {
                case .shocked: sx = 1.22; sy = 1.32
                case .whee: sx = 1.1; sy = 1.18
                case .sneaky: sy = 0.6
                case .angry: sy = 0.78
                case .oops: sy = 0.9
                default: break
                }
                s.xScale = sx
                s.yScale = sy * lid
                s.position = CGPoint(x: base.x + look, y: base.y)
            } else {
                let tex = e == .sleep ? sleepTex : happyTex
                if s.texture !== tex { s.texture = tex; s.size = arcSize }
                s.xScale = 1; s.yScale = 1
                s.position = base
            }
        }
        let m: Mouth
        switch e {
        case .happy, .sneaky: m = .grin
        case .shocked, .whee: m = .open
        case .angry, .oops: m = .flat
        default: m = .smile
        }
        if let mt = mouthTex[m], let mouth = parts["mouth"], mouth.texture !== mt { mouth.texture = mt }

        var bAlpha: CGFloat = 0, bL: CGFloat = 0, bR: CGFloat = 0, bY: CGFloat = 0
        switch e {
        case .angry: bAlpha = 1; bL = -0.42; bR = 0.42; bY = -0.4
        case .sneaky: bAlpha = 1; bL = 0.12; bR = 0.32; bY = 0.2
        case .shocked: bAlpha = 1; bL = 0.14; bR = -0.14; bY = 1.8
        case .oops: bAlpha = 1; bL = 0.28; bR = -0.28; bY = 0.9
        default: break
        }
        for (n, r) in [("browL", bL), ("browR", bR)] {
            guard let s = parts[n], let base = eyeBase[n] else { continue }
            s.alpha += (bAlpha - s.alpha) * min(1, dt * 14)
            s.zRotation += (r - s.zRotation) * min(1, dt * 14)
            s.position = CGPoint(x: base.x + look, y: base.y + bY)
        }
        let blush: CGFloat = e == .happy ? 1 : 0.75
        parts["cheekL"]?.alpha = blush
        parts["cheekR"]?.alpha = blush
        if let s = parts["splat"] {
            if mode == .shake { s.alpha = max(0, s.alpha - dt * 2.4) }
            else if mode != .hit { s.alpha = 0 }
        }
    }
}
