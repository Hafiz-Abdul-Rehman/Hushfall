import AppKit
import SpriteKit

struct WinInfo {
    let id: UInt32
    var frame: CGRect   // scene coordinates (origin bottom-left of the main display)
}

/// Reads where the other apps' windows are. Window positions need no permission.
enum WindowTracker {
    static let queue = DispatchQueue(label: "hushfall.windows", qos: .userInteractive)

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
    var maxH: CGFloat
    let isFloor: Bool
    let node = SKSpriteNode()
    private var shape: [CGFloat]      // smooth 0...1 profile: where drifts like to be taller
    var dirty = true
    var renderIn: CGFloat = 0
    /// Snow and leaves are painted here, so a big drift never holds up the ones still falling.
    static let brush = DispatchQueue(label: "hushfall.brush", qos: .userInitiated)
    private var painting = false, edition = 0
    /// How far the image sits below the surface, tucked behind the window edge.
    static let tuck: CGFloat = 4
    /// Keep window snow inside the straight part of the title bar (macOS windows have rounded corners).
    static let cornerInset: CGFloat = 12
    /// How far this pile stays clear of rounded corners.
    var inset: CGFloat = Pile.cornerInset
    /// Snow that drapes over a front edge (the Dock): a soft lip with little icicles.
    var lip = false
    /// Autumn and spring: the real leaves lying here. Snow and puddles leave this empty.
    private(set) var bed: LeafBed?
    /// Winter: the snow lying here.
    private(set) var snow: SnowField?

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
        if isFloor || bed != nil {
            disp = Pile.boxBlur(h, radius: bed == nil ? 7 : 4, passes: bed == nil ? 3 : 2)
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

    // MARK: - Leaves

    /// Turns this surface into leaf litter. The floor starts with a scatter that has already gathered in drifts.
    func layLeaves(_ season: Season, scattered: Bool) {
        bed?.node.removeFromParent()
        let bed = LeafBed(season: season, width: width, maxH: maxH, isFloor: isFloor)
        bed.node.position = CGPoint(x: 0, y: Pile.tuck)
        node.addChild(bed.node)
        node.texture = nil
        node.size = .zero
        node.isHidden = false
        self.bed = bed
        if heaps.isEmpty { heaps = Pile.makeHeaps(width, seed: UInt64(id) &+ 41, floor: isFloor) }
        for i in h.indices { h[i] = 0 }
        updateDisplay()
        guard scattered else { return }
        let art = LeafArt.of(season)
        for _ in 0..<Int(width / 1.7) {
            let x = CGFloat.random(in: 0...width)
            guard CGFloat.random(in: 0...1) < 0.05 + pow(gather(at: x), 1.5) * 0.8 else { continue }
            let lane = isFloor ? pow(CGFloat.random(in: 0...1), 1.2) : .random(in: 0...1), far = isFloor ? 1 - lane * 0.42 : 1
            let i = art.pick()
            var roll = isFloor ? CGFloat.random(in: 0.4...0.72) : .random(in: 0.4...0.95)
            if Bool.random() { roll = -roll }
            receive(RestingLeaf(x: x, y: height(at: x) + seat(lane), tilt: .random(in: -0.3...0.3), face: roll, spin: .random(in: -3.1...3.1),
                                size: .random(in: art.pieces[i].size) * .random(in: 0.8...1) * far, art: i, lane: lane), build: 0.5)
        }
    }

    /// The gust that clears a surface takes the loose leaves; the rest slide off after them.
    func sweepLeaves(_ season: Season, toward dir: CGFloat) {
        guard let old = bed?.node, let host = node.parent else { return }
        old.removeFromParent()
        old.position = CGPoint(x: node.position.x, y: node.position.y + Pile.tuck)
        old.zPosition = node.zPosition
        host.addChild(old)
        let slide = SKAction.moveBy(x: dir * 90, y: 0, duration: 0.8)
        slide.timingMode = .easeIn
        old.run(.sequence([.group([slide, .fadeOut(withDuration: 0.8)]), .removeFromParent()]))
        layLeaves(season, scattered: false)
    }

    /// Where wind leaves its heaps: against the ends of things, and in a few places along the way.
    private var heaps: [(x: CGFloat, reach: CGFloat, height: CGFloat)] = []

    private static func makeHeaps(_ w: CGFloat, seed: UInt64, floor: Bool) -> [(x: CGFloat, reach: CGFloat, height: CGFloat)] {
        var g = SeededRNG(seed)
        if floor {
            return [(0, g.range(110, 170), 1), (w, g.range(120, 190), 1), (w * g.range(0.17, 0.26), g.range(40, 70), 0.5), (w * g.range(0.76, 0.84), g.range(40, 70), 0.42)]
        }
        let lee: CGFloat = g.range(0, 1) < 0.5 ? 0.05 : 0.95
        var out = [(x: w * lee, reach: min(70, w * 0.13), height: CGFloat(1))]
        for _ in 0..<max(1, Int(w / 420)) { out.append((w * g.range(0.18, 0.82), g.range(20, 38), g.range(0.35, 0.65))) }
        return out
    }

    /// The Dock is an obstacle: leaves on the ground bank up against both of its ends.
    func bank(against ends: [CGFloat]) {
        guard isFloor else { return }
        heaps = Pile.makeHeaps(width, seed: UInt64(id) &+ 41, floor: true).filter { h in !ends.contains { abs($0 - h.x) < 90 } } + ends.map { ($0, 64, 0.72) }
    }

    /// 0 where the wind sweeps the surface clean, 1 in the middle of a heap.
    private func gather(at x: CGFloat) -> CGFloat {
        min(1, heaps.reduce(0) { sum, h in let d = (x - h.x) / h.reach; return sum + h.height * exp(-d * d) })
    }

    func seat(_ lane: CGFloat) -> CGFloat { bed?.seat(lane) ?? 0 }

    /// How high something resting at this depth sits above the bare surface.
    func top(at x: CGFloat, lane: CGFloat) -> CGFloat { snow?.surface(at: x, lane: lane) ?? height(at: x) + seat(lane) }

    /// The leaf that has to go when one more has landed where the wind allows only a few.
    func giveWay(at x: CGFloat, build: CGFloat) -> RestingLeaf? {
        guard let bed else { return nil }
        let most = (isFloor ? 5 : 2) + pow(gather(at: x), 1.2) * (isFloor ? 44 : 24) * (0.4 + build * 1.2)
        guard let leaf = bed.crowded(at: x, limit: Int(most)) else { return nil }
        dirty = true
        return leaf
    }

    func dropLeaves() {
        snow?.node.removeFromParent()
        snow = nil
        guard let bed else { return }
        bed.node.removeFromParent()
        self.bed = nil
        node.isHidden = true
    }

    /// A leaf came to rest: it takes up a little room, so the next one lies on top of it.
    func receive(_ leaf: RestingLeaf, build: CGFloat) {
        guard let bed else { return }
        bed.add(leaf)
        add(at: leaf.x, 3.6 * (0.35 + build) * leaf.size / 22, spread: leaf.size * 0.5)
        updateDisplay()
        dirty = true
    }

    /// Takes leaves off the top, and lowers the pile where they were.
    func loosen(at x: CGFloat, y: CGFloat? = nil, radius: CGFloat, limit: Int) -> [RestingLeaf] {
        guard let bed else { return [] }
        let out = bed.take(near: x, y: y, radius: radius, limit: limit)
        guard !out.isEmpty else { return out }
        for leaf in out { _ = take(at: leaf.x, radius: leaf.size * 0.6, depth: 1.1) }
        updateDisplay()
        dirty = true
        return out
    }

    private func cap(_ i: Int) -> CGFloat {
        if bed != nil {
            // wind leaves some ground nearly bare and heaps the rest
            let x = CGFloat(i) * step, drift = maxH * pow(gather(at: x), 1.3)
            if isFloor { return drift }
            let edge = min(x, width - x) - 6
            return edge <= 0 ? 0 : drift * min(1, edge / 20)
        }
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
            h[j] = min(bed == nil ? cap(j) * 1.25 + 2 : max(h[j], cap(j)), h[j] + a / max(1, wsum * 0.5) * exp(-d * d))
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
        if let snow {
            // a scoop leaves a hollow where it was taken, not a slot across the whole drift
            snow.press(at: lx, lane: SnowField.lane, radius: radius * 0.8, depth: max(3, depth * 2.4))
            for j in lo...hi { let d = (CGFloat(j) - c) / r; h[j] += min(h[j], depth * max(0, 1 - d * d)) * 0.7 }
        }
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
        edition += 1
        renderIn = 0
        bed?.resize(w)
        snow?.node.removeFromParent()
        snow = nil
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

    private static func drawPuddle(in ctx: CGContext, points: [CGPoint], heights: [CGFloat], step: CGFloat, width: CGFloat, seed: UInt64, floor: Bool, top: CGFloat) {
        let surface = Pile.surfacePath(points)
        let body = Pile.bodyPath(surface, points, width: width, floor: floor)
        var rng = SeededRNG(seed + 12)
        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        ctx.drawLinearGradient(Paint.gradient([Paint.c(0x376d9a, 0.65), Paint.c(0x82d7ef, 0.48),
                                                Paint.c(0xd9ffff, 0.84)], [0, 0.77, 1]),
                               start: .zero, end: CGPoint(x: 0, y: top + Pile.tuck), options: [.drawsAfterEndLocation])
        for _ in 0..<Int(width / 22) {
            let x = rng.range(0, width)
            let y = Pile.tuck + heights[min(heights.count - 1, Int(x / step))] - rng.range(1, 5)
            ctx.setFillColor(Paint.c(0xffffff, rng.range(0.26, 0.78)))
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: rng.range(3, 15), height: 0.85))
        }
        ctx.restoreGState()
        ctx.addPath(surface)
        ctx.setStrokeColor(Paint.c(0xd8faff, 0.88))
        ctx.setLineWidth(1)
        ctx.strokePath()
    }

