// The pictures in the README: the app's own friends, photographed on little felt sets.
//   mkdir -p build/cards && cp tools/postcards.swift build/cards/main.swift
//   swiftc -O $(ls Sources/*.swift | grep -v main.swift) build/cards/main.swift -o build/postcards
//   build/postcards <folder> [samples] [scale] [names...]
// Every picture is many exposures added up. Between them the lens and the lights move a little, which is what makes
// real soft shadows and a real out-of-focus background.
import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import SceneKit

setbuf(stdout, nil)
let args = CommandLine.arguments
let folder = args[1], samples = args.count > 2 ? Int(args[2])! : 24, quality = args.count > 3 ? CGFloat(Double(args[3])!) : 0.5
let wanted = Set(args.dropFirst(4))
typealias V = SCNVector3
private func +(a: V, b: V) -> V { V(a.x + b.x, a.y + b.y, a.z + b.z) }
private func -(a: V, b: V) -> V { V(a.x - b.x, a.y - b.y, a.z - b.z) }
private func *(a: V, k: CGFloat) -> V { V(a.x * k, a.y * k, a.z * k) }
private func unit(_ a: V) -> V { a * (1 / max(1e-6, sqrt(a.x * a.x + a.y * a.y + a.z * a.z))) }
private func cross(_ a: V, _ b: V) -> V { V(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }

// MARK: - Noise and meshes
func grit(_ x: Int, _ y: Int) -> CGFloat { var h = UInt64(bitPattern: Int64(x &* 374_761_393 &+ y &* 668_265_263)); h = (h ^ (h >> 13)) &* 1_274_126_177; return CGFloat((h ^ (h >> 16)) & 0xffff) / 65535 }
func noise(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
    let i = floor(x), j = floor(y); var u = x - i, v = y - j; u = u * u * (3 - 2 * u); v = v * v * (3 - 2 * v)
    let a = Int(i), b = Int(j)
    return (grit(a, b) * (1 - u) + grit(a + 1, b) * u) * (1 - v) + (grit(a, b + 1) * (1 - u) + grit(a + 1, b + 1) * u) * v
}
func lumps(_ x: CGFloat, _ y: CGFloat) -> CGFloat { noise(x, y) * 0.6 + noise(x * 2.1 + 5, y * 2.1) * 0.27 + noise(x * 4.3, y * 4.3 + 9) * 0.13 }
func mesh(_ v: [V], _ n: [V], _ c: [(CGFloat, CGFloat, CGFloat)]? = nil, _ uv: [CGPoint]? = nil, _ idx: [UInt32]) -> SCNGeometry {
    var s = [SCNGeometrySource(vertices: v), SCNGeometrySource(normals: n)]
    if let uv { s.append(SCNGeometrySource(textureCoordinates: uv)) }
    if let c {
        let f = c.flatMap { [Float($0.0), Float($0.1), Float($0.2), 1] }
        s.append(SCNGeometrySource(data: f.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: .color, vectorCount: c.count, usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16))
    }
    return SCNGeometry(sources: s, elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
}
func rgb(_ h: UInt32) -> (CGFloat, CGFloat, CGFloat) { func l(_ v: UInt32) -> CGFloat { pow(CGFloat(v & 0xff) / 255, 2.2) }; return (l(h >> 16), l(h >> 8), l(h)) }
func mixed(_ a: UInt32, _ b: UInt32, _ t: CGFloat) -> UInt32 { var o: UInt32 = 0; for s in [UInt32(16), 8, 0] { let x = CGFloat((a >> s) & 0xff), y = CGFloat((b >> s) & 0xff); o |= UInt32(max(0, min(255, x + (y - x) * t))) << s }; return o }

/// Thousands of short fibres standing on a surface: grass, pompom trees, felt hills.
func fibres(_ roots: [(p: V, n: V, tone: UInt32)], length: CGFloat, width: CGFloat, _ g: inout SeededRNG) -> SCNNode {
    var v: [V] = [], n: [V] = [], uv: [CGPoint] = [], idx: [UInt32] = [], tones: [UInt32] = [], place: [UInt32: Int] = [:]
    for r in roots {
        let lean = unit(r.n + V(g.range(-0.45, 0.45), g.range(-0.2, 0.3), g.range(-0.45, 0.45))), side = unit(cross(lean, V(g.range(-1, 1), g.range(-1, 1), g.range(-1, 1)))) * width
        let l = length * g.range(0.55, 1.2), k = UInt32(v.count), tone = r.tone & 0xf8f8f8, i = place[tone] ?? { tones.append(tone); place[tone] = tones.count - 1; return tones.count - 1 }()
        v += [r.p - side, r.p + side, r.p + lean * l]; n += [r.n, r.n, r.n]; idx += [k, k + 1, k + 2]
        uv += [CGPoint(x: CGFloat(i), y: 0.95), CGPoint(x: CGFloat(i), y: 0.95), CGPoint(x: CGFloat(i), y: g.range(0.03, 0.4))]
    }
    let wide = CGFloat(tones.count)
    let palette = Paint.image(CGSize(width: wide * 4, height: 32), scale: 1) { ctx in
        for (i, t) in tones.enumerated() { ctx.saveGState(); ctx.clip(to: CGRect(x: CGFloat(i) * 4, y: 0, width: 4, height: 32))
            ctx.drawLinearGradient(Paint.gradient([Paint.c(mixed(t, 0x101828, 0.42)), Paint.c(t), Paint.c(mixed(t, 0xfff2d0, 0.25))], [0, 0.6, 1]), start: .zero, end: CGPoint(x: 0, y: 32), options: []); ctx.restoreGState() } }
    let m = SCNMaterial(); m.lightingModel = .physicallyBased; m.diffuse.contents = palette; m.roughness.contents = 1.0; m.metalness.contents = 0.0; m.isDoubleSided = true; m.specular.contents = NSColor.black
    let geo = mesh(v, n, nil, uv.map { CGPoint(x: ($0.x + 0.5) / wide, y: $0.y) }, idx); geo.materials = [m]
    return SCNNode(geometry: geo)
}
func pompom(_ at: V, _ r: CGFloat, _ tones: [UInt32], _ g: inout SeededRNG, squash: CGFloat = 0.92) -> SCNNode {
    let holder = SCNNode(), core = Toy.sphere(r * 0.93, Toy.mat(mixed(tones[0], 0x000000, 0.12), .fluffy, rim: 0), at: at, scale: V(1, squash, 1))
    holder.addChildNode(core)
    let roots = (0..<Int(min(9000, (at.z < -300 ? 260 : 1500) * r * r / 200))).map { _ -> (p: V, n: V, tone: UInt32) in
        let d = unit(V(g.range(-1, 1), g.range(-1, 1), g.range(-1, 1)))
        return (at + V(d.x * r * 0.9, d.y * r * 0.9 * squash, d.z * r * 0.9), d, tones[Int(g.unit() * CGFloat(tones.count)) % tones.count])
    }
    holder.addChildNode(fibres(roots, length: r * 0.17, width: at.z < -300 ? 0.9 : 0.4, &g))
    return holder
}

// MARK: - A set
struct Weather {
    var sky: [UInt32], fog: UInt32, key: UInt32, keyLevel: CGFloat, keyFrom: V, dome: UInt32, domeLevel: CGFloat, ground: [UInt32], trees: [UInt32], glow: UInt32 = 0xffc27a
    static let winter = Weather(sky: [0x1d3a78, 0x5f86cc, 0xf0b3b4, 0xffd9b0], fog: 0xa9aed8, key: 0xffc09a, keyLevel: 640, keyFrom: V(-0.95, 0.5, -0.1), dome: 0x7f9cf0, domeLevel: 620, ground: [0xf2f5ff], trees: [0x2f6a68, 0x3b7a72])
    static let spring = Weather(sky: [0x7fa3da, 0xc4cdea, 0xffd9d6, 0xffeccf], fog: 0xe3cfdc, key: 0xffe0b8, keyLevel: 860, keyFrom: V(-0.7, 0.75, 0.45), dome: 0xcfd9ff, domeLevel: 560, ground: [0x8fb56a, 0xa3c078, 0x7da65f], trees: [0xf0a9c4, 0xf7c3d5, 0xe58fb2])
    static let summer = Weather(sky: [0x14204f, 0x35508f, 0xc07b8e, 0xffab72], fog: 0x46588c, key: 0xff9f6a, keyLevel: 330, keyFrom: V(0.9, 0.35, 0.1), dome: 0x6f86dc, domeLevel: 760, ground: [0x4f9068, 0x4c8a5c, 0x356b56], trees: [0x46897a, 0x559a7c, 0x3a7669])
    static let autumn = Weather(sky: [0x6b78ae, 0xd6a08e, 0xffbf80, 0xffe0a6], fog: 0xe0a67e, key: 0xffc47e, keyLevel: 900, keyFrom: V(-0.85, 0.5, 0.35), dome: 0xd9c2dc, domeLevel: 480, ground: [0xa88a4c, 0xb8974f, 0x94803f], trees: [0xdc7a32, 0xe89a3a, 0xc4502c])
    static let rain = Weather(sky: [0x2f4458, 0x54707f, 0x8fa9ae, 0xb7c6c0], fog: 0x7d959d, key: 0xc4dbe6, keyLevel: 260, keyFrom: V(-0.4, 0.9, 0.4), dome: 0x9ab8cc, domeLevel: 820, ground: [0x5c8f6e, 0x578767, 0x426b55], trees: [0x33605a, 0x3d6e64])
    static let storm = Weather(sky: [0x24305a, 0x3c4d80, 0x6f7fb0, 0x98a2c8], fog: 0x5b6a9c, key: 0xc6d4ff, keyLevel: 620, keyFrom: V(0.7, 0.75, -0.3), dome: 0x8ba0e0, domeLevel: 720, ground: [0x4f8478, 0x5a917f, 0x44756c], trees: [0x33646c, 0x3d7274])
}

final class Studio {
    let scene = SCNScene(), key = SCNNode(), dome = SCNNode(), eye = SCNNode(), w: Weather
    var g: SeededRNG, height: (CGFloat, CGFloat) -> CGFloat = { _, _ in 0 }
    var lens: CGFloat = 26, from = V(0, 62, 430), at = V(0, 40, 0), focus: CGFloat = 0, aperture: CGFloat = 5, clear: CGFloat = 60
    let size: CGSize
    static let device = MTLCreateSystemDefaultDevice()!

    init(_ w: Weather, _ size: CGSize, seed: UInt64 = 7) {
        self.w = w; self.size = size; g = SeededRNG(seed)
        for n in [key, dome] {
            let l = SCNLight(); l.type = .directional; l.castsShadow = true; l.shadowMode = .forward; l.shadowMapSize = CGSize(width: 4096, height: 4096)
            l.shadowSampleCount = 1; l.shadowRadius = 1; l.shadowBias = 1.2; l.automaticallyAdjustsShadowProjection = false; l.orthographicScale = 330; l.zNear = 1; l.zFar = 1800
            l.shadowColor = NSColor(white: 0, alpha: 1); n.light = l; scene.rootNode.addChildNode(n)
        }
        key.light!.color = Toy.color(w.key); key.light!.intensity = w.keyLevel
        dome.light!.color = Toy.color(w.dome); dome.light!.intensity = w.domeLevel * 1.5
        let a = SCNNode(); a.light = SCNLight(); a.light!.type = .ambient; a.light!.color = Toy.color(w.dome); a.light!.intensity = w.domeLevel * 0.28; scene.rootNode.addChildNode(a)
        scene.lightingEnvironment.contents = Toy.environment; scene.lightingEnvironment.intensity = w.domeLevel / 2600
        scene.fogColor = Toy.color(w.fog); scene.fogStartDistance = 560; scene.fogEndDistance = 1650; scene.fogDensityExponent = 1
        eye.camera = SCNCamera(); eye.camera!.zNear = 20; eye.camera!.zFar = 4000; scene.rootNode.addChildNode(eye)
        sky()
    }
    func add(_ n: SCNNode) { scene.rootNode.addChildNode(n) }

    func sky(_ more: ((CGContext, CGSize) -> Void)? = nil, clouds: CGFloat = 0.5) {
        let s = CGSize(width: size.width * 0.8, height: size.height * 0.8 + 1); var g = SeededRNG(31)
        let img = Paint.image(s, scale: 1) { ctx in
            ctx.drawLinearGradient(Paint.gradient(w.sky.reversed().map { Paint.c($0) }, [0.34, 0.5, 0.72, 1]), start: .zero, end: CGPoint(x: 0, y: s.height), options: [.drawsBeforeStartLocation])
            for _ in 0..<(clouds > 0 ? 10 : 0) {
                let x = g.unit() * s.width, y = s.height * g.range(0.55, 0.95), wide = s.width * g.range(0.08, 0.2)
                for _ in 0..<16 {
                    let r = wide * g.range(0.15, 0.4), p = CGPoint(x: x + wide * g.range(-1, 1), y: y + r * g.range(-0.2, 0.3)), c = mixed(w.sky[3], 0xffffff, 0.25)
                    ctx.saveGState(); ctx.translateBy(x: p.x, y: p.y); ctx.scaleBy(x: 1.7, y: 0.45)
                    ctx.drawRadialGradient(Paint.gradient([Paint.c(c, 0.13 * clouds), Paint.c(c, 0)], [0, 1]), startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: r, options: []); ctx.restoreGState()
                }
            }
            more?(ctx, s)
        }
        scene.background.contents = img
    }

    /// The floor of the set. Snow is a smooth lumpy sheet; everywhere else it is a carpet of felt grass.
    func ground(snow: Bool, _ shape: @escaping (CGFloat, CGFloat) -> CGFloat = { _, _ in 0 }) {
        height = { x, z in
            let far = max(0, -z - 60) / 900
            return (lumps(x / 95 + 3, z / 95 + 8) - 0.5) * 11 + (lumps(x / 300 + 20, z / 260) - 0.4) * 230 * min(1, far) + far * 40 + shape(x, z)
        }
        func ticks(_ lo: CGFloat, _ hi: CGFloat, _ a: CGFloat, _ b: CGFloat, _ fine: CGFloat) -> [CGFloat] {
            var o = [lo]; while o.last! < hi { let x = o.last!, d = max(0, a - x, x - b); o.append(x + fine + d * 0.05) }; return o }
        let xs = ticks(-1500, 1500, -260, 260, snow ? 1.1 : 3), zs = ticks(-1500, 330, -90, 330, snow ? 1.1 : 3)
        var v: [V] = [], n: [V] = [], uv: [CGPoint] = [], idx: [UInt32] = []
        for z in zs { for x in xs {
            v.append(V(x, height(x, z), z)); let e: CGFloat = 0.8
            n.append(unit(V(height(x - e, z) - height(x + e, z), 2 * e, height(x, z - e) - height(x, z + e)))); uv.append(CGPoint(x: x / 60, y: z / 60))
        } }
        let c = UInt32(xs.count)
        for j in 0..<UInt32(zs.count - 1) { for i in 0..<(c - 1) { let a = j * c + i; idx += [a, a + c, a + 1, a + 1, a + c, a + c + 1] } }
        let m = Toy.mat(snow ? w.ground[0] : mixed(w.ground[0], 0, 0.35), .fluffy, tile: CGSize(width: 1, height: 1), rim: snow ? 0.05 : 0)
        if snow { m.normal.intensity = 0.5; m.roughness.contents = 0.8 }
        let geo = mesh(v, n, nil, uv, idx); geo.materials = [m]; add(SCNNode(geometry: geo))
        guard !snow else { return }
        let roots = (0..<260_000).map { _ -> (p: V, n: V, tone: UInt32) in
            let t = g.unit(), z = 300 - pow(t, 1.7) * 1250, wide = 190 + (300 - z) * 0.62, x = g.range(-wide, wide)
            let patch = lumps(x / 40, z / 40)
            return (V(x, height(x, z) - 0.3, z), V(0, 1, 0), mixed(w.ground[Int(g.unit() * 3) % 3], w.ground[1], patch))
        }
        add(fibres(roots, length: 5.4, width: 0.42, &g))
    }

    func conifer(_ x: CGFloat, _ z: CGFloat, _ h: CGFloat, snow: Bool) {
        let y = height(x, z), tone = mixed(w.trees[0], w.trees[1], g.unit()), felt = Toy.mat(tone, .fluffy, rim: 0.12)
        let white = Toy.mat(0xf4f7ff, .fluffy, rim: 0.05), tree = SCNNode(); tree.position = V(x, y, z); tree.eulerAngles.y = g.range(0, 6)
        tree.addChildNode(Toy.node(SCNCylinder(radius: h * 0.045, height: h * 0.2), Toy.mat(0x6b4a3a, .plush, rim: 0), at: V(0, h * 0.08, 0)))
        for i in 0..<4 {
            let k = CGFloat(i) / 4, r = h * 0.30 * (1 - k * 0.74), b = h * (0.13 + k * 0.62), t = b + h * (0.40 - k * 0.12)
            func skirt(_ grow: CGFloat, _ lo: CGFloat, _ m: SCNMaterial) -> SCNNode { Toy.turned([(0, b + (t - b) * lo + 1), (r * grow * (1 - lo) * 0.8, b + (t - b) * lo), (r * grow * (1 - lo), b + (t - b) * lo + h * 0.022), (r * grow * (1 - lo) * 0.55, b + (t - b) * (lo + (1 - lo) * 0.45)), (h * 0.012, t + grow), (0, t + grow + 0.4)], material: m, segments: 40) }
            tree.addChildNode(skirt(1, 0, felt)); if snow { let s = skirt(1.07, 0.30, white); s.eulerAngles = V(0.04, 0, 0.05); tree.addChildNode(s) }
        }
        add(tree)
    }
    func puffTree(_ x: CGFloat, _ z: CGFloat, _ h: CGFloat) {
        let y = height(x, z), bark = Toy.mat(0x7a5646, .plush, rim: 0.1)
        add(Toy.turned([(h * 0.075, y - 4), (h * 0.045, y + h * 0.15), (h * 0.04, y + h * 0.5), (0, y + h * 0.55)], material: bark).moved(V(x, 0, z)))
        for i in 0..<7 {
            let a = CGFloat(i) * 2.4, d = i == 0 ? 0 : h * 0.19, r = h * (i == 0 ? 0.27 : g.range(0.15, 0.21))
            add(pompom(V(x + cos(a) * d, y + h * (i == 0 ? 0.74 : 0.62 + 0.09 * CGFloat(i % 4)), z + sin(a) * d), r, w.trees, &g))
        }
    }
    /// Trees all along the back, and a few close enough to frame the picture.
    func woods(_ make: (CGFloat, CGFloat, CGFloat) -> Void, count: Int = 34, clear: CGFloat = 0) {
        for i in 0..<count { let z = -150 - pow(g.unit(), 1.2) * 620, wide = 230 - z * 0.62; var x = -wide + 2 * wide * (CGFloat(i) + g.unit()) / CGFloat(count); if abs(x) < clear { x += x < 0 ? -clear : clear }; make(x, z, g.range(85, 165)) }
    }

    // MARK: The window: somebody's work, lit from inside like a house at dusk
    func window(_ x: CGFloat, _ z: CGFloat, _ wide: CGFloat, _ tall: CGFloat, sunk: CGFloat = 8, turn: CGFloat = 0, light: CGFloat = 1) -> SCNNode {
        let n = SCNNode(); n.position = V(x, height(x, z) - sunk, z); n.eulerAngles.y = turn
        let r = CGRect(x: -wide / 2, y: 0, width: wide, height: tall), frame = Toy.shape(Paint.rounded(r, 11), Toy.mat(0xf3e6d6, .smooth, rim: 0.1), depth: 13); n.addChildNode(frame)
        let px = CGSize(width: 1200, height: 1200 * tall / wide), k = px.width / wide, glow = w.glow
        let pic = Paint.image(px, scale: 1) { ctx in
            ctx.addPath(Paint.rounded(CGRect(origin: .zero, size: px), 8 * k)); ctx.clip()
            ctx.drawLinearGradient(Paint.gradient([Paint.c(mixed(glow, 0xff7a3a, 0.35)), Paint.c(mixed(glow, 0xffffff, 0.35))], [0, 1]), start: .zero, end: CGPoint(x: 0, y: px.height), options: [])
            ctx.drawRadialGradient(Paint.gradient([Paint.c(0xfff6dc, 0.95), Paint.c(0xfff0cc, 0)], [0, 1]), startCenter: CGPoint(x: px.width * 0.58, y: px.height * 0.55), startRadius: 0, endCenter: CGPoint(x: px.width * 0.58, y: px.height * 0.55), endRadius: px.width * 0.45, options: [])
            let ink = Paint.c(0xc8743a, 0.30), top = px.height
            ctx.setFillColor(Paint.c(0xfff4e0, 0.55)); ctx.fill(CGRect(x: 0, y: top - 13 * k, width: px.width, height: 13 * k))
            ctx.setFillColor(Paint.c(0xffe0b0, 0.45)); ctx.fill(CGRect(x: 0, y: 0, width: px.width * 0.24, height: top - 13 * k))
            var g = SeededRNG(5); ctx.setFillColor(ink)
            for i in 0..<30 { let y = top - (25 + CGFloat(i) * 8) * k; guard y > 9 * k else { break }
                ctx.addPath(Paint.rounded(CGRect(x: 11 * k, y: y, width: wide * 0.13 * k * g.range(0.5, 1), height: 3 * k), 1.5 * k))
                if i % 5 != 4 { ctx.addPath(Paint.rounded(CGRect(x: (wide * 0.29 + (i % 5 == 0 ? 0 : 6)) * k, y: y, width: wide * g.range(0.22, 0.6) * k, height: 3 * k), 1.5 * k)) } }
            ctx.fillPath()
        }
        let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = pic; m.diffuse.intensity = 0.9 * light + 0.05; m.diffuse.mipFilter = .linear; m.diffuse.maxAnisotropy = 8; m.blendMode = .alpha
        let glass = Toy.node(SCNPlane(width: wide - 7, height: tall - 7), m, at: V(0, tall / 2, 6.7)); glass.castsShadow = false; n.addChildNode(glass)
        for (i, c) in [UInt32(0xff6b5e), 0xffc04a, 0x5fcf6a].enumerated() { let b = Toy.sphere(2.9, Toy.mat(c, .glossy, rim: 0.2), at: V(-wide / 2 + 14 + CGFloat(i) * 9.5, tall - 11.5, 7.2), scale: V(1, 1, 0.6)); b.castsShadow = false; n.addChildNode(b) }
        for sx in [-0.28, 0.28] as [CGFloat] {
            let o = SCNNode(); o.light = SCNLight(); o.light!.type = .omni; o.light!.color = Toy.color(mixed(glow, 0xff8a3c, 0.4)); o.light!.intensity = 1500 * light; o.light!.attenuationStartDistance = 20; o.light!.attenuationEndDistance = wide * 0.62 + 60; o.light!.attenuationFalloffExponent = 1.5
            o.position = V(wide * sx, tall * 0.36, 40); n.addChildNode(o)
        }
        add(n); return n
    }
    /// Snow lying along the top of something: thick in the middle, rounded over the edge.
    func cap(on n: SCNNode, wide: CGFloat, y: CGFloat, thick: CGFloat, deep: CGFloat = 9) {
        var v: [V] = [], nn: [V] = [], uv: [CGPoint] = [], idx: [UInt32] = []; let a = 220, b = 28
        func p(_ i: Int, _ j: Int) -> V {
            let u = CGFloat(i) / CGFloat(a), t = CGFloat(j) / CGFloat(b) * .pi * 2, e = pow(max(0, 1 - pow(abs(u * 2 - 1), 7)), 0.5), l = 0.62 + 0.75 * lumps(u * wide / 26 + y, 2), x = (u - 0.5) * (wide - 1)
            let droop = sin(t) < 0 ? 0.42 + 0.9 * pow(noise(u * wide / 12, 7 + (cos(t) > 0 ? 3 : 0)), 2) : 1
            return V(x, sin(t) * thick * l * e * droop, cos(t) * (deep + thick * 0.16 * l) * (0.35 + 0.65 * e))
        }
        for i in 0...a { for j in 0...b { v.append(p(i, j)); let x = p(min(a, i + 1), j) - p(max(0, i - 1), j), y = p(i, (j + 1) % b) - p(i, (j + b - 1) % b); nn.append(unit(cross(x, y))); uv.append(CGPoint(x: CGFloat(i) / 10, y: CGFloat(j) / 14)) } }
        for i in 0..<UInt32(a) { for j in 0..<UInt32(b) { let q = i * UInt32(b + 1) + j, r = q + UInt32(b + 1); idx += [q, q + 1, r, q + 1, r + 1, r] } }
        let m = Toy.mat(0xf4f7ff, .fluffy, tile: CGSize(width: 1, height: 1), rim: 0.05); m.normal.intensity = 0.5; m.isDoubleSided = false
        let geo = mesh(v, nn, nil, uv, idx); geo.materials = [m]; let c = SCNNode(geometry: geo); c.position = V(0, y, 0); n.addChildNode(c)
    }

    // MARK: Who is in it
    @discardableResult func friend(_ k: Kind, _ p: V, scale: CGFloat = 1, turn: CGFloat = 0, _ set: (inout Pose) -> Void = { _ in }) -> SCNNode {
        let puppet = Puppet(kind: k); var pose = Pose(); pose.yaw = turn; pose.look = -turn * 1.2; pose.blush = 1; set(&pose); puppet.pose(pose)
        let body = puppet.scene.rootNode.childNodes[0]; body.removeFromParentNode()
        let holder = SCNNode(); holder.addChildNode(body); holder.position = p; holder.scale = V(scale, scale, scale); keep.append(puppet); add(holder); return holder
    }
    private var keep: [Puppet] = []
    func on(_ x: CGFloat, _ z: CGFloat, _ lift: CGFloat = 0) -> V { V(x, height(x, z) + lift, z) }

    /// Something small hanging in the air, from right in front of the lens to far behind.
    func air(_ count: Int, near: CGFloat = 330, far: CGFloat = -420, low: CGFloat = 0, high: CGFloat = 260, _ make: (V, inout SeededRNG) -> SCNNode?) {
        for _ in 0..<count { let z = far + (near - far) * pow(g.unit(), 0.8), wide = (from.z - z) * tan(lens * .pi / 360) * size.width / size.height * 1.15 + 20
            let p = V(from.x + g.range(-wide, wide), low + (high - low) * g.unit(), z), k = from.z / max(1, from.z - z)
            // nothing may drift across a face
            if z > -25, abs(p.x - from.x) * k < clear, (p.y - from.y) * k < 125 { continue }
            if let n = make(p, &g) { n.castsShadow = false; add(n) } }
    }
    func leaf(_ art: LeafArt, _ p: V, _ s: CGFloat, _ e: V) -> SCNNode {
        let q = art.pieces[art.pick()], m = SCNMaterial(); m.lightingModel = .physicallyBased; m.diffuse.contents = q.face; m.roughness.contents = 0.8; m.metalness.contents = 0.0; m.isDoubleSided = true; m.diffuse.mipFilter = .linear
        m.shaderModifiers = [.surface: "if (_surface.diffuse.a < 0.5) discard_fragment();"]
        let plane = SCNPlane(width: s, height: s); plane.widthSegmentCount = 8; plane.heightSegmentCount = 8; m.shaderModifiers![.geometry] = "_geometry.position.z += _geometry.position.x * _geometry.position.x * \(0.9 / s) - _geometry.position.y * _geometry.position.y * \(0.35 / s);"
        let n = Toy.node(plane, m, at: p); n.eulerAngles = e; return n
    }

    // MARK: The camera
    /// With nothing behind it, for a picture that is laid over others. `tall` is how much of the set fits from top to bottom, seen from far away.
    func cutout(_ W: Int, _ H: Int, shots: Int, tall: CGFloat? = nil) -> CGImage {
        let r = SCNRenderer(device: Studio.device, options: nil); r.scene = scene; r.pointOfView = eye; scene.background.contents = NSColor.clear
        eye.position = from; eye.look(at: at, up: V(0, 1, 0), localFront: V(0, 0, -1))
        let axis = unit(at - from), right = unit(cross(axis, V(0, 1, 0))), up = cross(right, axis), d0 = at - from, gap = focus > 0 ? focus : sqrt(d0.x * d0.x + d0.y * d0.y + d0.z * d0.z)
        let f = tall.map { 2 * gap / $0 } ?? 1 / tan(lens * .pi / 360), near: CGFloat = 20, far: CGFloat = 4000
        var sum = [Float](repeating: 0, count: W * H * 4), px = [UInt8](repeating: 0, count: W * H * 4), rng = SeededRNG(5)
        let ctx = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for i in 0..<shots { autoreleasepool {
            let a = CGFloat(i) * 2.39996, d = sqrt((CGFloat(i) + 0.5) / CGFloat(shots)) * aperture, dx = cos(a) * d, dy = sin(a) * d
            eye.position = from + right * dx + up * dy
            var m = SCNMatrix4Identity; m.m11 = f * CGFloat(H) / CGFloat(W); m.m22 = f; m.m33 = -(far + near) / (far - near); m.m34 = -1; m.m43 = -2 * far * near / (far - near); m.m44 = 0
            m.m31 = -m.m11 * dx / gap + (rng.unit() - 0.5) * 2 / CGFloat(W); m.m32 = -m.m22 * dy / gap + (rng.unit() - 0.5) * 2 / CGFloat(H); eye.camera!.projectionTransform = m
            func aim(_ n: SCNNode, _ v: V) { n.position = at + v * 800; n.look(at: at, up: V(0.01, 1, 0.02), localFront: V(0, 0, -1)) }
            aim(key, unit(unit(w.keyFrom) + V(rng.range(-0.07, 0.07), rng.range(-0.07, 0.07), 0))); let e = a + 1, high = 0.2 + 0.8 * ((CGFloat(i) * 0.61803).truncatingRemainder(dividingBy: 1)), flat = sqrt(1 - high * high); aim(dome, V(cos(e) * flat, high, sin(e) * flat * 0.8 + 0.3))
            let shot = r.snapshot(atTime: 0, with: CGSize(width: W, height: H), antialiasingMode: .multisampling4X); guard let cg = shot.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            ctx.clear(CGRect(x: 0, y: 0, width: W, height: H)); ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H)); for q in 0..<(W * H * 4) { sum[q] += Float(px[q]) }
        } }
        for q in 0..<(W * H) { let a = min(255, sum[q * 4 + 3] / Float(shots)); px[q * 4 + 3] = UInt8(a); for c in 0..<3 { px[q * 4 + c] = UInt8(min(a, sum[q * 4 + c] / Float(shots))) } }
        return ctx.makeImage()!
    }
    func shoot(_ name: String, bloom: CGFloat = 0.5, lift: CGFloat = 0.9, contrast: CGFloat = 0.75) {
        guard wanted.isEmpty || wanted.contains(name) else { return }
        let t0 = Date(), W = Int(size.width * quality), H = Int(size.height * quality), r = SCNRenderer(device: Studio.device, options: nil)
        r.scene = scene; r.pointOfView = eye
        eye.position = from; eye.look(at: at, up: V(0, 1, 0), localFront: V(0, 0, -1))
        let axis = unit(at - from), right = unit(cross(axis, V(0, 1, 0))), up = cross(right, axis), gap = focus > 0 ? focus : { let d = at - from; return sqrt(d.x * d.x + d.y * d.y + d.z * d.z) }()
        let f = 1 / tan(lens * .pi / 360), near: CGFloat = 20, far: CGFloat = 4000, aspect = CGFloat(W) / CGFloat(H)
        var sum = [Float](repeating: 0, count: W * H * 4), px = [UInt8](repeating: 0, count: W * H * 4), rng = SeededRNG(99)
        let ctx = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for i in 0..<samples {
            autoreleasepool {
                let u = (CGFloat(i) + 0.5) / CGFloat(samples), a = CGFloat(i) * 2.39996, d = sqrt(u) * aperture, dx = cos(a) * d, dy = sin(a) * d
                eye.position = from + right * dx + up * dy
                var m = SCNMatrix4Identity
                m.m11 = f / aspect; m.m22 = f; m.m33 = -(far + near) / (far - near); m.m34 = -1; m.m43 = -2 * far * near / (far - near); m.m44 = 0
                m.m31 = -m.m11 * dx / gap + (rng.unit() - 0.5) * 2 / CGFloat(W); m.m32 = -m.m22 * dy / gap + (rng.unit() - 0.5) * 2 / CGFloat(H)
                eye.camera!.projectionTransform = m
                func aim(_ n: SCNNode, _ v: V) { n.position = at + v * 800; n.look(at: at, up: V(0.01, 1, 0.02), localFront: V(0, 0, -1)) }
                aim(key, unit(unit(w.keyFrom) + V(rng.range(-0.07, 0.07), rng.range(-0.07, 0.07), rng.range(-0.07, 0.07))))
                // the sky lights from everywhere, a different piece of it for each exposure
                let e = CGFloat(i) * 2.39996 + 1, up2 = 0.15 + 0.85 * ((CGFloat(i) * 0.61803).truncatingRemainder(dividingBy: 1)), flat = sqrt(1 - up2 * up2)
                aim(dome, V(cos(e) * flat, up2, sin(e) * flat * 0.9 + 0.12))
                let shot = r.snapshot(atTime: 0, with: CGSize(width: W, height: H), antialiasingMode: .multisampling4X)
                guard let cg = shot.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
                px.withUnsafeBufferPointer { p in sum.withUnsafeMutableBufferPointer { s in for q in 0..<(W * H * 4) { let v = Float(p[q]) / 255; s[q] += v * v } } }     // add light, not paint
            }
        }
        var grain = SeededRNG(3); let k = 1 / Float(samples)
        for q in 0..<(W * H) { let n = Float(grain.unit() - 0.5) * 0.018; for c in 0..<3 { px[q * 4 + c] = UInt8(max(0, min(255, (sqrt(sum[q * 4 + c] * k) + n) * 255))) }; px[q * 4 + 3] = 255 }
        var out = CIImage(cgImage: ctx.makeImage()!); let whole = out.extent
        let hot = CIFilter.colorMatrix(); hot.inputImage = out; let up3: CGFloat = 3
        hot.rVector = CIVector(x: up3, y: 0, z: 0, w: 0); hot.gVector = CIVector(x: 0, y: up3, z: 0, w: 0); hot.bVector = CIVector(x: 0, y: 0, z: up3, w: 0); hot.biasVector = CIVector(x: -2.1, y: -2.1, z: -2.1, w: 0)
        let cl = CIFilter.colorClamp(); cl.inputImage = hot.outputImage!
        for (wide, much) in [(CGFloat(10), 0.45), (48, 0.55)] as [(CGFloat, CGFloat)] {
            let bl = CIFilter.gaussianBlur(); bl.inputImage = cl.outputImage!.clampedToExtent(); bl.radius = Float(wide * quality * size.height / 1200)
            let dim = CIFilter.colorMatrix(); dim.inputImage = bl.outputImage!.cropped(to: whole); let z = much * bloom
            dim.rVector = CIVector(x: z, y: 0, z: 0, w: 0); dim.gVector = CIVector(x: 0, y: z * 0.9, z: 0, w: 0); dim.bVector = CIVector(x: 0, y: 0, z: z * 0.8, w: 0)
            let sc = CIFilter.screenBlendMode(); sc.inputImage = dim.outputImage!; sc.backgroundImage = out; out = sc.outputImage!.cropped(to: whole)
        }
        let bright = CIContext().createCGImage(out, from: whole, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!
        ctx.draw(bright, in: whole)
        for y in 0..<H { for x in 0..<W {
            let q = (y * W + x) * 4, dx = Float(x) / Float(W) - 0.5, dy = Float(y) / Float(H) - 0.5, edge = max(0, dx * dx * 1.5 + dy * dy * 1.2 - 0.16), dim = 1 - 0.62 * edge
            var v = (0..<3).map { Float(px[q + $0]) / 255 }; let l = v[0] * 0.3 + v[1] * 0.59 + v[2] * 0.11
            for c in 0..<3 { var t = l + (v[c] - l) * 1.07; t = pow(max(0, t), Float(lift)); t = t + Float(contrast) * t * (1 - t) * (t - 0.42); v[c] = t * dim; px[q + c] = UInt8(max(0, min(255, v[c] * 255))) }
        } }
        let done = ctx.makeImage()!
        try! NSBitmapImageRep(cgImage: done).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        print(name, String(format: "%.1f s", Date().timeIntervalSince(t0)))
    }
}
extension SCNNode { func moved(_ p: V) -> SCNNode { position = p; return self } }
func go(_ name: String, _ build: () -> Void) { if wanted.isEmpty || wanted.contains(name) { autoreleasepool { build() } } }

// MARK: - The pictures
let snowMat = Toy.mat(0xffffff, .plush, rim: 0.2)
func flakes(_ s: Studio, _ n: Int) { s.air(n) { p, g in p.z > -60 && abs(p.x) < 135 && p.y < 200 && p.z < 290 ? nil : Toy.sphere(g.range(0.7, 1.9), snowMat, at: p, seg: 10) } }

func stars(_ s: Studio, _ n: Int = 150) { s.sky({ c, z in var g = SeededRNG(8); for _ in 0..<n { let r = g.range(0.5, 1.5); c.setFillColor(Paint.c(0xffffff, g.range(0.2, 0.8))); c.fillEllipse(in: CGRect(x: g.unit() * z.width, y: z.height * g.range(0.7, 1), width: r * 2, height: r * 2)) } }) }
func leaves(_ s: Studio, _ art: LeafArt, ground: Int, air: Int, size: ClosedRange<CGFloat>, clear: CGFloat = 45) {
    for _ in 0..<ground { let x = s.g.range(-250, 250), z = s.g.range(-190, 210); let p = s.on(x, z, 4.5 + s.g.range(0, 2)); s.add(s.leaf(art, p, s.g.range(size.lowerBound, size.upperBound), V(-1.45 + s.g.range(-0.4, 0.4), s.g.range(-0.4, 0.4), s.g.range(0, 6)))) }
    s.air(air) { p, g in p.z > -50 && p.z < 70 && abs(p.x) < clear && p.y < 130 ? nil : s.leaf(art, p, g.range(size.lowerBound, size.upperBound), V(g.range(-2, 2), g.range(-2, 2), g.range(0, 6))) }
}
func glowflies(_ s: Studio, _ n: Int) { let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = Toy.color(0xfff3a8); s.air(n, high: 170) { p, g in p.z > -40 && p.z < 60 && abs(p.x) < 70 && p.y < 120 ? nil : Toy.sphere(g.range(0.8, 1.8), m, at: p, seg: 10) } }
func streaks(_ s: Studio, _ n: Int, slant: CGFloat, _ strength: CGFloat = 0.5) {
    let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = NSColor(white: 1, alpha: 1); m.transparency = strength; m.writesToDepthBuffer = false
    s.air(n, near: 210, high: 330) { p, g in let l = g.range(12, 26), b = Toy.node(SCNCylinder(radius: 0.22, height: l), m, at: p); b.eulerAngles.z = slant + g.range(-0.02, 0.02); return b }
    let ring = Toy.mat(0xdff1f6, .glossy, rim: 0.4)
    for _ in 0..<70 { let p = s.on(s.g.range(-240, 240), s.g.range(-120, 200), 6); for k in 0..<4 { let a = CGFloat(k) * 1.6 + s.g.unit(); s.add(Toy.sphere(s.g.range(0.4, 0.9), ring, at: p + V(cos(a) * 3, s.g.range(0, 4), sin(a) * 3), seg: 8)) } }
}
func umbrella(_ s: Studio, _ p: V, _ r: CGFloat, _ color: UInt32, tilt: CGFloat) {
    let n = SCNNode(); n.position = p; n.eulerAngles.z = tilt; let cloth = Toy.mat(color, .knit, tile: CGSize(width: 7, height: 3), rim: 0.2); cloth.isDoubleSided = true
    var v: [V] = [], nn: [V] = [], uv: [CGPoint] = [], idx: [UInt32] = []; let a = 160, b = 24
    func q(_ i: Int, _ j: Int) -> V { let t = CGFloat(j) / CGFloat(b), e = CGFloat(i) / CGFloat(a) * .pi * 2, scallop = abs(cos(e * 4)), rr = r * sin(t * 1.36) / sin(1.36); return V(sin(e) * rr * (1 - 0.05 * t * (1 - scallop)), r * 0.62 * cos(t * 1.45) + t * t * t * r * 0.10 * (1 - scallop), cos(e) * rr * (1 - 0.05 * t * (1 - scallop))) }
    for i in 0...a { for j in 0...b { v.append(q(i, j)); let x = q((i + 1) % a, j) - q((i + a - 1) % a, j), y = q(i, min(b, j + 1)) - q(i, max(0, j - 1)); let c = cross(y, x); nn.append(j == 0 ? V(0, 1, 0) : unit(c)); uv.append(CGPoint(x: CGFloat(i) / CGFloat(a), y: CGFloat(j) / CGFloat(b))) } }
    for i in 0..<UInt32(a) { for j in 0..<UInt32(b) { let k = i * UInt32(b + 1) + j, m = k + UInt32(b + 1); idx += [k, k + 1, m, m, k + 1, m + 1] } }
    let g = mesh(v, nn, nil, uv, idx); g.materials = [cloth]; n.addChildNode(SCNNode(geometry: g))
    let wood = Toy.mat(0xb98258, .smooth, rim: 0.1); n.addChildNode(Toy.node(SCNCylinder(radius: 1.4, height: r * 1.55), wood, at: V(0, -r * 0.18, 0))); n.addChildNode(Toy.sphere(3, Toy.mat(0xfff0d8, .fluffy), at: V(0, r * 0.64, 0)))
    s.add(n)
}
/// Lightning painted into the sky behind the hills.
func bolt(_ s: Studio, x: CGFloat, seed: UInt64) {
    s.sky({ c, z in
        let p = CGPoint(x: z.width * x, y: z.height * 0.97)
        c.drawRadialGradient(Paint.gradient([Paint.c(0xdfe6ff, 0.85), Paint.c(0x9fb2ff, 0.35), Paint.c(0x9fb2ff, 0)], [0, 0.35, 1]), startCenter: p, startRadius: 0, endCenter: p, endRadius: z.width * 0.42, options: [])
        let (img, box) = Bolt.paint(from: CGPoint(x: p.x, y: z.height + 20), to: CGPoint(x: p.x - z.width * 0.05, y: z.height * 0.34), weight: 3.6, fades: false, seed: seed)
        c.draw(img, in: box)
    }, clouds: 0.9)
}

go("hero") {
    let s = Studio(.winter, CGSize(width: 2400, height: 1200))
    stars(s)
    s.ground(snow: true) { x, z in 7 * exp(-pow((z - 8) / 34, 2)) * exp(-pow(x / 150, 4)) }
    s.woods({ s.conifer($0, $1, $2, snow: true) }, clear: 60)
    for (x, z, h) in [(-262, 20, 150), (-305, -60, 190), (268, -10, 165), (318, -90, 200), (222, -110, 130), (-214, -120, 140)] as [(CGFloat, CGFloat, CGFloat)] { s.conifer(x, z, h, snow: true) }
    let win = s.window(0, -8, 206, 110); s.cap(on: win, wide: 206, y: 109, thick: 9)
    let top = win.position.y + 114
    s.friend(.pebble, V(-52, top, -8), turn: 0.25) { $0.head = 0.08; $0.armF = 0.5 }
    s.friend(.puff, V(50, top + 1, -8), turn: -0.3) { $0.head = -0.08; $0.armF = 1.3; $0.eyes = .happy; $0.mouth = .grin }
    s.friend(.button, s.on(-122, 44), scale: 1.08, turn: 0.42) { $0.armF = 1.2; $0.mouth = .grin }
    s.friend(.maple, s.on(112, 54), scale: 1.05, turn: -0.45) { $0.head = 0.07; $0.mouth = .smile; $0.armB = 0.2 }
    s.friend(.mochi, s.on(164, 30), scale: 1.05, turn: -0.55) { $0.head = -0.09; $0.eyes = .happy }
    s.from = V(0, 62, 450); s.clear = 215; flakes(s, 640); s.at = V(0, 82, 0); s.lens = 26; s.focus = 412; s.aperture = 5
    s.shoot("hero", bloom: 0.8)
}

// Five cards: the same little window, a different time of year
func card(_ name: String, _ w: Weather, _ who: Kind, snow: Bool = false, turn: CGFloat, _ pose: @escaping (inout Pose) -> Void, _ dress: @escaping (Studio, SCNNode) -> Void) {
    go(name) {
        let s = Studio(w, CGSize(width: 900, height: 1240), seed: UInt64(who.height))
        if name == "winter" || name == "summer" { stars(s, 70) }
        s.ground(snow: snow)
        s.woods({ if snow || name == "rain" { s.conifer($0, $1, $2, snow: snow) } else { s.puffTree($0, $1, $2) } }, count: 26)
        let win = s.window(0, 0, 118, 76, sunk: 7, light: name == "spring" || name == "autumn" ? 0.75 : 1)
        s.friend(who, V(6, win.position.y + (snow ? 80 : 76), 0), scale: 1.12, turn: turn, pose)
        s.from = V(0, 66, 430); s.at = V(0, 72, 0); s.lens = 30; s.focus = 425; s.aperture = 6.5
        dress(s, win); s.shoot(name, bloom: 0.8)
    }
}
card("winter", .winter, .button, snow: true, turn: 0.28, { $0.armF = 1.2; $0.mouth = .grin }) { s, win in s.cap(on: win, wide: 118, y: 76, thick: 8); flakes(s, 330); s.conifer(-105, -70, 170, snow: true); s.conifer(112, -110, 190, snow: true) }
card("spring", .spring, .puff, turn: -0.28, { $0.eyes = .happy; $0.head = -0.08; $0.armF = 0.5 }) { s, win in
    s.puffTree(-98, -80, 190); leaves(s, .spring, ground: 170, air: 90, size: 5...10)
    for i in 0..<16 { let l = s.leaf(.spring, win.position + V(-54 + CGFloat(i) * 7.2, 77.2, s.g.range(-4, 5)), s.g.range(6, 10), V(-0.95, s.g.range(-0.3, 0.3), s.g.range(0, 6))); s.add(l) } }
card("summer", .summer, .mochi, turn: 0.25, { $0.mouth = .open; $0.lookY = 1; $0.headPitch = 0.12; $0.armF = 0.9 }) { s, win in s.puffTree(104, -90, 185); glowflies(s, 90) }
card("autumn", .autumn, .maple, turn: -0.3, { $0.mouth = .grin; $0.head = 0.07; $0.armF = 1.1 }) { s, win in
    s.puffTree(100, -80, 195); leaves(s, .autumn, ground: 230, air: 60, size: 10...19)
    for i in 0..<14 { s.add(s.leaf(.autumn, win.position + V(-52 + CGFloat(i) * 8, 78 + s.g.range(0, 2), s.g.range(-4, 6)), s.g.range(12, 19), V(-0.95 + s.g.range(-0.3, 0.3), s.g.range(-0.5, 0.5), s.g.range(0, 6)))) } }
card("rain", .rain, .pebble, turn: 0.22, { $0.eyes = .happy; $0.armF = 0.4 }) { s, win in umbrella(s, win.position + V(14, 128, 6), 40, 0xe2574c, tilt: -0.16); streaks(s, 420, slant: 0.1) }

go("storm") {
    let s = Studio(.storm, CGSize(width: 2400, height: 1100), seed: 12); bolt(s, x: 0.80, seed: 41)
    s.ground(snow: false); s.woods({ s.conifer($0, $1, $2, snow: false) }, count: 40)
    let win = s.window(-122, -30, 142, 88, turn: 0.2); _ = win
    umbrella(s, s.on(14, 30, 86), 62, 0xe2574c, tilt: -0.08)
    s.friend(.button, s.on(-22, 34), turn: 0.35) { $0.mouth = .open; $0.eyeSX = 1.08; $0.eyeSY = 1.1 }
    s.friend(.puff, s.on(14, 50), scale: 1.02, turn: 0.4) { $0.mouth = .open; $0.eyeSY = 1.1; $0.head = 0.06 }
    s.friend(.maple, s.on(50, 38), turn: 0.35) { $0.mouth = .open; $0.eyeSY = 1.1 }
    s.friend(.pebble, V(-132, s.height(-122, -30) + 80, -28), turn: 0.5) { $0.eyes = .happy; $0.armF = 1.3; $0.mouth = .grin }
    streaks(s, 1100, slant: 0.26, 0.45); s.from = V(0, 50, 430); s.at = V(0, 74, 0); s.lens = 25; s.focus = 395; s.aperture = 5
    s.shoot("storm", bloom: 0.9)
}
go("snow") {
    let s = Studio(.winter, CGSize(width: 2400, height: 1000), seed: 4); s.sky()
    func path(_ x: CGFloat) -> CGFloat { 62 + 34 * sin(x / 46) }
    s.ground(snow: true) { x, z in
        guard x < 38 && x > -260 else { return 0 }
        let d = abs(z - path(x)), end = min(1, (38 - x) / 14)
        return (-9 * exp(-pow(d / 13, 4)) + 3.2 * exp(-pow((d - 18) / 5, 2)) * (0.6 + lumps(x / 9, z / 9))) * end
    }
    s.woods({ s.conifer($0, $1, $2, snow: true) }, count: 34)
    func ball(_ p: V, _ r: CGFloat) { let g = SCNSphere(radius: r); g.segmentCount = 90; let m = Toy.mat(0xf4f7ff, .fluffy, tile: CGSize(width: 5, height: 3), rim: 0.06); m.normal.intensity = 0.7
        m.shaderModifiers![.geometry] = "float3 q = _geometry.position.xyz * \(6 / r); _geometry.position.xyz += _geometry.normal * \(r * 0.03) * (sin(q.x * 1.3 + q.y) * sin(q.y * 1.7 - q.z) + 0.6 * sin(q.z * 2.3 + q.x * 1.9));"
        s.add(Toy.node(g, m, at: p)) }
    ball(s.on(44, path(38), 17), 23)
    s.friend(.maple, s.on(4, path(20) - 20), turn: 0.62) { $0.armF = 1.3; $0.lean = 0.1; $0.mouth = .grin }
    // the one they have already finished, and the friend it was modelled on
    ball(s.on(128, 6, 20), 26); ball(s.on(128, 6, 58), 18); let coal = Toy.mat(0x2b2833, .glossy, rim: 0.1), hd = s.on(128, 6, 58)
    for x in [-6.2, 6.2] as [CGFloat] { s.add(Toy.sphere(2.1, coal, at: hd + V(x - 1, 4, 17))) }
    for y in [-22, -32] as [CGFloat] { s.add(Toy.sphere(1.8, coal, at: hd + V(-1, y, y < -30 ? 26 : 22))) }
    let nose = Toy.node(SCNCone(topRadius: 0.4, bottomRadius: 2.4, height: 13), Toy.mat(0xf08a3c, .plush), at: hd + V(-2, -1, 23)); nose.eulerAngles = V(1.45, 0, 0.15); s.add(nose)
    s.friend(.button, s.on(180, 22), turn: -0.45) { $0.armF = 1.35; $0.mouth = .grin; $0.eyes = .happy }
    s.friend(.pebble, s.on(-122, 14), turn: 0.4) { $0.armF = 1.2; $0.armB = 1.1; $0.mouth = .grin }
    s.from = V(24, 88, 410); s.clear = 230; flakes(s, 420); s.at = V(24, 46, 20); s.lens = 22; s.focus = 400; s.aperture = 5
    s.shoot("snow", bloom: 0.7)
}
go("friends") {
    let s = Studio(.autumn, CGSize(width: 2400, height: 1000), seed: 9); s.ground(snow: false); s.woods({ s.puffTree($0, $1, $2) }, count: 26)
    s.friend(.pebble, s.on(-124, 24), scale: 1.12, turn: 0.35) { $0.armF = 1.2; $0.mouth = .grin }
    s.friend(.button, s.on(-66, 4), scale: 1.12, turn: 0.18) { $0.eyes = .happy; $0.mouth = .grin; $0.head = -0.05 }
    s.friend(.puff, s.on(-4, 16), scale: 1.12, turn: 0.05) { $0.armF = 1.4; $0.armB = 0.3; $0.mouth = .open }
    s.friend(.maple, s.on(58, 8), scale: 1.12, turn: -0.22) { $0.head = 0.09; $0.mouth = .grin }
    s.friend(.mochi, s.on(120, 24), scale: 1.12, turn: -0.35) { $0.eyes = .happy; $0.head = -0.08; $0.hug = 0.3 }
    s.from = V(0, 46, 400); s.clear = 190; leaves(s, .autumn, ground: 330, air: 110, size: 11...20, clear: 170); s.at = V(0, 48, 0); s.lens = 21; s.focus = 384; s.aperture = 7
    s.shoot("friends", bloom: 0.6, lift: 0.82)
}

// MARK: - The website: empty sets for every season, and the friends cut out in every direction they can look
func write(_ i: CGImage, _ name: String) { try! NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(name).png")); print(name, i.width, i.height) }
extension Weather { static let night = Weather(sky: [0x0e1738, 0x1d2f63, 0x4a5a98, 0x8c86b8], fog: 0x4c5a94, key: 0xa9c0ff, keyLevel: 420, keyFrom: V(0.6, 0.8, 0.1), dome: 0x6d86dc, domeLevel: 520, ground: [0xdfe6ff], trees: [0x24505c, 0x2b5b62]) }
func world(_ name: String, _ w: Weather, snow: Bool, _ dress: @escaping (Studio) -> Void) {
    go("world-" + name) {
        let s = Studio(w, CGSize(width: 2600, height: 1500), seed: 21); if ["winter", "summer", "night"].contains(name) { stars(s, name == "night" ? 260 : 130) }
        s.ground(snow: snow); dress(s)
        s.from = V(0, 66, 520); s.at = V(0, 112, 0); s.lens = 33; s.focus = 470; s.aperture = 6.5; s.shoot("world-" + name, bloom: 0.7)
    }
    go("near-" + name) {
        let s = Studio(w, CGSize(width: 2600, height: 520), seed: 33); s.ground(snow: snow); s.scene.fogStartDistance = 9000; s.scene.fogEndDistance = 10000
        s.scene.rootNode.childNodes.forEach { if $0.light != nil { $0.light!.intensity *= 0.72 } }
        s.from = V(0, 27, 300); s.at = V(0, 33, 200); s.focus = 330; s.aperture = 5; s.lens = 17; write(s.cutout(2600, 520, shots: 40), "near-" + name)
    }
}
func edges(_ s: Studio, _ tree: (CGFloat, CGFloat, CGFloat) -> Void) { for (x, z, h) in [(-330, -30, 235), (-262, -120, 190), (345, -50, 250), (270, -150, 200), (-420, -100, 260), (430, -130, 250)] as [(CGFloat, CGFloat, CGFloat)] { tree(x, z, h) } }
world("winter", .winter, snow: true) { s in s.woods({ s.conifer($0, $1, $2, snow: true) }, count: 46, clear: 30); edges(s) { s.conifer($0, $1, $2, snow: true) } }
world("spring", .spring, snow: false) { s in s.woods({ s.puffTree($0, $1, $2) }, count: 26); edges(s) { s.puffTree($0, $1, $2) }; leaves(s, .spring, ground: 240, air: 0, size: 5...10) }
world("summer", .summer, snow: false) { s in s.woods({ s.puffTree($0, $1, $2) }, count: 26); edges(s) { s.puffTree($0, $1, $2) } }
world("autumn", .autumn, snow: false) { s in s.woods({ s.puffTree($0, $1, $2) }, count: 26); edges(s) { s.puffTree($0, $1, $2) }; leaves(s, .autumn, ground: 300, air: 0, size: 10...19) }
world("storm", .storm, snow: false) { s in s.woods({ s.conifer($0, $1, $2, snow: false) }, count: 46, clear: 30); edges(s) { s.conifer($0, $1, $2, snow: false) } }
world("night", .night, snow: true) { s in s.woods({ s.conifer($0, $1, $2, snow: true) }, count: 46, clear: 30); edges(s) { s.conifer($0, $1, $2, snow: true) } }

let booth = Weather(sky: [0, 0, 0, 0], fog: 0xffffff, key: 0xffe6cc, keyLevel: 720, keyFrom: V(-0.7, 0.75, 0.6), dome: 0xdfe6ff, domeLevel: 640, ground: [0], trees: [0])
/// One sheet for each friend: 9 columns, left to right the way it looks. Rows: up, level, down, blinking, then moods.
for k in Kind.allCases { go("friend-" + k.rawValue) {
    let fw = 336, fh = 368, sheet = CGContext(data: nil, width: fw * 9, height: fh * 6, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = Studio(booth, CGSize(width: fw, height: fh)); s.scene.fogStartDistance = 9000; s.scene.fogEndDistance = 10000; s.from = V(0, 74, 700); s.at = V(0, 41, 0); s.aperture = 0
    func put(_ col: Int, _ row: Int, _ set: (inout Pose) -> Void) {
        let n = s.friend(k, V(0, 0, 0), turn: 0, set); sheet.draw(s.cutout(fw, fh, shots: 14, tall: 94), in: CGRect(x: col * fw, y: (5 - row) * fh, width: fw, height: fh)); n.removeFromParentNode() }
    func gaze(_ c: Int, _ p: inout Pose, _ v: CGFloat = 0) { let g = CGFloat(c - 4) / 4; p.yaw = g * 0.40; p.headYaw = g * 0.20; p.look = g * 1.35; p.lookY = v * 1.5; p.headPitch = v * 0.2; p.facing = g < 0 ? -1 : 1; p.armF = 0.12; p.armB = 0.05 }
    for c in 0..<9 {
        for (row, v) in [(0, 1), (1, 0), (2, -1)] as [(Int, CGFloat)] { put(c, row) { gaze(c, &$0, v) } }
        put(c, 3) { gaze(c, &$0); $0.eyes = .sleep }
        put(c, 4) { gaze(c, &$0); $0.eyes = .happy; $0.mouth = .grin; $0.armF = 0.9; $0.armB = 0.5; $0.blush = 1 }
    }
    // moods: startled x3, asleep, dangling, then a wave
    for c in 0..<3 { put(c, 5) { gaze(1 + c * 3, &$0, 0.5); $0.mouth = .open; $0.eyeSX = 1.1; $0.eyeSY = 1.14; $0.armF = 1.0; $0.armB = 0.9 } }
    put(3, 5) { $0.eyes = .sleep; $0.mouth = .flat; $0.head = 0.16; $0.headPitch = -0.16; $0.blush = 0.9 }
    put(4, 5) { $0.mouth = .open; $0.armF = 1.7; $0.armB = 1.6; $0.eyeSY = 1.08; $0.footL = -2; $0.footR = -1 }
    for (i, a) in [0.9, 1.3, 1.7, 1.3].enumerated() { put(5 + i, 5) { gaze(4, &$0); $0.mouth = .grin; $0.armF = a; $0.head = 0.05 } }
    write(sheet.makeImage()!, "friend-" + k.rawValue)
} }
go("umbrella") { let s = Studio(booth, CGSize(width: 900, height: 900)); s.scene.fogStartDistance = 9000; s.scene.fogEndDistance = 10000; umbrella(s, V(0, 60, 0), 60, 0xe2574c, tilt: 0); s.from = V(0, 62, 700); s.at = V(0, 46, 0); s.aperture = 0; write(s.cutout(900, 780, shots: 30, tall: 112), "umbrella") }
go("leaves") {
    for (name, art) in [("petals", LeafArt.spring), ("leaves", LeafArt.autumn)] as [(String, LeafArt)] {
        let n = min(8, art.pieces.count), side = 96, c = CGContext(data: nil, width: side * n, height: side * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.interpolationQuality = .high
        for i in 0..<n { c.draw(art.pieces[i].face, in: CGRect(x: i * side, y: side, width: side, height: side)); c.draw(art.pieces[i].back, in: CGRect(x: i * side, y: 0, width: side, height: side)) }
        write(c.makeImage()!, name)
    }
}

// MARK: - The website's opening: a snow globe on a shelf at night. The page itself is inside the glass.
extension Weather { static let shelf = Weather(sky: [0, 0, 0, 0], fog: 0xffffff, key: 0xffc890, keyLevel: 900, keyFrom: V(-0.55, 0.75, 0.62), dome: 0x7d86e0, domeLevel: 430, ground: [0], trees: [0]) }
func wood(_ tone: UInt32, _ size: CGSize, seed: UInt64) -> SCNMaterial {
    var g = SeededRNG(seed); let m = Toy.mat(tone, .smooth, rim: 0.05)
    m.diffuse.contents = Paint.image(size, scale: 1) { c in
        c.setFillColor(Paint.c(tone)); c.fill(CGRect(origin: .zero, size: size))
        for _ in 0..<520 {
            let y = g.unit() * size.height, a = g.range(1, 7), k = g.range(0.002, 0.008), s = g.range(0, 6), dark = g.unit() < 0.6
            c.setStrokeColor(Paint.c(dark ? 0x3a1c10 : 0xffcf98, g.range(0.03, 0.13))); c.setLineWidth(g.range(0.6, 3.2)); c.beginPath()
            for x in stride(from: -10 as CGFloat, to: size.width + 10, by: 12) { let p = CGPoint(x: x, y: y + sin(x * k + s) * a + sin(x * k * 2.7 + s) * a * 0.3); if x < 0 { c.move(to: p) } else { c.addLine(to: p) } }
            c.strokePath()
        }
    }
    m.roughness.contents = 0.55; return m
}
func onShelf(_ W: Int, _ H: Int) -> Studio { let s = Studio(.shelf, CGSize(width: W, height: H), seed: 4); s.scene.fogStartDistance = 9000; s.scene.fogEndDistance = 10000; s.from = V(0, 118, 640); s.at = V(0, 62, 0); s.focus = 640; return s }
for (name, W, H, tall) in [("globe-set", 2200, 1300, 240), ("globe-set-s", 900, 1700, 500)] as [(String, Int, Int, CGFloat)] { go(name) {
    let s = onShelf(W, H); s.aperture = 13
    let wall = Toy.mat(0x343062, .smooth, rim: 0); let p = SCNNode(geometry: SCNPlane(width: 3400, height: 1900)); p.geometry!.materials = [wall]; p.position = V(0, 300, -460); s.add(p)
    let box = SCNBox(width: 1500, height: 16, length: 330, chamferRadius: 5); box.materials = [wood(0x9a5f3b, CGSize(width: 2200, height: 700), seed: 3)]; let b = SCNNode(geometry: box); b.position = V(0, -8, -70); s.add(b)
    let tones: [UInt32] = [0x8fd0ff, 0xff9dbd, 0xffd84f, 0xff8b3d, 0x7f95ff, 0xc49bff]
    for row in 0..<2 { for i in 0..<15 {
        let x = CGFloat(i - 7) * 74 + CGFloat(row) * 31, sag = pow(CGFloat(i - 7) / 7, 2) * 60, m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = Toy.color(tones[(i + row * 2) % 6])
        let n = SCNNode(geometry: SCNSphere(radius: 7.5)); n.geometry!.materials = [m]; n.castsShadow = false; n.position = V(x, (name == "globe-set" ? 126 : 178) + sag + CGFloat(row) * 74 + s.g.range(-9, 9), -330 - CGFloat(row) * 60); s.add(n) } }
    // cocoa
    let mug = SCNNode(); mug.position = V(103, 0, -8); let clay = Toy.mat(0xf6e9d6, .glossy, rim: 0.15), red = Toy.mat(0xd94f45, .knit, tile: CGSize(width: 9, height: 3), rim: 0.2)
    mug.addChildNode(Toy.node(SCNCylinder(radius: 17, height: 33), clay, at: V(0, 16.5, 0))); mug.addChildNode(Toy.node(SCNCylinder(radius: 17.9, height: 17), red, at: V(0, 14, 0)))
    mug.addChildNode(Toy.node(SCNTorus(ringRadius: 16.4, pipeRadius: 1.3), clay, at: V(0, 33, 0))); mug.addChildNode(Toy.node(SCNCylinder(radius: 15.4, height: 0.6), Toy.mat(0x5a2f1f, .glossy, rim: 0.05), at: V(0, 33, 0)))
    let ear = Toy.node(SCNTorus(ringRadius: 9, pipeRadius: 2.6), clay, at: V(19, 18, 3)); ear.eulerAngles.x = .pi / 2; mug.addChildNode(ear)
    for (x, z, t) in [(-5, 3, 0.3), (4, 6, 0.9), (2, -4, 0.1)] as [(CGFloat, CGFloat, CGFloat)] { let q = SCNBox(width: 7, height: 6, length: 7, chamferRadius: 2.2), n = Toy.node(q, Toy.mat(0xfff6ea, .fluffy), at: V(x, 35, z)); n.eulerAngles = SCNVector3(0.2, t * 3, 0.15); mug.addChildNode(n) }
    s.add(mug); write(s.cutout(W, H, shots: 90, tall: tall), name)
} }
go("globe-base") {
    let s = onShelf(900, 420); s.aperture = 0; s.at = V(0, 20, 0); s.from = V(0, 76, 640)
    let oak = wood(0xa9693f, CGSize(width: 1200, height: 200), seed: 9)
    s.add(Toy.node(SCNCylinder(radius: 47, height: 6), oak, at: V(0, 3, 0))); s.add(Toy.node(SCNTorus(ringRadius: 47, pipeRadius: 3), oak, at: V(0, 3, 0)))
    s.add(Toy.node(SCNCylinder(radius: 43, height: 19), Toy.mat(0xd94f45, .knit, tile: CGSize(width: 20, height: 3), rim: 0.22), at: V(0, 15, 0)))
    s.add(Toy.node(SCNTorus(ringRadius: 42, pipeRadius: 3.4), oak, at: V(0, 25.5, 0)))
    // snow that has settled on the collar
    for _ in 0..<130 { let a = s.g.unit() * .pi * 2, r = s.g.range(2.4, 4.6) * (0.7 + 0.5 * lumps(a * 1.6, 2)), n = Toy.sphere(r, Toy.mat(0xf4f7ff, .fluffy, rim: 0.1), at: V(sin(a) * (39.6 + s.g.range(-1.5, 1.5)), 27.4, cos(a) * (39.6 + s.g.range(-1.5, 1.5)))); n.scale = SCNVector3(1.5, 0.72, 1.5); s.add(n) }
    write(s.cutout(900, 420, shots: 40, tall: 56), "globe-base")
}
go("globe-friend") {
    let fw = 560, fh = 612, c = CGContext(data: nil, width: fw * 3, height: fh, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = onShelf(fw, fh); s.aperture = 0; s.from = V(0, 97, 640); s.at = V(0, 41, 0)
    for i in 0..<3 {
        let n = s.friend(.puff, V(0, 0, 0), turn: 0) { p in
            p.yaw = 0.62; p.headYaw = 0.3; p.look = 1.5; p.lookY = 0.7; p.facing = 1; p.headPitch = 0.12; p.head = -0.05; p.armF = 0.75; p.armB = 0.3; p.blush = 0.8
            if i == 1 { p.eyes = .sleep }
            if i == 2 { p.mouth = .open; p.eyeSX = 1.08; p.eyeSY = 1.12; p.armF = 1.3; p.armB = 1.1; p.lookY = 1.2; p.headPitch = 0.2 }
        }
        c.draw(s.cutout(fw, fh, shots: 24, tall: 94), in: CGRect(x: i * fw, y: 0, width: fw, height: fh)); n.removeFromParentNode()
    }
    write(c.makeImage()!, "globe-friend")
}
