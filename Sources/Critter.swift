import SpriteKit

enum Mode { case idle, walk, windup, recover, hit, shake, angry, laugh, cheer, sleep, wake, wave, giggle, gone, catchFlake, dance, slide, held, placed, bruised, trick, petted }
enum Expression { case normal, happy, shocked, angry, sneaky, sleep, whee, oops }

/// A living character: physics, behaviour and Pixar-style secondary motion
/// (squash and stretch, anticipation, follow-through, blinking, breathing).
final class Critter {
    let kind: Kind
    let root = SKNode()
    private let shadow: SKSpriteNode
    private var headTilt: CGFloat = 0
    // where the head is turned; the eyes get there first
    private var headYaw: CGFloat = 0, headYawV: CGFloat = 0, headPitch: CGFloat = 0, headPitchV: CGFloat = 0
    private var glance = CGPoint.zero, glanceIn: CGFloat = 1
    private var flipV: CGFloat = 0
    private var lids: CGFloat = 1
    // being held: the body hangs from the hand and swings
    private var swing: CGFloat = 0, swingV: CGFloat = 0, grab: CGFloat = 0, lastVelX: CGFloat = 0
    // being petted
    private var rubbed: CGFloat = 0, rubSide: CGFloat = 0, heartIn: CGFloat = 0
    // a leaf that landed on the head
    private var worn: (leaf: RestingLeaf, node: SKNode, left: CGFloat)?
    private var wornCool: CGFloat = 4
    private var visiting = false
    private var eyeOpen: CGFloat = 1
    private(set) var tossed = false
    var inFront: Bool { mode == .held || mode == .placed || tossed || mode == .bruised }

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
    var scaleK: CGFloat = 1 { didSet { if abs(scaleK - oldValue) > 0.001 { puppet.resize(scaleK) } } }
    /// The character as a real little 3D toy.
    let puppet: Puppet
    private var pose = Pose()
    private var splatA: CGFloat = 0
    private var yawAmt: CGFloat = 0.4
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
    private struct DangleState {
        let name: String
        let sign: CGFloat
        let k: CGFloat
        var a: CGFloat = 0
        var v: CGFloat = 0
    }
    private var dangles: [DangleState] = []

    // locomotion: hops have anticipation (crouch), a clean arc, a squashy landing and a little rest
    private enum HopPhase { case none, crouch, air, rest }
    private var hopPhase: HopPhase = .none
    private var hopT: CGFloat = 0, hopDur: CGFloat = 0.3, hopH: CGFloat = 0, hopDX: CGFloat = 0, hopDir: CGFloat = 0
    private var hopP: CGFloat = 0
    private var lift: CGFloat = 0, prevLift: CGFloat = 0, liftV: CGFloat = 0
    private var crouch: CGFloat = 0
    private var walkV: CGFloat = 0, waddle: CGFloat = 0, bob: CGFloat = 0
    private var pendingJump: CGVector?
    private weak var greetTarget: Critter?
    private var kickPlan = false
    private var slideV: CGFloat = 0
    private var sprayT: CGFloat = 0
    private var noticeCool: CGFloat = 0
    private var jumpIn: CGFloat = 0

    init(kind: Kind, z: CGFloat) {
        self.kind = kind
        puppet = Puppet(kind: kind)
        let size = CGSize(width: kind.halfWidth * 2.6, height: 8)
        shadow = SKSpriteNode(texture: Paint.texture(Art.shadow(size)), size: size)
        root.zPosition = z
        root.addChild(shadow)
        let model = puppet.makeNode(scale: 1)
        model.zPosition = 1
        root.addChild(model)
        switch kind {
        case .button, .pebble:
            dangles.append(DangleState(name: "scarfTail", sign: 1, k: 45))
            if kind == .button { dangles.append(DangleState(name: "pom", sign: -1, k: 70)) }
        case .puff, .maple, .mochi:
            dangles = [DangleState(name: "earL", sign: -1, k: 36), DangleState(name: "earR", sign: -1, k: 40)]
            if kind == .maple { dangles.append(DangleState(name: "tail", sign: -1, k: 32)) }
        }
        blinkIn = .random(in: 1...4)
    }

    // MARK: - Geometry

    var hitRect: CGRect {
        CGRect(x: x - kind.halfWidth * scaleK, y: y + lift + bob, width: kind.halfWidth * 2 * scaleK, height: kind.height * scaleK)
    }
    // Include the silhouette of accessories, the swept tail, and the horizontal belly slide.
    var clearance: CGFloat {
        if kind == .pebble && (mode == .slide || mode == .trick || abs(lean) > 0.45) { return 51 * scaleK }
        switch kind {
        case .button: return 29 * scaleK
        case .maple: return 35 * scaleK
        case .pebble: return 25 * scaleK
        default: return 23 * scaleK
        }
    }

    func avoidOverlap(at newX: CGFloat, in world: SnowScene) {
        let delta = newX - x
        guard abs(delta) > 0.001 else { return }
        x = newX
        lastX = x
        if onGround {
            if surface == 0 {
                y = world.floorY(at: x)
            } else if let win = world.window(surface) {
                surfaceOffset = x - win.frame.minX
                y = world.groundY(onWindow: win, at: x)
                if x < win.frame.minX || x > win.frame.maxX {
                    onGround = false
                    vy = 0
                }
            }
            if mode == .walk || mode == .slide {
                targetX = nil
                hopPhase = .none
                facing = delta < 0 ? -1 : 1
                set(.idle, for: .random(in: 1.2...3))
            }
        } else if vx * delta < 0 {
            vx *= -0.45
        }
        root.position = CGPoint(x: x, y: y + lift + bob)
    }

