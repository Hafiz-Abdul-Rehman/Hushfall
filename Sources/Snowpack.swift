import AppKit
import SpriteKit

struct WinInfo {
    let id: UInt32
    var frame: CGRect   // scene coordinates (origin bottom-left of the main display)
}

/// Reads where the other apps' windows are. Window positions need no permission.
enum WindowTracker {
    static func visible(screenHeight H: CGFloat, ownPID: Int32) -> [WinInfo] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        var out: [WinInfo] = []
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? Int, Int32(pid) != ownPID,
                  let num = w[kCGWindowNumber as String] as? Int,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bd as CFDictionary) else { continue }
            if (w[kCGWindowAlpha as String] as? Double ?? 1) < 0.05 { continue }
            if r.width < 90 || r.height < 60 { continue }
            out.append(WinInfo(id: UInt32(num), frame: CGRect(x: r.minX, y: H - r.maxY, width: r.width, height: r.height)))
        }
        return out
    }
}

/// A drift of snow: a soft cushion on top of a window, or rolling drifts along the bottom of the screen.
/// Heights are kept smooth (snow slumps instead of stacking into spikes), and drawn as puffy, glossy snow.
final class Pile {
    let id: UInt32
    private(set) var width: CGFloat
    let step: CGFloat
    var h: [CGFloat]
    /// What is drawn and stood on: a soft, smoothed version of the raw snow, so it never looks jagged.
    private(set) var disp: [CGFloat]
    let maxH: CGFloat
    let isFloor: Bool
    let node = SKSpriteNode()
    private var shape: [CGFloat]      // smooth 0...1 profile: where drifts like to be taller
    var dirty = true
    var renderIn: CGFloat = 0
    /// How far the image sits below the surface, tucked behind the window edge.
    static let tuck: CGFloat = 4
    /// Keep window snow inside the straight part of the title bar (macOS windows have rounded corners).
    static let cornerInset: CGFloat = 12
    /// How far this pile stays clear of rounded corners.
    var inset: CGFloat = Pile.cornerInset
    /// Snow that drapes over a front edge (the Dock): a soft lip with little icicles.
    var lip = false

    init(id: UInt32, width: CGFloat, step: CGFloat, maxH: CGFloat, isFloor: Bool) {
        self.id = id
        self.width = width
        self.step = step
        self.maxH = maxH
        self.isFloor = isFloor
        let n = Int(width / step) + 2
        h = Array(repeating: 0, count: n)
        disp = h
        shape = Pile.makeShape(n, step: step, seed: UInt64(id) &+ 99, floor: isFloor)
        // the ground already has a soft blanket of snow when the app starts
        if isFloor { for i in h.indices { h[i] = cap(i) * 0.4 }; updateDisplay() }
        node.anchorPoint = .zero
        node.zPosition = isFloor ? 12 : 10
        node.isHidden = true
    }

    /// A few long, gentle waves: rolling hills, never spikes.
    private static func makeShape(_ n: Int, step: CGFloat, seed: UInt64, floor: Bool) -> [CGFloat] {
        var g = SeededRNG(seed)
        let waves: [(len: CGFloat, amp: CGFloat, ph: CGFloat)] = floor
            ? [(g.range(180, 240), 1, g.range(0, 6.3)), (g.range(90, 120), 0.6, g.range(0, 6.3)), (g.range(50, 64), 0.3, g.range(0, 6.3))]
            : [(g.range(220, 320), 1, g.range(0, 6.3)), (g.range(90, 130), 0.55, g.range(0, 6.3)), (g.range(46, 60), 0.22, g.range(0, 6.3))]
        let raw = (0..<n).map { i -> CGFloat in
            let x = CGFloat(i) * step
            return waves.reduce(0) { $0 + sin(x / $1.len * .pi * 2 + $1.ph) * $1.amp }
        }
        let lo = raw.min() ?? 0, hi = raw.max() ?? 1
        return raw.map { ($0 - lo) / max(0.0001, hi - lo) }
    }

