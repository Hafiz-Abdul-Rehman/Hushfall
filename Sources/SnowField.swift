import SpriteKit

/// Snow lying on the ground or on a window, as a real little landscape: a grid of heights seen at a low angle and lit
/// from behind the left shoulder. Anything can press into it, and it fills in again as more snow falls.
final class SnowField {
    let node = SKNode()
    /// How much of the ground's depth we see, in points on screen.
    let band: CGFloat
    /// Where friends and snowballs stand, between the near edge (0) and the far one (1).
    static let lane: CGFloat = 0.42
    private static let step: CGFloat = 3, tallest: CGFloat = 64, below: CGFloat = 9
    private static let squash: CGFloat = 2          // the ground is this much deeper than it looks

    private let isFloor: Bool, width: CGFloat
    private let nx: Int, nz: Int
    private var level: [Float], goal: [Float]       // the drift itself, along its length
    private var dent: [Float]                       // what has been pressed in or pushed up
    private let dune: [Float]                       // the unevenness wind leaves
    private let rise: [Float]                       // cross-section, near to far
    private let body = SKSpriteNode(), near = SKSpriteNode()
    /// A touch shows at once. Flakes settling and hollows filling are too slow to see, so they wait for a few to add up.
    private var changed = true, settling = false, wait: CGFloat = 0, healIn: CGFloat = 0, lag: CGFloat = 0

    init(width: CGFloat, isFloor: Bool, lip: Bool, seed: UInt64) {
        self.width = width
        self.isFloor = isFloor
        band = isFloor ? 27 : 5
        nx = max(4, Int(ceil(width / SnowField.step)) + 1)
        nz = isFloor ? 16 : 7
        level = Array(repeating: 0, count: nx)
        goal = level
        dent = Array(repeating: 0, count: nx * nz)
        let nz = nz, nx = nx
        rise = (0..<nz).map { k in
            let z = Float(k) / Float(nz - 1)
            if isFloor { return 0.62 + 0.38 * sin(min(1, z / 0.85) * .pi / 2) }
            return 0.42 + 0.58 * (1 - (1 - z) * (1 - z))        // a cushion rolls over toward us
        }
        var g = SeededRNG(seed &+ 41)
        let waves = (0..<7).map { i -> (Float, Float, Float, Float) in
            // wind lays long soft swells across the ground, at a slant, with smaller ones on their backs
            let len = Float(i < 3 ? g.range(150, 330) : g.range(38, 80))
            return (6.283 / len, Float(g.range(2.2, 4.6)) * (i % 3 == 1 ? -0.6 : 1), Float(g.range(0, 6.28)), i < 3 ? (isFloor ? 1.05 : 0.3) : 0.12)
        }
        dune = (0..<(nx * nz)).map { n in
            let x = Float(n % nx) * Float(SnowField.step), z = Float(n / nx) / Float(nz - 1)
            return waves.reduce(0) { $0 + sin(x * $1.0 + z * $1.1 + $1.2) * $1.3 }
        }
        let high = SnowField.below + band + 50
        for (sprite, tall, cut) in [(body, high, CGFloat(0)), (near, SnowField.below + band * 0.3 + 26, 0.29)] {
            sprite.anchorPoint = .zero
            sprite.size = CGSize(width: width, height: tall)
            sprite.position.y = -SnowField.below
            sprite.shader = SnowField.shader
            sprite.setValue(SKAttributeValue(vectorFloat2: vector_float2(Float(width), Float(tall))), forAttribute: "a_size")
            sprite.setValue(SKAttributeValue(vectorFloat4: vector_float4(Float(band), Float(SnowField.below), Float(cut), isFloor ? 0 : (lip ? 2 : 1))), forAttribute: "a_kind")
        }
        node.addChild(body)
        if isFloor { near.zPosition = 170; node.addChild(near) }      // in front of the feet of whoever stands here
    }

    // MARK: - Heights

    func aim(at heights: [CGFloat], step: CGFloat) {
        for i in 0..<nx {
            let f = CGFloat(i) * SnowField.step / step, j = min(heights.count - 1, Int(f)), k = min(heights.count - 1, j + 1)
            goal[i] = Float(heights[j] + (heights[k] - heights[j]) * (f - CGFloat(j)))
        }
    }

    func jump() { level = goal; changed = true }

    private func drift(_ i: Int, _ k: Int) -> Float { let l = level[i]; return l * rise[k] + dune[k * nx + i] * min(1.5, l * 0.12) }
    private func height(_ i: Int, _ k: Int) -> Float { max(0, drift(i, k) + dent[k * nx + i]) }

