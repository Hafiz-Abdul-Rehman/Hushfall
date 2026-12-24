import AppKit
import Combine
import SpriteKit

/// The strongest rain. Storm decides when lightning strikes; the desktop, the popover and the sound all answer the same strike.
final class Storm {
    static let shared = Storm()

    struct Strike {
        let x: CGFloat               // across the sky, 0 to 1
        let distance: CGFloat        // 0 is overhead, 1 is far beyond the hills
        let forked: Bool             // whether the bolt itself is seen, or only the clouds lighting up
        var at: CGPoint? = nil       // the pointer called it down here
        let seed = UInt64.random(in: 1...9_999_999)
        /// Light arrives at once, sound takes its time.
        var delay: TimeInterval { at == nil ? 0.25 + Double(distance) * 3.4 : 0.06 }
    }
    let strikes = PassthroughSubject<Strike, Never>()

    private let settings = SnowSettings.shared
    private var next: TimeInterval?, last: TimeInterval = 0, fresh = true

    static var on: Bool { let s = SnowSettings.shared; return s.season == .rain && s.storm && !s.paused }

    /// Anyone who has a clock may call this, as often as they like.
    func tick() {
        guard Storm.on else { next = nil; fresh = true; return }
        let now = CACurrentMediaTime()
        // choosing a storm shows what it is straight away
        guard let due = next else { next = now + 1.8; return }
        guard now >= due else { return }
        let near = CGFloat.random(in: 0...1)
        strike(Strike(x: .random(in: 0.1...0.9), distance: fresh ? 0.25 : near, forked: fresh || near < 0.72))
        fresh = false
        next = now + 5 + min(16, -log(Double.random(in: 0.02...1)) * 6)
    }

    /// Lightning where the pointer let go. Never so often that the sky could flicker.
    func call(at p: CGPoint, x: CGFloat) -> Bool {
        guard Storm.on, CACurrentMediaTime() - last > 2.5 else { return false }
        strike(Strike(x: x, distance: 0, forked: true, at: p))
        next = CACurrentMediaTime() + .random(in: 6...12)
        return true
    }

    func strike(_ s: Strike) {
        last = CACurrentMediaTime()
        strikes.send(s)
    }
}

/// The sky of a storm, laid over a scene: clouds that take the light away, and lightning that gives it back for a moment.
final class StormSky: SKNode {
    private let shade = SKSpriteNode(texture: StormSky.gloom), glow = SKSpriteNode(texture: StormSky.sheet), bolt = SKSpriteNode()
    private let dark: CGFloat, small: Bool
    private var size: CGSize
    private var age: CGFloat = 99, far: CGFloat = 0, forked = false, bag = Set<AnyCancellable>()
    /// How far the storm has gathered, 0 to 1. It comes over in a few seconds and leaves as slowly.
    private(set) var strength: CGFloat = 0
    /// How bright the sky is this moment, 0 to 1.
    private(set) var flash: CGFloat = 0
    var struck: ((Storm.Strike) -> Void)?

    init(size: CGSize, dark: CGFloat, small: Bool = false) {
        self.size = size
        self.dark = dark
        self.small = small
        super.init()
        for n in [shade, glow, bolt] { n.isHidden = true; addChild(n) }
        shade.anchorPoint = .zero
        if small { shade.texture = StormSky.gloomOverGround }
        shade.zPosition = 0; glow.zPosition = 0.1; bolt.zPosition = 0.2
        fit(size)
        Storm.shared.strikes.receive(on: DispatchQueue.main).sink { [weak self] in self?.strike($0) }.store(in: &bag)
    }
    required init?(coder: NSCoder) { fatalError() }

    func fit(_ s: CGSize) { size = s; shade.size = s }

