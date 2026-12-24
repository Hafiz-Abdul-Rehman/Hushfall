
extension SnowScene {
    func filmPlace(_ list: [WinInfo]) { pollIn = 1e6; fightIn = 1e6; idleCheckIn = 1e6; place(list) }
    func filmAdd(_ f: Critter) { critters[f.kind] = f; addChild(f.root) }
    /// Only the falling snow: the letters bring their own.
    func filmBare() { piles.values.forEach { $0.node.isHidden = true }; floorPile.node.isHidden = true }
    var filmCast: [Kind: Critter] { critters }
    /// Snow that has been falling for a while already.
    func filmSettle(floor: CGFloat, windows: CGFloat) {
        for _ in 0..<40 { floorPile.grow(floor / 40); piles.values.forEach { $0.grow(windows / 40) } }
        floorPile.relax(passes: 1); piles.values.forEach { $0.relax(passes: 1) }
        for p in [floorPile!] + Array(piles.values) { p.render(season: .winter) }
    }
    func filmBall(_ x: CGFloat, _ r: CGFloat) { let b = RollBall(surface: 0, lx: x, r: r); rolls.append(b); addChild(b.node) }
    var filmBalls: String { "rolls " + rolls.map { "\(Int($0.p.x)):\(Int($0.r))" }.joined(separator: " ") + " men " + men.map { "\(Int($0.foot.x)):\($0.balls.count)" }.joined(separator: " ") }
}