    /// How high the snow's surface is drawn, above the bare ledge or the bottom of the screen.
    func surface(at x: CGFloat, lane z: CGFloat) -> CGFloat {
        let i = max(0, min(nx - 1, Int((x / SnowField.step).rounded()))), k = max(0, min(nz - 1, Int((z * CGFloat(nz - 1)).rounded())))
        let h = CGFloat(height(i, k))
        return h + z * band * min(1, h / 3)
    }

    /// The part of the ground seen at this spot, or nil when it is above the snow.
    func lane(at x: CGFloat, y: CGFloat) -> CGFloat? {
        guard x >= 0, x <= width, y > -6 else { return nil }
        for k in 0..<nz { let z = CGFloat(k) / CGFloat(nz - 1); if surface(at: x, lane: z) >= y - 3 { return z } }
        return nil
    }

    // MARK: - Touching it

    /// Presses a round hollow. The snow has to go somewhere, so it rises in a rim, more on the side it was pushed toward.
    func press(at x: CGFloat, lane z: CGFloat, radius r: CGFloat, depth: CGFloat, push: CGFloat = 0) {
        let s = SnowField.step, deep = band * SnowField.squash, reach = r * 1.9
        let i0 = max(0, Int((x - reach) / s)), i1 = min(nx - 1, Int((x + reach) / s) + 1)
        guard i0 <= i1 else { return }
        for k in 0..<nz {
            let dz = (CGFloat(k) / CGFloat(nz - 1) - z) * deep
            guard abs(dz) < reach else { continue }
            for i in i0...i1 {
                let dx = CGFloat(i) * s - x, q = hypot(dx, dz) / r, n = k * nx + i
                guard q < 1.9 else { continue }
                let there = drift(i, k)
                if q < 1 {
                    let hollow = -min(max(0, there - 1.4) * 0.85, Float(depth * (1 - q * q * q)))
                    if hollow < dent[n] { dent[n] += (hollow - dent[n]) * 0.6 }
                } else if dent[n] > -0.6 {
                    let bump = sin((q - 1) / 0.9 * .pi), side = 1 + 0.7 * max(-1, min(1, push / 300)) * (dx / reach)
                    let rim = min(there * 0.5, Float(depth * 0.36 * bump * side))
                    if rim > dent[n] { dent[n] += (rim - dent[n]) * 0.4 }
                }
            }
        }
        changed = true
    }

    /// A heap of loose snow, part of the way to its full size.
    struct Mound {
        let x: CGFloat, radius: CGFloat, tall: CGFloat, seed: Float
        /// Lumps that did not fall to powder.
        fileprivate let lumps: [(x: CGFloat, z: CGFloat, r: CGFloat, h: CGFloat)]
        fileprivate(set) var grown: CGFloat = 0
        /// Loose snow comes to rest at a certain slope, so its amount says how wide and how high it lies.
        init(x: CGFloat, volume: CGFloat, seed: CGFloat) {
            self.x = x
            let free = pow(volume * 3 / (.pi * 0.62), 1 / 3)
            tall = min(27, free * 0.62)
            radius = sqrt(volume * 3 / (.pi * tall))
            self.seed = Float(seed)
            var g = SeededRNG(UInt64(seed * 9999) &+ 3)
            let wide = radius
            lumps = (0..<14).map { _ in
                let a = g.range(0, 6.28), d = wide * g.range(0.15, 0.95), r = g.range(4.5, 9)
                return (cos(a) * d, sin(a) * d, r, r * g.range(0.28, 0.46))
            }
        }
    }

