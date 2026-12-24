import AppKit
import SpriteKit
import SwiftUI

/// What the film decides in place of a person at the Mac: where the pointer is and what time it is.
enum Film {
    static var pointer = CGPoint(x: -999, y: -999), buttons = 0, scale: CGFloat = 3, clock: Double = 100, drawing = 0
    static var dice = SeededRNG(11)
}
func CACurrentMediaTime() -> CFTimeInterval { Film.clock }
// every take comes out the same each time
struct Dice: RandomNumberGenerator { mutating func next() -> UInt64 { let a = UInt64(Film.dice.unit() * 4294967295), b = UInt64(Film.dice.unit() * 4294967295); return a << 32 | b } }
extension CGFloat { static func random(in r: ClosedRange<CGFloat>) -> CGFloat { r.lowerBound + (r.upperBound - r.lowerBound) * Film.dice.unit() } }
extension Double { static func random(in r: ClosedRange<Double>) -> Double { r.lowerBound + (r.upperBound - r.lowerBound) * Double(Film.dice.unit()) } }
extension Int {
    static func random(in r: Range<Int>) -> Int { var d = Dice(); return Int.random(in: r, using: &d) }
    static func random(in r: ClosedRange<Int>) -> Int { var d = Dice(); return Int.random(in: r, using: &d) }
}
extension Bool { static func random() -> Bool { Film.dice.unit() < 0.5 } }
extension Array { func randomElement() -> Element? { var d = Dice(); return randomElement(using: &d) } }

/// The pointer, moved the way a hand moves it: slow out, slow in, never quite straight.
struct Hand {
    struct Key { let t: Double, p: CGPoint, down: Bool }
    var keys: [Key]
    init(_ k: [(Double, CGFloat, CGFloat)], down: [ClosedRange<Double>] = []) { keys = k.map { Key(t: $0.0, p: CGPoint(x: $0.1, y: $0.2), down: false) }; press = down }
    let press: [ClosedRange<Double>]
    func at(_ t: Double) -> CGPoint {
        guard let i = keys.lastIndex(where: { $0.t <= t }) else { return keys.first?.p ?? CGPoint(x: -999, y: -999) }
        guard i + 1 < keys.count else { return keys[i].p }
        let a = keys[i], b = keys[i + 1], u = (t - a.t) / (b.t - a.t), e = CGFloat(u * u * u * (u * (u * 6 - 15) + 10))
        let dx = b.p.x - a.p.x, dy = b.p.y - a.p.y, bow = sin(.pi * e) * 0.05
        return CGPoint(x: a.p.x + dx * e - dy * bow, y: a.p.y + dy * e + dx * bow)
    }
    func isDown(_ t: Double) -> Bool { press.contains { $0.contains(t) } }
}

final class LitWindow: NSWindow { override var isKeyWindow: Bool { true }; override var isMainWindow: Bool { true } }

