import SpriteKit

enum Season: String, CaseIterable {
    case winter = "Winter", spring = "Spring", summer = "Summer", autumn = "Autumn", rain = "Rain"

    var title: String { rawValue }

    var collects: Bool { self != .summer }
    /// Seasons whose weather is made of leaves or petals.
    var leafy: Bool { self == .autumn || self == .spring }

    var collectionTitle: String {
        switch self {
        case .spring: return "Petals gather on surfaces"
        case .autumn: return "Leaves gather on surfaces"
        case .rain: return "Water gathers on windows"
        case .winter: return "Snow piles up on windows"
        case .summer: return ""
        }
    }

    var symbol: String {
        switch self {
        case .winter: return "snowflake"
        case .spring: return "camera.macro"
        case .summer: return "sun.max.fill"
        case .autumn: return "leaf.fill"
        case .rain: return "cloud.rain.fill"
        }
    }

    var clearTitle: String {
        switch self {
        case .winter: return "Clear snow"
        case .spring: return "Clear petals"
        case .autumn: return "Clear leaves"
        case .rain: return "Dry up"
        case .summer: return ""
        }
    }
}

/// Small shared textures. All drawing happens once, outside the animation loop.
enum SeasonArt {
    static func mote(_ season: Season, color: UInt32) -> CGImage {
        Paint.image(CGSize(width: 30, height: 30)) { ctx in
            let c = Paint.c(color)
            switch season {
            case .winter, .summer:
                Paint.soft(ctx, CGRect(x: 0, y: 0, width: 30, height: 30), Paint.c(color, 0.64))
                Paint.soft(ctx, CGRect(x: 9, y: 9, width: 12, height: 12), Paint.c(0xffec87), hard: 0.23)
                ctx.setFillColor(Paint.c(0xffffdf))
                ctx.fillEllipse(in: CGRect(x: 13, y: 13, width: 4, height: 4))
            case .rain:
                // a thin streak, soft at both ends and strongest where the drop is
                ctx.addEllipse(in: CGRect(x: 14.1, y: 0, width: 1.8, height: 30))
                ctx.clip()
                ctx.drawLinearGradient(Paint.gradient([Paint.c(color, 0), c, Paint.c(color, 0.5), Paint.c(color, 0)], [0, 0.12, 0.45, 1]),
                                       start: CGPoint(x: 15, y: 0), end: CGPoint(x: 15, y: 30), options: [])
            case .spring, .autumn: break
            }
        }
    }

    static let star = Paint.texture(Paint.image(CGSize(width: 20, height: 20)) { ctx in
        for i in 0..<10 {
            let angle = CGFloat(i) * .pi / 5
            let r: CGFloat = i.isMultiple(of: 2) ? 9.8 : 5.1
            let point = CGPoint(x: 10 + r * sin(angle), y: 10 + r * cos(angle))
            if i == 0 { ctx.move(to: point) } else { ctx.addLine(to: point) }
        }
        ctx.setFillColor(Paint.c(0xffda65))
        ctx.fillPath()
    })
}

final class SeasonLayer: SKNode {
    private struct Mote {
        let node: SKSpriteNode
        let speed: CGFloat
        var phase: CGFloat
    }
    private var motes: [Mote] = []
    private let effects = SKNode()
    private var textures: [SKTexture] = []
    private var season = Season.winter
    let leaves = LeafLayer()

    func change(to next: Season) {
        removeAllChildren()
        effects.removeAllChildren()
        motes.removeAll()
        season = next
        guard next != .winter, next != .rain else { return }     // these two are drawn by the flurry
        addChild(effects)
        if next.leafy {
            addChild(leaves)
            leaves.start(next)
            return
        }
        switch next {
        default: textures = [Paint.texture(SeasonArt.mote(next, color: 0xffda62))]
        }
    }

    private func addMote(in size: CGSize) {
        let node = SKSpriteNode(texture: textures.randomElement()!)
        node.position = CGPoint(x: .random(in: 0...size.width), y: .random(in: 0...size.height))
        let depth = CGFloat.random(in: 0.5...1)
        node.alpha = depth * 0.96
        node.zPosition = depth
        let speed: CGFloat
        let diameter: CGFloat
        switch season {
        default: speed = -22; diameter = 27
        }
        node.size = CGSize(width: diameter * depth, height: diameter * depth)
        addChild(node)
        motes.append(Mote(node: node, speed: speed * depth, phase: .random(in: 0...6.28)))
    }