    func height(at lx: CGFloat) -> CGFloat {
        let f = lx / step
        let i = Int(floor(f))
        guard i >= 0, i < disp.count - 1 else { return i == disp.count - 1 ? disp[i] : 0 }
        let t = f - CGFloat(i)
        return disp[i] * (1 - t) + disp[i + 1] * t
    }

    private static func boxBlur(_ a: [CGFloat], radius r: Int, passes: Int) -> [CGFloat] {
        var cur = a
        let n = a.count
        guard n > 2, r > 0 else { return a }
        for _ in 0..<passes {
            var out = cur
            var sum: CGFloat = 0
            var cnt: CGFloat = 0
            for j in 0...min(n - 1, r) { sum += cur[j]; cnt += 1 }
            for i in 0..<n {
                out[i] = sum / cnt
                let add = i + r + 1, drop = i - r
                if add < n { sum += cur[add]; cnt += 1 }
                if drop >= 0 { sum -= cur[drop]; cnt -= 1 }
            }
            cur = out
        }
        return cur
    }

    /// Rebuilds the soft surface: heavy smoothing for the ground, and for windows a blend
    /// toward a tidy rounded cushion so the cap always looks like a neat little pillow of snow.
    func updateDisplay() {
        if isFloor {
            disp = Pile.boxBlur(h, radius: 7, passes: 3)
            return
        }
        let smooth = Pile.boxBlur(h, radius: 4, passes: 3)
        let caps = h.indices.map { cap($0) }
        let capSum = caps.reduce(0, +)
        let k = capSum > 0 ? smooth.reduce(0, +) / capSum : 0
        var out = h.indices.map { i in caps[i] == 0 ? 0 : smooth[i] * 0.45 + caps[i] * k * 0.55 }
        out = Pile.boxBlur(out, radius: 2, passes: 2)
        for i in out.indices where caps[i] == 0 { out[i] = 0 }
        disp = out
    }

    private func cap(_ i: Int) -> CGFloat {
        if isFloor { return maxH * (0.74 + 0.26 * shape[i]) }
        // a cushion: rounded ends, slightly fuller in the middle
        // stay off the window's rounded corners, then swell into a soft rounded cushion
        let x = CGFloat(i) * step
        let edge = min(x, width - x) - inset
        guard edge > 0 else { return 0 }
        let e = max(0, min(1, edge / 30))
        let round = sqrt(1 - (1 - e) * (1 - e))
        return maxH * round * (0.58 + 0.42 * shape[i])
    }

    func grow(_ amount: CGFloat) {
        guard amount > 0 else { return }
        for i in h.indices {
            let c = cap(i)
            if h[i] < c { h[i] = min(c, h[i] + amount * (0.7 + 0.6 * shape[i])) }
        }
        relax()
        dirty = true
    }

    /// A soft gaussian dab of snow where a flake or clump landed.
    func add(at lx: CGFloat, _ a: CGFloat, spread: CGFloat = 9) {
        let c = lx / step
        let r = max(1, spread / step)
        let lo = max(0, Int(c - r * 2.5)), hi = min(h.count - 1, Int(c + r * 2.5))
        guard lo <= hi else { return }
        var wsum: CGFloat = 0
        for j in lo...hi { let d = (CGFloat(j) - c) / r; wsum += exp(-d * d) }
        guard wsum > 0 else { return }
        for j in lo...hi {
            let d = (CGFloat(j) - c) / r
            h[j] = min(cap(j) * 1.25 + 2, h[j] + a / max(1, wsum * 0.5) * exp(-d * d))
        }
        dirty = true
    }

