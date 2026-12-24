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
    var look: CGFloat = 0, lookY: CGFloat = 0
    var headYaw: CGFloat = 0, headPitch: CGFloat = 0
    var mouth: Mouth = .smile
    var brow: CGFloat = 0, browL: CGFloat = 0, browR: CGFloat = 0, browY: CGFloat = 0
    var blush: CGFloat = 0.8
    var hug: CGFloat = 0
    var splat: CGFloat = 0

    /// How much has changed since `o`: under 1, nobody could tell the two apart at desktop size.
    func change(from o: Pose) -> CGFloat {
        guard eyes == o.eyes, mouth == o.mouth, facing == o.facing, dangles.count == o.dangles.count else { return 100 }
        var most: CGFloat = 0
        func see(_ a: CGFloat, _ b: CGFloat, _ least: CGFloat) { most = max(most, abs(a - b) / least) }
        let turn: CGFloat = 0.006
        see(yaw, o.yaw, turn); see(sx, o.sx, turn); see(sy, o.sy, turn); see(lean, o.lean, turn); see(head, o.head, turn)
        see(headYaw, o.headYaw, turn); see(headPitch, o.headPitch, turn); see(hug, o.hug, turn)
        see(armF, o.armF, turn * 1.5); see(armB, o.armB, turn * 1.5)
        see(footL, o.footL, 0.25); see(footR, o.footR, 0.25)
        see(eyeSX, o.eyeSX, 0.03); see(eyeSY, o.eyeSY, 0.03); see(look, o.look, 0.03); see(lookY, o.lookY, 0.03)
        see(brow, o.brow, 0.04); see(browL, o.browL, 0.04); see(browR, o.browR, 0.04); see(browY, o.browY, 0.1)
        see(blush, o.blush, 0.04); see(splat, o.splat, 0.02)
        for (k, v) in dangles { guard let w = o.dangles[k] else { return 100 }; see(v, w, 0.018) }
        return most
    }
}

final class Puppet {
    let kind: Kind
    let scene = SCNScene()
    let camera = SCNNode()
    private var easel: Easel?
    private var drawn: Pose?
    private var drawnAt: TimeInterval = 0
    private let root = SCNNode(), leanN = SCNNode(), squashN = SCNNode(), yawN = SCNNode()
    private var headN = SCNNode()
    private var armPlus: SCNNode?, armMinus: SCNNode?
    private var armRest: (plus: CGFloat, minus: CGFloat) = (0, 0)
    private var feet: [String: (SCNNode, SCNVector3)] = [:]
    private var dangleN: [String: (SCNNode, CGFloat)] = [:]
    private var eyesOpen: [SCNNode] = [], pupils: [SCNNode] = []
    private var eyesHappy: [SCNNode] = [], eyesSleep: [SCNNode] = []
    private var brows: [SCNNode] = [], browBase: [SCNVector3] = []
    private var mouths: [Mouth: SCNNode] = [:]
    private var cheeks: [SCNNode] = []
    private var splat: SCNNode?
    private var current: Mouth?
    private var mouthPop: CGFloat = 1
    private var eyeR: CGFloat = 3