    func step(_ dt: CGFloat, world: SnowScene) {
        if season.leafy { leaves.step(dt, world: world); return }
        let settings = world.settings
        let size = world.size
        let density: CGFloat = season == .summer ? 135 : 240
        let target = settings.paused ? 0 : min(1500, Int(density * settings.amount * size.width * size.height / 1_500_000))
        while motes.count > target { motes.removeLast().node.removeFromParent() }
        for _ in 0..<min(32, target - motes.count) { addMote(in: size) }
        let mouse = world.cursor
        let breeze = settings.cursorBreeze
        let wind = world.windNow
        let rate = CGFloat(settings.fallSpeed)
        let scale = CGFloat(settings.flakeSize)
        var roomForImpacts = max(0, 60 - effects.children.count)
        for i in motes.indices {
            var m = motes[i]
            let node = m.node
            var p = node.position
            let oldY = p.y
            m.phase += dt * (1.3 + abs(m.speed) * 0.015)
            let wave = sin(m.phase)
            let dx = mouse.x - p.x, dy = mouse.y - p.y
            let near = breeze && dx * dx + dy * dy < 125 * 125
            let speed = m.speed * rate
            var vx = wind
            var vy = -speed
            switch season {
            case .summer:
                vx = wind * 0.24 + wave * 28
                vy += cos(m.phase * 0.61) * 22
                if near {
                    vx = dx * 1.2 + wave * 45
                    vy = dy * 1.2 + cos(m.phase) * 45
                }
                node.alpha = 0.62 + 0.36 * wave
            case .winter, .spring, .autumn, .rain: break
            }
            let stirred = world.air.flow(at: p)
            vx += stirred.dx * 0.8
            vy += stirred.dy * 0.8
            node.yScale = scale
            node.xScale = scale
            p.x += vx * dt
            p.y += vy * dt
            if p.x < -16 { p.x = size.width + 16 }
            if p.x > size.width + 16 { p.x = -16 }
            if season != .summer, p.y < oldY, let land = world.landing(from: oldY, to: p.y, x: p.x) {
                if settings.accumulate { world.collect(at: p.x, on: land.id) }
                if roomForImpacts > 0 {
                    roomForImpacts -= 1
                    touch(CGPoint(x: p.x, y: land.y + 2), texture: node.texture!, size: node.size.width * scale)
                }
                p.y = size.height + 20
                p.x = .random(in: 0...size.width)
            } else if p.y > size.height + 24 || p.y < -24 {
                p.y = season == .summer ? -12 : size.height + 12
                p.x = .random(in: 0...size.width)
            }
            node.position = p
            motes[i] = m
        }
    }

    private func touch(_ point: CGPoint, texture: SKTexture, size: CGFloat) {
        let node = SKSpriteNode(texture: texture, size: CGSize(width: size, height: size * 0.6))
        node.position = point
        node.zRotation = .random(in: -0.45...0.45)
        effects.addChild(node)
        let duration = 1.8
        node.run(.sequence([.group([.scale(to: 1, duration: duration), .fadeOut(withDuration: duration)]), .removeFromParent()]))
    }

    func burst(at point: CGPoint, count: Int, world: SnowScene? = nil) {
        if season.leafy { leaves.burst(at: point, count: count, world: world); return }
        guard season == .summer, effects.children.count < 100 else { return }
        let n = min(12, count)
        for i in 0..<n {
            let angle = CGFloat(i) * 2 * .pi / CGFloat(n)
            let sprite = SKSpriteNode(texture: textures.randomElement()!, size: CGSize(width: 16, height: 16))
            sprite.position = point
            sprite.zRotation = -angle
            effects.addChild(sprite)
            let radius = CGFloat.random(in: 18...49)
            let move = SKAction.moveBy(x: sin(angle) * radius, y: abs(cos(angle)) * radius, duration: 0.38)
            move.timingMode = .easeOut
            let fade = SKAction.group([SKAction.fadeOut(withDuration: 0.55), .moveBy(x: 0, y: -20, duration: 0.55)])
            sprite.run(.sequence([move, fade, .removeFromParent()]))
        }
    }
}