    /// Scoops snow up from under a rolling snowball. Returns the area gathered (pt²).
    func take(at lx: CGFloat, radius: CGFloat, depth: CGFloat) -> CGFloat {
        let c = lx / step, r = max(1, radius / step)
        let lo = max(0, Int(c - r)), hi = min(h.count - 1, Int(c + r))
        guard lo <= hi else { return 0 }
        var got: CGFloat = 0
        for j in lo...hi {
            let d = (CGFloat(j) - c) / r
            let t = min(h[j], depth * max(0, 1 - d * d))
            h[j] -= t
            got += t * step
        }
        if got > 0 { dirty = true }
        return got
    }

    /// Snow slumps: slopes steeper than snow can hold slide sideways, and the surface gets a gentle blur.
    func relax(passes: Int = 2, blur: Bool = true) {
        let n = h.count
        guard n > 2 else { return }
        let maxSlope = (isFloor ? 0.5 : 0.8) * step
        for _ in 0..<passes {
            for i in 0..<(n - 1) {
                let d = h[i] - h[i + 1]
                if abs(d) > maxSlope {
                    let move = (abs(d) - maxSlope) * 0.5 * (d > 0 ? 1 : -1)
                    h[i] -= move; h[i + 1] += move
                }
            }
            guard blur else { continue }
            var prev = h[0]
            for i in 1..<(n - 1) {
                let cur = h[i]
                h[i] = cur * 0.6 + (prev + h[i + 1]) * 0.2
                prev = cur
            }
        }
        if !isFloor { for i in h.indices { h[i] = min(h[i], cap(i) * 1.25 + 1) } ; for i in h.indices where cap(i) == 0 { h[i] = 0 } }
        dirty = true
    }

    func scale(_ k: CGFloat) {
        for i in h.indices { h[i] *= k }
        dirty = true
    }

    func resize(_ w: CGFloat) {
        let old = h, oldStep = step
        width = w
        let n = Int(w / step) + 2
        h = (0..<n).map { i in
            let src = CGFloat(i) * step / oldStep
            let j = min(old.count - 1, max(0, Int(src)))
            return old[j]
        }
        shape = Pile.makeShape(n, step: step, seed: UInt64(id) &+ 99, floor: isFloor)
        for i in h.indices { h[i] = min(h[i], cap(i)) }
        updateDisplay()
        dirty = true
    }

    var total: CGFloat { h.reduce(0, +) * step }

    // MARK: - Drawing

    private static func surfacePath(_ pts: [CGPoint]) -> CGMutablePath {
        let p = CGMutablePath()
        p.move(to: pts[0])
        appendSurface(p, pts)
        return p
    }

    /// Continues a path along the snow surface (no new subpath, so fills close properly).
    private static func appendSurface(_ p: CGMutablePath, _ pts: [CGPoint]) {
        for i in 1..<pts.count {
            let mid = CGPoint(x: (pts[i - 1].x + pts[i].x) / 2, y: (pts[i - 1].y + pts[i].y) / 2)
            p.addQuadCurve(to: mid, control: pts[i - 1])
        }
        p.addLine(to: pts[pts.count - 1])
    }

    private static func bodyPath(_ surface: CGPath, _ pts: [CGPoint], width w: CGFloat, floor: Bool) -> CGMutablePath {
        let b = CGMutablePath()
        if floor {
            b.move(to: CGPoint(x: 0, y: -2))
            b.addLine(to: pts[0])
            appendSurface(b, pts)
            b.addLine(to: CGPoint(x: w, y: -2))
        } else {
            // the underside hugs the window top and pinches to nothing where the snow ends
            b.move(to: pts[0])
            appendSurface(b, pts)
            for p in pts.reversed() {
                let depth = min(Pile.tuck + 1, max(0, p.y - Pile.tuck) * 1.4)
                b.addLine(to: CGPoint(x: p.x, y: Pile.tuck - depth))
            }
        }
        b.closeSubpath()
        return b
    }