    private func strike(_ s: Storm.Strike) {
        guard strength > 0.05 else { return }
        let asked = CACurrentMediaTime(), size = size, small = small
        let begin = { [weak self] (picture: CGImage?, box: CGRect) in
            // nobody was looking: a flash kept for later would come out of nowhere
            guard let self, CACurrentMediaTime() - asked < 0.6 else { return }
            self.age = 0; self.far = s.distance; self.forked = picture != nil
            self.glow.size = CGSize(width: size.width * 1.9, height: size.height * 1.7)
            self.glow.position = CGPoint(x: size.width * s.x, y: size.height * 0.98)
            if let picture {
                self.bolt.texture = Paint.texture(picture)
                self.bolt.size = box.size
                self.bolt.position = CGPoint(x: box.midX, y: box.midY)
            }
            self.struck?(s)
        }
        guard s.forked, SnowSettings.shared.lightning else { begin(nil, .zero); return }
        // it comes out of the clouds at the top and, unless it was called, dies away before it reaches anything
        let reach = s.at.map { size.height - $0.y } ?? size.height * (0.66 - 0.26 * s.distance)
        let foot = s.at ?? CGPoint(x: size.width * s.x + size.width * .random(in: -0.1...0.1), y: size.height - reach)
        let head = CGPoint(x: s.at == nil ? size.width * s.x : foot.x + .random(in: -0.12...0.12) * size.width, y: size.height + (small ? 6 : 16))
        let weight = (small ? 0.62 : 2.0) * (1 - 0.5 * s.distance), fades = s.at == nil
        StormSky.brush.async {
            let (picture, box) = Bolt.paint(from: head, to: foot, weight: weight, fades: fades, seed: s.seed)
            DispatchQueue.main.async { begin(picture, box) }
        }
    }
    private static let brush = DispatchQueue(label: "hushfall.lightning", qos: .userInteractive)

    func step(_ dt: CGFloat, on: Bool) {
        strength += max(-dt / 3, min(dt / 3.5, (on ? 1 : 0) - strength))
        age += dt
        flash = age < 3 ? StormSky.light(age, calm: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) * (1 - 0.5 * far) : 0
        let shown = SnowSettings.shared.lightning ? flash : 0
        shade.isHidden = strength < 0.005
        // the clouds light up from inside, so for that moment they are not dark at all
        let soft = strength * strength * (3 - 2 * strength)
        shade.alpha = dark * soft * (1 - 0.75 * shown)
        glow.isHidden = shown < 0.004
        glow.alpha = shown * (forked ? 0.62 : 0.5)
        bolt.isHidden = !forked || shown < 0.01
        bolt.alpha = min(1, shown * 1.7)
        if !SnowSettings.shared.lightning { flash = 0 }
    }

    /// The stroke, one weaker stroke down the same path, and the clouds glowing on after it. Two rises and no more:
    /// faster flicker is what real lightning does, and what can make people ill.
    static func light(_ a: CGFloat, calm: Bool) -> CGFloat {
        if calm { return 0.55 * min(1, a / 0.35) * exp(-max(0, a - 0.35) / 0.6) }
        let first = exp(-a / 0.075), again = a > 0.19 ? 0.62 * exp(-(a - 0.19) / 0.11) : 0
        return min(1, max(first, again) * 0.85 + 0.24 * exp(-a / 0.5) * min(1, a / 0.03))
    }

    /// Heaviest overhead, and lighter towards the ground, where the picture has to stay clear.
    private static let gloom = Paint.texture(Paint.image(CGSize(width: 4, height: 256), scale: 1) { ctx in
        ctx.drawLinearGradient(Paint.gradient([Paint.c(0x0b1220, 0.62), Paint.c(0x0c1424, 0.72), Paint.c(0x0a1020, 0.96)], [0, 0.4, 1]),
                               start: .zero, end: CGPoint(x: 0, y: 256), options: [])
    })
    /// The same for the popover, whose ground runs on into the shelf below and must not end in a line.
    private static let gloomOverGround = Paint.texture(Paint.image(CGSize(width: 4, height: 256), scale: 1) { ctx in
        ctx.drawLinearGradient(Paint.gradient([Paint.c(0x0b1220, 0), Paint.c(0x0b1220, 0.42), Paint.c(0x0c1424, 0.62), Paint.c(0x0a1020, 0.95)], [0, 0.16, 0.5, 1]),
                               start: .zero, end: CGPoint(x: 0, y: 256), options: [])
    })
    private static let sheet = Paint.texture(Paint.image(CGSize(width: 256, height: 256), scale: 1) { ctx in
        ctx.drawRadialGradient(Paint.gradient([Paint.c(0xeef2ff, 0.95), Paint.c(0xd3defc, 0.55), Paint.c(0xb9c9f6, 0.2), Paint.c(0xa9bcf2, 0)], [0, 0.22, 0.58, 1]),
                               startCenter: CGPoint(x: 128, y: 128), startRadius: 0, endCenter: CGPoint(x: 128, y: 128), endRadius: 128, options: [])
    })
}