    /// Base viewport (points, before size scaling) and where the feet sit inside it.
    static let view = CGSize(width: 150, height: 124)
    static let footY: CGFloat = 14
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
        case .maple, .mochi: buildWoodland()
        }
        light()
        let cam = SCNCamera()
        cam.usesOrthographicProjection = true
        cam.orthographicScale = Double(Puppet.view.height / 2)
        finishLens(cam)
        camera.camera = cam
        let d: CGFloat = 400
        let target = v3(0, Puppet.view.height / 2 - Puppet.footY, 0)
        camera.position = target + v3(0, d * sin(tilt), d * cos(tilt))
        camera.eulerAngles.x = -tilt
        scene.rootNode.addChildNode(camera)
        scene.lightingEnvironment.contents = Toy.environment
        scene.lightingEnvironment.intensity = 0.39
    }

    /// The live view for the desktop, at a given size multiplier.
    func makeNode(scale k: CGFloat) -> SKNode {
        finishForScreen(scene.rootNode)
        let e = Easel(scene: scene, camera: camera)
        easel = e
        resize(k)
        return e.sprite
    }

    /// The live picture leaves SceneKit as linear light, which would show pastel wool as dark brick.
    /// Each material does the last conversion itself, so soft edges blend correctly too.
    private func finishForScreen(_ top: SCNNode) {
        var seen = Set<ObjectIdentifier>()
        top.enumerateHierarchy { n, _ in
            for m in n.geometry?.materials ?? [] where seen.insert(ObjectIdentifier(m)).inserted {
                let own = m.shaderModifiers?[.fragment] ?? "#pragma body\n"
                m.shaderModifiers = [.fragment: own + """

                float liveA = max(_output.color.a, 0.0001);
                _output.color.rgb = pow(saturate(_output.color.rgb / liveA), float3(1.0 / 2.2)) * liveA;
                """]
            }
        }
    }

    /// Under heavy cloud everyone stands in less light.
    func dusk(_ k: CGFloat) {
        guard let s = easel?.sprite, abs(s.colorBlendFactor - k * 0.42) > 0.004 || (k == 0 && s.colorBlendFactor != 0) else { return }
        s.color = NSColor(srgbRed: 0.42, green: 0.50, blue: 0.72, alpha: 1)
        s.colorBlendFactor = k * 0.42
    }

    func resize(_ k: CGFloat) {
        easel?.size = CGSize(width: Puppet.view.width * k, height: Puppet.view.height * k)
        easel?.sprite.position = CGPoint(x: 0, y: (Puppet.view.height / 2 - Puppet.footY * cos(tilt)) * k)
        drawn = nil
    }

    /// A still, antialiased picture (menu portraits, the app icon).
    func snapshot(side: CGFloat, happy: Bool = false, yaw: CGFloat = 0.32, openEyes: Bool = false) -> NSImage {
        var p = Pose()
        p.yaw = yaw
        p.head = kind == .puff || kind == .mochi ? -0.075 : 0.045
        switch kind {
        case .button: p.armF = 0.62
        case .pebble: p.armF = 0.54
        case .puff: p.armF = 0.16
        case .maple: p.armF = 0.28
        case .mochi: p.armF = 0.24
        }
        p.armB = -0.06
        p.look = -yaw * 1.45
        if happy {
            p.eyes = openEyes ? .open : .happy
            p.mouth = .grin
            p.armF = 1.44
            p.blush = 1
            p.eyeSY = openEyes ? 1.06 : 1
        }
        pose(p)
        let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        r.scene = scene
        let cam = SCNNode()
        let c = SCNCamera()
        c.usesOrthographicProjection = true
        let h = kind.height
        c.orthographicScale = Double(h / 2 + 4)
        finishLens(c)
        cam.camera = c
        cam.position = v3(0, h / 2 + 400 * sin(tilt), 400 * cos(tilt))
        cam.eulerAngles.x = -tilt
        scene.rootNode.addChildNode(cam)
        r.pointOfView = cam
        let big = r.snapshot(atTime: 0, with: CGSize(width: side * 3, height: side * 3), antialiasingMode: .multisampling4X)
        cam.removeFromParentNode()
        // ambient occlusion turns multisampling off, so smooth edges come from reducing a larger render
        guard let cg = big.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return big }
        let small = Paint.image(CGSize(width: side, height: side), scale: 1) { $0.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side)) }
        return NSImage(cgImage: small, size: NSSize(width: side, height: side))
    }

    private func finishLens(_ lens: SCNCamera) {
        lens.zNear = 305
        lens.zFar = 495
        // no ambient occlusion: it made every friend render through buffers the size of the screen,
        // more than 100 MB each, and switched off multisampling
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
                l.shadowSampleCount = 6
                l.shadowMapSize = CGSize(width: 512, height: 512)
                l.shadowColor = NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.3, alpha: 0.38)
                l.orthographicScale = 60
                l.zNear = 1; l.zFar = 600
                l.shadowMode = .forward
            }
            let n = SCNNode()
            n.light = l
            n.eulerAngles = euler
            n.position = v3(-76, 145, 110)
            scene.rootNode.addChildNode(n)
        }
        add(.ambient, 0xf0e7ff, 95)
        add(.directional, 0xffebce, 735, euler: v3(-0.7, -0.6, 0), shadow: true)    // key: warm, from the upper left
        add(.directional, 0xc9deff, 270, euler: v3(-0.15, 0.95, 0))                 // fill: cool, from the right
        add(.directional, 0xffdeac, 620, euler: v3(-0.4, .pi, 0))                  // rim: from behind
    }

    // MARK: - Face kit

    private func onSurface(_ n: SCNNode, center c: SCNVector3, radius r: CGFloat, yaw a: CGFloat, pitch b: CGFloat, lift: CGFloat = 0.15, parent: SCNNode) {
        let dir = v3(sin(a) * cos(b), sin(b), cos(a) * cos(b))
        n.position = c + dir * (r + lift)
        parent.addChildNode(n)
        // The face is defined in head-local coordinates. Its normal must rotate with the head.
        n.eulerAngles = v3(-b, a, 0)
    }

    private struct FaceSpec {
        var center: SCNVector3
        var radius: CGFloat
        var eyeYaw: CGFloat, eyePitch: CGFloat, eyeR: CGFloat
        var mouthPitch: CGFloat
        var mouthScale: CGFloat = 1
        var cheekYaw: CGFloat, cheekPitch: CGFloat
    }

    /// A thin shell just above the face, painted in (yaw, pitch) space, so colour wraps with the head
    /// instead of sitting on it like a sticker.
    private func blushShell(_ f: FaceSpec) -> SCNNode {
        let img = Paint.image(CGSize(width: 512, height: 256), scale: 2) { ctx in
            ctx.translateBy(x: 256, y: 128)
            ctx.scaleBy(x: 1, y: -1)
            for s in [-1, 1] as [CGFloat] {
                let c = CGPoint(x: s * f.cheekYaw / (2 * .pi) * 512, y: f.cheekPitch / .pi * 256)
                Paint.soft(ctx, CGRect(x: c.x - 20, y: c.y - 14, width: 40, height: 28), Paint.c(0xff7f7a, 0.62), hard: 0.12)
            }
        }
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.roughness.contents = 0.9
        m.metalness.contents = 0.0
        m.diffuse.contents = NSImage(cgImage: img, size: NSSize(width: 512, height: 256))
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        let r = f.radius + 0.12
        let n = Toy.node(Toy.egg(bottom: -r, top: r, radius: r, center: 0), m, at: f.center)
        n.eulerAngles.y = .pi
        n.castsShadow = false
        return n
    }

    private func eye(radius r: CGFloat, side: CGFloat, ink: SCNMaterial) -> SCNNode {
        let eye = SCNNode()
        let white = Toy.mat(0xfff9ed, .smooth, rim: 0.05)
        eye.addChildNode(Toy.sphere(1.09 * r, white, scale: v3(1, 1.1, 0.3)))
        let iris = SCNNode()
        let tint: UInt32
        switch kind {
        case .pebble: tint = 0x427999
        case .puff: tint = 0x905a71
        case .mochi: tint = 0x936040
        default: tint = 0x965332
        }
        iris.addChildNode(Toy.sphere(r, ink, scale: v3(1, 1.1, 0.35)))
        iris.addChildNode(Toy.sphere(r * 0.89, Toy.mat(tint, .glossy, rim: 0), at: v3(0, -r * 0.07, r * 0.13),
                                     scale: v3(1, 1.06, 0.33)))
        iris.addChildNode(Toy.sphere(r * 0.8, Toy.mat(0x1c1320, .glossy, rim: 0), at: v3(0, r * 0.14, r * 0.28),
                                     scale: v3(1, 1.1, 0.32)))
        let glint = Toy.flat(0xffffff, glow: 1)
        iris.addChildNode(Toy.sphere(r * 0.29, glint, at: v3(-r * 0.31, r * 0.44, r * 0.47), seg: 16))
        iris.addChildNode(Toy.sphere(r * 0.13, glint, at: v3(r * 0.36, -r * 0.36, r * 0.46), seg: 12))
        iris.scale = v3(1, 0.99, 0.66)
        iris.position = v3(0, 0, r * 0.32)
        eye.addChildNode(iris)
        pupils.append(iris)
        return eye
    }

    private func face(_ f: FaceSpec, on parent: SCNNode) {
        let ink = Toy.mat(0x301e28, .smooth, rim: 0)
        eyeR = f.eyeR
        let blush = blushShell(f)
        parent.addChildNode(blush)
        cheeks.append(blush)
        for s in [-1, 1] as [CGFloat] {
            let e = eye(radius: f.eyeR, side: s, ink: ink)
            onSurface(e, center: f.center, radius: f.radius, yaw: s * f.eyeYaw, pitch: f.eyePitch, lift: 0.1, parent: parent)
            eyesOpen.append(e)

            let w = f.eyeR * 1.23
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

            let brow = Toy.shape(Toy.stroke({ path in
                path.move(to: CGPoint(x: -w * 0.62, y: 0))
                path.addQuadCurve(to: CGPoint(x: w * 0.62, y: 0), control: CGPoint(x: 0, y: w * 0.47))
            }, width: f.eyeR * 0.24), Toy.mat(0x663637, .plush, rim: 0), depth: 0.32)
            let browPitch = f.eyePitch + (kind == .button ? 0.31 : 0.355)
            onSurface(brow, center: f.center, radius: f.radius, yaw: s * f.eyeYaw, pitch: browPitch, parent: parent)
            brow.opacity = 0
            brows.append(brow)
            browBase.append(brow.position)
        }

        // mouths
        let k = f.eyeR * 0.85 * f.mouthScale
        let lips = Toy.mat(0x5b2333, .smooth, rim: 0)
        let tongue = Toy.mat(0xff7f96, .smooth, rim: 0)
        func mouth(_ m: Mouth, _ n: SCNNode) {
            onSurface(n, center: f.center, radius: f.radius, yaw: 0, pitch: f.mouthPitch, lift: kind == .mochi ? 0.35 : 0.12, parent: parent)
            n.isHidden = true
            mouths[m] = n
        }
        // A curved upper lip and a pink tongue read even at menu-bar scale.
        func smile(width: CGFloat, depth: CGFloat) -> SCNNode {
            let group = SCNNode()
            let opening = CGMutablePath()
            opening.move(to: CGPoint(x: -width, y: depth * 0.39))
            opening.addQuadCurve(to: CGPoint(x: width, y: depth * 0.39),
                                 control: CGPoint(x: 0, y: -depth * 0.08))
            opening.addCurve(to: CGPoint(x: -width, y: depth * 0.39),
                             control1: CGPoint(x: width * 0.78, y: -depth),
                             control2: CGPoint(x: -width * 0.78, y: -depth))
            opening.closeSubpath()
            group.addChildNode(Toy.shape(opening, lips, depth: 0.25))
            let tonguePath = CGMutablePath()
            tonguePath.move(to: CGPoint(x: -width * 0.59, y: -depth * 0.37))
            tonguePath.addQuadCurve(to: CGPoint(x: width * 0.59, y: -depth * 0.37),
                                    control: CGPoint(x: 0, y: depth * 0.05))
            tonguePath.addQuadCurve(to: CGPoint(x: -width * 0.59, y: -depth * 0.37),
                                    control: CGPoint(x: 0, y: -depth * 0.87))
            tonguePath.closeSubpath()
            let lowerLip = Toy.shape(tonguePath, tongue, depth: 0.12)
            lowerLip.position.z = 0.23
            group.addChildNode(lowerLip)
            return group
        }
        // at rest the mouth is only a small stitched curve; animals get the little "w" under the nose
        let w = k * 1.12
        mouth(.smile, Toy.shape(Toy.stroke({ p in
            if self.kind == .button || self.kind == .pebble {
                p.move(to: CGPoint(x: -w * 1.15, y: w * 0.34))
                p.addQuadCurve(to: CGPoint(x: w * 1.15, y: w * 0.34), control: CGPoint(x: 0, y: -w * 0.75))
            }
        }, width: k * 0.34), lips, depth: 0.3))
        if kind != .button && kind != .pebble {
            let muzzle = SCNNode()
            for s in [-1, 1] as [CGFloat] {
                muzzle.addChildNode(Toy.shape(Toy.stroke({ p in
                    p.move(to: CGPoint(x: 0, y: w * 0.4))
                    p.addCurve(to: CGPoint(x: s * w * 1.3, y: w * 0.3), control1: CGPoint(x: s * w * 0.1, y: -w * 0.6), control2: CGPoint(x: s * w * 1.1, y: -w * 0.6))
                }, width: k * 0.36), lips, depth: 0.3))
            }
            mouths[.smile]?.removeFromParentNode()
            mouth(.smile, muzzle)
        }
        mouth(.grin, smile(width: k * 1.62, depth: k * 1.95))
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

    // Paint markings onto the curved face so they follow the plush instead of floating above it.
    private func hood(_ base: UInt32, radius: CGFloat) -> SCNNode {
        let material = Toy.mat(base, .plush, tile: CGSize(width: 8, height: 4), rim: 0.19)
        let img = Paint.image(CGSize(width: 512, height: 256), scale: 2) { ctx in
            ctx.setFillColor(Paint.c(base))
            ctx.fill(CGRect(x: 0, y: 0, width: 512, height: 256))
            ctx.translateBy(x: 256, y: 128)
            ctx.scaleBy(x: 1, y: -1)
            let patch = CGMutablePath()
            if kind == .maple {
                patch.move(to: CGPoint(x: -148, y: -60))
                patch.addCurve(to: CGPoint(x: 0, y: -10), control1: CGPoint(x: -97, y: 55), control2: CGPoint(x: -49, y: -25))
                patch.addCurve(to: CGPoint(x: 148, y: -60), control1: CGPoint(x: 49, y: -25), control2: CGPoint(x: 97, y: 55))

            } else {
                patch.move(to: CGPoint(x: -115, y: -88))
                patch.addCurve(to: CGPoint(x: 0, y: 35), control1: CGPoint(x: -110, y: 25), control2: CGPoint(x: -44, y: 94))
                patch.addCurve(to: CGPoint(x: 115, y: -88), control1: CGPoint(x: 44, y: 94), control2: CGPoint(x: 110, y: 25))
            }
            patch.addLine(to: CGPoint(x: 182, y: -128))
            patch.addLine(to: CGPoint(x: -182, y: -128))
            patch.closeSubpath()
            ctx.addPath(patch)
            ctx.setFillColor(Paint.c(0xffefd9))
            ctx.fillPath()
        }
        material.diffuse.contents = NSImage(cgImage: img, size: NSSize(width: 512, height: 256))
        let n = Toy.node(Toy.egg(bottom: -radius, top: radius, radius: radius, center: 0), material)
        n.eulerAngles.y = .pi
        return n
    }

    private func blossom(at point: SCNVector3, on parent: SCNNode, tint: UInt32, scale: CGFloat = 1) {
        let flower = SCNNode()
        let petals = Toy.mat(tint, .plush)
        for i in 0..<5 {
            let a = CGFloat(i) * 2 * .pi / 5
            let petal = Toy.sphere(1.55, petals, at: v3(2.1 * sin(a), 2.1 * cos(a), 0), scale: v3(1, 1.34, 0.63), seg: 16)
            petal.eulerAngles.z = -a
            flower.addChildNode(petal)
        }
        flower.addChildNode(Toy.sphere(1.55, Toy.mat(0xffbc49, .smooth), at: v3(0, 0, 0.8), seg: 18))
        flower.position = point
        flower.eulerAngles.y = atan2(point.x, point.z)
        flower.scale = v3(scale, scale, scale)
        parent.addChildNode(flower)
    }

    /// A rolled ribbed trim with a rounded lip, cast on the same axis as the garment.
    private func ribbing(radius: CGFloat, height: CGFloat, color: UInt32, at center: SCNVector3) -> SCNNode {
        let h = height / 2
        let yarn = Toy.wool(color, columns: max(12, radius * 5), rows: 2)
        let trim = Toy.turned([(radius - 1.6, -h), (radius - 0.6, -h), (radius, -h * 0.67),
                              (radius + 0.15, 0), (radius, h * 0.67), (radius - 0.6, h), (radius - 1.6, h)],
                             material: yarn)
        trim.position = center
        return trim
    }

    /// Sleeves, hem and collar sit on the moving rig so a raised hand carries its whole cuff.
    private func pullover(color: UInt32, trim: UInt32, paws: SCNMaterial, length: CGFloat) {
        let torso = Toy.turned([(0, 4), (9, 4), (12.7, 4.8), (13.8, 7.2), (13.6, 10.5),
                               (12.8, 14), (11.4, 17.5), (9.4, 20), (5, 21), (0, 21)],
                              material: Toy.wool(color, columns: 42, rows: 15))
        torso.scale.z = 0.87
        yawN.addChildNode(torso)
        let hem = ribbing(radius: 13, height: 2.5, color: trim, at: v3(0, 5, 0))
        hem.scale.z = 0.89
        yawN.addChildNode(hem)
        let neck = ribbing(radius: 12.8, height: 4.9, color: trim, at: v3(0, 19, 0))
        neck.eulerAngles.z = -0.06
        yawN.addChildNode(neck)
        for side in [-1, 1] as [CGFloat] {
            arm(side: side, at: v3(10.3 * side, 16, 3.5), rest: 0.34 * side) { pivot in
                let sleeve = Toy.turned([(0, -7.9), (3.2, -7.6), (4.3, -6), (4.65, -3.8), (4.3, -1.2),
                                         (3, 1.7), (0, 2.8)], material: Toy.wool(color, columns: 17, rows: 8), segments: 28)
                let cuff = ribbing(radius: 3.95, height: 2.1, color: trim, at: v3(0, -7.2, 0))
                sleeve.addChildNode(cuff)
                sleeve.addChildNode(Toy.sphere(3.1, paws, at: v3(0, -9.3, 0.45), scale: v3(1, 1.13, 1)))
                sleeve.addChildNode(Toy.sphere(1.45, paws, at: v3(-side * 2.1, -8.8, 2.15), seg: 18))
                sleeve.eulerAngles.x = -0.41
                sleeve.scale.y = length
                pivot.addChildNode(sleeve)
            }
        }
    }

    // MARK: - Button, a plush snowman in a knitted beanie

    private func buildButton() {
        let snow = Toy.mat(0xeef2fa, .plush, tile: CGSize(width: 7, height: 7), rim: 0.2, rimTint: 0xd8e6ff)
        let coral = Toy.wool(0xdf5960, columns: 41, rows: 12)
        let cream = Toy.wool(0xffdfab, columns: 7, rows: 2)
        let teal = Toy.wool(0x328c83, columns: 5, rows: 9)

        yawN.addChildNode(Toy.node(Toy.egg(bottom: 0, top: 31, radius: 17.5, center: 14), snow))
        // buttons
        for (b, r) in [(0.28, 1.7), (-0.1, 1.9)] as [(CGFloat, CGFloat)] {
            let n = Toy.sphere(r, Toy.mat(0x513329, .smooth, rim: 0.1), scale: v3(1, 1, 0.58), seg: 22)
            let thread = Toy.mat(0xf1c08c, .smooth)
            for angle in [-0.75, 0.75] as [CGFloat] {
                let stitch = Toy.sphere(0.21, thread, at: v3(0, 0, r), scale: v3(1, 4.2, 1), seg: 10)
                stitch.eulerAngles.z = angle
                n.addChildNode(stitch)
            }
            onSurface(n, center: v3(0, 14, 0), radius: 17.2, yaw: 0, pitch: b, lift: 0.22, parent: yawN)
        }
        // scarf
        let wrap = ribbing(radius: 16.2, height: 6.1, color: 0x3e9088, at: v3(0, 29.2, 0))
        wrap.eulerAngles.z = 0.07
        yawN.addChildNode(wrap)
        let tailPivot = SCNNode()
        tailPivot.position = v3(-7, 28, 14.4)
        let tail = Toy.node(SCNBox(width: 6.2, height: 13.5, length: 2.8, chamferRadius: 1.3), teal, at: v3(0, -6.6, 0))
        let stripe = Toy.node(SCNBox(width: 6.4, height: 1.6, length: 3.0, chamferRadius: 0.6), cream, at: v3(0, -2.5, 0))
        tail.addChildNode(stripe)
        for index in -2...2 {
            let tassel = Toy.sphere(0.64, teal, at: v3(CGFloat(index) * 1.19, -7.1, 0), scale: v3(0.8, 1.98, 1), seg: 12)
            tail.addChildNode(tassel)
        }
        tailPivot.addChildNode(tail)
        tailPivot.eulerAngles = v3(-0.2, 0, -0.25)
        yawN.addChildNode(tailPivot)
        dangle("scarfTail", tailPivot)

        // head
        headN.position = v3(0, 27, 0)
        yawN.addChildNode(headN)
        headN.scale = v3(1.29, 1.12, 1.16)
        let hc = v3(0, 12.8, 0)
        headN.addChildNode(Toy.sphere(14, snow, at: hc, scale: v3(1, 1, 1)))
        let hat = SCNNode()
        hat.position = v3(0, 20.4, -0.6)
        hat.eulerAngles = v3(-0.07, 0, -0.09)
        let crown = Toy.turned([(0, -1), (13.5, -1), (14.7, 1), (14.25, 4.5), (12.4, 8),
                                (9.7, 10.5), (6.4, 12.1), (3, 12.8), (0, 13)], material: coral)
        hat.addChildNode(crown)
        hat.addChildNode(ribbing(radius: 15.5, height: 5.5, color: 0xf99275, at: v3(0, 0.65, 0)))
        let pomPivot = SCNNode()
        pomPivot.position = v3(0, 11.8, 0)
        pomPivot.addChildNode(Toy.sphere(5, Toy.mat(0xf6e9d6, .fluffy, tile: CGSize(width: 3, height: 3), rim: 0.25, rimTint: 0xfff4e0), at: v3(0, 3.2, 0)))
        hat.addChildNode(pomPivot)
        blossom(at: v3(-9.2, 0.8, 13.2), on: hat, tint: 0xffecce, scale: 0.67)
        headN.addChildNode(hat)
        dangle("pom", pomPivot)

        face(FaceSpec(center: hc, radius: 14, eyeYaw: 0.42, eyePitch: 0.0, eyeR: 2.95, mouthPitch: -0.33, mouthScale: 0.66,
                      cheekYaw: 0.76, cheekPitch: -0.27), on: headN)
        // carrot nose
        let nose = SCNNode()
        let cone = Toy.node(SCNCone(topRadius: 0.25, bottomRadius: 1.6, height: 4.4), Toy.mat(0xff8a2e, .smooth, rim: 0.2, rimTint: 0xffe0c0), at: v3(0, 0, 2.1))
        cone.eulerAngles.x = .pi / 2
        nose.addChildNode(cone)
        onSurface(nose, center: hc, radius: 14, yaw: 0, pitch: -0.08, lift: -0.35, parent: headN)
        nose.eulerAngles.x -= 0.12

        // stubby plush arms with knitted mittens
        for s in [-1, 1] as [CGFloat] {
            arm(side: s, at: v3(s * 12, 23, 6), rest: s * -0.88) { pivot in
                let cap = Toy.node(SCNCapsule(capRadius: 3.3, height: 13), snow, at: v3(s * 5.5, 0, 0))
                cap.eulerAngles.z = .pi / 2
                pivot.addChildNode(cap)
                pivot.addChildNode(Toy.sphere(4.6, Toy.wool(0xe65e62, columns: 16, rows: 8), at: v3(s * 10, 0.3, 2.1)))
                pivot.addChildNode(Toy.sphere(2.1, coral, at: v3(s * 8.6, 3.2, 3.1)))
            }
        }
    }

    // MARK: - Pebble, a round little penguin with a mint scarf

    private func buildPebble() {
        let navy = Toy.mat(0x435983, .plush, tile: CGSize(width: 7, height: 7), rim: 0.42, rimTint: 0xb4caff)
        let cream = Toy.mat(0xf6efe3, .plush, tile: CGSize(width: 5, height: 5), rim: 0.15, rimTint: 0xfff4e0)
        let orange = Toy.mat(0xffa23a, .smooth, rim: 0.25, rimTint: 0xffe6c0)
        let mint = Toy.wool(0x60c2ad, columns: 4, rows: 7)

        yawN.addChildNode(Toy.sphere(14, navy, at: v3(0, 14, 0)))
        yawN.addChildNode(Toy.sphere(10.8, cream, at: v3(0, 11.8, 6), scale: v3(1, 0.94, 0.83)))
        for s in [-1, 1] as [CGFloat] {
            let foot = Toy.sphere(3.6, orange, at: v3(s * 5.2, 1.7, 7), scale: v3(1.3, 0.5, 1.6))
            yawN.addChildNode(foot)
            feet[s < 0 ? "footL" : "footR"] = (foot, foot.position)
        }
        let collar = ribbing(radius: 15.2, height: 5, color: 0x55b5a8, at: v3(0, 18.8, 0.7))
        collar.eulerAngles.z = -0.07
        yawN.addChildNode(collar)
        let tail = SCNNode()
        tail.position = v3(6, 18, 13.5)
        for y in [-6.6, -8.2] as [CGFloat] {
            tail.addChildNode(Toy.node(SCNBox(width: 4.8, height: 0.76, length: 2.55, chamferRadius: 0.3), cream, at: v3(0, y, 0)))
        }
        tail.addChildNode(Toy.node(SCNBox(width: 5, height: 10, length: 2.4, chamferRadius: 1.1), mint, at: v3(0, -4, 0)))
        tail.eulerAngles.z = 0.18
        yawN.addChildNode(tail)
        dangle("scarfTail", tail)

        headN.position = v3(0, 30, 0)
        yawN.addChildNode(headN)
        headN.scale = v3(1.26, 1, 1.12)
        headN.addChildNode(hood(0x435983, radius: 15))
        let fc = v3(0, 0, 0)
        let muff = Toy.mat(0xdf8b81, .fluffy)
        let band = SCNTorus(ringRadius: 15.4, pipeRadius: 1.15)
        let bandNode = Toy.node(band, muff, at: v3(0, 0, -1))
        bandNode.eulerAngles.x = .pi / 2
        headN.addChildNode(bandNode)
        for side in [-1, 1] as [CGFloat] {
            headN.addChildNode(Toy.sphere(4.7, muff, at: v3(side * 14.8, 0, -0.4), scale: v3(0.7, 1, 1)))
            let pad = Toy.sphere(3.55, Toy.wool(0xfeb599, columns: 12, rows: 9), at: v3(side * 17.1, 0, -0.4),
                                 scale: v3(0.47, 1, 1))
            headN.addChildNode(pad)
        }
        for s in [-1, 1] as [CGFloat] {
            let tuft = Toy.sphere(2.1, navy, at: v3(s * 1.5, 14.6, 0), scale: v3(0.78, 1.9, 0.8))
            tuft.eulerAngles.z = -s * 0.56
            headN.addChildNode(tuft)
        }
        face(FaceSpec(center: fc, radius: 15, eyeYaw: 0.45, eyePitch: 0.03, eyeR: 3.05,
                      mouthPitch: -0.29, mouthScale: 0.55, cheekYaw: 0.76, cheekPitch: -0.26), on: headN)
        let beak = Toy.sphere(2.4, orange, scale: v3(1.16, 0.58, 1.08))
        onSurface(beak, center: fc, radius: 15, yaw: 0, pitch: -0.095, lift: 0.2, parent: headN)

        // flippers
        for s in [-1, 1] as [CGFloat] {
            arm(side: s, at: v3(s * 13.2, 20, 0), rest: s * 0.12) { pivot in
                let f = Toy.node(Toy.egg(bottom: -13.8, top: 1, radius: 3.7, center: -4), navy, scale: v3(0.91, 1, 1.2))
                pivot.addChildNode(f)
            }
        }
    }

    // MARK: - Puff, a cloud of a bunny with a lilac bow

    private func buildPuff() {
        let fluff = Toy.mat(0xffebdf, .fluffy, tile: CGSize(width: 6, height: 6), rim: 0.28, rimTint: 0xffe9e0)
        let pink = Toy.mat(0xee899a, .plush, tile: CGSize(width: 3, height: 3), rim: 0.15, rimTint: 0xffe0ea)
        let lilac = Toy.mat(0xb09adf, .smooth, rim: 0.2, rimTint: 0xeee0ff)

        pullover(color: 0xb5a0dd, trim: 0x8367aa, paws: fluff, length: 0.91)
        blossom(at: v3(0, 11, 12), on: yawN, tint: 0xfff5df, scale: 0.84)
        yawN.addChildNode(Toy.sphere(5.2, fluff, at: v3(0, 9.5, -10.6)))     // tail
        for s in [-1, 1] as [CGFloat] {
            let foot = Toy.sphere(4, fluff, at: v3(s * 6.1, 3, 5.6), scale: v3(1.05, 0.8, 1.25))
            yawN.addChildNode(foot)
            feet[s < 0 ? "footL" : "footR"] = (foot, foot.position)
        }
        headN.position = v3(0, 21, 0)
        yawN.addChildNode(headN)
        let fc = v3(0, 10.5, 0)
        headN.scale = v3(1.19, 0.94, 1)
        headN.addChildNode(Toy.sphere(15.6, fluff, at: fc))
        // ears
        for s in [-1, 1] as [CGFloat] {
            let pivot = SCNNode()
            pivot.position = v3(s * 6, 22, 0)
            pivot.eulerAngles.z = -s * 0.32
            let ear = Toy.node(Toy.egg(bottom: 0, top: 17, radius: 4.3, center: 7.5), fluff, scale: v3(1, 1, 0.55))
            ear.addChildNode(Toy.node(Toy.egg(bottom: 2.5, top: 15, radius: 2.4, center: 7.5), pink, at: v3(0, 0, 3.8), scale: v3(1, 1, 0.55)))
            if s < 0 { ear.eulerAngles.z = 0.25; ear.position = v3(-0.5, 0, 0) }   // one ear flops a little
            pivot.addChildNode(ear)
            if s > 0 {
                for b in [-1, 1] as [CGFloat] {
                    let loop = Toy.sphere(3, lilac, at: v3(b * 3.2, 3.8, 5.4), scale: v3(1.2, 0.75, 0.55))
                    loop.eulerAngles.z = b * 0.25
                    pivot.addChildNode(loop)
                }
                pivot.addChildNode(Toy.sphere(1.6, lilac, at: v3(0, 3.8, 6.3)))
            }
            headN.addChildNode(pivot)
            dangle(s < 0 ? "earL" : "earR", pivot)
        }
        face(FaceSpec(center: fc, radius: 15.6, eyeYaw: 0.45, eyePitch: 0.02, eyeR: 3.3, mouthPitch: -0.24, mouthScale: 0.6,
                      cheekYaw: 0.78, cheekPitch: -0.24), on: headN)
        let nose = Toy.sphere(1.2, pink, scale: v3(1.3, 0.9, 0.8), seg: 20)
        onSurface(nose, center: fc, radius: 15.6, yaw: 0, pitch: -0.1, lift: 0.1, parent: headN)
    }

    private func buildWoodland() {
        let fox = kind == .maple
        let coat = Toy.mat(fox ? 0xde8650 : 0xc5926a, .plush, rim: 0.18, rimTint: 0xffdbc0)
        let cream = Toy.mat(0xffe7c6, .fluffy, rim: 0.12)
        let paws = Toy.mat(fox ? 0x844939 : 0xaf795a, .plush)
        let pink = Toy.mat(0xf3968a, .smooth)
        if fox {
            yawN.addChildNode(Toy.node(Toy.egg(bottom: 0, top: 25, radius: 12.8, center: 10), coat))
            let bib = Toy.sphere(7, cream, at: v3(0, 8.5, 9.6), scale: v3(1, 1, 0.6))
            yawN.addChildNode(bib)
            let cape = Toy.turned([(0, 11.6), (13, 11.6), (15.7, 11.9), (16.3, 13), (15, 16), (12.7, 19.2), (9, 21)],
                                  material: Toy.wool(0x318579, columns: 42, rows: 7))
            cape.eulerAngles.z = 0.04
            let piping = SCNTorus(ringRadius: 15.75, pipeRadius: 0.48)
            cape.addChildNode(Toy.node(piping, Toy.mat(0xffcf7c, .smooth), at: v3(0, 12, 0)))
            yawN.addChildNode(cape)
            yawN.addChildNode(ribbing(radius: 13.3, height: 3.4, color: 0x50a594, at: v3(0, 19, 0.8)))
        } else {
            pullover(color: 0xe7ae54, trim: 0xa96b3c, paws: paws, length: 1.05)
        }
        headN.position = v3(0, 32, 0)
        headN.scale = fox ? v3(1.27, 1.01, 1.06) : v3(1.26, 1.11, 1.12)
        if fox {
            let bell = Toy.mat(0xf7b441, .smooth)
            yawN.addChildNode(Toy.sphere(2.8, bell, at: v3(0, 14, 16.5)))
            yawN.addChildNode(Toy.sphere(0.65, paws, at: v3(0, 14, 19.25)))
        } else {
            blossom(at: v3(-5, 17.8, 12.3), on: yawN, tint: 0xffefbb, scale: 0.9)
        }
        yawN.addChildNode(headN)
        headN.addChildNode(fox ? hood(0xde8650, radius: 15.3) : Toy.sphere(15.3, coat))
        for side in [-1, 1] as [CGFloat] {
            let ear = SCNNode()
            ear.position = v3(side * 10, 10, -1)
            ear.eulerAngles.z = -side * (fox ? 0.28 : 0.34)
            if fox {
                ear.addChildNode(Toy.node(Toy.egg(bottom: -5, top: 12.8, radius: 5.8, center: -1), coat))
                ear.addChildNode(Toy.node(Toy.egg(bottom: -2, top: 9, radius: 3.2, center: 0), pink,
                                          at: v3(0, 0, 3.2), scale: v3(1, 1, 0.85)))
            } else {
                ear.addChildNode(Toy.sphere(5.9, coat))
                ear.addChildNode(Toy.sphere(3.8, pink, at: v3(0, 0, 3.2)))
            }
            headN.addChildNode(ear)
            dangle(side < 0 ? "earL" : "earR", ear)
            let foot = Toy.sphere(4.5, paws, at: v3(side * 5.9, 3, 6), scale: v3(1, 0.75, 1.27))
            yawN.addChildNode(foot)
            feet[side < 0 ? "footL" : "footR"] = (foot, foot.position)
            guard fox else { continue }
            arm(side: side, at: v3(side * 11.5, 13, 3.6), rest: side * 0.34) { pivot in
                pivot.addChildNode(Toy.sphere(3.55, coat, at: v3(0, -2, 0), scale: v3(1, 1.22, 1)))
                pivot.addChildNode(Toy.sphere(3.4, paws, at: v3(0, -5, 1.75)))
            }
        }
        if fox {
            let tail = SCNNode()
            tail.position = v3(-6, 7, -7)
            tail.eulerAngles.z = 0.84
            tail.addChildNode(Toy.sphere(6.7, coat, at: v3(0, 10, 0), scale: v3(1, 1.75, 1)))
            tail.addChildNode(Toy.node(Toy.egg(bottom: 15, top: 26, radius: 5.3, center: 16), cream))
            yawN.addChildNode(tail)
            dangle("tail", tail)
        } else {
            // A pair of tender leaves on Mochi's head.
            for side in [-1, 1] as [CGFloat] {
                let leaf = Toy.sphere(2.2, Toy.mat(side < 0 ? 0x60996b : 0x92b951, .smooth),
                                      at: v3(side * 3, 16.5, 0), scale: v3(1, 2, 0.6))
                leaf.eulerAngles.z = -side * 0.98
                headN.addChildNode(leaf)
            }
        }
        if !fox {
            headN.addChildNode(Toy.sphere(4.9, cream, at: v3(0, -3.6, 12.9), scale: v3(1.1, 0.76, 0.42)))
        }
        face(FaceSpec(center: v3(0, 0, 0.65), radius: 15.4, eyeYaw: fox ? 0.47 : 0.45, eyePitch: fox ? 0.04 : 0.07,
                      eyeR: fox ? 3.1 : 3.0, mouthPitch: fox ? -0.25 : -0.29, mouthScale: 0.6, cheekYaw: 0.78, cheekPitch: -0.25), on: headN)
        headN.addChildNode(Toy.sphere(1.55, Toy.mat(0x39212a, .glossy), at: v3(0, -1.8, 15.8), scale: v3(1.25, 0.82, 0.8)))
    }

    // MARK: - Posing

    func pose(_ p: Pose) {
        // a change too small to see is not worth a new picture
        if easel?.warming == true { return }
        // breathing and looking about are slow: a dozen pictures a second show all of it. Anything quicker is drawn as it happens
        if easel != nil, let drawn, mouthPop > 0.98 {
            let change = p.change(from: drawn), now = CACurrentMediaTime()
            if change < 1 || change < 4 && now - drawnAt < 0.075 { return }
        }
        defer { if let easel, easel.draw() { drawn = p; drawnAt = CACurrentMediaTime() } }
        yawN.eulerAngles.y = p.yaw
        squashN.scale = v3(p.sx, p.sy, p.sx)
        leanN.eulerAngles.z = p.lean * p.facing
        headN.eulerAngles = v3(-p.headPitch, p.headYaw, p.head * p.facing)
        // the front arm is the one on the side the character is turned toward
        let plusIsFront = p.facing < 0
        let plusRaise = plusIsFront ? p.armF : -p.armB
        let minusRaise = plusIsFront ? -p.armB : p.armF
        armPlus?.eulerAngles.z = armRest.plus + plusRaise
        armMinus?.eulerAngles.z = armRest.minus - minusRaise
        if kind == .mochi {
            armPlus?.eulerAngles = v3(-1.45 * p.hug, -1.1 * p.hug, armRest.plus + plusRaise * (1 - p.hug))
            armMinus?.eulerAngles = v3(-1.45 * p.hug, 1.1 * p.hug, armRest.minus - minusRaise * (1 - p.hug))
        }
        if let (f, b) = feet["footL"] { f.position = b + v3(0, p.footL, 0) }
        if let (f, b) = feet["footR"] { f.position = b + v3(0, p.footR, 0) }
        for (name, a) in p.dangles { if let (n, rest) = dangleN[name] { n.eulerAngles.z = rest + a * p.facing } }

        for (i, e) in eyesOpen.enumerated() {
            e.isHidden = p.eyes != .open
            e.scale = v3(p.eyeSX, max(0.06, p.eyeSY), 1)
            pupils[i].position.x = p.look * eyeR * 0.13
            pupils[i].position.y = p.lookY * eyeR * 0.13
        }
        eyesHappy.forEach { $0.isHidden = p.eyes != .happy }
        eyesSleep.forEach { $0.isHidden = p.eyes != .sleep }
        for (i, b) in brows.enumerated() {
            b.opacity = p.brow * 0.9
            b.isHidden = p.brow < 0.01
            b.eulerAngles.z = i == 0 ? p.browL : p.browR
            b.position = browBase[i] + v3(p.look * 0.9, p.browY * 0.6, 0)
        }
        if current != p.mouth {
            mouths.values.forEach { $0.isHidden = true }
            mouths[p.mouth]?.isHidden = false
            mouthPop = current == nil ? 1 : 0
            current = p.mouth
        }
        if let m = mouths[p.mouth] {
            // a new mouth opens up rather than switching on
            mouthPop += (1 - mouthPop) * 0.3
            m.scale = v3(0.8 + 0.2 * mouthPop, 0.35 + 0.65 * mouthPop, 1)
        }
        cheeks.forEach { $0.opacity = p.blush }
        splat?.opacity = p.splat
        splat?.scale = v3(1.25 * (0.4 + 0.6 * min(1, p.splat * 2)), 1.0 * (0.4 + 0.6 * min(1, p.splat * 2)), 0.42)
    }
}