    func render(season: Season = .winter) {
        dirty = false
        if let bed {
            updateDisplay()
            if !bed.flush(surface: { self.height(at: $0) }) { dirty = true }
            return
        }
        let previous = disp
        updateDisplay()
        if season != .winter, !node.isHidden, previous.count == disp.count,
           !disp.indices.contains(where: { abs(disp[$0] - previous[$0]) > 0.35 }) {
            // Keep the displayed collision surface and its texture in sync until a visible change.
            disp = previous
            return
        }
        let top = disp.max() ?? 0
        guard top > 0.6 else {
            node.isHidden = true
            edition += 1
            snow?.aim(at: disp, step: step)
            snow?.jump()
            return
        }
        if season == .winter {
            let field = snow ?? {
                let f = SnowField(width: width, isFloor: isFloor, lip: lip, seed: UInt64(id))
                f.node.position.y = Pile.tuck
                node.texture = nil
                node.size = .zero
                node.addChild(f.node)
                snow = f
                f.aim(at: disp, step: step)
                if isFloor { f.jump() }
                return f
            }()
            field.aim(at: disp, step: step)
            node.isHidden = false
            return
        }
        guard !painting else { dirty = true; return }
        let H = ceil(top) + Pile.tuck + 12
        let size = CGSize(width: width, height: H)
        let hs = disp, st = step, w = width, seed = UInt64(id), floor = isFloor
        painting = true
        let mine = edition
        Pile.brush.async { [weak self] in
        let img = Paint.image(size, scale: 2) { ctx in
            let base = Pile.tuck
            var pts = hs.indices.map { CGPoint(x: min(w, CGFloat($0) * st), y: base + hs[$0]) }
            if !floor {
                guard let a = hs.firstIndex(where: { $0 > 0.3 }), let b = hs.lastIndex(where: { $0 > 0.3 }), b > a + 1 else { return }
                pts = Array(pts[max(0, a - 1)...min(pts.count - 1, b + 1)])
            }

            Pile.drawPuddle(in: ctx, points: pts, heights: hs, step: st, width: w, seed: seed, floor: floor, top: top)
        }
        let texture = Paint.texture(img)
        texture.preload {
            DispatchQueue.main.async {
                guard let self else { return }
                self.painting = false
                guard self.edition == mine else { self.dirty = true; return }
                self.node.texture = texture
                self.node.size = size
                self.node.anchorPoint = .zero
                self.node.isHidden = false
            }
        }
        }
    }
}