/// A lightning channel: kinked at every scale, with side branches that reach down and give up.
enum Bolt {
    private static func channel(_ a: CGPoint, _ b: CGPoint, rough: CGFloat, _ g: inout SeededRNG) -> [CGPoint] {
        var line = [a, b], sway = hypot(b.x - a.x, b.y - a.y) * rough
        while hypot(line[1].x - line[0].x, line[1].y - line[0].y) > 5, line.count < 600 {
            var out = [line[0]]
            for i in 1..<line.count {
                let p = line[i - 1], q = line[i], d = max(0.01, hypot(q.x - p.x, q.y - p.y)), k = g.range(0.36, 0.64)
                let off = (g.unit() + g.unit() - 1) * sway
                out.append(CGPoint(x: p.x + (q.x - p.x) * k - (q.y - p.y) / d * off, y: p.y + (q.y - p.y) * k + (q.x - p.x) / d * off))
                out.append(q)
            }
            line = out
            sway *= 0.56
        }
        return line
    }

    static func paint(from a: CGPoint, to b: CGPoint, weight: CGFloat, fades: Bool, seed: UInt64) -> (CGImage, CGRect) {
        var g = SeededRNG(seed)
        let main = channel(a, b, rough: 0.15, &g), length = max(20, hypot(b.x - a.x, b.y - a.y))
        var arms: [(line: [CGPoint], weight: CGFloat)] = []
        func branch(from line: [CGPoint], _ w: CGFloat, _ reach: CGFloat, _ count: Int, _ deep: Int) {
            for _ in 0..<count {
                let i = Int(g.range(0.1, 0.8) * CGFloat(line.count - 1)), p = line[i], q = line[min(line.count - 1, i + 6)]
                // branches lean away from the channel, but still down
                let along = atan2(q.y - p.y, q.x - p.x), turn = g.range(0.35, 0.95) * (g.unit() < 0.5 ? -1 : 1)
                let left = 1 - CGFloat(i) / CGFloat(line.count), r = reach * g.range(0.35, 1) * (0.4 + 0.6 * left)
                let to = CGPoint(x: p.x + cos(along + turn) * r, y: p.y + min(-r * 0.25, sin(along + turn) * r))
                let arm = channel(p, to, rough: 0.17, &g)
                arms.append((arm, w))
                if deep > 0 { branch(from: arm, w * 0.6, r * 0.5, Int(g.range(0, 2.9)), deep - 1) }
            }
        }
        branch(from: main, weight * 0.5, length * 0.42, 4 + Int(g.range(0, 3)), 1)
        let all = (main + arms.flatMap(\.line)), pad = 26 * max(0.5, weight)
        let box = CGRect(x: all.map(\.x).min()! - pad, y: all.map(\.y).min()! - pad, width: 0, height: 0)
            .union(CGRect(x: all.map(\.x).max()! + pad, y: all.map(\.y).max()! + pad, width: 0, height: 0))
        let picture = Paint.image(box.size, scale: 2) { ctx in
            ctx.translateBy(x: -box.minX, y: -box.minY)
            ctx.setLineCap(.round); ctx.setLineJoin(.round)
            func stroke(_ line: [CGPoint], _ w: CGFloat, _ c: CGColor) {
                ctx.addLines(between: line); ctx.setLineWidth(w); ctx.setStrokeColor(c); ctx.strokePath()
            }
            /// Thick at the top, a thread at the end.
            func taper(_ line: [CGPoint], _ w: CGFloat, to end: CGFloat, _ c: UInt32, _ alpha: CGFloat, dies: Bool) {
                let parts = 10
                for k in 0..<parts {
                    let i = k * (line.count - 1) / parts, j = (k + 1) * (line.count - 1) / parts, u = CGFloat(k) / CGFloat(parts - 1)
                    guard j > i else { continue }
                    stroke(Array(line[i...j]), w * (1 - u) + w * end * u, Paint.c(c, alpha * (dies ? 1 - u * u * 0.92 : 1)))
                }
            }
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 40 * weight, color: Paint.c(0x8fa8ff, 0.9))
            taper(main, weight * 1.5, to: 0.5, 0xb8c8ff, 0.5, dies: fades)
            ctx.setShadow(offset: .zero, blur: 14 * weight, color: Paint.c(0xb9c8ff, 0.9))
            taper(main, weight * 1.5, to: 0.5, 0xc9d6ff, 0.7, dies: fades)
            for arm in arms { taper(arm.line, arm.weight, to: 0.35, 0xc3d1ff, 0.4, dies: true) }
            ctx.restoreGState()
            for arm in arms { taper(arm.line, arm.weight, to: 0.3, 0xeaf0ff, 0.85, dies: true) }
            taper(main, weight * 1.35, to: 0.45, 0xffffff, 1, dies: fades)
        }
        return (picture, box)
    }
}