    /// Snow runs down onto the heap: it spreads and rises together.
    func pour(_ m: inout Mound, to grown: CGFloat) {
        guard grown > m.grown else { return }
        let was = m.grown, s = SnowField.step, deep = band * SnowField.squash
        m.grown = grown
        let i0 = max(0, Int((m.x - m.radius * 1.3) / s)), i1 = min(nx - 1, Int((m.x + m.radius * 1.3) / s) + 1)
        guard i0 <= i1 else { return }
        func lie(_ q: CGFloat, _ g: CGFloat) -> CGFloat {
            guard g > 0 else { return 0 }
            let e = q / (0.5 + 0.5 * g)
            return e >= 1 ? 0 : m.tall * g * pow(1 - e * e, 1.25) * (1 - 0.22 * e)
        }
        func lump(_ dx: CGFloat, _ dz: CGFloat) -> CGFloat {
            m.lumps.reduce(0) { let d = ((dx - $1.x) * (dx - $1.x) + (dz - $1.z) * (dz - $1.z)) / ($1.r * $1.r); return d < 1 ? max($0, $1.h * (1 - d) * (1.4 - 0.4 * d)) : $0 }
        }
        for k in 0..<nz {
            let dz = (CGFloat(k) / CGFloat(nz - 1) - SnowField.lane) * deep
            for i in i0...i1 {
                let dx = CGFloat(i) * s - m.x, n = k * nx + i, f = Float(i) * Float(s), z = Float(k)
                // it never runs out evenly on all sides
                let lumpy = 1 + 0.07 * sin(f * 0.045 + z * 0.12 + m.seed * 9) + 0.04 * sin(f * 0.10 - z * 0.16 + m.seed * 23)
                let q = hypot(dx, dz) / m.radius * CGFloat(lumpy)
                let more = Float(lie(q, grown) - lie(q, was) + lump(dx, dz) * (grown - was))
                if more != 0 { dent[n] = min(Float(SnowField.tallest) - 2 - drift(i, k), max(dent[n], -2) + more) }
            }
        }
        changed = true
    }

    /// A flake or a clump came down here: a tiny bump, and hollows fill first.
    func dab(at x: CGFloat, lane z: CGFloat, _ a: CGFloat) {
        let c = Int((x / SnowField.step).rounded()), m = Int((z * CGFloat(nz - 1)).rounded())
        // a flake can come down just past the edge
        guard c > -3, c < nx + 2, m >= 0, m < nz else { return }
        for k in max(0, m - 1)...min(nz - 1, m + 1) {
            for i in max(0, c - 2)...min(nx - 1, c + 2) {
                let n = k * nx + i, f = Float(a) * exp(-Float((i - c) * (i - c)) / 2.5 - Float((k - m) * (k - m)))
                dent[n] = max(dent[n], min(2.6, dent[n] + (dent[n] < 0 ? f * 2 : f * 0.5)))
            }
        }
        settling = true
    }

    /// Follows the drift underneath smoothly, and slowly forgets what was pressed into it.
    func advance(_ step: CGFloat) {
        lag += step
        guard changed || lag > 0.09 else { return }
        let dt = lag
        lag = 0
        var most: Float = 0
        let up = Float(1 - exp(-2.5 * dt)), down = Float(1 - exp(-11 * dt))
        for i in 0..<nx { let d = goal[i] - level[i]; if abs(d) > 0.004 { level[i] += d * (d > 0 ? up : down); most = max(most, abs(d)) } }
        if most > 1.5 { changed = true } else if most > 0.05 { settling = true }
        healIn -= dt
        if healIn <= 0 {
            healIn = 0.5
            var left: Float = 0
            for n in dent.indices where dent[n] != 0 {
                dent[n] *= 0.993
                if abs(dent[n]) < 0.03 { dent[n] = 0 }
                left = max(left, abs(dent[n]))
            }
            if left > 0 { settling = true }
        }
        wait -= dt
        if changed || (settling && wait <= 0) {
            changed = false
            settling = false
            wait = 0.35
            light()
        }
    }

    // MARK: - Light

    private var h: [Float] = [], bytes: [UInt8] = []

