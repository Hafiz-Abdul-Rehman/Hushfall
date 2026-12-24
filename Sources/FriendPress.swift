import SpriteKit

/// Keep the original grab offset, and use only recent movement to distinguish a flick from a placement.
final class FriendPress {
    let friend: Critter
    let offset: CGPoint
    let startedInFront: Bool
    private let start: CGPoint
    private var samples: [(point: CGPoint, time: TimeInterval)]
    private(set) var dragging = false

    init(friend: Critter, point: CGPoint, time: TimeInterval, startedInFront: Bool) {
        self.friend = friend
        self.startedInFront = startedInFront
        start = point
        offset = CGPoint(x: point.x - friend.root.position.x, y: point.y - friend.root.position.y)
        samples = [(point, time)]
    }

    func sample(_ point: CGPoint, at time: TimeInterval) {
        if !dragging && hypot(point.x - start.x, point.y - start.y) >= 4 {
            dragging = true
            friend.pickUp()
        }
        samples.removeAll { time - $0.time > 0.105 }
        samples.append((point, time))
    }

    // A Space change or interrupted drag can swallow mouseUp. Never leave an overlay capturing clicks.
    var releaseOverdue: Bool {
        ProcessInfo.processInfo.systemUptime - (samples.last?.time ?? 0) > 0.2
    }

    var velocity: CGVector {
        guard let first = samples.first, let last = samples.last else { return .zero }
        let span = max(1.0 / 60, last.time - first.time)
        return CGVector(dx: (last.point.x - first.point.x) / span, dy: (last.point.y - first.point.y) / span)
    }
}

/// What is in front of every window: a friend in the hand, thrown snowballs, falling clumps.
final class FriendOverlayScene: SKScene {
    weak var world: SnowScene?
}