    var facePoint: CGPoint { CGPoint(x: x + 2 * facing * scaleK, y: y + lift + kind.faceHeight * scaleK) }
    private var handPoint: CGPoint { CGPoint(x: x + kind.halfWidth * 0.6 * facing * scaleK, y: y + lift + kind.height * 0.78 * scaleK) }
    var isGone: Bool { mode == .gone }
    var available: Bool { onGround && (mode == .idle || mode == .walk) && lockT <= 0 && !leaving }
    var isSleeping: Bool { mode == .sleep }
    private lazy var beat = kind.hashValue & 1 == 0      // friends take turns
    /// Doing something that deserves every frame.
    var isBusy: Bool { !(mode == .idle || mode == .sleep || mode == .gone) || !onGround || hopPhase != .none }

    private func set(_ m: Mode, for len: CGFloat = 0) {
        mode = m; modeT = 0; modeLen = len
        if m != .idle { pendingJump = nil }
        if m != .idle && m != .walk && m != .dance { hopPhase = .none }
    }
    private func flashFace(_ e: Expression, _ t: CGFloat) { flash = (e, t) }

    // MARK: - Commands from the world

    /// The pointer is brushing over this friend. A few gentle strokes and they lean into it.
    func rub(speed: CGFloat, at p: CGPoint, dt: CGFloat) {
        guard speed > 25, !inFront, onGround else { return }
        let side = max(-1, min(1, (p.x - x) / (kind.halfWidth * scaleK)))
        rubSide += (side - rubSide) * min(1, dt * 7)
        guard (p.y - y) / (kind.height * scaleK) > 0.42 else {
            if speed > 420 { giggle() }   // a quick tickle on the tummy
            return
        }
        rubbed = min(1.5, rubbed + dt * min(1.7, speed / 150))
        guard rubbed > 0.4, [.idle, .walk, .wave, .giggle, .sleep, .catchFlake, .cheer].contains(mode), pendingJump == nil else { return }
        targetX = nil
        lockT = 0
        heartIn = 0.25
        set(.petted)
        squash = 0.07
    }

    /// The pointer arrived: look up, sit a little taller.
    func perk() {
        guard available, mode == .idle else { return }
        squash = min(squash, -0.06)
    }

    /// Top of the head, relative to the feet, following every lean and squash.
    private var crown: CGPoint {
        let h = (kind.height - ([.puff: 13, .maple: 9, .mochi: 5][kind] ?? 1)) * scaleK * pose.sy, a = lean * facing + headTilt * facing * 0.4
        return CGPoint(x: -sin(a) * h, y: cos(a) * h)
    }

    func canWear(_ p: CGPoint, from oldY: CGFloat) -> Bool {
        guard worn == nil, wornCool <= 0, onGround, mode == .idle || mode == .sleep || mode == .petted else { return false }
        let top = CGPoint(x: root.position.x + crown.x, y: root.position.y + crown.y)
        return abs(p.x - top.x) < 10 * scaleK && oldY >= top.y && p.y <= top.y
    }

    func wear(_ leaf: RestingLeaf, texture: SKTexture) {
        let plane = SKNode()
        let sprite = SKSpriteNode(texture: texture, size: CGSize(width: leaf.size, height: leaf.size))
        sprite.zRotation = leaf.spin
        plane.yScale = leaf.face
        plane.zRotation = leaf.tilt
        plane.zPosition = 6
        plane.addChild(sprite)
        root.addChild(plane)
        worn = (leaf, plane, .random(in: 3.5...7))
        squash = max(squash, 0.05)
        if mode == .idle { flashFace(.whee, 0.7) }
    }

    private func dropWorn(_ v: CGVector) {
        guard let w = worn else { return }
        world?.shakeOff(w.leaf, at: CGPoint(x: root.position.x + crown.x, y: root.position.y + crown.y + 2), v: v)
        w.node.removeFromParent()
        worn = nil
        wornCool = .random(in: 7...16)
    }

    func pickUp() {
        dropWorn(CGVector(dx: -40 * facing, dy: 60))
        swing = 0
        swingV = 0
        lastVelX = velX
        targetX = nil
        resetFlight()
        set(.held)
        onGround = false
        lift = 0
        bob = 0
        squash = -0.12
        flash = nil
        lockT = 0
    }

    private func resetFlight() {
        tossed = false
        vx = 0
        vy = 0
        airT = 0
    }

    func moveHeld(to point: CGPoint, in world: SnowScene) {
        let inset = kind.halfWidth * scaleK
        x = max(inset, min(world.size.width - inset, point.x))
        y = max(0, min(world.ceiling - kind.height * scaleK, point.y))
        root.position = CGPoint(x: x, y: y)
    }

    func letGo(velocity: CGVector, in world: SnowScene) {
        guard mode == .held else { return }
        lean = swing * facing
        if hypot(velocity.dx, velocity.dy) < 265 {
            if let land = world.landing(from: y + 14, to: y - 14, x: x) {
                settle(on: land, in: world)
                set(.idle, for: 5)
            } else {
                set(.placed)
            }
            squash = 0.12
            flashFace(.happy, 0.7)
            return
        }
        set(.idle, for: 2)
        tossed = true
        vx = max(-1250, min(1250, velocity.dx * 0.85))
        vy = max(-1100, min(1200, velocity.dy * 0.85))
        facing = vx < 0 ? -1 : 1
        flashFace(.shocked, 0.45)
    }

    private func settle(on land: (id: UInt32, y: CGFloat), in world: SnowScene) {
        y = land.y
        surface = land.id
        if let win = world.window(surface) {
            surfaceOffset = x - win.frame.minX
            lastTop = win.frame.maxY
        }
        onGround = true
    }