    /// Works out how much light every spot gets. The shader only has to add grain and glitter.
    private func light() {
        let nx = nx, nz = nz, s = Float(SnowField.step), dz = Float(band * SnowField.squash) / Float(nz - 1)
        if h.count != nx * nz { h = Array(repeating: 0, count: nx * nz); bytes = Array(repeating: 255, count: nx * nz * 4) }
        for k in 0..<nz { for i in 0..<nx { h[k * nx + i] = height(i, k) } }
        let isFloor = isFloor
        let over: [(dx: Int, dk: Int, rise: Float)] = ([4, 8, 13, 20] as [Float]).map {
            (Int(($0 * 0.84 / s).rounded()), Int(($0 * 0.54 / dz).rounded()), $0 * 0.42)
        }
        h.withUnsafeBufferPointer { h in over.withUnsafeBufferPointer { over in bytes.withUnsafeMutableBufferPointer { bytes in
            @inline(__always) func at(_ i: Int, _ k: Int) -> Float { h[max(0, min(nz - 1, k)) * nx + max(0, min(nx - 1, i))] }
            for k in 0..<nz { for i in 0..<nx {
                let here = h[k * nx + i]
                let hx = (at(i + 1, k) - at(i - 1, k)) / (2 * s), hz = (at(i, k + 1) - at(i, k - 1)) / (2 * dz)
                let facing = (0.66 * hx + 0.47 - (isFloor ? 0.44 : 0.2) * hz) / (1 + hx * hx + hz * hz).squareRoot()
                var shade: Float = 0
                for o in over { shade = max(shade, min(1, (at(i - o.dx, k + o.dk) - here - o.rise) / 6)) }
                let around = (at(i - 3, k) + at(i + 3, k) + at(i, k - 2) + at(i, k + 2) + at(i - 6, k) + at(i + 6, k)) / 6
                let sunk = max(-3, min(5, around - here))
                // a low sun: the backs of the swells glow and what they hide from it turns blue
                var l = isFloor ? 0.70 + (facing - 0.47) * 1.35 - shade * 0.30 - sunk * 0.05 : 0.74 + (facing - 0.47) * 0.7 - shade * 0.2 - sunk * 0.045
                if l < 0.34 { l = 0.34 * exp((l - 0.34) / 0.42) }        // however deep, some sky still gets in
                let n = (k * nx + i) * 4
                bytes[n] = UInt8(max(0, min(255, here / Float(SnowField.tallest) * 255)))
                bytes[n + 1] = UInt8(max(0, min(255, l * 255)))
                bytes[n + 2] = UInt8(max(0, min(255, 128 + sunk * 20)))
            } }
        } } }
        let t = SKTexture(data: Data(bytes), size: CGSize(width: nx, height: nz))
        t.filteringMode = .linear
        body.texture = t
        near.texture = t
    }

    // MARK: - A rolled snowball