    func render() {
        dirty = false
        updateDisplay()
        let top = disp.max() ?? 0
        guard top > 0.6 else { node.isHidden = true; return }
        node.isHidden = false
        let pad: CGFloat = 6
        let below: CGFloat = lip ? 10 : 0
        let H = ceil(top) + Pile.tuck + pad + below
        let size = CGSize(width: width, height: H)
        let hs = disp, st = step, w = width, seed = UInt64(id), floor = isFloor, lip = lip
        let img = Paint.image(size, scale: 2) { ctx in
            ctx.translateBy(x: 0, y: below)
            let base = Pile.tuck
            var pts = hs.indices.map { CGPoint(x: min(w, CGFloat($0) * st), y: base + hs[$0]) }
            if !floor {
                guard let a = hs.firstIndex(where: { $0 > 0.3 }), let b = hs.lastIndex(where: { $0 > 0.3 }), b > a + 1 else { return }
                pts = Array(pts[max(0, a - 1)...min(pts.count - 1, b + 1)])
            }

            // back layer on the floor: a second row of bluish drifts peeking out behind, for depth
            if floor {
                let ph = CGFloat(seed % 97)
                let back = hs.indices.map { i -> CGPoint in
                    let x = CGFloat(i) * st
                    let bump = 0.86 + 0.2 * sin(x / 47 + ph) * sin(x / 131 + ph * 0.3)
                    return CGPoint(x: min(w, x), y: base + hs[i] * bump + min(3, hs[i] * 0.15))
                }
                let bs = Pile.surfacePath(back)
                ctx.saveGState()
                ctx.addPath(Pile.bodyPath(bs, back, width: w, floor: true))
                ctx.setFillColor(Paint.c(0xd9e4f7))
                ctx.fillPath()
                ctx.restoreGState()
                ctx.addPath(bs)
                ctx.setStrokeColor(Paint.c(0xffffff, 0.8))
                ctx.setLineWidth(1.4)
                ctx.strokePath()
            }

            let surface = Pile.surfacePath(pts)
            let body = Pile.bodyPath(surface, pts, width: w, floor: floor)

            if lip, let a = hs.firstIndex(where: { $0 > 0.3 }), let b = hs.lastIndex(where: { $0 > 0.3 }), b > a + 2 {
                // the lip: snow rolls over the edge in soft scallops, with a few glassy icicles
                let x0 = CGFloat(a) * st, x1 = CGFloat(b) * st
                let lipPath = CGMutablePath()
                lipPath.move(to: CGPoint(x: x0, y: base + 1))
                var x = x0
                while x < x1 {
                    let fade = min(1, min(x - x0, x1 - x) / 24)
                    let d = (2.2 + 1.6 * abs(sin(x / 7.5 + CGFloat(seed % 5)))) * fade
                    lipPath.addLine(to: CGPoint(x: x, y: base - d))
                    x += 1.5
                }
                lipPath.addLine(to: CGPoint(x: x1, y: base + 1))
                lipPath.closeSubpath()
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: -0.6), blur: 2.5, color: Paint.c(0x4d6aa8, 0.3))
                ctx.addPath(lipPath)
                ctx.setFillColor(Paint.c(0xf2f6ff))
                ctx.fillPath()
                ctx.restoreGState()
                var g = SeededRNG(seed &+ 3)
                var ix = x0 + 30
                while ix < x1 - 30 {
                    let len = g.range(3, 8), half = g.range(1.1, 1.9)
                    let top = base - 2.5
                    let p = CGMutablePath()
                    p.move(to: CGPoint(x: ix - half, y: top))
                    p.addQuadCurve(to: CGPoint(x: ix, y: top - len), control: CGPoint(x: ix - half * 0.3, y: top - len * 0.55))
                    p.addQuadCurve(to: CGPoint(x: ix + half, y: top), control: CGPoint(x: ix + half * 0.3, y: top - len * 0.55))
                    p.closeSubpath()
                    ctx.addPath(p)
                    ctx.setFillColor(Paint.c(0xdff1ff, 0.85))
                    ctx.fillPath()
                    ctx.move(to: CGPoint(x: ix - half * 0.3, y: top - 0.5)); ctx.addLine(to: CGPoint(x: ix - half * 0.1, y: top - len * 0.6))
                    ctx.setStrokeColor(Paint.c(0xffffff, 0.9)); ctx.setLineWidth(0.5); ctx.strokePath()
                    ix += g.range(26, 60)
                }
            }