    func play(in world: SnowScene) {
        guard !tossed, mode != .held, mode != .bruised else { return }
        if mode == .placed {
            set(.idle, for: 2)
            flashFace(.happy, 0.8)
            return
        }
        guard onGround else { return }
        targetX = nil
        hopPhase = .none
        set(.trick, for: 1.55)
        squash = 0.15
        world.poof(at: CGPoint(x: x, y: y), count: 6)
    }

    func weatherChanged() {
        worn?.node.removeFromParent()
        worn = nil
        if [.windup, .recover, .angry, .hit, .shake].contains(mode) {
            set(.idle, for: 1)
            revengeOn = nil
            revengeAtCursor = false
            splatA = 0
        }
    }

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
        guard mode != .gone, !inFront else { return }
        facing = p.x >= x ? 1 : -1
        set(.hit)
        squash = 0.24
        lean = 0.32
        splatA = 1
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

    /// Startled up into the air (the Dock swelling under their feet).
    func bump() {
        guard onGround, !inFront, mode != .gone else { return }
        onGround = false
        vy = .random(in: 240...320)
        vx = .random(in: -90...90)
        airT = 0
        hopPhase = .none
        squash = -0.2
        flashFace(.shocked, 0.8)
    }

    func cheer() { if mode == .recover || mode == .idle { set(.cheer, for: 0.9); squash = -0.18 } }
    func laugh() { if !inFront && mode != .gone && mode != .hit && mode != .shake { set(.laugh, for: 2.4) } }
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

    /// Thunder, close by.
    func startle(from sx: CGFloat) {
        if mode == .sleep { wake(); return }
        guard onGround, !inFront, [.idle, .walk, .catchFlake, .dance, .wave].contains(mode) else { return }
        targetX = nil
        facing = sx >= x ? 1 : -1
        set(.idle, for: .random(in: 1.4...2.6))
        flashFace(.shocked, 1.2)
        vx = 0; vy = .random(in: 120...165)
        onGround = false; airT = 0
        squash = -0.2; squashV = 0
    }

    /// A friend came over to say hi.
    func greeted(by o: Critter) {
        guard available, mode != .walk else { return }
        facing = o.x >= x ? 1 : -1
        targetX = nil
        set(.wave, for: 1.5)
        squash = -0.12
    }

    /// Something exciting rolled past (a snowball the user is rolling).
    func notice(_ p: CGPoint, size: CGFloat) {
        guard noticeCool <= 0, available, mode == .idle else { return }
        noticeCool = 6
        facing = p.x >= x ? 1 : -1
        if size > 10 { set(.cheer, for: 1.1); squash = -0.16 } else { flashFace(.whee, 1.2) }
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

    private weak var world: SnowScene?

    func update(_ dt: CGFloat, _ w: SnowScene) {
        world = w
        modeT += dt; hopCool -= dt; lockT -= dt; giggleCool -= dt; noticeCool -= dt
        phase += dt
        rubbed = max(0, rubbed - dt * 0.75)
        wornCool -= dt
        if let left = worn?.left {
            worn?.left = left - dt
            if left <= 0, mode == .idle || mode == .petted || mode == .walk {
                // a quick shake sends it off again
                dropWorn(CGVector(dx: .random(in: -70...70), dy: .random(in: 90...150)))
                if mode != .petted { giggleCool = 0; giggle() }
            }
        }
        if let f = flash { flash = f.1 - dt > 0 ? (f.0, f.1 - dt) : nil }
        if mode == .gone {
            goneT -= dt
            if goneT <= 0 && !leaving { w.dropIn(self) }
            return
        }
        physics(dt, w)
        if mode == .gone { return }
        if !onGround { hopPhase = .none; pendingJump = nil }
        crouch = 0
        behave(dt, w)
        if onGround, surface != 0, let win = w.window(surface) { surfaceOffset = x - win.frame.minX }
        velX = velX * 0.8 + ((x - lastX) / max(dt, 0.001)) * 0.2
        lastX = x
        animate(dt, w)
    }

    private func physics(_ dt: CGFloat, _ w: SnowScene) {
        if mode == .held || mode == .placed {
            moveHeld(to: CGPoint(x: x, y: y), in: w)
            return
        }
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
            if tossed {
                let edge = kind.halfWidth * scaleK
                if x < edge || x > w.size.width - edge {
                    x = max(edge, min(w.size.width - edge, x))
                    vx *= -0.54
                }
                let top = max(0, w.ceiling - kind.height * scaleK)
                if y > top { y = top; vy = -abs(vy) * 0.4 }
            }
            if vy <= 0, let land = w.landing(from: prevY, to: y, x: x) {
                settle(on: land, in: w)
                if tossed {
                    let hard = -vy > 465 || hypot(vx, vy) > 760
                    tossed = false
                    if hard {
                        set(.bruised, for: 1.65)
                        w.stars(above: self)
                    } else {
                        flashFace(.happy, 0.8)
                    }
                    w.poof(at: CGPoint(x: x, y: y), count: hard ? 12 : 5)
                } else if airT > 0.4 {
                    w.poof(at: CGPoint(x: x, y: y), count: 12)
                }
                let impact = min(0.34, -vy / 1500)
                squash = max(squash, impact)
                squashV = 0
                for i in dangles.indices { dangles[i].v += CGFloat.random(in: -3...3) - 4 * dangles[i].sign }
                airT = 0; vx = 0; vy = 0
            }
            if y < -150 || x < -150 || x > w.size.width + 150 { vanish() }
        }
    }