    /// Draws a packed ball of snow. The sprite is `ballRoom` times the ball's width, to leave space for its shadow.
    static let ballRoom: CGFloat = 1.5
    static let ball: SKShader = {
        let s = SKShader(source: """
        float grit(vec3 p) { vec3 q = fract(p * 0.1031); q += dot(q, q.zyx + 31.32); return fract((q.x + q.y) * q.z); }
        float soft(vec3 p) {
            vec3 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
            return mix(mix(mix(grit(i), grit(i + vec3(1,0,0)), f.x), mix(grit(i + vec3(0,1,0)), grit(i + vec3(1,1,0)), f.x), f.y),
                       mix(mix(grit(i + vec3(0,0,1)), grit(i + vec3(1,0,1)), f.x), mix(grit(i + vec3(0,1,1)), grit(i + vec3(1,1,1)), f.x), f.y), f.z);
        }
        float lumps(vec3 n) { return soft(n * 1.9 + 20.0) * 0.50 + soft(n * 4.3 + 50.0) * 0.32 + soft(n * 9.5 + 9.0) * 0.18; }
        void main() {
            vec2 p = (v_tex_coord - 0.5) * 3.0;
            float c = cos(a_ball.x), k = sin(a_ball.x), radius = a_ball.y;
            float d = length(p);
            vec2 e = d > 0.001 ? p / d : vec2(0.0, 1.0);
            vec3 own = vec3(a_more.x * 37.0);
            // packed by hand: never quite round, and a little furry at the rim
            float edge = 0.885 + 0.16 * lumps(vec3(c * e.x + k * e.y, c * e.y - k * e.x, 0.0) + own);
            float fur = (grit(vec3(floor(p * radius * 2.0), 5.0)) - 0.5) * 0.45 / radius;
            float inside = 1.0 - smoothstep(edge - 1.1 / radius, edge + 0.8 / radius, d + fur);
            vec2 q = p / edge;
            vec3 n = vec3(q, sqrt(max(0.0, 1.0 - dot(q, q))));
            vec3 m = vec3(c * n.x + k * n.y, c * n.y - k * n.x, n.z) + own;
            float h = lumps(m);
            vec3 g = vec3(lumps(m + vec3(0.05,0,0)) - h, lumps(m + vec3(0,0.05,0)) - h, lumps(m + vec3(0,0,0.05)) - h) * 6.2;
            // grains, always the same size however big the ball
            float w = radius * 0.62;
            float f = soft(m * w);
            g += vec3(soft(m * w + vec3(0.4,0,0)) - f, soft(m * w + vec3(0,0.4,0)) - f, soft(m * w + vec3(0,0,0.4)) - f) * 0.42;
            g = vec3(c * g.x - k * g.y, k * g.x + c * g.y, g.z);
            vec3 b = normalize(n - g);
            float sun = smoothstep(-0.30, 0.92, dot(b, normalize(vec3(-0.58, 0.62, 0.53))));
            // light seeps through the snow, so the dark side is blue and soft rather than grey
            float round = smoothstep(-0.55, 0.75, dot(n, normalize(vec3(-0.58, 0.62, 0.53))));
            float l = sun * 0.62 + round * 0.38;
            float sky = 0.5 + 0.5 * b.y;
            vec3 dark = mix(vec3(0.55, 0.65, 0.88), vec3(0.62, 0.73, 0.94), sky), mid = vec3(0.86, 0.915, 0.985), lit = vec3(1.0, 0.988, 0.965);
            vec3 col = l < 0.5 ? mix(dark, mid, smoothstep(0.0, 0.5, l)) : mix(mid, lit, smoothstep(0.5, 0.92, l));
            // pits between the lumps, and the glow of the ground from below
            col *= mix(vec3(0.83, 0.89, 0.975), vec3(1.0), smoothstep(0.30, 0.52, h));
            col += vec3(0.10, 0.09, 0.06) * max(0.0, -b.y) * a_ball.z;
            col *= 1.0 - vec3(0.20, 0.15, 0.06) * smoothstep(-0.55, -1.0, p.y) * a_ball.z;
            // whatever rests on this ball keeps the light off its top
            if (a_more.y > 0.0) {
                vec2 u = (p - vec2(0.10 * a_more.y, 0.80)) / vec2(a_more.y * 0.86, 0.30);
                col *= 1.0 - vec3(0.36, 0.27, 0.11) * exp(-dot(u, u) * 1.5);
            }
            col += (grit(vec3(floor(p * radius * 2.0), 3.0)) - 0.5) * 0.035;
            if (a_ball.w > 0.0) {
                // it lets go from the top, lump by lump
                float hold = p.y * 0.36 + (h - 0.5) * 1.5 + (f - 0.5) * 0.25 + smoothstep(0.62, 0.92, d) * 0.6;
                float left = 0.62 - a_ball.w * 1.5;
                inside *= 1.0 - smoothstep(left - 0.03, left + 0.03, hold);
                col *= 1.0 - vec3(0.20, 0.14, 0.05) * smoothstep(left - 0.22, left, hold);
            }
            vec2 s1 = (p - vec2(0.26, -0.90)) / vec2(0.66, 0.16), s2 = (p - vec2(0.02, -0.92)) / vec2(0.62, 0.10);
            float under = (exp(-dot(s1, s1)) * 0.30 + exp(-dot(s2, s2)) * 0.30) * a_ball.z * (1.0 - a_ball.w);
            float alpha = inside + under * (1.0 - inside);
            gl_FragColor = vec4(min(col, vec3(1.0)) * inside + vec3(0.30, 0.41, 0.68) * under * (1.0 - inside), alpha) * v_color_mix.a;
        }
        """)
        s.attributes = [SKAttribute(name: "a_ball", type: .vectorFloat4), SKAttribute(name: "a_more", type: .vectorFloat2)]
        return s
    }()

    // MARK: - The surface up close

    private static let clock = SKUniform(name: "u_clock", float: 0), pointer = SKUniform(name: "u_pointer", float: 0)
    static func tick(_ t: CGFloat, pointer x: CGFloat) {
        clock.floatValue = Float(t.truncatingRemainder(dividingBy: 900))
        pointer.floatValue = Float(x)
    }

