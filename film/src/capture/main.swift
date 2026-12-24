import AppKit
import SpriteKit

// cap <take> <wallpaper.png> <out folder> [still second...]   without seconds the whole take goes to <out>/<take>.mkv
setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments, name = args[1], out = args[3], stills = args.dropFirst(4).compactMap(Double.init)
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: ProcessInfo.processInfo.environment["GUMMY"]!) as CFURL, .process, nil)
let S = SnowSettings.shared
S.season = .winter; S.amount = 0.42; S.wind = 0.1; S.friendsOn = true; S.friendSize = 1.7; S.storm = false; S.paused = false; S.kiteUsed = true; S.accumulate = true; S.lightning = true; S.sound = true; S.cursorBreeze = true
for k in [\SnowSettings.showButton, \.showPebble, \.showPuff, \.showMaple, \.showMochi] as [ReferenceWritableKeyPath<SnowSettings, Bool>] { S[keyPath: k] = true }

struct Take {
    var length: Double, frame = CGRect(x: 330, y: 272, width: 540, height: 316), clock = "3:42 PM", warm = 240, floor: CGFloat = 16, shelf: CGFloat = 9, cast: [(Kind, CGFloat, UInt32)] = [], hand: Hand?
    var begin: (Desktop) -> Void = { _ in }, tick: (Desktop, Double) -> Void = { _, _ in }
}
var done = Set<String>()
/// Something that happens once, at a moment of the take.
func at(_ t: Double, _ now: Double, _ id: String, _ f: () -> Void) { if now >= t, done.insert(id).inserted { f() } }

let beat = 60.0 / 84
// who comes when, and where: a letter, or (-1) the snow beside the first one
let who: [(Kind, Int)] = [(.puff, 2), (.button, -1), (.mochi, 5), (.pebble, 4), (.maple, 7)]
var tall: CGFloat = 1, pull: CGFloat = 950
func place(_ q: Title, _ n: Int) -> CGPoint {
    if n < 0 { let x = q.plan.letters[0][0] + q.size * 0.07 - 30 * tall; return CGPoint(x: x, y: q.plan.ground[Int(x)] - 5) }
    let s = q.plan.spots[n]; return CGPoint(x: n == 7 ? (s[0] + q.plan.spots[6][0]) / 2 : n == 4 ? s[0] + q.size * 0.05 : s[0], y: s[1] - q.size * 0.012)
}
func title(_ d: Desktop, _ tag: String, _ wall: CGRect, _ size: CGFloat, _ scale: CGFloat) {
    let q = Title(out, tag, wall: wall, size: size); d.title = q; tall = scale
    d.windows = who.enumerated().map { i, w in let s = place(q, w.1); return WinInfo(id: UInt32(500 + i), frame: CGRect(x: s.x - 30, y: s.y - 40, width: 60, height: 40)) }
}
/// One on every beat, from the second.
func titleTick(_ d: Desktop, _ t: Double) {
    let q = d.title!, c = d.scene.filmCast; q.t = t; if let b = c[.button] { q.stands = CGPoint(x: b.x, y: b.y) }
    for (i, w) in who.enumerated() {
        // from above the picture, let go early enough to touch down on the beat
        let s = place(q, w.1), land = beat * Double(i + 2), top: CGFloat = 716, fall = Double((-40 + sqrt(1600 + 2 * pull * (top + 40 - s.y))) / pull)
        at(land - fall, t, "drop\(i)") { let f = Critter(kind: w.0, z: 60 + CGFloat(i) * 20); f.scaleK = tall; d.scene.filmAdd(f); f.film(drop: s.x, from: top) }
        if t > land - fall + 0.1, let f = c[w.0], f.onGround { at(0, t, "land\(i)") { print(w.0, "lands", t, "beat", land); if w.1 >= 0 { q.dips[w.1] = t } } }
    }
    at(beat * 7.6, t, "hi") { c[.puff]?.film(.wave, 1.6) }; at(beat * 9, t, "z1") { c[.mochi]?.film(nap: ()) }; at(beat * 10, t, "z2") { c[.pebble]?.film(nap: ()) }
}