    private func pickTarget(_ w: SnowScene) {
        greetTarget = nil
        kickPlan = false
        visiting = false
        // the pointer is resting nearby: go and see who it is
        if CGFloat.random(in: 0...1) < 0.45, let p = lookAt, abs(p.x - x) > 60 * scaleK {
            let side: CGFloat = p.x > x ? -1 : 1
            let b = w.surfaceBounds(surface)
            targetX = max(b.lowerBound, min(b.upperBound, p.x + side * (kind.halfWidth + 16) * scaleK))
            visiting = true
            return
        }
        // a snowball lying around is irresistible: go and give it a push
        if CGFloat.random(in: 0...1) < 0.55, let b = w.ballNear(self) {
            let side: CGFloat = b.x > x ? -1 : 1
            let bounds = w.surfaceBounds(surface)
            targetX = max(bounds.lowerBound, min(bounds.upperBound, b.x + side * (b.r + kind.halfWidth * scaleK + 4)))
            kickPlan = true
            return
        }
        if CGFloat.random(in: 0...1) < 0.3, let f = w.nearestFriend(to: self), abs(f.x - x) < 520, abs(f.x - x) > 60 {
            let side: CGFloat = f.x > x ? -1 : 1
            let b = w.surfaceBounds(surface)
            targetX = max(b.lowerBound, min(b.upperBound, f.x + side * (kind.halfWidth + f.kind.halfWidth + 6) * scaleK))
            greetTarget = f
            return
        }
        if surface == 0 {
            // from the ground: sometimes leap up onto a window, sometimes wander off-screen
            if CGFloat.random(in: 0...1) < 0.35, let jump = w.windowToJump(from: CGPoint(x: x, y: y), reach: 170 * scaleK) {
                let g: CGFloat = 980
                let dy = jump.y - y + 26 * scaleK
                let v0 = sqrt(2 * g * max(dy, 20))
                let tUp = v0 / g
                let tDown = sqrt(2 * (v0 * v0 / (2 * g) - (jump.y - y)) / g)
                let jvx = (jump.x - x) / max(0.2, tUp + tDown)
                facing = jvx >= 0 ? 1 : -1
                set(.idle, for: .random(in: 1.5...3))
                pendingJump = CGVector(dx: jvx, dy: v0)
                jumpIn = 0.22
                hopPhase = .none
                return
            }
            let r = CGFloat.random(in: 0...1)
            if r < 0.06 { targetX = Bool.random() ? -80 : w.size.width + 80 }
            else { targetX = max(30, min(w.size.width - 30, x + .random(in: 80...320) * (Bool.random() ? 1 : -1))) }
            if let span = w.dockSpan, let tx = targetX {
                let crosses = (min(x, tx)...max(x, tx)).overlaps(span)
                if crosses {
                    // hop up onto the Dock instead of walking behind it
                    if CGFloat.random(in: 0...1) < 0.6, let spot = w.dockSpot(near: x < span.lowerBound ? span.lowerBound + 40 : span.upperBound - 40) {
                        leap(to: spot); return
                    }
                    targetX = x < span.lowerBound ? span.lowerBound - 24 : span.upperBound + 24
                }
            }
        } else if let win = w.window(surface) {
            let r = CGFloat.random(in: 0...1)
            if r < 0.14 { targetX = Bool.random() ? win.frame.minX - 30 : win.frame.maxX + 30 }
            else {
                let lo = win.frame.minX + 16, hi = max(win.frame.minX + 17, win.frame.maxX - 16)
                targetX = max(lo, min(hi, x + .random(in: 60...260) * (Bool.random() ? 1 : -1)))
            }
        }
    }

    /// Crouch, then leap in an arc to a spot (used to get up onto windows and the Dock).
    private func leap(to p: CGPoint) {
        let g: CGFloat = 980
        let dy = p.y - y + 26 * scaleK
        let v0 = sqrt(2 * g * max(dy, 20))
        let tUp = v0 / g
        let tDown = sqrt(max(0, 2 * (v0 * v0 / (2 * g) - (p.y - y)) / g))
        let jvx = (p.x - x) / max(0.2, tUp + tDown)
        facing = jvx >= 0 ? 1 : -1
        set(.idle, for: .random(in: 1.5...3))
        pendingJump = CGVector(dx: jvx, dy: v0)
        jumpIn = 0.22
        hopPhase = .none
        targetX = nil
    }

    private func arrive() {
        targetX = nil
        if visiting {
            visiting = false
            if let p = lookAt { facing = p.x >= x ? 1 : -1 }
            set(.wave, for: 1.5)
            squash = -0.12
            return
        }
        if kickPlan {
            kickPlan = false
            if let w = world, let b = w.ballNear(self) {
                facing = b.x >= x ? 1 : -1
                if w.kickBall(from: self) { set(.cheer, for: 1.0); squash = -0.16; return }
            }
        }
        if let f = greetTarget, !f.isGone, abs(f.x - x) < 150 {
            facing = f.x >= x ? 1 : -1
            set(.wave, for: 1.6)
            squash = -0.12
            f.greeted(by: self)
        } else {
            set(.idle, for: .random(in: 2.5...6))
        }
        greetTarget = nil
    }

    private var gait: (crouch: CGFloat, air: CGFloat, len: CGFloat, height: CGFloat, rest: ClosedRange<CGFloat>, land: CGFloat) {
        switch kind {
        case .button: return (0.11, 0.3, 14, 8, 0.1...0.22, 0.22)   // heavy little bounces
        case .maple: return (0.065, 0.26, 36, 10, 0.05...0.14, 0.12)
        case .mochi: return (0.15, 0.28, 17, 5, 0.13...0.25, 0.19)
        default: return (0.09, 0.38, 30, 16, 0.12...0.34, 0.14)    // springy bunny hops
        }
    }

