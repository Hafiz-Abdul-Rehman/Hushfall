import AppKit
import SceneKit

/// Materials and surface detail for the plush, clay-toy look: matte velvet with a soft rim glow,
/// fine fur, chunky knit, glossy candy eyes. Every texture is generated in code.
enum Toy {
    // MARK: - Generated maps

    private static func normalMap(_ n: Int, strength: Float, _ height: ([Float], Int) -> [Float]) -> NSImage {
        let h = height(Array(repeating: 0, count: n * n), n)
        var px = [UInt8](repeating: 255, count: n * n * 4)
        for y in 0..<n {
            for x in 0..<n {
                let l = h[y * n + (x - 1 + n) % n], r = h[y * n + (x + 1) % n]
                let d = h[((y - 1 + n) % n) * n + x], u = h[((y + 1) % n) * n + x]
                var nx = (l - r) * strength, ny = (d - u) * strength, nz: Float = 1
                let len = sqrt(nx * nx + ny * ny + nz * nz)
                nx /= len; ny /= len; nz /= len
                let i = (y * n + x) * 4
                px[i] = UInt8(max(0, min(255, (nx * 0.5 + 0.5) * 255)))
                px[i + 1] = UInt8(max(0, min(255, (ny * 0.5 + 0.5) * 255)))
                px[i + 2] = UInt8(max(0, min(255, (nz * 0.5 + 0.5) * 255)))
            }
        }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: n * 4, bitsPerPixel: 32)!
        _ = px.withUnsafeBytes { memcpy(rep.bitmapData!, $0.baseAddress!, n * n * 4) }
        let img = NSImage(size: NSSize(width: n, height: n))
        img.addRepresentation(rep)
        return img
    }

    /// Short soft hairs going every which way: plush fur.
    static let fur: NSImage = normalMap(256, strength: 1.6) { h, n in
        var h = h
        var g = SeededRNG(7)
        for _ in 0..<2600 {
            var x = g.range(0, CGFloat(n)), y = g.range(0, CGFloat(n))
            let a = g.range(0, 6.283), len = Int(g.range(4, 11))
            let amp = Float(g.range(0.35, 1))
            for s in 0..<len {
                let t = Float(s) / Float(len)
                let xi = (Int(x) % n + n) % n, yi = (Int(y) % n + n) % n
                h[yi * n + xi] += amp * (1 - t)
                h[yi * n + (xi + 1) % n] += amp * (1 - t) * 0.4
                x += cos(a); y += sin(a)
            }
        }
        // soften
        for _ in 0..<1 {
            var o = h
            for y in 0..<n { for x in 0..<n {
                o[y * n + x] = (h[y * n + x] * 4 + h[y * n + (x + 1) % n] + h[y * n + (x - 1 + n) % n] + h[((y + 1) % n) * n + x] + h[((y - 1 + n) % n) * n + x]) / 8
            } }
            h = o
        }
        return h
    }

    // Each tile contains eight courses of interlocking yarn. The colour map keeps the
    // weave legible in diffuse light and the normal map catches highlights during motion.
    private static let stitches: [Float] = {
        var values = [Float](repeating: 0, count: 256 * 256)
        for y in 0..<256 {
            for x in 0..<256 {
                let u = Float(x % 32) / 32 - 0.5
                let v = Float(y % 32) / 32
                var surface: Float = 0
                for row in -1...1 {
                    let t = v - Float(row)
                    let dx = (abs(u) - 0.09 - 0.26 * t) / 0.213
                    let dy = (t - 0.47) / 0.74
                    let fiber = 0.035 * sin(dx * 17 + dy * 4)
                    let yarn = sqrt(max(0, 1 - dx * dx - dy * dy))
                    surface = max(surface, yarn * (0.86 + fiber + t * 0.12))
                }
                values[y * 256 + x] = surface
            }
        }
        return values
    }()

    private static let knit = normalMap(256, strength: 1.25) { _, _ in stitches }
    private static let yarn: NSImage = {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 256, bitsPerSample: 8,
                                   samplesPerPixel: 1, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceWhite,
                                   bytesPerRow: 256, bitsPerPixel: 8)!
        let data = rep.bitmapData!
        for (i, h) in stitches.enumerated() { data[i] = UInt8(min(255, 173 + h * 87)) }
        let image = NSImage(size: CGSize(width: 256, height: 256))
        image.addRepresentation(rep)
        return image
    }()

    static func wool(_ color: UInt32, columns: CGFloat, rows: CGFloat) -> SCNMaterial {
        mat(color, .knit, tile: CGSize(width: columns / 8, height: rows / 8), rim: 0.13, rimTint: 0xfff0d8)
    }

    /// Soft studio sky for image-based lighting: bright overhead, cool sides, warm bounce from below.
    static let environment: NSImage = {
        let w = 256, hgt = 128
        let img = Paint.image(CGSize(width: w, height: hgt), scale: 1) { ctx in
            ctx.drawLinearGradient(Paint.gradient([Paint.c(0xfff8f2), Paint.c(0xffffff), Paint.c(0xdfe7f7), Paint.c(0xb9c4dd), Paint.c(0xd9cfd6)],
                                                  [0, 0.25, 0.5, 0.7, 1]),
                                   start: CGPoint(x: 0, y: CGFloat(hgt)), end: .zero, options: [])
        }
        return NSImage(cgImage: img, size: NSSize(width: w, height: hgt))
    }()

    // MARK: - Materials

    static func color(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }

    /// The velvet rim: edges catch a soft halo of light, like felt or plush under a studio light.
    private static func rimShader(_ k: CGFloat, _ tint: UInt32) -> String {
        let c = color(tint)
        return """
        #pragma body
        float rimF = pow(1.0 - saturate(dot(_surface.normal, _surface.view)), 2.3);
        _output.color.rgb += rimF * \(k) * float3(\(c.redComponent), \(c.greenComponent), \(c.blueComponent));
        """
    }

    enum Surface { case plush, fluffy, knit, smooth, glossy }

    static func mat(_ hex: UInt32, _ s: Surface, tile: CGSize = CGSize(width: 4, height: 4), rim: CGFloat = 0.28, rimTint: UInt32 = 0xdfe9ff) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color(hex)
        m.metalness.contents = 0.0
        switch s {
        case .plush:
            m.roughness.contents = 0.88
            m.normal.contents = fur
            m.normal.intensity = 0.45
        case .fluffy:
            m.roughness.contents = 0.95
            m.normal.contents = fur
            m.normal.intensity = 0.9
        case .knit:
            m.roughness.contents = 0.95
            m.normal.contents = knit
            m.normal.intensity = 0.74
            m.multiply.contents = yarn
            m.multiply.wrapS = .repeat
            m.multiply.wrapT = .repeat
            m.multiply.contentsTransform = SCNMatrix4MakeScale(tile.width, tile.height, 1)
            m.multiply.mipFilter = .linear
        case .smooth:
            m.roughness.contents = 0.55
        case .glossy:
            m.roughness.contents = 0.12
        }
        if s != .smooth && s != .glossy {
            m.normal.wrapS = .repeat; m.normal.wrapT = .repeat
            m.normal.contentsTransform = SCNMatrix4MakeScale(tile.width, tile.height, 1)
            m.normal.mipFilter = .linear
        }
        if rim > 0 { m.shaderModifiers = [.fragment: rimShader(rim, rimTint)] }
        return m
    }

    static func flat(_ hex: UInt32, alpha: CGFloat = 1, glow: CGFloat = 0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color(hex)
        m.roughness.contents = 0.7
        m.metalness.contents = 0.0
        if glow > 0 { m.emission.contents = color(hex); m.emission.intensity = glow }
        if alpha < 1 { m.transparency = alpha; m.blendMode = .alpha; m.writesToDepthBuffer = false }
        return m
    }

    // MARK: - Shapes

    /// A surface of revolution from a (radius, height) profile, bottom to top.
    static func lathe(_ prof: [CGPoint], segments: Int = 56) -> SCNGeometry {
        var verts: [SCNVector3] = [], norms: [SCNVector3] = [], uvs: [CGPoint] = []
        let n = prof.count
        for i in 0..<n {
            let a = prof[max(0, i - 1)], b = prof[min(n - 1, i + 1)]
            var tr = b.x - a.x, ty = b.y - a.y
            let tl = max(0.0001, hypot(tr, ty)); tr /= tl; ty /= tl
            let nr = ty, ny = -tr
            for j in 0...segments {
                let ang = CGFloat(j) / CGFloat(segments) * .pi * 2
                verts.append(SCNVector3(prof[i].x * sin(ang), prof[i].y, prof[i].x * cos(ang)))
                norms.append(SCNVector3(nr * sin(ang), ny, nr * cos(ang)))
                uvs.append(CGPoint(x: CGFloat(j) / CGFloat(segments), y: CGFloat(i) / CGFloat(n - 1)))
            }
        }
        var idx: [UInt32] = []
        let row = UInt32(segments + 1)
        for i in 0..<(n - 1) {
            for j in 0..<segments {
                let a = UInt32(i) * row + UInt32(j), b = a + row
                idx += [a, a + 1, b, a + 1, b + 1, b]
            }
        }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: verts), SCNGeometrySource(normals: norms), SCNGeometrySource(textureCoordinates: uvs)],
                            elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        return g
    }

    /// Rounded seams and flared cuffs use a smooth profile with evenly spaced texture coordinates.
    static func turned(_ knots: [(CGFloat, CGFloat)], material: SCNMaterial, segments: Int = 48) -> SCNNode {
        let points = knots.map { CGPoint(x: $0.0, y: $0.1) }
        var profile: [CGPoint] = []
        for i in 0..<(points.count - 1) {
            let a = points[max(0, i - 1)], b = points[i]
            let c = points[i + 1], d = points[min(points.count - 1, i + 2)]
            for step in 0..<3 {
                let t = CGFloat(step) / 3
                let blend = t * t * (3 - 2 * t)
                let tangent1 = t * (1 - t) * (1 - t) / 2
                let tangent2 = t * t * (t - 1) / 2
                let x = b.x + (c.x - b.x) * blend + (c.x - a.x) * tangent1 + (d.x - b.x) * tangent2
                let y = b.y + (c.y - b.y) * blend + (c.y - a.y) * tangent1 + (d.y - b.y) * tangent2
                profile.append(CGPoint(x: max(x, 0), y: y))
            }
        }
        profile.append(points[points.count - 1])
        return node(lathe(profile, segments: segments), material)
    }

    /// An egg: rounder and fuller below, softer on top.
    static func egg(bottom: CGFloat, top: CGFloat, radius r: CGFloat, center c: CGFloat, steps: Int = 40) -> SCNGeometry {
        let pts = (0...steps).map { i -> CGPoint in
            let th = -CGFloat.pi / 2 + CGFloat(i) / CGFloat(steps) * .pi
            let reach = th < 0 ? (c - bottom) : (top - c)
            return CGPoint(x: max(0, r * cos(th)), y: c + reach * sin(th))
        }
        return lathe(pts)
    }

    static func node(_ g: SCNGeometry, _ m: SCNMaterial, at p: SCNVector3 = SCNVector3Zero, scale s: SCNVector3 = SCNVector3(1, 1, 1)) -> SCNNode {
        g.materials = [m]
        let n = SCNNode(geometry: g)
        n.position = p
        n.scale = s
        return n
    }

    static func sphere(_ r: CGFloat, _ m: SCNMaterial, at p: SCNVector3 = SCNVector3Zero, scale s: SCNVector3 = SCNVector3(1, 1, 1), seg: Int = 32) -> SCNNode {
        let g = SCNSphere(radius: r)
        g.segmentCount = seg
        return node(g, m, at: p, scale: s)
    }

    /// A flat little shape (smile, closed eye) extruded just enough to catch light.
    static func shape(_ path: CGPath, _ m: SCNMaterial, depth: CGFloat = 0.5) -> SCNNode {
        let bez = NSBezierPath(cgPath: path)
        bez.flatness = 0.04
        let s = SCNShape(path: bez, extrusionDepth: depth)
        s.chamferRadius = depth * 0.45
        s.materials = [m]
        return SCNNode(geometry: s)
    }

    static func stroke(_ build: (CGMutablePath) -> Void, width: CGFloat) -> CGPath {
        let p = CGMutablePath()
        build(p)
        return p.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 4)
    }
}
