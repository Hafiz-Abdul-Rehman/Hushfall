import CoreGraphics
import Foundation

/// The air over the desktop, as a small fluid simulation. Snow, leaves, petals, rain and fireflies all ride on it,
/// so a sweep of the pointer leaves curls that carry whatever drifts through them, and die away on their own.
final class Air {
    private static let cell: CGFloat = 26
    private var w = 0, h = 0, size = CGSize.zero
    private typealias Grid = UnsafeMutablePointer<Float>
    private var u = Grid.allocate(capacity: 1), v = Grid.allocate(capacity: 1), u0 = Grid.allocate(capacity: 1), v0 = Grid.allocate(capacity: 1)
    private var press = Grid.allocate(capacity: 1), div = Grid.allocate(capacity: 1), curl = Grid.allocate(capacity: 1)
    /// Places where air is being let out (or, below zero, drawn in), fading quickly.
    private var vents: [(p: CGPoint, rate: CGFloat, life: CGFloat)] = []
    private(set) var t: CGFloat = 0
    /// Nothing has stirred it for a while, so there is nothing to work out.
    private(set) var still = true

    func fit(_ s: CGSize) {
        guard s != size else { return }
        size = s
        w = Int(ceil(s.width / Air.cell)) + 3
        h = Int(ceil(s.height / Air.cell)) + 3
        free()
        func make() -> Grid { Grid.allocate(capacity: w * h) }
        u = make(); v = make(); u0 = make(); v0 = make(); press = make(); div = make(); curl = make()
        settle()
    }

    private func free() { for g in [u, v, u0, v0, press, div, curl] { g.deallocate() } }
    deinit { free() }

    private func settle() {
        for g in [u, v, u0, v0, press, div, curl] { g.update(repeating: 0, count: w * h) }
        vents = []
        still = true
    }

    // MARK: - The weather's own air

    /// A breath of wind that crosses the screen as a front, so one side stirs before the other.
    func gust(at x: CGFloat) -> CGFloat {
        let swell = 0.3 + 0.7 * (0.5 + 0.5 * sin(t * 0.23) * sin(t * 0.081 + 1))
        let front = 0.5 + 0.5 * sin(x / 340 - t * 0.62 + 1.4 * sin(t * 0.07))
        return swell * front * front * front
    }

    /// Wind, gusts and two slow layers of eddies. The flow curls round rather than converging.
    func breeze(at p: CGPoint, wind: CGFloat, gust g: CGFloat) -> CGVector {
        let side: CGFloat = wind >= 0 ? 1 : -1, strength = 9 + 20 * g
        let a = p.x * 0.0071 + t * 0.23, b = p.y * 0.0093 - t * 0.17
        let c = p.x * 0.019 - t * 0.41, d = p.y * 0.016 + t * 0.29
        return CGVector(dx: wind * 0.8 + side * g * (34 + abs(wind) * 0.7) + strength * (sin(a) * cos(b) + 0.45 * sin(c) * cos(d)),
                        dy: -strength * (0.8 * cos(a) * sin(b) + 0.45 * cos(c) * sin(d)))
    }

    // MARK: - What disturbs it

    private func each(around p: CGPoint, reach: CGFloat, _ body: (Int, CGFloat, CGFloat) -> Void) {
        let c = Air.cell
        let x0 = max(1, Int((p.x - reach) / c) + 1), x1 = min(w - 2, Int((p.x + reach) / c) + 2)
        let y0 = max(1, Int((p.y - reach) / c) + 1), y1 = min(h - 2, Int((p.y + reach) / c) + 2)
        guard x0 <= x1, y0 <= y1 else { return }
        for j in y0...y1 { for i in x0...x1 { body(j * w + i, CGFloat(i - 1) * c - p.x, CGFloat(j - 1) * c - p.y) } }
    }

    /// Something passed from a to b and dragged the air along.
    func stir(from a: CGPoint, to b: CGPoint, v vel: CGVector, radius r: CGFloat = 44) {
        still = false
        let n = max(1, min(8, Int(hypot(b.x - a.x, b.y - a.y) / 20)))
        for s in 1...n {
            let k = CGFloat(s) / CGFloat(n), p = CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
            each(around: p, reach: r * 2) { i, dx, dy in
                let f = Float(exp(-(dx * dx + dy * dy) / (r * r)) * 0.6)
                u[i] += (Float(vel.dx) - u[i]) * f
                v[i] += (Float(vel.dy) - v[i]) * f
            }
        }
    }

    /// A window being dragged takes the air with it.
    func shove(_ r: CGRect, v vel: CGVector) {
        still = false
        let c = Air.cell
        let x0 = max(1, Int(r.minX / c) + 1), x1 = min(w - 2, Int(r.maxX / c) + 1)
        let y0 = max(1, Int(r.minY / c) + 1), y1 = min(h - 2, Int(r.maxY / c) + 1)
        guard x0 <= x1, y0 <= y1 else { return }
        for j in y0...y1 { for i in x0...x1 { u[j * w + i] = Float(vel.dx); v[j * w + i] = Float(vel.dy) } }
    }