            // a soft cool shadow around the drift so it reads on bright wallpapers
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -0.5), blur: 3.5, color: Paint.c(0x4d6aa8, 0.32))
            ctx.addPath(body)
            ctx.setFillColor(Paint.c(0xf4f8ff))
            ctx.fillPath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(body)
            ctx.clip()
            // body: bright on top, cooling to a soft periwinkle underneath
            ctx.drawLinearGradient(Paint.gradient([Paint.c(0xffffff), Paint.c(0xf3f7ff), Paint.c(0xd3dff5)], [0, 0.5, 1]),
                                   start: CGPoint(x: 0, y: base + top), end: CGPoint(x: 0, y: 0), options: [.drawsAfterEndLocation])
            // under-crest shade gives every bump a rounded, pillowy volume
            ctx.saveGState()
            ctx.translateBy(x: 0, y: -min(5, top * 0.28))
            ctx.addPath(surface)
            ctx.setStrokeColor(Paint.c(0xb7c9ea, 0.45))
            ctx.setLineWidth(min(6, max(2, top * 0.3)))
            ctx.setLineCap(.round)
            ctx.strokePath()
            ctx.restoreGState()
            // glossy rim right under the crest
            ctx.saveGState()
            ctx.translateBy(x: 0, y: -1.1)
            ctx.addPath(surface)
            ctx.setStrokeColor(Paint.c(0xffffff, 1))
            ctx.setLineWidth(2.2)
            ctx.setLineCap(.round)
            ctx.strokePath()
            ctx.restoreGState()
            ctx.restoreGState()

            // a whisper of an outline
            ctx.addPath(surface)
            ctx.setStrokeColor(Paint.c(0x9db2d8, 0.35))
            ctx.setLineWidth(0.6)
            ctx.strokePath()

            // sparkles: a few tiny twinkling stars and glints
            var g = SeededRNG(seed &+ 7)
            for i in hs.indices where hs[i] > 3 {
                let r = g.unit()
                guard r < (floor ? 0.06 : 0.1) else { continue }
                let x = CGFloat(i) * st + g.range(-1, 1)
                let y = base + hs[i] - g.range(1.2, min(7, hs[i] * 0.6))
                if g.unit() < 0.3 {
                    let s = g.range(1.6, 2.6)
                    let star = CGMutablePath()
                    star.move(to: CGPoint(x: x, y: y + s))
                    star.addQuadCurve(to: CGPoint(x: x + s, y: y), control: CGPoint(x: x, y: y))
                    star.addQuadCurve(to: CGPoint(x: x, y: y - s), control: CGPoint(x: x, y: y))
                    star.addQuadCurve(to: CGPoint(x: x - s, y: y), control: CGPoint(x: x, y: y))
                    star.addQuadCurve(to: CGPoint(x: x, y: y + s), control: CGPoint(x: x, y: y))
                    ctx.addPath(star)
                    ctx.setFillColor(Paint.c(0xffffff))
                    ctx.fillPath()
                    Paint.soft(ctx, CGRect(x: x - s, y: y - s, width: s * 2, height: s * 2), Paint.c(0xb4dcff, 0.6), hard: 0.1)
                } else {
                    let s = g.range(0.5, 1.0)
                    let col = g.unit() < 0.5 ? Paint.c(0xffffff, 1) : Paint.c(0xa8d4ff, 0.9)
                    Paint.soft(ctx, CGRect(x: x - s, y: y - s, width: s * 2, height: s * 2), col, hard: 0.4)
                }
            }
        }
        node.texture = Paint.texture(img)
        node.size = size
        node.anchorPoint = CGPoint(x: 0, y: below / max(1, H))
    }
}