/// The letter: a real window with a real text view in it.
final class Letter {
    let window: LitWindow, view: NSTextView
    private var shown: (String, Bool)?, image: CGImage?
    init(_ size: CGSize) {
        window = LitWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        let bar = window.frame.height - size.height
        window.setContentSize(CGSize(width: size.width, height: size.height - bar))
        window.title = "Untitled"; window.appearance = NSAppearance(named: .aqua); window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(srgbRed: 0.992, green: 0.978, blue: 0.949, alpha: 1)
        view = NSTextView(frame: window.contentView!.bounds); view.autoresizingMask = [.width, .height]
        view.drawsBackground = false; view.textContainerInset = CGSize(width: 38, height: 16); window.contentView!.addSubview(view)
    }
    func picture(_ text: String, caret: Bool) -> CGImage {
        if let shown, shown == (text, caret), let image { return image }
        let style = NSMutableParagraphStyle(); style.lineSpacing = 9
        view.textStorage!.setAttributedString(NSAttributedString(string: text, attributes: [.font: Lettering.font(35, 500), .foregroundColor: NSColor(srgbRed: 0.18, green: 0.20, blue: 0.30, alpha: 1), .paragraphStyle: style]))
        let frame = window.contentView!.superview!, k = Film.scale
        frame.layoutSubtreeIfNeeded()
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(frame.bounds.width * k), pixelsHigh: Int(frame.bounds.height * k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = frame.bounds.size
        frame.cacheDisplay(in: frame.bounds, to: rep)
        // the window is not on any screen, so macOS leaves its three buttons grey: colour them as they are in front
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for (b, c) in [(NSWindow.ButtonType.closeButton, 0xff5f57), (.miniaturizeButton, 0xfebc2e), (.zoomButton, 0x28c840)] as [(NSWindow.ButtonType, UInt32)] {
            let n = window.standardWindowButton(b)!, q = n.convert(n.bounds, to: frame), y = frame.isFlipped ? frame.bounds.height - q.midY : q.midY
            Toy.color(c).setFill(); NSBezierPath(ovalIn: CGRect(x: q.midX - 6.6, y: y - 6.6, width: 13.2, height: 13.2)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        if caret {
            let m = view.layoutManager!, n = m.numberOfGlyphs; m.ensureLayout(for: view.textContainer!)
            var r = n > 0 && !text.hasSuffix("\n") ? m.boundingRect(forGlyphRange: NSRange(location: n - 1, length: 1), in: view.textContainer!) : m.extraLineFragmentRect
            if n > 0 && !text.hasSuffix("\n") { r.origin.x = r.maxX }
            let o = view.textContainerOrigin, p = view.convert(CGPoint(x: r.minX + o.x + 1, y: r.minY + o.y + 2), to: frame), ctx = NSGraphicsContext(bitmapImageRep: rep)!
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
            NSColor(srgbRed: 0.88, green: 0.38, blue: 0.24, alpha: 1).setFill()
            let y = frame.isFlipped ? frame.bounds.height - p.y - 37 : p.y - 37
            NSBezierPath(roundedRect: CGRect(x: p.x, y: y, width: 2.4, height: 36), xRadius: 1.2, yRadius: 1.2).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        shown = (text, caret); image = rep.cgImage; return image!
    }
}

/// A Mac's screen, 1200 by 750 points, with Hushfall running on it.
final class Desktop {
    static let size = CGSize(width: 1200, height: 750), top: CGFloat = 724
    let scene = SnowScene(size: Desktop.size), front = FriendOverlayScene(), behind: Canvas, before: Canvas
    let host = NSPanel(contentRect: CGRect(origin: .zero, size: Desktop.size), styleMask: [.borderless], backing: .buffered, defer: true)
    let letter: Letter, frame: CGRect, wall: CGImage, ctx: CGContext
    var text = "Dear Nana,\n", caret = true, menu: (stage: Canvas, scene: StageScene, cover: NSView, open: CGFloat)?
    var time: Double = 1, pictures: CGImage?, menuBar: CGImage?
    var symbol = "snowflake"

    var title: Title?, windows: [WinInfo]?
    init(wall: CGImage, frame: CGRect) {
        self.wall = wall; self.frame = frame; letter = Letter(frame.size)
        scene.panel = host; scene.ceiling = Desktop.top
        front.world = scene; front.size = Desktop.size; front.backgroundColor = .clear; scene.fx = front
        let f = Flurry(tiles: SnowScene.flakeArt()); scene.flurry = f; scene.begin()
        behind = Canvas(frame: CGRect(origin: .zero, size: Desktop.size), scene: scene); behind.flurry = f
        before = Canvas(frame: CGRect(origin: .zero, size: Desktop.size), scene: front)
        let k = Film.scale
        ctx = CGContext(data: nil, width: Int(Desktop.size.width * k), height: Int(Desktop.size.height * k), bitsPerComponent: 8, bytesPerRow: Int(Desktop.size.width * k) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        ctx.scaleBy(x: k, y: k); ctx.interpolationQuality = .high
    }
    func step(draw: Bool = true) {
        time += 1 / 60; Film.clock += 1 / 60
        scene.filmPlace(windows ?? [WinInfo(id: 3876, frame: frame)])
        if title != nil { scene.filmBare() }
        behind.tick(time); before.tick(time)
        menu?.stage.tick(time)
        // wait for the friends' own pictures, so nobody is ever a frame late
        let limit = Date() + (draw ? 1.5 : 0.003)
        repeat { RunLoop.main.run(until: Date() + 0.001) } while Film.drawing > 0 && Date() < limit
    }
    private func box(_ r: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil) }
    func bar() -> CGImage {
        if let menuBar { return menuBar }
        let k = Film.scale, s = CGSize(width: Desktop.size.width, height: 26), im = NSImage(size: s)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(s.width * k), pixelsHigh: Int(s.height * k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!; rep.size = s; _ = im
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        func put(_ t: String, _ x: CGFloat, bold: Bool = false, right: Bool = false) { let a = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: 13.5, weight: bold ? .bold : .medium), .foregroundColor: NSColor(white: 1, alpha: 0.95)]); a.draw(at: CGPoint(x: right ? x - a.size().width : x, y: 4.5)) }
        func icon(_ n: String, _ x: CGFloat, _ size: CGFloat = 14) { let c = NSImage.SymbolConfiguration(pointSize: size, weight: .medium).applying(.init(paletteColors: [NSColor(white: 1, alpha: 0.95)])); let i = NSImage(systemSymbolName: n, accessibilityDescription: nil)!.withSymbolConfiguration(c)!; i.draw(at: CGPoint(x: x - i.size.width / 2, y: 13 - i.size.height / 2), from: .zero, operation: .sourceOver, fraction: 1) }
        put("Letter", 22, bold: true); put("File", 84); put("Edit", 124); put("Format", 166); put("View", 226)
        icon(symbol, Desktop.icon.x); icon("wifi", 1040); icon("battery.75percent", 1074, 15)
        put(clock, 1182, right: true)
        NSGraphicsContext.restoreGraphicsState(); menuBar = rep.cgImage; return menuBar!
    }
    var clock = "3:42 PM" { didSet { if clock != oldValue { menuBar = nil } } }
    static let icon = CGPoint(x: 1002, y: 737)

    func paint(pointer: Bool) -> CGContext {
        let all = CGRect(origin: .zero, size: Desktop.size)
        if let title { title.paint(self, all); return ctx }
        ctx.setBlendMode(.copy); ctx.draw(wall, in: all); ctx.setBlendMode(.normal)
        ctx.draw(behind.snapshot()!, in: all)
        ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: -14 * Film.scale), blur: 40 * Film.scale, color: CGColor(gray: 0, alpha: 0.42)); ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        // the shadow falls from the lower part, so it never dirties the snow lying on top
        ctx.addPath(box(frame.insetBy(dx: 4, dy: 8), 12)); ctx.fillPath(); ctx.restoreGState()
        ctx.saveGState(); ctx.addPath(box(frame, 12)); ctx.clip(); ctx.draw(letter.picture(text, caret: caret && Int((time / 0.55).rounded(.down)) % 2 == 0), in: frame); ctx.restoreGState()
        ctx.draw(before.snapshot()!, in: all)
        ctx.setFillColor(CGColor(srgbRed: 0.05, green: 0.08, blue: 0.16, alpha: 0.26)); ctx.fill(CGRect(x: 0, y: Desktop.top, width: Desktop.size.width, height: 26))
        ctx.draw(bar(), in: CGRect(x: 0, y: Desktop.top, width: Desktop.size.width, height: 26))
        if let m = menu, m.open > 0.01 {
            let s = StageScene.full, r = CGRect(x: Desktop.icon.x - s.width / 2, y: Desktop.top - 12 - s.height, width: s.width, height: s.height), k = Film.scale
            ctx.saveGState(); ctx.setAlpha(m.open); ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            let shape = CGMutablePath(); shape.addPath(box(r, 14)); shape.move(to: CGPoint(x: r.midX - 12, y: r.maxY - 1)); shape.addQuadCurve(to: CGPoint(x: r.midX, y: r.maxY + 10), control: CGPoint(x: r.midX - 4, y: r.maxY + 1)); shape.addQuadCurve(to: CGPoint(x: r.midX + 12, y: r.maxY - 1), control: CGPoint(x: r.midX + 4, y: r.maxY + 1)); shape.closeSubpath()
            let stage = m.stage.snapshot()!, one = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            one.draw(stage.cropping(to: CGRect(x: stage.width / 2 - 20, y: 4, width: 40, height: 8))!, in: CGRect(x: 0, y: 0, width: 1, height: 1)); let q = one.data!.bindMemory(to: UInt8.self, capacity: 4), skyTop = CGColor(srgbRed: CGFloat(q[0]) / 255, green: CGFloat(q[1]) / 255, blue: CGFloat(q[2]) / 255, alpha: 1)
            ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 30 * k, color: CGColor(gray: 0, alpha: 0.45)); ctx.setFillColor(skyTop); ctx.addPath(shape); ctx.fillPath(); ctx.restoreGState()
            ctx.addPath(shape); ctx.clip()
            ctx.draw(stage, in: r)
            let v = m.cover; v.layoutSubtreeIfNeeded()
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(s.width * k), pixelsHigh: Int(s.height * k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!; rep.size = s
            v.cacheDisplay(in: v.bounds, to: rep); ctx.draw(rep.cgImage!, in: r)
            ctx.endTransparencyLayer(); ctx.restoreGState()
        }
        if pointer {
            let c = NSCursor.arrow, im = c.image, z: CGFloat = 1.25, sz = CGSize(width: im.size.width * z, height: im.size.height * z)
            var rect = CGRect(origin: .zero, size: CGSize(width: 400, height: 400))
            if let cg = im.cgImage(forProposedRect: &rect, context: nil, hints: nil) { ctx.draw(cg, in: CGRect(x: Film.pointer.x - c.hotSpot.x * z, y: Film.pointer.y - sz.height + c.hotSpot.y * z, width: sz.width, height: sz.height)) }
        }
        return ctx
    }
    func openMenu() {
        let st = StageScene(size: StageScene.full), c = Canvas(frame: CGRect(origin: .zero, size: StageScene.full), scene: st), state = PanelState(); state.open = true
        st.film(CGPoint(x: -99, y: -99))
        let v = NSHostingView(rootView: ControlPanel(state: state, stage: st, onQuit: {})); v.frame = CGRect(origin: .zero, size: StageScene.full); v.appearance = NSAppearance(named: .darkAqua)
        let w = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: false); w.contentView = v; w.isOpaque = false; w.backgroundColor = .clear; keep.append(w)
        menu = (c, st, v, 0)
    }
    private var keep: [NSWindow] = []
}