    /// A puff: everything near is pushed outward, and a few uneven jets leave curls behind.
    func puff(at p: CGPoint, strength k: CGFloat) {
        vents.append((p, 270_000 * k, 0.34))
        let turn = CGFloat.random(in: 0...6.28)
        for i in 0..<5 {
            let a = turn + CGFloat(i) * 1.2566 + .random(in: -0.4...0.4), s = 480 * k * .random(in: 0.5...1.1)
            let q = CGPoint(x: p.x + cos(a) * 46, y: p.y + sin(a) * 46)
            stir(from: q, to: q, v: CGVector(dx: cos(a) * s, dy: sin(a) * s), radius: 26)
        }
    }

    /// Air wound round a point and drawn gently toward it.
    func swirl(at p: CGPoint, strength k: CGFloat, turning dir: CGFloat) {
        still = false
        vents.append((p, -26_000 * k, 0))
        each(around: p, reach: 200) { i, dx, dy in
            let d = max(14, hypot(dx, dy)), s = 300 * k * min(1, d / 50) * exp(-d * d / 16_000)
            u[i] += (Float(-dy / d * s * dir) - u[i]) * 0.2
            v[i] += (Float(dx / d * s * dir) - v[i]) * 0.2
        }
    }

    // MARK: - Moving it on

    /// The stirred part of the flow at a point.
    func flow(at p: CGPoint) -> CGVector {
        guard !still else { return .zero }
        let (a, b) = sample(u, v, Float(p.x / Air.cell) + 1, Float(p.y / Air.cell) + 1)
        return CGVector(dx: CGFloat(a), dy: CGFloat(b))
    }

    @inline(__always) private func sample(_ a: Grid, _ b: Grid, _ x: Float, _ y: Float) -> (Float, Float) {
        let x = max(0, min(Float(w) - 1.001, x)), y = max(0, min(Float(h) - 1.001, y))
        let i = Int(x), j = Int(y), fx = x - Float(i), fy = y - Float(j), k = j * w + i
        func mix(_ q: Grid) -> Float {
            let low = q[k] + (q[k + 1] - q[k]) * fx, high = q[k + w] + (q[k + w + 1] - q[k + w]) * fx
            return low + (high - low) * fy
        }
        return (mix(a), mix(b))
    }

    func step(_ dt: CGFloat) {
        t += dt
        guard !still, w > 4, h > 4 else { return }
        let w = w, h = h, press = press, div = div, curl = curl
        let c = Float(Air.cell), d = Float(dt)

        // keep small curls from smearing away
        for j in 1..<(h - 1) { for i in 1..<(w - 1) { let k = j * w + i; curl[k] = (v[k + 1] - v[k - 1] - u[k + w] + u[k - w]) / (2 * c) } }
        for j in 2..<(h - 2) { for i in 2..<(w - 2) {
            let k = j * w + i
            let gx = abs(curl[k + 1]) - abs(curl[k - 1]), gy = abs(curl[k + w]) - abs(curl[k - w]), n = (gx * gx + gy * gy).squareRoot() + 0.0001
            u[k] += gy / n * curl[k] * c * 1.6 * d
            v[k] -= gx / n * curl[k] * c * 1.6 * d
        } }

        // the flow carries itself along
        swap(&u, &u0); swap(&v, &v0)
        let fade = Float(exp(-0.85 * dt))
        for j in 1..<(h - 1) { for i in 1..<(w - 1) {
            let k = j * w + i
            let (a, b) = sample(u0, v0, Float(i) - u0[k] * d / c, Float(j) - v0[k] * d / c)
            u[k] = a * fade
            v[k] = b * fade
        } }

        // air does not pile up: what goes in one side comes out another
        for j in 1..<(h - 1) { for i in 1..<(w - 1) { let k = j * w + i; div[k] = (u[k + 1] - u[k - 1] + v[k + w] - v[k - w]) / (2 * c) } }
        for vent in vents {
            let r: CGFloat = 38, s = vent.rate / (.pi * r * r)
            each(around: vent.p, reach: 90) { k, dx, dy in div[k] -= Float(s * exp(-(dx * dx + dy * dy) / (r * r))) }
        }
        vents = vents.compactMap { $0.life - dt > 0 ? ($0.p, $0.rate * exp(-9 * dt), $0.life - dt) : nil }
        // each pass leans past the answer it is heading for, which gets there in fewer of them
        for _ in 0..<9 {
            for j in 1..<(h - 1) { for i in 1..<(w - 1) {
                let k = j * w + i
                let below = j == 1 ? press[k] : press[k - w]         // the ground is solid
                press[k] += ((press[k - 1] + press[k + 1] + below + press[k + w] - div[k] * c * c) * 0.25 - press[k]) * 1.6
            } }
        }
        var most: Float = 0
        for j in 1..<(h - 1) { for i in 1..<(w - 1) {
            let k = j * w + i
            u[k] = max(-900, min(900, u[k] - (press[k + 1] - press[k - 1]) / (2 * c)))
            v[k] = max(-900, min(900, v[k] - (press[k + w] - (j == 1 ? press[k] : press[k - w])) / (2 * c)))
            most = max(most, abs(u[k]) + abs(v[k]))
        } }
        if most < 9, vents.isEmpty { settle() }
    }
}