    private static let shader: SKShader = {
        let s = SKShader(source: """
        float grit(vec2 p) { vec3 q = fract(vec3(p.x, p.y, p.x) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
        float soft(vec2 p) {
            vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
            return mix(mix(grit(i), grit(i + vec2(1.0, 0.0)), f.x), mix(grit(i + vec2(0.0, 1.0)), grit(i + vec2(1.0, 1.0)), f.x), f.y);
        }
        void main() {
            float band = a_kind.x, cut = a_kind.z, ledge = a_kind.w;
            vec2 pt = v_tex_coord * a_size;
            float y = pt.y - a_kind.y;
            float x = v_tex_coord.x;
            // loose grains along the skyline, never a drawn line
            float ragged = (soft(vec2(pt.x * 0.8, 7.0)) - 0.5) * 0.45 + (soft(vec2(pt.x * 0.11, 3.0)) - 0.5) * 1.1;
            float hit = -1.0, was = -1000.0, crest = -1000.0, deep = 0.0;
            for (int i = 0; i < 18; i++) {
                float z = float(i) / 17.0;
                float t = texture2D(u_texture, vec2(x, z)).r * 64.0;
                float s = z * band * min(1.0, t / 3.0) + t;
                crest = max(crest, s);
                if (hit < 0.0 && s + ragged * z >= y) {
                    hit = i == 0 ? 0.0 : z - (1.0 - clamp((y - was) / max(0.001, s + ragged * z - was), 0.0, 1.0)) / 17.0;
                    deep = i == 0 ? s - y : 0.0;
                }
                was = s + ragged * z;
            }
            float z = max(hit, 0.0);
            if (hit < 0.0) { z = 1.0; }
            vec4 g = texture2D(u_texture, vec2(x, z));
            float thick = g.r * 64.0;
            float alpha = smoothstep(-1.0, 0.9, crest + ragged - y);
            // the first snow is a patchy dusting
            alpha *= smoothstep(0.05, 0.9, thick + (soft(pt * vec2(0.3, 0.6)) - 0.5) * 0.7);
            // the cut edge nearest us has no slope of its own, so its light evens out toward the bottom
            float l = mix(g.g, 0.70, smoothstep(0.0, 5.0, deep));
            if (ledge > 0.5) {
                float hang = (ledge > 1.5 ? 2.6 : 1.4) + 2.6 * soft(vec2(pt.x * 0.13, 11.0));
                hang *= min(1.0, thick / 5.0);
                alpha *= smoothstep(-hang - 0.8, -hang + 0.8, y);
                l -= 0.32 * smoothstep(0.0, 7.0, deep);
            }
            if (cut > 0.0) { alpha *= hit < 0.0 ? 0.0 : 1.0 - smoothstep(cut - 0.1, cut, hit); }
            // the wind's fine ripples, and under them the grain. Both are little slopes, so they catch the same sun
            vec2 on = vec2(pt.x, z * band * 2.0 - (hit < 0.0 ? 0.0 : deep));
            vec2 w1 = vec2(0.055, 0.21), w2 = vec2(0.42, 0.62);
            vec2 a1 = vec2(on.x + on.y * 0.8, on.y);
            float far = 1.0 - 0.45 * z;
            float calm = ledge > 0.5 ? 0.45 : 1.0;
            l += (soft(a1 * w1) - soft((a1 + vec2(-2.6, 2.2)) * w1)) * 0.30 * calm;
            l += (soft(on * w2) - soft((on + vec2(-0.9, 0.7)) * w2)) * 0.11 * far;
            l += (grit(floor(pt * 2.0)) - 0.5) * 0.035 * far;
            // the ground nearest us falls away from the sun
            if (ledge < 0.5) { l -= 0.13 * smoothstep(0.30, 0.0, z) + 0.05 * smoothstep(0.0, 9.0, deep); }
            l = clamp(l, 0.0, 1.0);
            vec3 cool = vec3(0.56, 0.67, 0.90), mid = vec3(0.86, 0.915, 0.985), warm = vec3(1.0, 0.988, 0.965);
            vec3 c = l < 0.62 ? mix(cool, mid, smoothstep(0.04, 0.62, l)) : mix(mid, warm, smoothstep(0.62, 0.90, l));
            // light goes a little way into snow, so hollows glow blue instead of going grey
            c += vec3(-0.035, 0.0, 0.035) * max(0.0, (g.b - 0.5) * 3.0);
            // glitter: a crystal flashes when it faces you, and turns as you or the light move
            vec2 cell = vec2(pt.x / 2.6, y / 2.0);
            float r = grit(floor(cell) + 17.0);
            if (r > 0.95) {
                float r2 = grit(floor(cell) + 91.0);
                vec2 f = fract(cell) - 0.5;
                float flash = pow(0.5 + 0.5 * sin(u_clock * (0.5 + r2 * 1.6) + r2 * 80.0 + u_pointer * 0.012 * (r2 - 0.5)), 18.0);
                c += flash * exp(-dot(f, f) * (r > 0.988 ? 15.0 : 30.0)) * vec3(0.70, 0.80, 0.9) * (0.4 + 0.6 * step(0.982, r));
            }
            c = min(c, vec3(1.0));
            alpha *= v_color_mix.a;
            gl_FragColor = vec4(c * alpha, alpha);
        }
        """, uniforms: [clock, pointer])
        s.attributes = [SKAttribute(name: "a_size", type: .vectorFloat2), SKAttribute(name: "a_kind", type: .vectorFloat4)]
        return s
    }()
}