    private func startHop(dir: CGFloat) {
        hopDir = dir
        if dir != 0 { facing = dir }
        hopPhase = .crouch
        hopT = 0
    }

    /// One hop at a time: crouch → arc → squash on landing → short rest.
    private func stepHop(_ dt: CGFloat, dist: CGFloat, _ w: SnowScene) {
        let g = gait
        switch hopPhase {
        case .none:
            break
        case .crouch:
            hopT += dt
            crouch = 0.16 * min(1, hopT / g.crouch)
            if hopT >= g.crouch {
                hopPhase = .air
                hopT = 0
                hopP = 0
                let len = hopDir == 0 ? 0 : min(g.len * scaleK, max(4, dist))
                hopDX = hopDir * len
                hopDur = g.air * .random(in: 0.92...1.08) * (hopDir == 0 ? 0.85 : 1)
                hopH = g.height * scaleK * .random(in: 0.85...1.12) * (hopDir == 0 ? 0.8 : 1)
                squash = -0.17
                squashV = 0
            }
        case .air:
            hopT += dt
            let p = min(1, hopT / hopDur)
            // ease the travel a touch so takeoff and touchdown feel planted
            let e = p * p * (3 - 2 * p) * 0.35 + p * 0.65
            x += hopDX * (e - hopP)
            hopP = e
            lift = 4 * hopH * p * (1 - p)
            if p >= 1 {
                lift = 0
                hopPhase = .rest
                hopT = .random(in: g.rest)
                squash = max(squash, g.land)
                squashV = 0
                for i in dangles.indices { dangles[i].v -= 3.2 * dangles[i].sign }
                if CGFloat.random(in: 0...1) < 0.35 { w.poof(at: CGPoint(x: x, y: y), count: 2) }
            }
        case .rest:
            hopT -= dt
            if hopT <= 0 { hopPhase = .none }
        }
    }