/// The last scene: the name standing in the snow, and everybody on it.
final class Title {
    struct Plan: Decodable { let letters: [[CGFloat]], spots: [[CGFloat]], ground: [CGFloat] }
    let plan: Plan, letters: [CGImage], glow: CGImage, bank: CGImage, line: CGImage, url: CGImage, wall: CGRect, size: CGFloat
    var t: Double = -9, dips: [Int: Double] = [:], stands: CGPoint?
    init(_ folder: String, _ tag: String, wall: CGRect, size: CGFloat) {
        func im(_ n: String) -> CGImage { NSImage(contentsOfFile: "\(folder)/\(tag)-\(n).png")!.cgImage(forProposedRect: nil, context: nil, hints: nil)! }
        plan = try! JSONDecoder().decode(Plan.self, from: Data(contentsOf: URL(fileURLWithPath: "\(folder)/\(tag).json"))); letters = (0..<8).map { im("\($0)") }; glow = im("glow"); bank = im("bank"); line = im("line"); url = im("url"); self.wall = wall; self.size = size
    }
    private func ease(_ a: Double, _ b: Double) -> CGFloat { let u = CGFloat(max(0, min(1, (t - a) / (b - a)))); return u * u * (3 - 2 * u) }
    func paint(_ d: Desktop, _ all: CGRect) {
        let c = d.ctx, far = 1 + 0.016 * CGFloat(max(0, t)) / 8, near = 1 + 0.045 * CGFloat(max(0, t)) / 8, mid = CGPoint(x: 600, y: 360)
        func zoom(_ k: CGFloat, _ f: () -> Void) { c.saveGState(); c.translateBy(x: mid.x * (1 - k), y: mid.y * (1 - k)); c.scaleBy(x: k, y: k); f(); c.restoreGState() }
        c.setBlendMode(.copy); zoom(far) { c.draw(d.wall, in: wall) }; c.setBlendMode(.normal)
        c.draw(d.behind.snapshot()!, in: all)
        zoom(near) {
            c.saveGState(); c.setAlpha(ease(0.25, 1.5)); c.setBlendMode(.screen); c.draw(glow, in: all); c.restoreGState()
            for (i, r) in plan.letters.enumerated() {
                // up out of the snow, one after the other, a little too far and back
                let a = CGFloat(t - 0.06 - Double(i) * 0.055) / 0.62, up = a <= 0 ? 0 : 1 - exp(-6.2 * a) * cos(7.4 * a), q = t - (dips[i] ?? 99), dip = q > 0 ? -size * 0.055 * CGFloat(exp(-q * 9) * sin(q * 24)) : 0
                c.draw(letters[i], in: CGRect(x: r[0], y: r[1] - (1 - up) * (r[3] + 14) + dip, width: r[2], height: r[3]))
            }
            c.draw(bank, in: all)
            if let k = stands { let y = plan.ground[Int(k.x)] - 5, near = max(0, min(1, 1 - (k.y - y) / 90)); c.saveGState(); c.setFillColor(CGColor(srgbRed: 0.10, green: 0.17, blue: 0.34, alpha: 0.26 * near)); c.setShadow(offset: .zero, blur: 14, color: CGColor(srgbRed: 0.10, green: 0.17, blue: 0.34, alpha: 0.42 * near)); c.fillEllipse(in: CGRect(x: k.x - size * 0.17, y: y - 0.5, width: size * 0.38, height: 5)); c.restoreGState() }
        }
        c.saveGState(); zoom(near) { c.draw(d.before.snapshot()!, in: all) }; c.restoreGState()
        zoom(near) { for (im, a) in [(line, 4.75), (url, 5.4)] { let e = ease(a, a + 0.7); c.saveGState(); c.setAlpha(e); c.draw(im, in: all.offsetBy(dx: 0, dy: -7 * (1 - e))); c.restoreGState() } }
    }
}
