import AppKit
import SpriteKit

/// Small deterministic random generator, so hand-made details (fur, sparkles, crystals) look the same every launch.
struct SeededRNG {
    private var s: UInt64
    init(_ seed: UInt64) { s = (seed &+ 1) &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
    mutating func unit() -> CGFloat { CGFloat(next() % 1_000_000) / 1_000_000 }
    mutating func range(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * unit() }
}

/// The painting toolkit every asset is made with: soft volumetric shading, rim light, gloss, knit.
enum Paint {
    /// Pixel density textures are painted at. Raised when rendering the app icon.
    static var scale: CGFloat = 3
    static let space: CGColorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()

    static func image(_ size: CGSize, scale s: CGFloat? = nil, _ draw: (CGContext) -> Void) -> CGImage {
        let k = s ?? scale
        let w = max(1, Int((size.width * k).rounded(.up)))
        let h = max(1, Int((size.height * k).rounded(.up)))
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: k, y: k)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high
        draw(ctx)
        return ctx.makeImage()!
    }

    static func texture(_ img: CGImage) -> SKTexture {
        let t = SKTexture(cgImage: img)
        t.filteringMode = .linear
        return t
    }

    static func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
                green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: a)
    }

    static func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
        CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
    }

    static func ellipse(_ r: CGRect) -> CGPath { CGPath(ellipseIn: r, transform: nil) }

    static func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
        CGPath(roundedRect: r, cornerWidth: min(radius, r.width / 2), cornerHeight: min(radius, r.height / 2), transform: nil)
    }

    /// How a volume is lit: key light from the upper left, cool rim light from behind on the lower right.
    struct Shade {
        var light: CGColor
        var mid: CGColor
        var dark: CGColor
        var rim: CGColor? = nil
        var key = CGPoint(x: 0.34, y: 0.76)
        var occlusion: CGFloat = 0.12
    }

    /// Fills `path` as a soft, lit 3D volume.
    static func fill(_ ctx: CGContext, _ path: CGPath, _ s: Shade, rimPath: CGPath? = nil) {
        let r = path.boundingBox
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let ctr = CGPoint(x: r.minX + r.width * s.key.x, y: r.minY + r.height * s.key.y)
        let radius = hypot(r.width, r.height) * 0.8
        ctx.drawRadialGradient(gradient([s.light, s.mid, s.dark], [0, 0.48, 1]),
                               startCenter: ctr, startRadius: 0, endCenter: ctr, endRadius: radius,
                               options: [.drawsAfterEndLocation])
        if s.occlusion > 0 {
            ctx.drawLinearGradient(gradient([c(0x101a3a, 0), c(0x101a3a, s.occlusion)], [0, 1]),
                                   start: CGPoint(x: r.midX, y: r.minY + r.height * 0.45),
                                   end: CGPoint(x: r.midX, y: r.minY), options: [.drawsAfterEndLocation])
        }
        if let rim = s.rim {
            let base = rimPath ?? path
            let big = r.insetBy(dx: -8, dy: -8)
            for i in 1...8 {
                let k = CGFloat(i) * 0.017
                var t = CGAffineTransform(translationX: -r.width * k, y: r.height * k * 0.8)
                guard let shifted = base.copy(using: &t) else { continue }
                ctx.saveGState()
                ctx.addRect(big)
                ctx.addPath(shifted)
                ctx.clip(using: .evenOdd)
                ctx.setFillColor(rim.copy(alpha: rim.alpha * 0.12)!)
                ctx.fill(big)
                ctx.restoreGState()
            }
        }
        ctx.restoreGState()
    }

    /// A soft elliptical glow: highlights, blush, shadows.
    static func soft(_ ctx: CGContext, _ r: CGRect, _ color: CGColor, hard: CGFloat = 0) {
        guard r.width > 0, r.height > 0 else { return }
        ctx.saveGState()
        ctx.translateBy(x: r.midX, y: r.midY)
        ctx.scaleBy(x: 1, y: r.height / r.width)
        let g = gradient([color, color, color.copy(alpha: 0)!], [0, max(0.001, hard), 1])
        ctx.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: r.width / 2, options: [])
        ctx.restoreGState()
    }

    /// A blob whose outline is made of little bumps: fur, pom-poms, snow clumps.
    static func fuzzy(_ r: CGRect, bumps: Int, depth: CGFloat, seed: UInt64) -> CGPath {
        let p = CGMutablePath()
        p.addEllipse(in: r.insetBy(dx: depth, dy: depth))
        var g = SeededRNG(seed)
        for i in 0..<bumps {
            let a = CGFloat(i) / CGFloat(bumps) * .pi * 2 + g.range(-0.08, 0.08)
            let rad = depth * g.range(0.95, 1.45)
            let cx = r.midX + cos(a) * (r.width / 2 - depth)
            let cy = r.midY + sin(a) * (r.height / 2 - depth)
            p.addEllipse(in: CGRect(x: cx - rad, y: cy - rad, width: rad * 2, height: rad * 2))
        }
        return p
    }

    /// Knitted stitches (rows of little Vs) inside the current clip.
    static func knit(_ ctx: CGContext, in r: CGRect, color: CGColor, stitch: CGFloat = 2.2) {
        ctx.saveGState()
        ctx.setStrokeColor(color)
        ctx.setLineWidth(stitch * 0.24)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        var y = r.minY + stitch * 0.3
        var row = 0
        while y < r.maxY {
            var x = r.minX - (row % 2 == 0 ? 0 : stitch * 0.5)
            while x < r.maxX + stitch {
                ctx.move(to: CGPoint(x: x, y: y + stitch * 0.42))
                ctx.addLine(to: CGPoint(x: x + stitch * 0.5, y: y))
                ctx.addLine(to: CGPoint(x: x + stitch, y: y + stitch * 0.42))
                x += stitch
            }
            y += stitch * 0.78
            row += 1
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// Fine speckle that gives snow and fur a tactile surface.
    static func grain(_ ctx: CGContext, in path: CGPath, color: CGColor, count: Int, seed: UInt64) {
        let r = path.boundingBox
        var g = SeededRNG(seed)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        for _ in 0..<count {
            let x = g.range(r.minX, r.maxX), y = g.range(r.minY, r.maxY)
            let s = g.range(0.25, 0.55)
            soft(ctx, CGRect(x: x - s, y: y - s, width: s * 2, height: s * 2), color, hard: 0.4)
        }
        ctx.restoreGState()
    }

    /// Short curved fur strokes.
    static func fur(_ ctx: CGContext, in path: CGPath, color: CGColor, count: Int, seed: UInt64) {
        let r = path.boundingBox
        var g = SeededRNG(seed)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.setStrokeColor(color)
        ctx.setLineWidth(0.32)
        ctx.setLineCap(.round)
        for _ in 0..<count {
            let x = g.range(r.minX, r.maxX), y = g.range(r.minY, r.maxY)
            let a = g.range(-0.6, 0.6) + (x < r.midX ? 0.4 : -0.4)
            let l = g.range(0.8, 1.6)
            ctx.move(to: CGPoint(x: x, y: y))
            ctx.addQuadCurve(to: CGPoint(x: x + sin(a) * l, y: y - cos(a) * l),
                             control: CGPoint(x: x + sin(a) * l * 0.2 + 0.3, y: y - l * 0.5))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }
}