    private func behave(_ dt: CGFloat, _ w: SnowScene) {
        switch mode {
        case .idle:
            if pendingJump == nil, onGround, surface == 0, let span = w.dockSpan, span.contains(x), let spot = w.dockSpot(near: x) {
                leap(to: spot)
            }
            if let pj = pendingJump {
                jumpIn -= dt
                crouch = 0.22
                if jumpIn <= 0 {
                    pendingJump = nil
                    vx = pj.dx; vy = pj.dy
                    onGround = false
                    squash = -0.26; squashV = 0
                    w.poof(at: CGPoint(x: x, y: y), count: 4)
                }
                break
            }
            if hopPhase != .none { stepHop(dt, dist: 0, w); break }
            walkV = 0
            if lockT > 0 { break }
            if modeT > modeLen && onGround {
                let r = CGFloat.random(in: 0...1)
                if r < 0.13 { play(in: w) }
                else if r < 0.23 { set(.catchFlake, for: .random(in: 2.6...3.6)) }
                else if r < 0.29 { set(.dance, for: 1.8); squash = -0.1 }
                else if r < 0.34 { set(.idle, for: .random(in: 2...4)) }
                else { pickTarget(w); if targetX != nil { set(.walk) } }
            }
            else if onGround && CGFloat.random(in: 0...1) < dt * 0.07 { facing *= -1; squash = max(squash, 0.06) }
            else if onGround && kind != .pebble && CGFloat.random(in: 0...1) < dt * 0.06 { startHop(dir: 0) }
        case .walk:
            if lockT > 0 { targetX = nil; set(.idle, for: 1); break }
            guard onGround else { break }
            let settle = hopPhase == .none || hopPhase == .rest
            guard let tx = targetX else { if settle { set(.idle, for: .random(in: 1.5...4)) } else { stepHop(dt, dist: 0, w) }; break }
            let dist = abs(tx - x)
            let dir: CGFloat = tx > x ? 1 : -1
            if kind == .pebble {
                facing = dir
                let want = min(36 * scaleK, dist * 2.5 + 8)
                walkV += (want - walkV) * min(1, dt * 3.5)
                x += dir * min(dist, walkV * dt)
                waddle += walkV * dt * 0.3
                if dist < 2 { arrive() }
                else if dist > 140 && walkV > 24 && CGFloat.random(in: 0...1) < dt * 0.5 {
                    // belly slide!
                    set(.slide); slideV = 170 * scaleK; squash = 0.18; squashV = 0
                }
            } else {
                if hopPhase == .none {
                    if dist < 3 { arrive(); break }
                    startHop(dir: dir)
                }
                stepHop(dt, dist: dist, w)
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
        case .catchFlake:
            if modeT >= modeLen { flashFace(.happy, 0.9); squash = -0.1; set(.idle, for: .random(in: 1...3)) }
        case .dance:
            if kind != .pebble {
                if hopPhase == .none && modeT < modeLen - 0.35 { startHop(dir: 0); hopDir = 0 }
                if hopPhase != .none { stepHop(dt, dist: 0, w) }
                }
            if modeT >= modeLen && (hopPhase == .none || hopPhase == .rest) { set(.idle, for: .random(in: 1...3)) }
        case .slide:
            guard onGround else { set(.idle, for: 1); break }
            x += facing * slideV * dt
            slideV = max(0, slideV * exp(-0.8 * dt) - 22 * dt)
            sprayT -= dt
            if sprayT <= 0 { sprayT = 0.07; w.poof(at: CGPoint(x: x + facing * kind.halfWidth * scaleK, y: y), count: 1) }
            if let tx = targetX, (tx - x) * facing < 0 { slideV = min(slideV, 30) }
            if slideV < 26 { targetX = nil; set(.cheer, for: 1.0); squash = 0.24; squashV = 0 }
        case .sleep:
            zzzT -= dt
            if zzzT <= 0 {
                zzzT = 1.8
                w.zzz(at: CGPoint(x: x + facing * 8 * scaleK, y: y + kind.height * 0.92 * scaleK))
            }
        case .wake:
            if modeT > 0.6 { set(.wave, for: 1.5) }
        case .held, .placed:
            break
        case .bruised:
            if modeT >= modeLen { set(.wave, for: 1.1); squash = -0.12 }
        case .trick:
            if modeT >= modeLen { set(.idle, for: 2); squash = 0.1 }
        case .petted:
            heartIn -= dt
            if heartIn <= 0 && rubbed > 0.3 {
                heartIn = .random(in: 0.5...0.8)
                w.heart(at: CGPoint(x: x + rubSide * 8 * scaleK + .random(in: -7...7) * scaleK, y: y + kind.height * 0.96 * scaleK))
            }
            if rubbed <= 0.04 {
                set(.idle, for: .random(in: 2.5...4))
                flashFace(.happy, 0.9)
                squash = -0.07
            }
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
        armF = -0.4
        set(.recover)
    }

    // MARK: - Animation

    private func spring(_ v: inout CGFloat, _ vel: inout CGFloat, to t: CGFloat, k: CGFloat, c: CGFloat, dt: CGFloat) {
        vel += (-(v - t) * k - vel * c) * dt
        v += vel * dt
    }

    private func animate(_ dt: CGFloat, _ w: SnowScene) {
        let k = scaleK
        if hopPhase != .air { lift += (0 - lift) * min(1, dt * 20) }
        liftV = liftV * 0.6 + ((lift - prevLift) / max(dt, 0.001)) * 0.4
        prevLift = lift
        let walking = mode == .walk && onGround && kind == .pebble
        if !walking { walkV += (0 - walkV) * min(1, dt * 6) }
        var bobT = walking ? abs(sin(waddle)) * 1.4 * k * min(1, walkV / 20) : 0
        bobT += kind.halfWidth * 0.95 * k * sin(min(1.45, abs(lean)))
        bob += (bobT - bob) * min(1, dt * 20)
        let trick = mode == .trick ? min(1, modeT / modeLen) : 0
        let arc = sin(.pi * trick)
        if mode == .trick {
            switch kind {
            case .puff: lift = 38 * k * pow(abs(sin(2 * .pi * trick)), 1.35)
            case .maple: lift = 18 * k * arc
            default: break
            }
        }
        // hanging from the hand: the head stays put and the body swings below it
        let dv = velX - lastVelX
        lastVelX = velX
        if mode == .held {
            swingV += (-44 * swing - 2.9 * swingV) * dt - max(-260, min(260, dv)) * 0.0052
            swing = max(-0.95, min(0.95, swing + swingV * dt))
        }
        grab += ((mode == .held ? 1 : 0) - grab) * min(1, dt * (mode == .held ? 14 : 9))
        let reach = kind.height * 0.8 * k * grab, sway = lean * facing
        let drift = mode == .placed ? sin(modeT * 1.7) * 2.6 * k * min(1, modeT) : 0
        root.position = CGPoint(x: x + reach * sin(sway), y: y + lift + bob + reach * (1 - cos(sway)) + drift)
        // turning round: the body swings past centre, overshoots a hair and settles
        spring(&flipS, &flipV, to: facing, k: 95, c: 15.5, dt: dt)
        shadow.setScale(k)
        shadow.position.y = -lift - bob
        let shade: CGFloat = onGround ? max(0.15, 1 - lift / (36 * k)) : 0
        shadow.alpha += (shade - shadow.alpha) * min(1, dt * 10)

        // squash & stretch with springy overshoot
        var sqT: CGFloat = 0
        if mode == .sleep { sqT = 0.07 }
        if mode == .windup { sqT = 0.13 * min(1, modeT / 0.35) }
        if mode == .angry { sqT = 0.06 + abs(sin(modeT * 18)) * 0.04 }
        sqT += crouch
        if mode == .petted { sqT = 0.05 + 0.018 * sin(modeT * 5.2) }
        squashV += (-(squash - sqT) * 250 - squashV * 16) * dt
        squash += squashV * dt
        var breathe = sin(phase * (mode == .sleep ? 1.5 : 2.4) + seed) * (mode == .sleep ? 0.035 : 0.014)
        if mode == .laugh || mode == .cheer { breathe += abs(sin(modeT * 15)) * 0.07 }
        if mode == .wave { breathe += abs(sin(modeT * 7)) * 0.04 }
        if mode == .dance && kind == .pebble { breathe += abs(sin(modeT * 9)) * 0.08 }
        if !onGround { breathe -= min(0.08, abs(vy) / 6000) }
        if hopPhase == .air { breathe -= min(0.06, abs(liftV) / 3500) }
        pose.sy = 1 - squash + breathe
        pose.sx = 1 + squash * 0.7 - breathe * 0.5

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
        case .held: leanT = swing * facing
        case .petted: leanT = -rubSide * facing * 0.1
        case .placed: leanT = sin(phase * 2) * 0.035
        case .bruised: leanT = 0.13 + 0.12 * sin(modeT * 12) * exp(-modeT)
        case .trick: leanT = kind == .pebble ? -1.25 * arc : sin(trick * 4 * .pi) * 0.14
        case .slide: leanT = -1.4
        case .dance: leanT = sin(modeT * 9) * 0.16
        case .catchFlake: leanT = 0.1
        case .wave: leanT = sin(modeT * 7) * 0.06
        default:
            if walking { leanT = sin(waddle) * 0.11 * min(1, walkV / 20) }
            if hopPhase == .air { leanT = -0.08 * (hopDX == 0 ? 0 : 1) + (hopP < 0.5 ? -0.04 : 0.05) }
            if !onGround { leanT = max(-0.25, min(0.25, -velX * facing * 0.0006)) }
        }
        if mode == .idle { leanT += sin(phase * 0.9 + seed) * 0.018 }
        lean += (leanT - lean) * min(1, dt * (mode == .held ? 30 : mode == .slide || abs(lean) > 0.5 ? 9 : 14))

        // head
        if mode == .shake {
            headTilt = sin(modeT * 44) * 0.27 * max(0, 1 - modeT / 0.6)
        } else {
            var hT: CGFloat = 0
            if mode == .sleep { hT = 0.14 + sin(phase * 1.5) * 0.03 }
            else if mode == .idle { hT = sin(phase * 0.7 + seed) * 0.05 }
            else if mode == .laugh { hT = 0.1 + sin(modeT * 15) * 0.05 }
            else if mode == .catchFlake { hT = 0.3 + sin(modeT * 3) * 0.06 }
            else if mode == .dance { hT = sin(modeT * 9 + 1) * 0.12 }
            else if mode == .wave { hT = 0.08 }
            else if mode == .petted { hT = -rubSide * facing * 0.2 + sin(modeT * 2.6) * 0.045 }
            headTilt += (hT - headTilt) * min(1, dt * 10)
        }

        // arms (anticipation → snap → follow-through)
        let swing = sin(phase * 2.4 + seed) * 0.045
        var fT: CGFloat = 0.105 + swing, bT: CGFloat = -0.065 + swing
        switch mode {
        case .windup: fT = 2.3 * min(1, modeT / 0.3); bT = -0.45
        case .recover: fT = -0.45
        case .wave: fT = 1.6 + sin(modeT * 14) * 0.45
        case .cheer, .laugh: fT = 1.3 + sin(modeT * 12) * 0.25; bT = -1.3 - sin(modeT * 12) * 0.25
        case .held: fT = 0.65 + sin(phase * 12) * 0.25; bT = -fT
        case .bruised: fT = 1.65; bT = -0.25
        case .trick:
            switch kind {
            case .button: fT = 0.9 + 0.72 * sin(16 * modeT); bT = fT - 1.8
            case .mochi: fT = 0.95 * arc; bT = -fT
            default: fT = 1.3 * arc; bT = -fT
            }
        case .hit: fT = 1.0; bT = -1.0
        case .giggle: fT = 0.5; bT = -0.5
        case .petted: fT = 0.34 + sin(modeT * 5.2) * 0.06; bT = -0.34 - sin(modeT * 5.2) * 0.06
        case .sleep: fT = -0.2; bT = 0.2
        case .angry: fT = -0.3 + sin(modeT * 30) * 0.1; bT = 0.3
        case .slide: fT = -0.9; bT = 0.9
        case .dance: fT = 1.2 + sin(modeT * 9) * 0.5; bT = -1.2 + sin(modeT * 9) * 0.5
        case .catchFlake: fT = 0.6; bT = -0.6
        default:
            if !onGround && airT > 0.15 { fT = 1.4; bT = -1.4 }
            else if hopPhase == .air {
                let up = sin(.pi * min(1, hopT / max(0.01, hopDur)))
                fT += 0.9 * up; bT -= 0.9 * up
            } else if hopPhase == .crouch {
                fT -= 0.25; bT += 0.25
            } else if walking {
                let s = sin(waddle) * 0.35
                fT += s; bT += s
            }
        }
        let armK: CGFloat = mode == .recover ? 520 : 260
        spring(&armF, &armFV, to: fT, k: armK, c: 16, dt: dt)
        spring(&armB, &armBV, to: bT, k: 260, c: 16, dt: dt)
        pose.footL = walking ? max(0, sin(waddle)) * 2.4 : 0
        pose.footR = walking ? max(0, -sin(waddle)) * 2.4 : 0
        if !onGround || hopPhase == .air {
            pose.footL = -0.8
            pose.footR = -0.8
        }

        // follow-through on scarves, ears and pom-poms
        let windLocal = w.windNow * facing
        let vLocal = velX * facing
        for i in dangles.indices {
            let d = dangles[i]
            let vert = onGround ? liftV : vy
            let drive = max(-0.9, min(0.9, d.sign * (windLocal * 0.005 - vLocal * 0.004) + d.sign * vert * 0.0007))
            let flutter = sin(phase * 7 + CGFloat(i)) * min(0.12, abs(w.windNow) * 0.0012)
            var a = d.a, v = d.v
            spring(&a, &v, to: drive + flutter, k: d.k, c: 5, dt: dt)
            dangles[i].a = a; dangles[i].v = v
            // ears relax outward and tails wag while being petted
            if mode == .petted {
                a += d.name == "earL" ? 0.16 : (d.name == "earR" ? -0.16 : 0)
                if d.name == "tail" { a += sin(modeT * 9) * 0.3 }
            }
            pose.dangles[d.name] = a + (d.name == "tail" ? sin(phase * 5) * 0.21 : 0)
        }

        applyFace(dt)

        // hand the pose to the 3D toy
        let turning = mode == .walk || mode == .windup || mode == .recover || mode == .slide || mode == .angry || !onGround
        yawAmt += ((turning ? 0.5 : 0.22) - yawAmt) * min(1, dt * 4)
        if mode == .petted { yawAmt += (0.1 - yawAmt) * min(1, dt * 4) }
        pose.yaw = flipS * yawAmt
        gaze(dt, w)
        if let node = worn?.node { node.position = CGPoint(x: crown.x, y: crown.y) }
        pose.facing = facing
        pose.lean = lean
        pose.head = headTilt
        pose.armF = armF
        pose.armB = armB
        if kind == .maple { pose.yaw += facing * 2 * .pi * trick * trick * (3 - 2 * trick) }
        pose.hug = kind == .mochi ? arc : 0
        // breathing and blinking need half the pictures that walking does
        beat.toggle()
        let calm = (mode == .idle || mode == .sleep) && onGround && abs(squash) < 0.02 && trick == 0
        puppet.dusk(w.stormy * (1 - w.flash))
        if !calm || beat { puppet.pose(pose) }
    }

    /// Eyes lead, the head follows. With nothing to watch, a friend looks around now and then.
    private func gaze(_ dt: CGFloat, _ w: SnowScene) {
        glanceIn -= dt
        if glanceIn <= 0 {
            glanceIn = .random(in: 1.4...4.2)
            glance = CGFloat.random(in: 0...1) < 0.4 ? .zero : CGPoint(x: .random(in: -1...1), y: .random(in: -0.35...0.7))
        }
        var eye = glance
        let calm = [.idle, .walk, .wave, .placed, .catchFlake, .cheer].contains(mode)
        if mode == .petted || mode == .sleep { eye = .zero }
        else if mode == .catchFlake || (worn?.left ?? 0) > 4.5 { eye = CGPoint(x: glance.x * 0.4, y: 1) }
        else if let p = lookAt, calm {
            eye = CGPoint(x: max(-1, min(1, (p.x - x) / (95 * scaleK))), y: max(-1, min(1, (p.y - facePoint.y) / (95 * scaleK))))
        }
        else if mode == .walk { eye = CGPoint(x: facing * 0.6, y: 0) }
        let follow = calm || mode == .petted ? 1.0 : 0.3
        // the head turns relative to the body, which may already be facing that way
        let wantYaw = max(-0.55, min(0.55, eye.x * 0.62 - pose.yaw * 0.75)) * follow
        let wantPitch = (mode == .petted ? 0.1 : eye.y * 0.2) * follow
        spring(&headYaw, &headYawV, to: wantYaw, k: 62, c: 14, dt: dt)
        spring(&headPitch, &headPitchV, to: wantPitch, k: 62, c: 14, dt: dt)
        pose.headYaw = headYaw
        pose.headPitch = headPitch
        let quick = min(1, dt * 16)
        pose.look += (eye.x - pose.look) * quick
        pose.lookY += (eye.y - pose.lookY) * quick
    }

    private func applyFace(_ dt: CGFloat) {
        var e: Expression = .normal
        switch mode {
        case .windup, .recover: e = .sneaky
        case .bruised: e = .oops
        case .held: e = .whee
        case .trick: e = .happy
        case .hit: e = .shocked
        case .angry: e = .angry
        case .laugh, .cheer, .giggle, .wave, .dance: e = .happy
        case .petted: e = .happy
        case .slide: e = .whee
        case .catchFlake: e = .whee
        case .sleep: e = .sleep
        case .wake: e = .shocked
        default:
            if !onGround && airT > 0.35 { e = .whee }
            else if kind == .puff && hopPhase == .air && hopH > 14 { e = .happy }
        }
        if let f = flash, mode == .idle || mode == .walk || mode == .recover || mode == .placed { e = f.0 }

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
        let smilingWithOpenEyes = mode == .wave || mode == .cheer || (mode == .trick && modeT < 0.8)
        let open = e != .sleep && (e != .happy || smilingWithOpenEyes)
        let m: Mouth
        switch e {
        case .happy, .sneaky: m = .grin
        case .shocked, .whee: m = .open
        case .angry, .oops: m = .flat
        default: m = .smile
        }
        var bAlpha: CGFloat = 0, bL: CGFloat = 0, bR: CGFloat = 0, bY: CGFloat = 0
        switch e {
        case .angry: bAlpha = 1; bL = -0.42; bR = 0.42; bY = -0.4
        case .sneaky: bAlpha = 1; bL = 0.12; bR = 0.32; bY = 0.2
        case .shocked: bAlpha = 1; bL = 0.14; bR = -0.14; bY = 1.8
        case .oops: bAlpha = 1; bL = 0.28; bR = -0.28; bY = 0.9
        default: break
        }
        // eyelids close before the expression changes and open after, so nothing snaps
        var want: Pose.Eyes = open ? .open : (e == .sleep ? .sleep : .happy)
        if mode == .petted && modeT > 0.2 { want = .happy }
        if want != pose.eyes {
            lids -= dt / 0.07
            if lids <= 0.1 || pose.eyes != .open { pose.eyes = want; lids = 0.1 }
        } else {
            lids = min(1, lids + dt / 0.12)
        }
        var esx: CGFloat = 1, esy: CGFloat = 1
        switch e {
        case .shocked: esx = 1.22; esy = 1.32
        case .whee: esx = 1.1; esy = 1.18
        case .sneaky: esy = 0.6
        case .angry: esy = 0.78
        case .oops: esy = 0.9
        default: break
        }
        pose.eyeSX += (esx - pose.eyeSX) * min(1, dt * 18)
        eyeOpen += (esy - eyeOpen) * min(1, dt * 18)
        pose.eyeSY = eyeOpen * min(lid, lids)
        pose.mouth = m
        let ease = min(1, dt * 14)
        pose.brow += (bAlpha - pose.brow) * ease
        pose.browL += (bL - pose.browL) * ease
        pose.browR += (bR - pose.browR) * ease
        pose.browY = bY
        if mode == .shake { splatA = max(0, splatA - dt * 2.4) } else if mode != .hit { splatA = 0 }
        pose.splat = splatA
        let blush: CGFloat = e == .happy ? 1 : 0.75
        pose.blush = blush
        if mode == .bruised && modeT < 0.48 { pose.eyes = .sleep }
    }
}
