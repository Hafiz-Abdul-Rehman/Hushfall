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

/// A drift of snow: on top of a window, or along the bottom of the screen.
final class Pile {
    let id: UInt32
    private(set) var width: CGFloat
    let step: CGFloat
    var h: [CGFloat]
    let maxH: CGFloat
    let isFloor: Bool
    let node = SKSpriteNode()
    private var noise: [CGFloat]
    var dirty = true
    var renderIn: CGFloat = 0
    /// How far the image sits below the surface, tucked behind the window edge.
    static let tuck: CGFloat = 3

    init(id: UInt32, width: CGFloat, step: CGFloat, maxH: CGFloat, isFloor: Bool) {
        self.id = id
        self.width = width
        self.step = step
        self.maxH = maxH
        self.isFloor = isFloor
        let n = Int(width / step) + 2
        h = Array(repeating: 0, count: n)
        noise = Pile.makeNoise(n, seed: UInt64(id) &+ 99)
        node.anchorPoint = .zero
        node.zPosition = isFloor ? 12 : 10
        node.isHidden = true
    }

    private static func makeNoise(_ n: Int, seed: UInt64) -> [CGFloat] {
        var g = SeededRNG(seed)
        var raw = (0..<n).map { _ in g.unit() }
        for _ in 0..<4 {
            raw = raw.indices.map { i in (raw[max(0, i - 1)] + raw[i] * 2 + raw[min(n - 1, i + 1)]) / 4 }
        }
        let lo = raw.min() ?? 0, hi = raw.max() ?? 1
        return raw.map { ($0 - lo) / max(0.0001, hi - lo) }
    }

    func height(at lx: CGFloat) -> CGFloat {
        let f = lx / step
        let i = Int(floor(f))
        guard i >= 0, i < h.count - 1 else { return 0 }
        let t = f - CGFloat(i)
        return h[i] * (1 - t) + h[i + 1] * t
    }

    private func cap(_ i: Int) -> CGFloat {
        let x = CGFloat(i) * step
        if isFloor { return maxH * (0.45 + 0.55 * noise[i]) }
        let edge = min(x, width - x)
        let taper = sqrt(max(0, min(1, edge / 26)))
        return maxH * taper * (0.62 + 0.38 * noise[i])
    }

    func grow(_ amount: CGFloat) {
        guard amount > 0 else { return }
        for i in h.indices {
            let c = cap(i)
            if h[i] < c { h[i] = min(c, h[i] + amount * (0.5 + noise[i])) }
        }
        dirty = true
    }

    func add(at lx: CGFloat, _ a: CGFloat) {
        let i = Int((lx / step).rounded())
        for (j, w) in [(i - 1, 0.25), (i, 0.5), (i + 1, 0.25)] as [(Int, CGFloat)] where j >= 0 && j < h.count {
            h[j] = min(cap(j) * 1.15, h[j] + a * w)
        }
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
        noise = Pile.makeNoise(n, seed: UInt64(id) &+ 99)
        for i in h.indices { h[i] = min(h[i], cap(i)) }
        dirty = true
    }

    var total: CGFloat { h.reduce(0, +) * step }

    func render() {
        dirty = false
        let top = h.max() ?? 0
        guard top > 0.4 else { node.isHidden = true; return }
        node.isHidden = false
        let H = ceil(top) + Pile.tuck + 3
        let size = CGSize(width: width, height: H)
        let hs = h, st = step, w = width, seed = UInt64(id)
        let img = Paint.image(size, scale: 2) { ctx in
            let base = Pile.tuck
            var pts: [CGPoint] = []
            for i in hs.indices { pts.append(CGPoint(x: min(w, CGFloat(i) * st), y: base + hs[i])) }
            let surface = CGMutablePath()
            surface.move(to: pts[0])
            for i in 1..<pts.count {
                let mid = CGPoint(x: (pts[i - 1].x + pts[i].x) / 2, y: (pts[i - 1].y + pts[i].y) / 2)
                surface.addQuadCurve(to: mid, control: pts[i - 1])
            }
            surface.addLine(to: pts[pts.count - 1])
            let body = CGMutablePath()
            body.move(to: CGPoint(x: 0, y: 0))
            body.addLine(to: pts[0])
            body.addPath(surface)
            body.addLine(to: CGPoint(x: w, y: 0))
            body.closeSubpath()

            ctx.saveGState()
            ctx.addPath(body)
            ctx.clip()
            ctx.drawLinearGradient(Paint.gradient([Paint.c(0xffffff), Paint.c(0xedf3fc), Paint.c(0xc6d5ee)], [0, 0.45, 1]),
                                   start: CGPoint(x: 0, y: base + top), end: CGPoint(x: 0, y: 0), options: [.drawsAfterEndLocation])
            // soft blue shade a little under the crest, for volume
            ctx.saveGState()
            ctx.translateBy(x: 0, y: -2.2)
            ctx.addPath(surface)
            ctx.setStrokeColor(Paint.c(0xa9bfe2, 0.35))
            ctx.setLineWidth(2.4)
            ctx.strokePath()
            ctx.restoreGState()
            ctx.restoreGState()
            // crisp outline so the drift reads on bright wallpapers, then a bright crest
            ctx.addPath(surface)
            ctx.setStrokeColor(Paint.c(0x7f97c0, 0.4))
            ctx.setLineWidth(0.7)
            ctx.strokePath()
            ctx.saveGState()
            ctx.translateBy(x: 0, y: -0.6)
            ctx.addPath(surface)
            ctx.setStrokeColor(Paint.c(0xffffff, 0.95))
            ctx.setLineWidth(1.1)
            ctx.strokePath()
            ctx.restoreGState()
            // glitter
            var g = SeededRNG(seed &+ 7)
            for i in stride(from: 0, to: hs.count, by: 1) where hs[i] > 2.5 {
                if g.unit() < 0.35 {
                    let x = CGFloat(i) * st + g.range(-1, 1)
                    let y = base + hs[i] - g.range(0.8, min(6, hs[i] * 0.7))
                    let s = g.range(0.5, 1.1)
                    let col = g.unit() < 0.5 ? Paint.c(0xffffff, 1) : Paint.c(0x9fd0ff, 0.85)
                    Paint.soft(ctx, CGRect(x: x - s, y: y - s, width: s * 2, height: s * 2), col, hard: 0.35)
                }
            }
        }
        node.texture = Paint.texture(img)
        node.size = size
    }
}