let takes: [String: Take] = [
    // the empty letter, and snow where there should be none
    "blank": Take(length: 11, floor: 13, shelf: 6, hand: nil, tick: { d, t in
        let c = d.scene.filmCast
        at(0.96, t, "in") { let p = Critter(kind: .puff, z: 80); p.scaleK = 1.7; d.scene.filmAdd(p); p.film(drop: 720, from: 720) }
        at(2.45, t, "go") { c[.puff]?.film(to: 575) }
        at(4.9, t, "look") { c[.puff]?.film(face: -1); c[.puff]?.film(.catchFlake, 3) }
    }),
    "snowman": Take(length: 9, clock: "4:05 PM", floor: 24, shelf: 11, cast: [(.button, 818, 0), (.mochi, 935, 0)],
        hand: Hand([(0, 250, 60), (0.7, 262, 14), (2.9, 640, 15), (3.7, 610, 100), (9, 596, 118)]),
        begin: { d in d.scene.filmBall(668, 25) }, tick: { d, t in
            let c = d.scene.filmCast
            at(3.7, t, "yay") { c[.button]?.film(face: -1); c[.button]?.film(.cheer, 1.3); c[.mochi]?.film(face: -1); c[.mochi]?.film(.laugh, 2) }
            at(5.4, t, "near") { c[.button]?.film(to: 768) }
        }),
    "globe": Take(length: 8, clock: "4:31 PM", cast: [(.maple, 400, 0), (.pebble, 560, 3876)],
        hand: Hand([(0, 760, 420), (0.9, 1002, 733), (1.35, 1002, 733), (2.2, 1068, 350), (2.9, 1068, 350), (3.7, 1000, 200), (4.3, 780, 60), (5.1, 330, 95), (5.7, 210, 60), (6.6, 560, 70), (8, 640, 120)]),
        tick: { d, t in
            if d.menu == nil { d.openMenu() }
            let e = max(0, min(1, (t - 1.15) / 0.16)) * (1 - max(0, min(1, (t - 3.75) / 0.2)))
            d.menu!.open = CGFloat(e)
            at(2.45, t, "pick") { d.menu!.scene.pick(.autumn) }
        }),
    // the whole shelf, a season to every other beat
    "seasons": Take(length: 8.4, clock: "4:31 PM", cast: [(.maple, 400, 0), (.pebble, 560, 3876)],
        hand: Hand([(0, 940, 372), (0.62, 959, 350), (1.45, 959, 350), (2.02, 1014, 350), (2.9, 1014, 350), (3.45, 1068, 350), (4.3, 1068, 350), (4.95, 900, 120), (5.6, 330, 95), (6.1, 210, 60), (6.9, 560, 70), (8.4, 640, 120)]),
        begin: { d in d.openMenu() },
        tick: { d, t in
            d.menu!.open = CGFloat(1 - max(0, min(1, (t - 4.65) / 0.18)))
            at(beat, t, "1") { d.menu!.scene.pick(.spring) }; at(3 * beat, t, "2") { d.menu!.scene.pick(.summer) }; at(5 * beat, t, "3") { d.menu!.scene.pick(.autumn) }
        }),
    // the name
    "title": Take(length: 8.8, warm: 200, floor: 0, hand: nil, begin: { d in title(d, "title", CGRect(x: 0, y: 0, width: 1200, height: 750), 176, 1.45) }, tick: titleTick),
    "titletall": Take(length: 8.8, warm: 200, floor: 0, hand: nil, begin: { d in title(d, "titletall", CGRect(x: 40, y: 108, width: 1056, height: 660), 79, 0.86) }, tick: titleTick),
    "storm": Take(length: 7, clock: "5:16 PM", cast: [(.maple, 470, 3876), (.pebble, 640, 3876), (.puff, 1010, 0)], hand: nil,
        begin: { d in S.season = .rain; S.storm = true; d.symbol = "cloud.bolt.rain.fill"; for _ in 0..<540 { d.step(draw: false) } },
        tick: { d, t in
            at(1.7, t, "far") { Storm.shared.strike(.init(x: 0.72, distance: 0.75, forked: false)) }
            at(3.3, t, "near") { Storm.shared.strike(.init(x: 0.13, distance: 0, forked: true)) }
            at(3.55, t, "jump") { for k in [Kind.maple, .puff] { d.scene.filmCast[k]?.startle(from: 100) } }
        }),
    "night": Take(length: 17, clock: "8:20 PM", floor: 24, shelf: 13, cast: [(.pebble, 388, 3876), (.puff, 473, 3876), (.maple, 575, 3876), (.mochi, 676, 3876), (.button, 768, 3876)], hand: nil,
        begin: { d in S.amount = 0.5 },
        tick: { d, t in
            let line = "It snowed today.", beats: [Double] = [1.2, 1.38, 1.62, 1.95, 2.1, 2.24, 2.46, 2.6, 2.76, 3.08, 3.24, 3.36, 3.55, 3.7, 3.86, 4.3]
            let n = beats.filter { $0 <= t }.count; d.text = "Dear Nana,\n" + line.prefix(n); d.caret = true
            let c = d.scene.filmCast
            at(2.0, t, "m") { c[.maple]?.film(.wave, 1.5) }
            at(5.0, t, "a") { c[.puff]?.film(nap: ()) }; at(6.2, t, "b") { c[.mochi]?.film(nap: ()) }; at(7.4, t, "c") { c[.pebble]?.film(nap: ()) }; at(8.8, t, "d") { c[.maple]?.film(nap: ()) }; at(10.5, t, "e") { c[.button]?.film(nap: ()) }
        }),
]
let take = takes[name]!
let picture = NSImage(contentsOfFile: args[2])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
// the wallpaper fills the screen the way a wallpaper does
let W = Desktop.size, fit = max(W.width / CGFloat(picture.width), W.height / CGFloat(picture.height)), part = CGSize(width: W.width / fit, height: W.height / fit)
let wall = picture.cropping(to: CGRect(x: (CGFloat(picture.width) - part.width) / 2, y: (CGFloat(picture.height) - part.height) / 2, width: part.width, height: part.height))!
let d = Desktop(wall: wall, frame: take.frame); d.clock = take.clock
d.step(draw: false); d.step(draw: false)
if take.floor > 0, name != "storm" { d.scene.filmSettle(floor: take.floor, windows: take.shelf) }
for (i, c) in take.cast.enumerated() { let f = Critter(kind: c.0, z: 60 + CGFloat(i) * 20); f.scaleK = 1.7; d.scene.filmAdd(f); f.film(drop: c.1, from: c.2 == 0 ? 120 : take.frame.maxY + 40) }
take.begin(d)
for _ in 0..<take.warm { d.step(draw: false) }
for _ in 0..<30 { d.step() }
if name == "globe" { S.wind = 0.14 }

