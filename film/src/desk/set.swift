// The desk: everything is modelled here, in millimetres. The middle of the laptop's hinge is at x 0, z 0, and the desk is at y 0.
import AppKit
import SceneKit

typealias V = SCNVector3
func +(a: V, b: V) -> V { V(a.x + b.x, a.y + b.y, a.z + b.z) }
func -(a: V, b: V) -> V { V(a.x - b.x, a.y - b.y, a.z - b.z) }
func *(a: V, k: CGFloat) -> V { V(a.x * k, a.y * k, a.z * k) }
func length(_ a: V) -> CGFloat { sqrt(a.x * a.x + a.y * a.y + a.z * a.z) }
func unit(_ a: V) -> V { a * (1 / max(1e-6, length(a))) }
func cross(_ a: V, _ b: V) -> V { V(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
func mix(_ a: V, _ b: V, _ t: CGFloat) -> V { a + (b - a) * t }
func smooth(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat { let t = max(0, min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t) }

func grit(_ x: Int, _ y: Int) -> CGFloat { var h = UInt64(bitPattern: Int64(x &* 374_761_393 &+ y &* 668_265_263)); h = (h ^ (h >> 13)) &* 1_274_126_177; return CGFloat((h ^ (h >> 16)) & 0xffff) / 65535 }
func noise(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
    let i = floor(x), j = floor(y); var u = x - i, v = y - j; u = u * u * (3 - 2 * u); v = v * v * (3 - 2 * v)
    let a = Int(i), b = Int(j)
    return (grit(a, b) * (1 - u) + grit(a + 1, b) * u) * (1 - v) + (grit(a, b + 1) * (1 - u) + grit(a + 1, b + 1) * u) * v
}
func lumps(_ x: CGFloat, _ y: CGFloat) -> CGFloat { noise(x, y) * 0.55 + noise(x * 2.1 + 5, y * 2.1) * 0.27 + noise(x * 4.3, y * 4.3 + 9) * 0.18 }

/// A sheet of points turned into a surface.
func sheet(_ a: Int, _ b: Int, tile: CGSize = CGSize(width: 1, height: 1), _ p: (CGFloat, CGFloat) -> V) -> SCNGeometry {
    var v: [V] = [], n: [V] = [], uv: [CGPoint] = [], idx: [UInt32] = []
    var grid = [[V]](); for i in 0...a { grid.append((0...b).map { p(CGFloat(i) / CGFloat(a), CGFloat($0) / CGFloat(b)) }) }
    for i in 0...a { for j in 0...b {
        v.append(grid[i][j]); uv.append(CGPoint(x: CGFloat(i) / CGFloat(a) * tile.width, y: CGFloat(j) / CGFloat(b) * tile.height))
        n.append(unit(cross(grid[i][min(b, j + 1)] - grid[i][max(0, j - 1)], grid[min(a, i + 1)][j] - grid[max(0, i - 1)][j])))
    } }
    let w = UInt32(b + 1)
    for i in 0..<UInt32(a) { for j in 0..<UInt32(b) { let q = i * w + j; idx += [q, q + 1, q + w, q + 1, q + w + 1, q + w] } }
    return SCNGeometry(sources: [SCNGeometrySource(vertices: v), SCNGeometrySource(normals: n), SCNGeometrySource(textureCoordinates: uv)], elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
}

func pixels(_ w: Int, _ h: Int, _ f: @escaping (Int, Int) -> (CGFloat, CGFloat, CGFloat)) -> CGImage {
    var px = [UInt8](repeating: 255, count: w * h * 4)
    px.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b
        DispatchQueue.concurrentPerform(iterations: h) { y in for x in 0..<w { let c = f(x, y), i = (y * w + x) * 4; b[i] = UInt8(max(0, min(255, c.0 * 255))); b[i + 1] = UInt8(max(0, min(255, c.1 * 255))); b[i + 2] = UInt8(max(0, min(255, c.2 * 255))) } } }
    let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    return c.makeImage()!
}
func drawn(_ w: Int, _ h: Int, _ f: (CGContext) -> Void) -> CGImage {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false); f(c); NSGraphicsContext.restoreGraphicsState(); return c.makeImage()!
}
func hex(_ h: UInt32, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
func parts(_ h: UInt32) -> (CGFloat, CGFloat, CGFloat) { (CGFloat(h >> 16 & 255) / 255, CGFloat(h >> 8 & 255) / 255, CGFloat(h & 255) / 255) }

func matter(_ colour: Any, rough: CGFloat, metal: CGFloat = 0, bump: Any? = nil, depth: CGFloat = 1, tile: CGSize? = nil, both: Bool = false) -> SCNMaterial {
    let m = SCNMaterial(); m.lightingModel = .physicallyBased; m.diffuse.contents = colour is UInt32 ? hex(colour as! UInt32) : colour
    m.roughness.contents = NSNumber(value: Double(rough)); m.metalness.contents = NSNumber(value: Double(metal)); m.isDoubleSided = both
    if let bump { m.normal.contents = bump; m.normal.intensity = depth }
    for p in [m.diffuse, m.normal, m.multiply] { p.wrapS = .repeat; p.wrapT = .repeat; p.mipFilter = .linear; p.maxAnisotropy = 8; if let tile { p.contentsTransform = SCNMatrix4MakeScale(tile.width, tile.height, 1) } }
    return m
}
/// A height picture turned into bumps.
func bumps(_ n: Int, _ strength: CGFloat, _ h: @escaping (CGFloat, CGFloat) -> CGFloat) -> CGImage {
    var z = [CGFloat](repeating: 0, count: n * n)
    z.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b; DispatchQueue.concurrentPerform(iterations: n) { y in for x in 0..<n { b[y * n + x] = h(CGFloat(x) / CGFloat(n), CGFloat(y) / CGFloat(n)) } } }
    let q = z
    return pixels(n, n) { x, y in
        let v = unit(V((q[y * n + (x + n - 1) % n] - q[y * n + (x + 1) % n]) * strength, (q[(y + 1) % n * n + x] - q[(y + n - 1) % n * n + x]) * strength, 1))
        return (v.x * 0.5 + 0.5, v.y * 0.5 + 0.5, v.z * 0.5 + 0.5)
    }
}
func node(_ g: SCNGeometry, _ m: SCNMaterial, _ p: V = V(0, 0, 0), _ e: V = V(0, 0, 0)) -> SCNNode { g.materials = [m]; let n = SCNNode(geometry: g); n.position = p; n.eulerAngles = e; return n }
func block(_ w: CGFloat, _ h: CGFloat, _ d: CGFloat, _ r: CGFloat, _ m: SCNMaterial, _ p: V) -> SCNNode { let b = SCNBox(width: w, height: h, length: d, chamferRadius: r); b.chamferSegmentCount = 6; return node(b, m, p) }
/// A flat shape with rounded corners and some thickness, lying on its back.
func slab(_ w: CGFloat, _ d: CGFloat, _ h: CGFloat, corner: CGFloat, edge: CGFloat, _ m: SCNMaterial) -> SCNNode {
    let p = NSBezierPath(roundedRect: CGRect(x: -w / 2, y: -d / 2, width: w, height: d), xRadius: corner, yRadius: corner); p.flatness = 0.05
    let s = SCNShape(path: p, extrusionDepth: h); s.chamferRadius = edge; s.chamferMode = .both; let q = NSBezierPath(); q.move(to: CGPoint(x: 0, y: 1)); q.curve(to: CGPoint(x: 1, y: 0), controlPoint1: CGPoint(x: 0.55, y: 1), controlPoint2: CGPoint(x: 1, y: 0.55)); q.flatness = 0.02; s.chamferProfile = q
    let n = node(s, m); n.eulerAngles.x = -CGFloat.pi / 2; let h = SCNNode(); h.addChildNode(n); return h
}
func turned(_ profile: [(CGFloat, CGFloat)], _ m: SCNMaterial, _ around: Int = 96, tile: CGSize = CGSize(width: 6, height: 2)) -> SCNNode {
    // rounded through its points, so a pot has no corners
    var pts: [CGPoint] = []; let p = profile.map { CGPoint(x: $0.0, y: $0.1) }
    for i in 0..<(p.count - 1) { let a = p[max(0, i - 1)], b = p[i], c = p[i + 1], d = p[min(p.count - 1, i + 2)]
        for k in 0..<8 { let t = CGFloat(k) / 8, t2 = t * t, t3 = t2 * t
            func q(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat { 0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (3 * b - a - 3 * c + d) * t3) }
            pts.append(CGPoint(x: max(0, q(a.x, b.x, c.x, d.x)), y: q(a.y, b.y, c.y, d.y))) } }
    pts.append(p.last!)
    let g = sheet(around, pts.count - 1, tile: tile) { u, v in let q = pts[min(pts.count - 1, Int((v * CGFloat(pts.count - 1)).rounded()))], e = u * 2 * CGFloat.pi; return V(sin(e) * q.x, q.y, cos(e) * q.x) }
    m.isDoubleSided = true; return node(g, m)
}

final class Set {
    let scene = SCNScene(), root = SCNNode()
    let glass = SCNMaterial(), outside = SCNMaterial(), bulb = SCNMaterial(), shade = matter(UInt32(0xf0e6d2), rough: 0.5, both: true)
    let lid = SCNNode(); static let tilt: CGFloat = 0.36, screen = CGSize(width: 295.4, height: 184.6), chin: CGFloat = 10.4
    let steam = SCNNode(), sky = SCNNode(), blanket = SCNNode(), mugAt = V(256, 0, 104), lampAt = V(-292, 0, -60)
    /// A place on the screen (points from its bottom left, 1200 by 750) in the room.
    func spot(_ x: CGFloat, _ y: CGFloat, off: CGFloat = 0) -> V { root.convertPosition(V((x / 1200 - 0.5) * Set.screen.width, Set.chin + y / 750 * Set.screen.height, 2.35 + off), from: lid) }

    init(view: CGImage) {
        scene.rootNode.addChildNode(root)
        desk(); laptop(); room(view); lamp(); mug(); paper(); knit(); fruit()
    }
    private func add(_ n: SCNNode) { root.addChildNode(n) }

    private func desk() {
        let n = 2048, plank: CGFloat = 5
        let wood = pixels(n, n) { x, y in
            let u = CGFloat(x) / CGFloat(n), v = CGFloat(y) / CGFloat(n), row = floor(v * plank), off = grit(Int(row), 7) * 40, w = v * plank - row
            // the rings of the tree, cut lengthwise
            let bend = lumps(u * 2.2 + off, w * 1.4 + off) * 2.6, ring = 0.5 + 0.5 * sin((w * 5 + bend) * 6.2), fine = noise(u * 26 + off, w * 210), pore = pow(noise(u * 60 + off, w * 420 + 3), 6)
            var k = 0.60 + 0.07 * ring + 0.13 * (fine - 0.5) - 0.3 * pore + 0.13 * (grit(Int(row), 3) - 0.5) + 0.16 * (lumps(u * 5 + off, w + off) - 0.5)
            k *= 1 - 0.75 * exp(-pow(min(w, 1 - w) / 0.008, 2))
            return (0.76 * k, 0.565 * k * (0.98 + 0.03 * ring), 0.405 * k * (0.96 + 0.05 * ring))
        }
        let rough = bumps(1024, 2.0) { u, v in let w = (v * 5).truncatingRemainder(dividingBy: 1), r = floor(v * 5) * 9; return noise(u * 26 + r, w * 105) * 0.5 - 1.6 * exp(-pow(min(w, 1 - w) / 0.009, 2)) }
        let top = SCNBox(width: 1900, height: 34, length: 760, chamferRadius: 5); top.chamferSegmentCount = 5
        let m = matter(wood, rough: 0.58, bump: rough, depth: 0.5); add(node(top, m, V(0, -17, 60)))
    }

    private func laptop() {
        let shell = matter(UInt32(0xe3e4e6), rough: 0.36, metal: 1, bump: bumps(512, 0.5) { u, v in grit(Int(u * 512), Int(v * 512)) }, depth: 0.07, tile: CGSize(width: 0.03, height: 0.03))
        let cut = matter(UInt32(0xf4f5f7), rough: 0.12, metal: 1)      // the polished edge
        for (w, y) in [(304.5, 9.7), (304.5, 3.6)] as [(CGFloat, CGFloat)] { let e = slab(w, 215.5, 0.5, corner: 13.2, edge: 0.2, cut); e.position = V(0, y, 107); add(e) }
        // where a finger goes to open it
        let scoop = slab(52, 5, 1.6, corner: 2.4, edge: 0.7, matter(UInt32(0x8d8f94), rough: 0.35, metal: 1)); scoop.position = V(0, 10.1, 213); add(scoop)
        // the speakers: rows of very small holes
        let holes = drawn(256, 2048) { c in c.setFillColor(hex(0x0c0d10, 0.92).cgColor); for j in 0..<96 { for i in 0..<9 { let x = 18 + CGFloat(i) * 27 + (j % 2 == 0 ? 0 : 13), y = 14 + CGFloat(j) * 21.2; c.fillEllipse(in: CGRect(x: x - 5.4, y: y - 5.4, width: 10.8, height: 10.8)) } } }
        for x in [-143.2, 143.2] as [CGFloat] { let m = matter(holes, rough: 0.8); m.blendMode = .alpha; m.writesToDepthBuffer = false; let n = node(SCNPlane(width: 9.6, height: 100), m, V(x, 10.72, 72), V(-CGFloat.pi / 2, 0, 0)); n.castsShadow = false; add(n) }
        let base = slab(304, 215, 8.4, corner: 13, edge: 2.6, shell); base.position = V(0, 6.4, 107); add(base)
        for x in [-125, 125] as [CGFloat] { for z in [18, 196] as [CGFloat] { add(node(SCNCylinder(radius: 7, height: 2.4), matter(UInt32(0x202226), rough: 0.8), V(x, 1.2, z))) } }
        let y: CGFloat = 10.62, well = matter(UInt32(0x0b0c0e), rough: 0.75); well.emission.contents = hex(0xffe9cf); well.emission.intensity = 0; under = well
        let bed = slab(267, 105, 0.5, corner: 4, edge: 0.2, well); bed.position = V(0, y - 0.18, 72); add(bed)
        // the keys, with the letters printed on them
        let rows: [[(String, CGFloat)]] = [
            [("esc", 1.5)] + (1...12).map { ("F\($0)", 1) } + [("", 1)],
            ["`", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "="].map { ($0, 1) } + [("delete", 1.5)],
            [("tab", 1.5)] + ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P", "[", "]", "\\"].map { ($0, 1) },
            [("caps", 1.77)] + ["A", "S", "D", "F", "G", "H", "J", "K", "L", ";", "'"].map { ($0, 1) } + [("return", 1.77)],
            [("shift", 2.3)] + ["Z", "X", "C", "V", "B", "N", "M", ",", ".", "/"].map { ($0, 1) } + [("shift", 2.3)],
            [("fn", 1), ("⌃", 1), ("⌥", 1), ("⌘", 1.25), ("", 5.2), ("⌘", 1.25), ("⌥", 1), ("", 1), ("", 1), ("", 1)]]
        let key = matter(UInt32(0x17181b), rough: 0.5), pitch: CGFloat = 18.35; var z: CGFloat = 28
        for (r, row) in rows.enumerated() {
            let tall: CGFloat = r == 0 ? 10 : 16.2, total = row.reduce(0) { $0 + $1.1 }, k = 263 / total; var x: CGFloat = -131.5
            for (t, w) in row {
                let wide = w * k - 2.3, c = slab(wide, tall, 1.5, corner: 1.9, edge: 0.35, key); c.position = V(x + w * k / 2, y + 0.75, z + tall / 2 - 5); add(c)
                if !t.isEmpty {
                    let face = drawn(160, 160) { _ in let s = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: t.count > 1 ? 34 : 62, weight: .regular), .foregroundColor: NSColor(white: 1, alpha: 0.9)]); let b = s.size(); s.draw(at: CGPoint(x: 80 - b.width / 2, y: 80 - b.height / 2)) }
                    let m = SCNMaterial(); m.diffuse.contents = face; m.lightingModel = .physicallyBased; m.roughness.contents = 0.7; m.blendMode = .alpha; m.emission.contents = face; m.emission.intensity = 0.22; letters.append(m); m.diffuse.mipFilter = .linear; m.diffuse.maxAnisotropy = 8; m.writesToDepthBuffer = false
                    let side = min(11.5, tall); let l = node(SCNPlane(width: side, height: side), m, V(x + w * k / 2, y + 1.56, z + tall / 2 - 5), V(-CGFloat.pi / 2, 0, 0)); l.castsShadow = false; add(l)
                }
                x += w * k
            }
            z += tall + 2.2
        }
        let pad = slab(126, 80, 0.35, corner: 5.5, edge: 0.12, matter(UInt32(0xdfe0e3), rough: 0.26, metal: 1)); pad.position = V(0, y - 0.05, 169.5); add(pad)
        let rim = slab(126.9, 80.9, 0.2, corner: 5.9, edge: 0.05, matter(UInt32(0x55575b), rough: 0.6)); rim.position = V(0, y - 0.03, 169.5); add(rim)
        // the lid
        lid.position = V(0, 9, 0); lid.eulerAngles.x = -Set.tilt; add(lid)
        let back = slab(304, 200, 4.0, corner: 12.5, edge: 1.5, shell); back.eulerAngles.x = CGFloat.pi / 2; back.position = V(0, 100, 0); lid.addChildNode(back)
        let shine = slab(304.3, 200.3, 0.5, corner: 12.7, edge: 0.2, cut); shine.eulerAngles.x = CGFloat.pi / 2; shine.position = V(0, 100, 1.7); lid.addChildNode(shine)
        let glassy = matter(UInt32(0x020203), rough: 0.07); glassy.clearCoat.contents = 1.0; glassy.clearCoatRoughness.contents = 0.03
        let bezel = slab(302.2, 198.2, 0.6, corner: 11.8, edge: 0.15, glassy); bezel.eulerAngles.x = CGFloat.pi / 2; bezel.position = V(0, 100, 2.0); lid.addChildNode(bezel)
        glass.lightingModel = .constant; glass.diffuse.mipFilter = .linear; glass.diffuse.maxAnisotropy = 8; glass.diffuse.minificationFilter = .linear; glass.diffuse.wrapS = .clamp; glass.diffuse.wrapT = .clamp
        let w = Set.screen.width, h = Set.screen.height, plane = SCNPlane(width: w, height: h); plane.cornerRadius = 8.2; plane.cornerSegmentCount = 16
        let face = node(plane, glass, V(0, Set.chin + h / 2, 2.35)); face.castsShadow = false; lid.addChildNode(face)
        let nw: CGFloat = 35, nh: CGFloat = 6.1, r: CGFloat = 2.6, np = NSBezierPath(); np.move(to: CGPoint(x: -nw / 2 - 1.4, y: 1)); np.line(to: CGPoint(x: -nw / 2 - 1.4, y: 0)); np.curve(to: CGPoint(x: -nw / 2, y: -1.4), controlPoint1: CGPoint(x: -nw / 2 - 0.6, y: 0), controlPoint2: CGPoint(x: -nw / 2, y: -0.6))
        np.line(to: CGPoint(x: -nw / 2, y: -nh + r)); np.curve(to: CGPoint(x: -nw / 2 + r, y: -nh), controlPoint1: CGPoint(x: -nw / 2, y: -nh + r * 0.45), controlPoint2: CGPoint(x: -nw / 2 + r * 0.45, y: -nh)); np.line(to: CGPoint(x: nw / 2 - r, y: -nh)); np.curve(to: CGPoint(x: nw / 2, y: -nh + r), controlPoint1: CGPoint(x: nw / 2 - r * 0.45, y: -nh), controlPoint2: CGPoint(x: nw / 2, y: -nh + r * 0.45)); np.line(to: CGPoint(x: nw / 2, y: -1.4)); np.curve(to: CGPoint(x: nw / 2 + 1.4, y: 0), controlPoint1: CGPoint(x: nw / 2, y: -0.6), controlPoint2: CGPoint(x: nw / 2 + 0.6, y: 0)); np.line(to: CGPoint(x: nw / 2 + 1.4, y: 1)); np.close(); np.flatness = 0.02
        let black = SCNMaterial(); black.lightingModel = .constant; black.diffuse.contents = hex(0x020203)
        let notch = node(SCNShape(path: np, extrusionDepth: 0), black, V(0, Set.chin + h, 2.42)); notch.castsShadow = false; lid.addChildNode(notch)
        lid.addChildNode(node(SCNSphere(radius: 1.0), matter(UInt32(0x141a2a), rough: 0.05), V(0, Set.chin + h - 2.7, 2.0)))
        let bar = node(SCNCylinder(radius: 3.4, height: 250), matter(UInt32(0x2a2b2f), rough: 0.5), V(0, 9.6, -1), V(0, 0, CGFloat.pi / 2)); add(bar)
    }

    private func room(_ view: CGImage) {
        // plaster that has been painted more than once
        let coat = bumps(1024, 5) { u, v in lumps(u * 9, v * 9) * 0.5 + noise(u * 90, v * 90) * 0.12 }
        let wall = matter(UInt32(0x4d6a72), rough: 0.93, bump: coat, depth: 0.6, tile: CGSize(width: 3, height: 3)), back: CGFloat = -330
        let L: CGFloat = -215, R: CGFloat = 425, B: CGFloat = 92, T: CGFloat = 760, far: CGFloat = 1500
        for (x0, x1, y0, y1) in [(-far, L, -400, 1300), (R, far, -400, 1300), (L, R, -400, B), (L, R, T, 1300)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            let b = SCNBox(width: x1 - x0, height: y1 - y0, length: 60, chamferRadius: 0); let m = wall.copy() as! SCNMaterial
            for p in [m.diffuse, m.normal] { p.contentsTransform = SCNMatrix4MakeScale((x1 - x0) / 700, (y1 - y0) / 700, 1) }
            add(node(b, m, V((x0 + x1) / 2, (y0 + y1) / 2, back - 30))) }
        let paint = matter(UInt32(0xe9e0cf), rough: 0.55, bump: coat, depth: 0.25), mid = (L + R) / 2, w = R - L, h = T - B
        for (x, y, a, b) in [(L + 11, B + h / 2, 24, h), (R - 11, B + h / 2, 24, h), (mid, T - 11, w, 24), (mid, B + 13, w, 28), (mid, B + h / 2, 17, h), (mid, B + 330, w, 15)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] { add(block(a, b, 26, 3, paint, V(x, y, back - 34))) }
        add(block(w + 90, 20, 96, 6, paint, V(mid, B - 8, back + 22)))      // the sill
        outside.lightingModel = .constant; outside.diffuse.contents = view; outside.diffuse.mipFilter = .linear
        let v = node(SCNPlane(width: 2700, height: 2700 * CGFloat(view.height) / CGFloat(view.width)), outside, V(mid + 60, 520, back - 900)); v.castsShadow = false; add(v)
    }

    private func lamp() {
        let brass = matter(UInt32(0xc79a55), rough: 0.32, metal: 0.9), enamel = matter(UInt32(0x2f5a5f), rough: 0.34, both: true), holder = SCNNode(); holder.position = lampAt; add(holder)
        holder.addChildNode(turned([(0, 0), (62, 0), (66, 5), (62, 12), (30, 17), (9, 20), (7, 26), (0, 27)], enamel))
        let a = V(0, 20, 0), b = V(-26, 215, -20), c = V(74, 330, 24)
        for (p, q) in [(a, b), (b, c)] { let d = q - p, n = node(SCNCylinder(radius: 4, height: length(d)), brass, mix(p, q, 0.5)); n.look(at: q, up: V(0, 0, 1), localFront: V(0, 1, 0)); holder.addChildNode(n) }
        for p in [b, c] { holder.addChildNode(node(SCNSphere(radius: 8.5), brass, p)) }
        let head = SCNNode(); head.position = c; head.eulerAngles = V(0.10, 0, 0.42); holder.addChildNode(head)
        shade.diffuse.contents = hex(0x2f5a5f); shade.roughness.contents = 0.34
        head.addChildNode(turned([(10, 12), (17, 10), (22, 0), (40, -22), (62, -56), (70, -74), (71.5, -76)], shade)); inner.emission.contents = hex(0xffc27a); inner.emission.intensity = 0
        head.addChildNode(turned([(71.2, -75.6), (69, -75), (60, -56), (38, -22), (18, -2)], inner))
        bulb.lightingModel = .constant; bulb.diffuse.contents = hex(0xffd9a0)
        let g = node(SCNSphere(radius: 19), bulb, V(0, -42, 0)); g.castsShadow = false; head.addChildNode(g); lampHead = head
    }
    private(set) var under = SCNMaterial(), letters: [SCNMaterial] = []
    let inner = matter(UInt32(0xf3eadb), rough: 0.6, both: true)
    private(set) var lampHead = SCNNode()

    private func mug() {
        // thin porcelain with a soft glaze; the foot is left bare
        func china(_ c: Any) -> SCNMaterial { let m = matter(c, rough: 0.30, bump: bumps(256, 0.8) { u, v in lumps(u * 4, v * 4) }, depth: 0.10, both: true); m.clearCoat.contents = 0.8; m.clearCoatRoughness.contents = 0.10; return m }
        let glaze = china(UInt32(0xf1ebe0)), raw = matter(UInt32(0xc9ae90), rough: 0.9, both: true), c = SCNNode(); c.position = mugAt; c.eulerAngles.y = -0.62; add(c)
        c.addChildNode(turned([(0, 1.4), (22, 1.4), (25, 0.6), (28, 1.6), (30, 3.4), (52, 6.6), (70, 11.6), (75.6, 14.2), (76.4, 15.2), (75.2, 15.6), (69, 13.4), (51, 8.6), (31, 6.0), (27, 6.4), (24.5, 5.2), (0, 5.0)], glaze, 140))
        c.addChildNode(turned([(0, 5.4), (20, 5.4), (23, 6), (23.4, 9), (23, 10)], raw, 100))
        c.addChildNode(turned([(22.6, 9), (26, 11.5), (33.5, 21), (39, 36), (41.8, 54), (43.2, 68), (43.7, 73.0), (43.2, 74.4), (42.2, 73.4), (41.3, 66), (39.4, 52), (36, 36), (30, 22), (20, 14), (0, 12)], glaze, 140))
        // an ear for two fingers, thin in the middle and growing out of the wall
        let path = [CGPoint(x: 33, y: 57), CGPoint(x: 44, y: 60.5), CGPoint(x: 57, y: 61.5), CGPoint(x: 66, y: 53), CGPoint(x: 62, y: 40), CGPoint(x: 49, y: 31.5), CGPoint(x: 36, y: 27), CGPoint(x: 24, y: 22)]
        func along(_ u: CGFloat) -> CGPoint { let f = u * CGFloat(path.count - 1), i = min(path.count - 2, Int(f)), t = f - CGFloat(i), a = path[max(0, i - 1)], b = path[i], c = path[i + 1], d = path[min(path.count - 1, i + 2)]
            func q(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat { 0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t * t * t) }; return CGPoint(x: q(a.x, b.x, c.x, d.x), y: q(a.y, b.y, c.y, d.y)) }
        c.addChildNode(node(sheet(90, 24) { u, v in let p = along(u), n = along(min(1, u + 0.01)), o = along(max(0, u - 0.01)), l = hypot(n.x - o.x, n.y - o.y), nx = (n.y - o.y) / l, ny = -(n.x - o.x) / l, a = v * 2 * CGFloat.pi, end = pow(abs(u * 2 - 1), 5), r1 = 2.6 + 1.3 * end, r2 = 4.4 + 2.2 * end
            return V(p.x + nx * cos(a) * r1, p.y + ny * cos(a) * r1, sin(a) * r2) }, glaze))
        // coffee, with its ring of crema and a leaf poured into the milk
        let top = drawn(1024, 1024) { g in let m = CGPoint(x: 512, y: 512)
            g.drawRadialGradient(CGGradient(colorsSpace: nil, colors: [hex(0x96500f).cgColor, hex(0x85440b).cgColor, hex(0x5e2c06).cgColor, hex(0x301404).cgColor] as CFArray, locations: [0, 0.6, 0.88, 1])!, startCenter: m, startRadius: 0, endCenter: m, endRadius: 512, options: [])
            g.setLineCap(.round); g.setLineJoin(.round); g.setShadow(offset: .zero, blur: 9, color: hex(0xf6e6cc, 0.9).cgColor); g.setStrokeColor(hex(0xf6e7cf, 0.96).cgColor)
            for k in 0..<8 { let y = 300 + CGFloat(k) * 54, w = 215 * sin(CGFloat.pi * (0.24 + 0.64 * CGFloat(k) / 7)), up = 74 + CGFloat(k) * 4; g.setLineWidth(27 - CGFloat(k) * 1.7)
                for s in [-1, 1] as [CGFloat] { g.move(to: CGPoint(x: 512, y: y)); g.addCurve(to: CGPoint(x: 512 + s * w, y: y + up), control1: CGPoint(x: 512 + s * w * 0.5, y: y - 6), control2: CGPoint(x: 512 + s * w * 0.98, y: y + up * 0.35)); g.strokePath() } }
            g.setLineWidth(9); g.setStrokeColor(hex(0xb57a44, 0.9).cgColor); g.move(to: CGPoint(x: 512, y: 214)); g.addLine(to: CGPoint(x: 512, y: 770)); g.strokePath() }
        let coffee = matter(top, rough: 0.95); coffee.clearCoat.contents = 0.0; coffee.multiply.contents = hex(0xe8d2b8); coffee.diffuse.intensity = 0.66; coffee.clearCoatRoughness.contents = 0.06
        let disc = SCNPlane(width: 82.4, height: 82.4); disc.cornerRadius = 41.2; disc.cornerSegmentCount = 40; let pool = SCNNode(); pool.addChildNode(node(disc, coffee, V(0, 64.5, 0), V(-CGFloat.pi / 2, 0, 0))); pool.eulerAngles.y = 1.0; c.addChildNode(pool)
        let brass = matter(UInt32(0xd8b06c), rough: 0.2, metal: 1), spoon = SCNNode(); spoon.position = V(4, 15.4, 58); spoon.eulerAngles = V(0, 0.16, 0.045); c.addChildNode(spoon)
        spoon.addChildNode(node(sheet(60, 10) { u, v in let a = (v - 0.5) * 2, w = u < 0.72 ? mix(4.6, 2.1, smooth(0, 0.5, u)) : 2.1 + 8.4 * sin(CGFloat.pi * min(1, (u - 0.72) / 0.29)), dip = u < 0.72 ? 0 : 4.2 * sin(CGFloat.pi * (u - 0.72) / 0.28) * (1 - a * a); return V(-52 + u * 104, 1.6 - dip - 0.5 * a * a, a * w) }, { let m = brass; m.isDoubleSided = true; return m }()))
        steam.position = mugAt + V(0, 68, 0); add(steam)
        for i in 0..<14 { let s = SCNMaterial(); s.lightingModel = .constant; s.blendMode = .add; s.writesToDepthBuffer = false; s.isDoubleSided = true
            s.diffuse.contents = drawn(256, 256) { c in for k in 0..<26 { let a = grit(i, k) * 6.28, r = 26 + 52 * grit(k, i), p = CGPoint(x: 128 + cos(a) * 42 * grit(k, 3 + i), y: 128 + sin(a) * 42 * grit(k + 9, i)); c.drawRadialGradient(CGGradient(colorsSpace: nil, colors: [hex(0xffffff, 0.05).cgColor, hex(0xffffff, 0).cgColor] as CFArray, locations: nil)!, startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: []) } }
            let n = node(SCNPlane(width: 60, height: 60), s); n.castsShadow = false; n.constraints = [SCNBillboardConstraint()]; steam.addChildNode(n) }
    }

    private func hand(_ t: String, _ size: CGFloat, _ p: CGPoint, _ turn: CGFloat = 0, _ c: CGContext, strike: Bool = false) {
        let s = NSAttributedString(string: t, attributes: [.font: NSFont(name: "BradleyHandITCTT-Bold", size: size)!, .foregroundColor: hex(0x2c3a63, 0.92)])
        c.saveGState(); c.translateBy(x: p.x, y: p.y); c.rotate(by: turn); s.draw(at: .zero)
        if strike { c.setStrokeColor(hex(0x2c3a63, 0.85).cgColor); c.setLineWidth(size * 0.05); c.setLineCap(.round); let w = s.size().width; c.move(to: CGPoint(x: -8, y: size * 0.45)); c.addCurve(to: CGPoint(x: w + 10, y: size * 0.52), control1: CGPoint(x: w * 0.3, y: size * 0.7), control2: CGPoint(x: w * 0.6, y: size * 0.3)); c.strokePath() }
        c.restoreGState()
    }
    private func paper() {
        // the notebook where the letter did not get any further either
        let fibre = bumps(512, 1.2) { u, v in noise(u * 120, v * 120) + noise(u * 30, v * 200) * 0.4 }
        func page(_ write: Bool) -> CGImage { drawn(1000, 1400) { c in
            c.setFillColor(hex(0xf6efe0).cgColor); c.fill(CGRect(x: 0, y: 0, width: 1000, height: 1400)); c.setFillColor(hex(0x9db3c4, 0.5).cgColor)
            for i in 0..<21 { c.fill(CGRect(x: 60, y: 120 + CGFloat(i) * 56, width: 880, height: 2.4)) }
            if write { hand("Dear Nana,", 92, CGPoint(x: 90, y: 1182), 0.01, c, strike: true); hand("Dear Nana,", 92, CGPoint(x: 96, y: 1068), -0.008, c) } } }
        let book = SCNNode(); book.position = V(-250, 0, 172); book.eulerAngles.y = 0.24; add(book)
        let cover = matter(UInt32(0x8f4a3c), rough: 0.7); let cv = slab(226, 156, 2, corner: 4, edge: 0.8, cover); cv.position = V(0, 1, 0); book.addChildNode(cv)
        for s in [-1, 1] as [CGFloat] {
            let m = matter(page(s > 0), rough: 0.9, bump: fibre, depth: 0.25, both: true), edge = matter(UInt32(0xe6dcc8), rough: 0.9, both: true)
            func lift(_ u: CGFloat) -> CGFloat { 2.2 + 7.5 * pow(sin(min(1, u * 1.02 + 0.03) * CGFloat.pi), 0.7) * (1 - u * 0.55) }
            book.addChildNode(node(sheet(40, 4) { u, v in let d = s > 0 ? u : 1 - u; return V(s * d * 108, lift(d), 75 - v * 150) }, m))
            book.addChildNode(node(sheet(40, 1) { u, v in let d = s > 0 ? u : 1 - u; return V(s * d * 108, 2 + (lift(d) - 2) * v, 75) }, edge)); book.addChildNode(node(sheet(1, 1) { u, v in V(s * 108, 2 + (lift(1) - 2) * v, 75 - u * 150) }, edge))
        }
        let pen = SCNNode(); pen.position = V(-188, 10.5, 176); pen.eulerAngles = V(0, 0.95, 0.02); add(pen)
        let ink = matter(UInt32(0x24304f), rough: 0.25), gold = matter(UInt32(0xd2a45c), rough: 0.25, metal: 0.95)
        for (r, l, x, m) in [(4.6, 78, -24, ink), (4.9, 3, 16, gold), (4.7, 44, 40, ink)] as [(CGFloat, CGFloat, CGFloat, SCNMaterial)] { pen.addChildNode(node(SCNCapsule(capRadius: r, height: l), m, V(x, 0, 0), V(0, 0, CGFloat.pi / 2))) }
        pen.addChildNode(node(SCNCone(topRadius: 0.4, bottomRadius: 3.4, height: 15), gold, V(-67, 0, 0), V(0, 0, CGFloat.pi / 2))); pen.addChildNode(block(36, 1.6, 2.6, 0.7, gold, V(38, 5.4, 0)))
        // the envelope waiting for it
        let front = drawn(1100, 760) { c in c.setFillColor(hex(0xe9dcc3).cgColor); c.fill(CGRect(x: 0, y: 0, width: 1100, height: 760)); hand("Nana", 150, CGPoint(x: 330, y: 270), 0.03, c)
            c.setFillColor(hex(0xfaf4e8).cgColor); c.fill(CGRect(x: 900, y: 540, width: 140, height: 170)); c.setFillColor(hex(0xc7473c).cgColor); c.fill(CGRect(x: 912, y: 552, width: 116, height: 146)); c.setStrokeColor(hex(0xfaf4e8).cgColor); c.setLineWidth(9); c.setLineCap(.round)
            for k in 0..<6 { let a = CGFloat(k) * CGFloat.pi / 3; c.move(to: CGPoint(x: 970, y: 625)); c.addLine(to: CGPoint(x: 970 + cos(a) * 42, y: 625 + sin(a) * 42)) }; c.strokePath() }
        let e = SCNNode(); e.position = V(196, 0.6, 232); e.eulerAngles.y = -0.16; add(e)
        let b = SCNBox(width: 132, height: 1.6, length: 91, chamferRadius: 0.6), plain = matter(UInt32(0xe2d5bb), rough: 0.9); b.materials = [plain, plain, plain, plain, matter(front, rough: 0.9, bump: fibre, depth: 0.25), plain]; let en = SCNNode(geometry: b); en.position.y = 0.4; e.addChildNode(en)
    }

    private func knit() {
        // a throw somebody took off their shoulders: thick yarn, falling over the corner of the desk
        let tex = bumps(512, 7) { u, v in
            let x = u * 8, y = v * 8, cx = x - floor(x) - 0.5; var top: CGFloat = 0
            for r in -1...1 { let t = y - floor(y) - CGFloat(r), dx = (abs(cx) - 0.09 - 0.26 * t) / 0.215, dy = (t - 0.47) / 0.74; top = max(top, sqrt(max(0, 1 - dx * dx - dy * dy)) * (0.93 + 0.07 * sin(dx * 15 + dy * 5))) }
            return top }
        let wool = matter(UInt32(0xb0433b), rough: 0.96, bump: tex, depth: 1, tile: CGSize(width: 1, height: 1), both: true)
        let deep = pixels(512, 512) { x, y in let u = CGFloat(x) / 512 * 8, v = CGFloat(y) / 512 * 8, cx = u - floor(u) - 0.5; var top: CGFloat = 0
            for r in -1...1 { let t = v - floor(v) - CGFloat(r), dx = (abs(cx) - 0.09 - 0.26 * t) / 0.215, dy = (t - 0.47) / 0.74; top = max(top, sqrt(max(0, 1 - dx * dx - dy * dy))) }
            let k = 0.34 + 0.66 * top; return (k, k, k) }
        wool.multiply.contents = deep
        let n = node(sheet(220, 160, tile: CGSize(width: 5, height: 3.6)) { u, v in
            let x = (u - 0.5) * 420, z = (v - 0.5) * 300, f = lumps(u * 3.2 + 1, v * 2.4), ridge = pow(max(0, sin(u * 9 + 2.2 * f + v * 2.5)), 2) * 26 + pow(max(0, sin(u * 5 - v * 6 + 3 * f)), 3) * 20
            let hem = smooth(0, 0.05, u) * smooth(0, 0.05, 1 - u) * smooth(0, 0.05, v) * smooth(0, 0.05, 1 - v)
            return V(x + 14 * sin(v * 5), 5 + (ridge + 14 * f) * (0.3 + 0.7 * hem), z + 12 * sin(u * 6)) }, wool)
        blanket.addChildNode(n); blanket.position = V(500, 0, 236); blanket.eulerAngles.y = -0.42; add(blanket)
    }
    private func fruit() {
        let peel = bumps(512, 3) { u, v in -pow(noise(u * 90, v * 60), 5) * 2 + lumps(u * 6, v * 5) * 0.4 }
        for (p, r, t) in [(V(300, 24, -78), 26, 0.2), (V(352, 22, -48), 24, 1.4)] as [(V, CGFloat, CGFloat)] {
            let s = SCNSphere(radius: r); s.segmentCount = 80; let n = node(s, matter(UInt32(0xe4812f), rough: 0.42, bump: peel, depth: 0.6, tile: CGSize(width: 2, height: 1)), p, V(0.25, t, 0.1)); n.scale = V(1.05, 0.9, 1.05); add(n)
            let stalk = node(SCNCylinder(radius: 1.7, height: 5), matter(UInt32(0x5c6b3a), rough: 0.8), V(0, r + 0.6, 0)); n.addChildNode(stalk) }
        let leaf = matter(UInt32(0x47693c), rough: 0.45, both: true)
        add(node(sheet(24, 10) { u, v in let w = 11 * sin(CGFloat.pi * pow(u, 0.8)) * (v - 0.5) * 2; return V(u * 46, 7 * sin(u * 3) - abs(w) * 0.25 + 4 * u, w) }, leaf, V(302, 47, -78), V(0, 0.7, 0.1)))
    }
}
