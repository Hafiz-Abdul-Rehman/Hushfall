import AppKit
import SceneKit
import SpriteKit

private func v3(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> SCNVector3 { SCNVector3(x, y, z) }
private func + (a: SCNVector3, b: SCNVector3) -> SCNVector3 { SCNVector3(a.x + b.x, a.y + b.y, a.z + b.z) }
private func * (a: SCNVector3, k: CGFloat) -> SCNVector3 { SCNVector3(a.x * k, a.y * k, a.z * k) }

/// Everything a pose can say: computed by the character's animation each frame.
struct Pose {
    var yaw: CGFloat = 0           // radians, + turns the face to screen-right
    var facing: CGFloat = 1
    var sx: CGFloat = 1, sy: CGFloat = 1
    var lean: CGFloat = 0          // screen-plane rotation about the feet
    var head: CGFloat = 0
    var armF: CGFloat = 0, armB: CGFloat = 0     // raise amount (radians) for the front / back arm
    var footL: CGFloat = 0, footR: CGFloat = 0
    var dangles: [String: CGFloat] = [:]
    enum Eyes { case open, happy, sleep }
    var eyes: Eyes = .open
    var eyeSX: CGFloat = 1, eyeSY: CGFloat = 1
    var look: CGFloat = 0
    var mouth: Mouth = .smile
    var brow: CGFloat = 0, browL: CGFloat = 0, browR: CGFloat = 0, browY: CGFloat = 0
    var blush: CGFloat = 0.8
    var splat: CGFloat = 0
}

/// A character as a real little 3D toy, rendered live into the SpriteKit desktop through an SK3DNode.
final class Puppet {
    let kind: Kind
    let scene = SCNScene()
    let camera = SCNNode()
    private(set) var node: SK3DNode!
    private let root = SCNNode(), leanN = SCNNode(), squashN = SCNNode(), yawN = SCNNode()
    private var headN = SCNNode()
    private var armPlus: SCNNode?, armMinus: SCNNode?
    private var armRest: (plus: CGFloat, minus: CGFloat) = (0, 0)
    private var feet: [String: (SCNNode, SCNVector3)] = [:]
    private var dangleN: [String: (SCNNode, CGFloat)] = [:]
    private var eyesOpen: [SCNNode] = [], eyeBase: [SCNVector3] = []
    private var eyesHappy: [SCNNode] = [], eyesSleep: [SCNNode] = []
    private var brows: [SCNNode] = [], browBase: [SCNVector3] = []
    private var mouths: [Mouth: SCNNode] = [:]
    private var cheeks: [SCNNode] = []
    private var splat: SCNNode?
    private var current: Mouth?

    /// Base viewport (points, before size scaling) and where the feet sit inside it.
    static let view = CGSize(width: 150, height: 124)
    static let footY: CGFloat = 14
    static let ss: CGFloat = 2
    private let tilt: CGFloat = 0.13

    init(kind: Kind) {
        self.kind = kind
        scene.rootNode.addChildNode(root)
        root.addChildNode(leanN)
        leanN.addChildNode(squashN)
        squashN.addChildNode(yawN)
        switch kind {
        case .button: buildButton()
        case .pebble: buildPebble()
        case .puff: buildPuff()
        }
        light()
        let cam = SCNCamera()
        cam.usesOrthographicProjection = true
        cam.orthographicScale = Double(Puppet.view.height / 2)
        cam.zNear = 1; cam.zFar = 2000
        camera.camera = cam
        let d: CGFloat = 400
        let target = v3(0, Puppet.view.height / 2 - Puppet.footY, 0)
        camera.position = target + v3(0, d * sin(tilt), d * cos(tilt))
        camera.eulerAngles.x = -tilt
        scene.rootNode.addChildNode(camera)
        scene.lightingEnvironment.contents = Toy.environment
        scene.lightingEnvironment.intensity = 0.75
    }

    /// The live view for the desktop, at a given size multiplier.
    /// The wrapper placed in the SpriteKit scene (it shrinks the oversized render for smooth edges).
    let holder = SKNode()

    func makeNode(scale k: CGFloat) -> SKNode {
        // rendered at twice the size and shrunk: smooth, antialiased edges
        let n = SK3DNode(viewportSize: CGSize(width: Puppet.view.width * k * Puppet.ss, height: Puppet.view.height * k * Puppet.ss))
        holder.setScale(1 / Puppet.ss)
        n.scnScene = scene
        n.pointOfView = camera
        n.autoenablesDefaultLighting = false
        n.isPlaying = true
        n.position = CGPoint(x: 0, y: (Puppet.view.height / 2 - Puppet.footY * cos(tilt)) * k * Puppet.ss)
        node = n
        holder.addChild(n)
        return holder
    }

    func resize(_ k: CGFloat) {
        node?.viewportSize = CGSize(width: Puppet.view.width * k * Puppet.ss, height: Puppet.view.height * k * Puppet.ss)
        node?.position = CGPoint(x: 0, y: (Puppet.view.height / 2 - Puppet.footY * cos(tilt)) * k * Puppet.ss)
    }

    /// A still, antialiased picture (menu portraits, the app icon).
    func snapshot(side: CGFloat, happy: Bool = false, yaw: CGFloat = 0.32, openEyes: Bool = false) -> NSImage {
        var p = Pose()
        p.yaw = yaw
        if happy { p.eyes = openEyes ? .open : .happy; p.mouth = .grin; p.armF = 0.9; p.blush = 1; p.eyeSY = openEyes ? 1.06 : 1 }
        pose(p)
        let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        r.scene = scene
        let cam = SCNNode()
        let c = SCNCamera()
        c.usesOrthographicProjection = true
        let h: CGFloat = kind == .button ? 64 : (kind == .pebble ? 42 : 46)
        c.orthographicScale = Double(h / 2 + 4)
        c.zNear = 1; c.zFar = 2000
        cam.camera = c
        cam.position = v3(0, h / 2 + 400 * sin(tilt), 400 * cos(tilt))
        cam.eulerAngles.x = -tilt
        scene.rootNode.addChildNode(cam)
        r.pointOfView = cam
        let img = r.snapshot(atTime: 0, with: CGSize(width: side, height: side), antialiasingMode: .multisampling4X)
        cam.removeFromParentNode()
        return img
    }

    // MARK: - Lighting: a soft studio setup

    private func light() {
        func add(_ type: SCNLight.LightType, _ hex: UInt32, _ intensity: CGFloat, euler: SCNVector3 = SCNVector3Zero, shadow: Bool = false) {
            let l = SCNLight()
            l.type = type
            l.color = Toy.color(hex)
            l.intensity = intensity
            if shadow {
                l.castsShadow = true
                l.shadowRadius = 7
                l.shadowSampleCount = 16
                l.shadowMapSize = CGSize(width: 1024, height: 1024)
                l.shadowColor = NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.3, alpha: 0.38)
                l.orthographicScale = 60
                l.zNear = 1; l.zFar = 600
                l.shadowMode = .forward
            }
            let n = SCNNode()
            n.light = l
            n.eulerAngles = euler
            n.position = v3(0, 40, 0)
            scene.rootNode.addChildNode(n)
        }
        add(.ambient, 0xe4ebff, 120)
        add(.directional, 0xfff1e4, 820, euler: v3(-0.7, -0.6, 0), shadow: true)    // key: warm, from the upper left
        add(.directional, 0xc9d7ff, 230, euler: v3(-0.15, 0.95, 0))                 // fill: cool, from the right
        add(.directional, 0xffffff, 520, euler: v3(-0.4, .pi, 0))                  // rim: from behind
    }

    // MARK: - Face kit

    private func onSurface(_ n: SCNNode, center c: SCNVector3, radius r: CGFloat, yaw a: CGFloat, pitch b: CGFloat, lift: CGFloat = 0.15, parent: SCNNode) {
        let dir = v3(sin(a) * cos(b), sin(b), cos(a) * cos(b))
        n.position = c + dir * (r + lift)
        parent.addChildNode(n)
        n.look(at: c + dir * (r + lift + 20), up: v3(0, 1, 0), localFront: v3(0, 0, 1))
    }

    private struct FaceSpec {
        var center: SCNVector3
        var radius: CGFloat
        var eyeYaw: CGFloat, eyePitch: CGFloat, eyeR: CGFloat
        var sclera = false
        var mouthPitch: CGFloat
        var mouthScale: CGFloat = 1
        var cheekYaw: CGFloat, cheekPitch: CGFloat
        var dotSmile = false
    }

    private func face(_ f: FaceSpec, on parent: SCNNode) {
        let ink = Toy.mat(0x231c26, .smooth, rim: 0)
        for s in [-1, 1] as [CGFloat] {
            // open eye: a glossy candy bead with two catchlights
            let e = SCNNode()
            if f.sclera {
                e.addChildNode(Toy.sphere(f.eyeR * 1.32, Toy.mat(0xffffff, .smooth, rim: 0.1), scale: v3(1, 1.08, 0.5)))
                let pupil = Toy.sphere(f.eyeR * 0.86, Toy.mat(0x1b1d2b, .glossy, rim: 0), at: v3(0.25 * s * 0, 0, f.eyeR * 0.42), scale: v3(1, 1.1, 0.55))
                e.addChildNode(pupil)
            } else {
                e.addChildNode(Toy.sphere(f.eyeR, Toy.mat(0x17151d, .glossy, rim: 0.12, rimTint: 0x9fb6ff), scale: v3(1, 1.18, 0.6)))
            }
            let glint = Toy.flat(0xffffff, glow: 1.5)
            e.addChildNode(Toy.sphere(f.eyeR * 0.3, glint, at: v3(-f.eyeR * 0.32, f.eyeR * 0.4, f.eyeR * (f.sclera ? 0.95 : 0.62)), seg: 16))
            e.addChildNode(Toy.sphere(f.eyeR * 0.14, glint, at: v3(f.eyeR * 0.32, -f.eyeR * 0.3, f.eyeR * (f.sclera ? 0.9 : 0.58)), seg: 12))
            onSurface(e, center: f.center, radius: f.radius, yaw: s * f.eyeYaw, pitch: f.eyePitch, lift: f.sclera ? 0.15 : 0, parent: parent)
            eyesOpen.append(e)
            eyeBase.append(e.position)

            let w = f.eyeR * 1.7
            let happy = Toy.shape(Toy.stroke({ p in
                p.move(to: CGPoint(x: -w, y: -w * 0.35)); p.addQuadCurve(to: CGPoint(x: w, y: -w * 0.35), control: CGPoint(x: 0, y: w * 1.1))
            }, width: f.eyeR * 0.55), ink)
            onSurface(happy, center: f.center, radius: f.radius, yaw: s * f.eyeYaw, pitch: f.eyePitch, lift: 0.05, parent: parent)
            happy.isHidden = true
            eyesHappy.append(happy)
            let sleep = Toy.shape(Toy.stroke({ p in
                p.move(to: CGPoint(x: -w, y: w * 0.2)); p.addQuadCurve(to: CGPoint(x: w, y: w * 0.2), control: CGPoint(x: 0, y: -w * 0.9))
            }, width: f.eyeR * 0.5), ink)
            onSurface(sleep, center: f.center, radius: f.radius, yaw: s * f.eyeYaw, pitch: f.eyePitch - 0.03, lift: 0.05, parent: parent)
            sleep.isHidden = true
            eyesSleep.append(sleep)

            let brow = Toy.shape(Toy.stroke({ p in p.move(to: CGPoint(x: -w * 0.8, y: 0)); p.addLine(to: CGPoint(x: w * 0.8, y: 0)) }, width: f.eyeR * 0.45), ink)
            onSurface(brow, center: f.center, radius: f.radius, yaw: s * f.eyeYaw, pitch: f.eyePitch + f.eyeR * 0.11, lift: 0.1, parent: parent)
            brow.opacity = 0
            brows.append(brow)
            browBase.append(brow.position)

            let cheek = Toy.sphere(f.eyeR * 1.15, Toy.flat(0xff8fa6, alpha: 0.55, glow: 0.25), scale: v3(1.35, 0.8, 0.22), seg: 24)
            onSurface(cheek, center: f.center, radius: f.radius, yaw: s * f.cheekYaw, pitch: f.cheekPitch, lift: -0.1, parent: parent)
            cheeks.append(cheek)
        }

        // mouths
        let k = f.eyeR * 0.85 * f.mouthScale
        let lips = Toy.mat(0x5b2333, .smooth, rim: 0)
        let tongue = Toy.mat(0xff7f96, .smooth, rim: 0)
        func mouth(_ m: Mouth, _ n: SCNNode) {
            onSurface(n, center: f.center, radius: f.radius, yaw: 0, pitch: f.mouthPitch, lift: 0.05, parent: parent)
            n.isHidden = true
            mouths[m] = n
        }
        if f.dotSmile {
            let dots = SCNNode()
            for i in -2...2 {
                let x = CGFloat(i) * k * 0.95
                let y = (CGFloat(i * i) * 0.22 - 0.4) * k
                dots.addChildNode(Toy.sphere(k * 0.34, Toy.mat(0x2b2329, .glossy, rim: 0.1), at: v3(x, y, 0), seg: 16))
            }
            mouth(.smile, dots)
        } else {
            mouth(.smile, Toy.shape(Toy.stroke({ p in
                p.move(to: CGPoint(x: -k * 1.5, y: k * 0.3)); p.addQuadCurve(to: CGPoint(x: k * 1.5, y: k * 0.3), control: CGPoint(x: 0, y: -k * 1.3))
            }, width: k * 0.42), lips))
        }
        let grin = SCNNode()
        let gp = CGMutablePath()
        gp.move(to: CGPoint(x: -k * 1.7, y: k * 0.5))
        gp.addQuadCurve(to: CGPoint(x: k * 1.7, y: k * 0.5), control: CGPoint(x: 0, y: k * 0.75))
        gp.addQuadCurve(to: CGPoint(x: -k * 1.7, y: k * 0.5), control: CGPoint(x: 0, y: -k * 2.6))
        grin.addChildNode(Toy.shape(gp, lips, depth: 0.4))
        let tg = Toy.shape(CGPath(ellipseIn: CGRect(x: -k * 0.8, y: -k * 1.05, width: k * 1.6, height: k * 0.9), transform: nil), tongue, depth: 0.3)
        tg.position.z = 0.25
        grin.addChildNode(tg)
        mouth(.grin, grin)
        let open = SCNNode()
        open.addChildNode(Toy.shape(CGPath(ellipseIn: CGRect(x: -k * 1.0, y: -k * 1.4, width: k * 2.0, height: k * 2.3), transform: nil), lips, depth: 0.4))
        let ot = Toy.shape(CGPath(ellipseIn: CGRect(x: -k * 0.65, y: -k * 1.25, width: k * 1.3, height: k * 0.8), transform: nil), tongue, depth: 0.3)
        ot.position.z = 0.25
        open.addChildNode(ot)
        mouth(.open, open)
        mouth(.flat, Toy.shape(Toy.stroke({ p in p.move(to: CGPoint(x: -k * 1.1, y: 0)); p.addLine(to: CGPoint(x: k * 1.1, y: 0)) }, width: k * 0.42), lips))

        // a snowball splat on the face
        let sp = Toy.sphere(f.radius * 0.42, Toy.mat(0xffffff, .fluffy, tile: CGSize(width: 2, height: 2), rim: 0.3), scale: v3(1.25, 1.0, 0.42))
        onSurface(sp, center: f.center, radius: f.radius, yaw: 0.05, pitch: f.eyePitch * 0.5, lift: 0.5, parent: parent)
        sp.opacity = 0
        splat = sp
    }

    private func arm(side s: CGFloat, at p: SCNVector3, rest: CGFloat, _ build: (SCNNode) -> Void) {
        let pivot = SCNNode()
        pivot.position = p
        build(pivot)
        yawN.addChildNode(pivot)
        if s > 0 { armPlus = pivot; armRest.plus = rest } else { armMinus = pivot; armRest.minus = rest }
        pivot.eulerAngles.z = rest
    }

    private func dangle(_ name: String, _ n: SCNNode) { dangleN[name] = (n, n.eulerAngles.z) }

    // MARK: - Button, a plush snowman in a knitted beanie

    private func buildButton() {
        let snow = Toy.mat(0xeef2fa, .plush, tile: CGSize(width: 7, height: 7), rim: 0.2, rimTint: 0xd8e6ff)
        let coral = Toy.mat(0xe0474f, .knit, tile: CGSize(width: 12, height: 5), rim: 0.22, rimTint: 0xffd8d0)
        let cream = Toy.mat(0xfbefdc, .knit, tile: CGSize(width: 30, height: 2), rim: 0.2, rimTint: 0xfff4e0)
        let teal = Toy.mat(0x259386, .knit, tile: CGSize(width: 30, height: 3), rim: 0.22, rimTint: 0xd0fff4)

        yawN.addChildNode(Toy.node(Toy.egg(bottom: 0, top: 31, radius: 17.5, center: 14), snow))
        // buttons
        for (b, r) in [(0.28, 1.7), (-0.1, 1.9)] as [(CGFloat, CGFloat)] {
            let n = Toy.sphere(r, Toy.mat(0x3d2c27, .glossy, rim: 0.1), scale: v3(1, 1, 0.6), seg: 20)
            onSurface(n, center: v3(0, 14, 0), radius: 17.2, yaw: 0, pitch: b, lift: -0.3, parent: yawN)
        }
        // scarf
        let ring = SCNTorus(ringRadius: 12.4, pipeRadius: 3.0)
        ring.ringSegmentCount = 64
        yawN.addChildNode(Toy.node(ring, teal, at: v3(0, 30.5, 0)))
        let tailPivot = SCNNode()
        tailPivot.position = v3(-7.5, 29, 10.3)
        let tail = Toy.node(SCNBox(width: 6.2, height: 13.5, length: 2.8, chamferRadius: 1.3), teal, at: v3(0, -6.6, 0))
        let stripe = Toy.node(SCNBox(width: 6.4, height: 1.6, length: 3.0, chamferRadius: 0.6), cream, at: v3(0, -2.5, 0))
        tail.addChildNode(stripe)
        tailPivot.addChildNode(tail)
        tailPivot.eulerAngles = v3(0.15, 0, 0.32)
        yawN.addChildNode(tailPivot)
        dangle("scarfTail", tailPivot)

        // head
        headN.position = v3(0, 30, 0)
        yawN.addChildNode(headN)
        let hc = v3(0, 11.5, 0)
        headN.addChildNode(Toy.sphere(14, snow, at: hc, scale: v3(1.06, 0.97, 1)))
        let hat = SCNNode()
        hat.position = v3(0, 15, -0.6)
        hat.eulerAngles = v3(-0.08, 0, -0.1)
        hat.addChildNode(Toy.node(Toy.dome(radius: 14.4, height: 12), coral))
        let cuff = SCNTorus(ringRadius: 14.1, pipeRadius: 2.9)
        cuff.ringSegmentCount = 64
        hat.addChildNode(Toy.node(cuff, cream, at: v3(0, 0.6, 0)))
        let pomPivot = SCNNode()
        pomPivot.position = v3(0, 10.4, 0)
        pomPivot.addChildNode(Toy.sphere(5, Toy.mat(0xf6e9d6, .fluffy, tile: CGSize(width: 3, height: 3), rim: 0.25, rimTint: 0xfff4e0), at: v3(0, 3.2, 0)))
        hat.addChildNode(pomPivot)
        headN.addChildNode(hat)
        dangle("pom", pomPivot)

        face(FaceSpec(center: hc, radius: 14, eyeYaw: 0.3, eyePitch: -0.02, eyeR: 2.5, mouthPitch: -0.4, mouthScale: 1.05,
                      cheekYaw: 0.58, cheekPitch: -0.2, dotSmile: true), on: headN)
        // carrot nose
        let nose = SCNNode()
        let cone = Toy.node(SCNCone(topRadius: 0.25, bottomRadius: 1.9, height: 7), Toy.mat(0xff8a2e, .smooth, rim: 0.2, rimTint: 0xffe0c0), at: v3(0, 0, 3.2))
        cone.eulerAngles.x = .pi / 2
        nose.addChildNode(cone)
        onSurface(nose, center: hc, radius: 14, yaw: 0, pitch: -0.12, lift: -1, parent: headN)
        nose.eulerAngles.x += 0.12

        // stubby plush arms with knitted mittens
        for s in [-1, 1] as [CGFloat] {
            arm(side: s, at: v3(s * 15, 24, 0), rest: s * -0.45) { pivot in
                let cap = Toy.node(SCNCapsule(capRadius: 3.3, height: 13), snow, at: v3(s * 5.5, 0, 0))
                cap.eulerAngles.z = .pi / 2
                pivot.addChildNode(cap)
                pivot.addChildNode(Toy.sphere(4.2, coral, at: v3(s * 12, 0.3, 0.4)))
                pivot.addChildNode(Toy.sphere(1.9, coral, at: v3(s * 10.6, 3.2, 1.2)))
            }
        }
    }

    // MARK: - Pebble, a round little penguin with a mint scarf

    private func buildPebble() {
        let navy = Toy.mat(0x3d5596, .plush, tile: CGSize(width: 7, height: 7), rim: 0.42, rimTint: 0xb4caff)
        let cream = Toy.mat(0xf6efe3, .plush, tile: CGSize(width: 5, height: 5), rim: 0.15, rimTint: 0xfff4e0)
        let orange = Toy.mat(0xffa23a, .smooth, rim: 0.25, rimTint: 0xffe6c0)
        let mint = Toy.mat(0x4cc2a6, .knit, tile: CGSize(width: 30, height: 3), rim: 0.22, rimTint: 0xe0fff6)

        yawN.addChildNode(Toy.node(Toy.egg(bottom: 0, top: 35, radius: 15, center: 14), navy))
        yawN.addChildNode(Toy.sphere(11.5, cream, at: v3(0, 12.5, 6.4), scale: v3(1, 1.22, 0.7)))
        for s in [-1, 1] as [CGFloat] {
            let foot = Toy.sphere(3.6, orange, at: v3(s * 5.2, 0.9, 7.5), scale: v3(1.3, 0.48, 1.6))
            yawN.addChildNode(foot)
            feet[s < 0 ? "footL" : "footR"] = (foot, foot.position)
        }
        // scarf
        let ring = SCNTorus(ringRadius: 12.9, pipeRadius: 2.3)
        ring.ringSegmentCount = 64
        yawN.addChildNode(Toy.node(ring, mint, at: v3(0, 17.2, 0.4)))
        let tailPivot = SCNNode()
        tailPivot.position = v3(6, 16.5, 11.3)
        tailPivot.addChildNode(Toy.node(SCNBox(width: 5, height: 11, length: 2.4, chamferRadius: 1.1), mint, at: v3(0, -5.2, 0)))
        tailPivot.eulerAngles.z = -0.1
        yawN.addChildNode(tailPivot)
        dangle("scarfTail", tailPivot)

        // head region
        headN.position = v3(0, 14, 0)
        yawN.addChildNode(headN)
        let fc = v3(0, 7, 0)
        for s in [-1, 1] as [CGFloat] {
            headN.addChildNode(Toy.sphere(5.4, cream, at: v3(s * 3.5, 9.4, 9.9), scale: v3(1, 1.05, 0.5)))
        }
        // a little tuft
        for (i, a) in [-0.35, 0, 0.35].enumerated() {
            let t = Toy.node(SCNCone(topRadius: 0.2, bottomRadius: 1.6, height: 4.5 - CGFloat(abs(i - 1))), navy, at: v3(CGFloat(a) * 5, 21.5, 0))
            t.eulerAngles.z = -CGFloat(a) * 1.2
            headN.addChildNode(t)
        }
        face(FaceSpec(center: fc, radius: 13.9, eyeYaw: 0.28, eyePitch: 0.18, eyeR: 2.3, sclera: true, mouthPitch: -0.12, mouthScale: 0.7,
                      cheekYaw: 0.58, cheekPitch: 0.06), on: headN)
        let beak = SCNNode()
        let cone = Toy.node(SCNCone(topRadius: 0.3, bottomRadius: 2.3, height: 4.6), orange, at: v3(0, 0, 2))
        cone.eulerAngles.x = .pi / 2
        beak.addChildNode(cone)
        onSurface(beak, center: fc, radius: 13.9, yaw: 0, pitch: 0.02, lift: -0.4, parent: headN)
        beak.eulerAngles.x += 0.2

        // flippers
        for s in [-1, 1] as [CGFloat] {
            arm(side: s, at: v3(s * 13.2, 20, 0), rest: s * 0.12) { pivot in
                let f = Toy.node(SCNCapsule(capRadius: 2.8, height: 12.5), navy, at: v3(s * 0.4, -5, 0), scale: v3(1, 1, 0.45))
                pivot.addChildNode(f)
            }
        }
    }

    // MARK: - Puff, a cloud of a bunny with a lilac bow

    private func buildPuff() {
        let fluff = Toy.mat(0xf9e6dc, .fluffy, tile: CGSize(width: 6, height: 6), rim: 0.28, rimTint: 0xffe9e0)
        let pink = Toy.mat(0xffb3c4, .plush, tile: CGSize(width: 3, height: 3), rim: 0.15, rimTint: 0xffe0ea)
        let lilac = Toy.mat(0xa98af5, .smooth, rim: 0.2, rimTint: 0xeee0ff)

        let c = v3(0, 15.5, 0)
        yawN.addChildNode(Toy.sphere(15.6, fluff, at: c, scale: v3(1.07, 1, 1)))
        yawN.addChildNode(Toy.sphere(5.2, fluff, at: v3(0, 9.5, -14.6)))     // tail
        for s in [-1, 1] as [CGFloat] {
            let foot = Toy.sphere(4, fluff, at: v3(s * 6.6, 2.6, 10.2), scale: v3(1.05, 0.8, 1.25))
            yawN.addChildNode(foot)
            feet[s < 0 ? "footL" : "footR"] = (foot, foot.position)
        }
        headN.position = v3(0, 5, 0)
        yawN.addChildNode(headN)
        let fc = v3(0, 10.5, 0)
        // ears
        for s in [-1, 1] as [CGFloat] {
            let pivot = SCNNode()
            pivot.position = v3(s * 6, 22, -1)
            pivot.eulerAngles.z = -s * 0.32
            let ear = Toy.node(Toy.egg(bottom: 0, top: 17, radius: 4.3, center: 7.5), fluff, scale: v3(1, 1, 0.55))
            ear.addChildNode(Toy.node(Toy.egg(bottom: 2.5, top: 15, radius: 2.4, center: 7.5), pink, at: v3(0, 0, 1.6), scale: v3(1, 1, 0.45)))
            if s < 0 { ear.eulerAngles.z = 0.25; ear.position = v3(-0.5, 0, 0) }   // one ear flops a little
            pivot.addChildNode(ear)
            if s > 0 {
                for b in [-1, 1] as [CGFloat] {
                    let loop = Toy.sphere(3, lilac, at: v3(b * 3.2, 2.4, 2.4), scale: v3(1.2, 0.75, 0.55))
                    loop.eulerAngles.z = b * 0.25
                    pivot.addChildNode(loop)
                }
                pivot.addChildNode(Toy.sphere(1.6, lilac, at: v3(0, 2.4, 2.9)))
            }
            headN.addChildNode(pivot)
            dangle(s < 0 ? "earL" : "earR", pivot)
        }
        face(FaceSpec(center: fc, radius: 15.6, eyeYaw: 0.38, eyePitch: 0.04, eyeR: 2.6, mouthPitch: -0.3, mouthScale: 0.75,
                      cheekYaw: 0.64, cheekPitch: -0.14), on: headN)
        let nose = Toy.sphere(1.2, pink, scale: v3(1.3, 0.9, 0.8), seg: 20)
        onSurface(nose, center: fc, radius: 15.6, yaw: 0, pitch: -0.14, lift: 0.1, parent: headN)
        // little paws
        for s in [-1, 1] as [CGFloat] {
            arm(side: s, at: v3(s * 11.5, 11, 8), rest: 0) { pivot in
                pivot.addChildNode(Toy.sphere(3.5, fluff, at: v3(s * 1.8, -1.2, 1)))
            }
        }
    }

    // MARK: - Posing

    func pose(_ p: Pose) {
        yawN.eulerAngles.y = p.yaw
        squashN.scale = v3(p.sx, p.sy, p.sx)
        leanN.eulerAngles.z = p.lean * p.facing
        headN.eulerAngles.z = p.head * p.facing
        // the front arm is the one on the side the character is turned toward
        let plusIsFront = p.facing < 0
        let plusRaise = plusIsFront ? p.armF : p.armB
        let minusRaise = plusIsFront ? p.armB : p.armF
        armPlus?.eulerAngles.z = armRest.plus + plusRaise
        armMinus?.eulerAngles.z = armRest.minus - minusRaise
        if let (f, b) = feet["footL"] { f.position = b + v3(0, p.footL, 0) }
        if let (f, b) = feet["footR"] { f.position = b + v3(0, p.footR, 0) }
        for (name, a) in p.dangles { if let (n, rest) = dangleN[name] { n.eulerAngles.z = rest + a * p.facing } }

        for (i, e) in eyesOpen.enumerated() {
            e.isHidden = p.eyes != .open
            e.scale = v3(p.eyeSX, max(0.06, p.eyeSY), 1)
            e.position = eyeBase[i] + v3(p.look * 0.9, 0, 0)
        }
        eyesHappy.forEach { $0.isHidden = p.eyes != .happy }
        eyesSleep.forEach { $0.isHidden = p.eyes != .sleep }
        for (i, b) in brows.enumerated() {
            b.opacity = p.brow
            b.eulerAngles.z = (i == 0 ? p.browL : -p.browR)
            b.position = browBase[i] + v3(p.look * 0.9, p.browY * 0.6, 0)
        }
        if current != p.mouth {
            mouths.values.forEach { $0.isHidden = true }
            mouths[p.mouth]?.isHidden = false
            current = p.mouth
        }
        cheeks.forEach { $0.opacity = p.blush }
        splat?.opacity = p.splat
        splat?.scale = v3(1.25 * (0.4 + 0.6 * min(1, p.splat * 2)), 1.0 * (0.4 + 0.6 * min(1, p.splat * 2)), 0.42)
    }
}