var pipe: Pipe?, coder: Process?
let px = (w: d.ctx.width, h: d.ctx.height)
if stills.isEmpty {
    let p = Process(), i = Pipe(); p.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
    p.arguments = ["-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(px.w)x\(px.h)", "-r", "30", "-i", "-", "-c:v", "libx264", "-preset", "veryfast", "-crf", "13", "-pix_fmt", "yuv444p", "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "-vf", "scale=out_color_matrix=bt709:out_range=tv", "\(out)/\(name).mkv"]
    p.standardInput = i; try! p.run(); pipe = i; coder = p
}
var light: [String] = [], left = stills
for f in 0..<Int(take.length * 30) {
    for half in 0..<2 {
        let t = Double(f) / 30 + Double(half) / 60
        if let h = take.hand { Film.pointer = h.at(t); Film.buttons = h.isDown(t) ? 1 : 0 }
        take.tick(d, t)
        if let m = d.menu, m.open > 0.5 { let s = StageScene.full; m.scene.film(CGPoint(x: Film.pointer.x - (Desktop.icon.x - s.width / 2), y: Film.pointer.y - (Desktop.top - 12 - s.height))) }
        d.step()
    }
    let t = Double(f) / 30
    light.append(String(format: "%.3f", d.scene.flash))
    if stills.isEmpty {
        let c = d.paint(pointer: take.hand != nil)
        try! pipe!.fileHandleForWriting.write(contentsOf: Data(bytesNoCopy: c.data!, count: px.w * px.h * 4, deallocator: .none))
    } else if let next = left.first, t >= next {
        left.removeFirst(); let c = d.paint(pointer: take.hand != nil)
        try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name)-\(String(format: "%04.1f", t)).png"))
        print(name, t, d.scene.filmBalls, d.scene.filmCast.values.map { "\($0.kind) \(Int($0.x)),\(Int($0.y)) \($0.mode)" })
        if left.isEmpty { exit(0) }
    }
}
if stills.isEmpty { try! pipe!.fileHandleForWriting.close(); coder!.waitUntilExit(); try! light.joined(separator: "\n").write(toFile: "\(out)/\(name).flash", atomically: true, encoding: .utf8); print(name, "saved") }
exit(0)
