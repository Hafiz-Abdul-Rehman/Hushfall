import AppKit
import ApplicationServices
import SpriteKit

// MARK: - Seeing the Dock and the desktop icons

/// Accessibility lets Hushfall read where the Dock items and desktop icons are (read-only).
enum AX {
    static var trusted: Bool { AXIsProcessTrusted() }
    static func ask() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }
    static func attr(_ e: AXUIElement, _ a: String) -> AnyObject? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
    }
    static func role(_ e: AXUIElement) -> String { attr(e, kAXRoleAttribute) as? String ?? "" }
    static func kids(_ e: AXUIElement) -> [AXUIElement] { attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
    /// Frame in AX space (top-left origin of the primary display).
    static func frame(_ e: AXUIElement) -> CGRect? {
        guard let p = attr(e, kAXPositionAttribute), let s = attr(e, kAXSizeAttribute) else { return nil }
        var pos = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &pos), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: pos, size: size)
    }
}

struct DockInfo: Equatable {
    var bar: CGRect          // scene coordinates
    var icons: [CGRect]      // scene coordinates (empty when not known)
}

/// Where the Dock is, when it is showing along the bottom.
enum DockTracker {
    private static var loggedDock = false
    static func current(screen: NSScreen) -> DockInfo? {
        let H = screen.frame.height
        let dockH = screen.visibleFrame.minY - screen.frame.minY
        // hidden (auto-hide) or on the side: no shelf to snow on
        guard dockH > 20, screen.visibleFrame.minX == screen.frame.minX, screen.visibleFrame.maxX == screen.frame.maxX else { return nil }
        if AX.trusted, let exact = fromAX(screenHeight: H) { return exact }
        if AX.trusted { Diag.note("dock: trusted but no AXList found") }
        return estimate(screen: screen, dockH: dockH)
    }

    private static func fromAX(screenHeight H: CGFloat) -> DockInfo? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        guard let list = AX.kids(root).first(where: { AX.role($0) == "AXList" }), let lf = AX.frame(list) else { return nil }
        let icons = AX.kids(list).compactMap { k -> CGRect? in
            guard AX.role(k) == "AXDockItem", let f = AX.frame(k), f.width > 8 else { return nil }
            let sub = AX.attr(k, kAXSubroleAttribute) as? String ?? ""
            if sub.contains("Separator") { return nil }
            // the icon sits low in its item, just above the running-app dot
            let side = f.width * 0.86
            let cy = f.maxY - f.width * 0.53
            let r = CGRect(x: f.midX - side / 2, y: cy - side / 2, width: side, height: side)
            return CGRect(x: r.minX, y: H - r.maxY, width: r.width, height: r.height)
        }
        // the visible glass: from the bottom of the items to a little above the icon tiles
        // only real items (dividers are thin and would throw the measurement off)
        let items = AX.kids(list).filter { !((AX.attr($0, kAXSubroleAttribute) as? String ?? "").contains("Separator")) }
            .compactMap { AX.frame($0) }.filter { $0.width > 20 }
        let itemBottom = items.map { $0.maxY }.max() ?? lf.maxY
        // the glass begins right at the top of the item columns
        let glassTop = (items.map { $0.minY }.min() ?? lf.minY) - 1
        let barAX = CGRect(x: lf.minX - 8, y: glassTop, width: lf.width + 16, height: itemBottom + 3 - glassTop)
        if !loggedDock {
            loggedDock = true
            let raw = AX.kids(list).prefix(3).compactMap { AX.frame($0) }
            Diag.note("dock AX list \(lf), items \(AX.kids(list).count), first frames \(raw)")
        }
        return DockInfo(bar: CGRect(x: barAX.minX, y: H - barAX.maxY, width: barAX.width, height: barAX.height), icons: icons)
    }

    /// Without Accessibility, a close guess from the Dock's own settings.
    private static func estimate(screen: NSScreen, dockH: CGFloat) -> DockInfo {
        let d = UserDefaults(suiteName: "com.apple.dock")
        var tile = CGFloat(d?.double(forKey: "tilesize") ?? 0)
        if tile < 16 { tile = 48 }
        let persistent = (d?.array(forKey: "persistent-apps") as? [[String: Any]]) ?? []
        let ids = Set(persistent.compactMap { ($0["tile-data"] as? [String: Any])?["bundle-identifier"] as? String })
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != "com.apple.finder" && !ids.contains($0.bundleIdentifier ?? "")
        }.count
        let others = (d?.array(forKey: "persistent-others") ?? []).count
        let showRecents = d?.object(forKey: "show-recents") as? Bool ?? true
        let recents = showRecents ? min(3, (d?.array(forKey: "recent-apps") ?? []).count) : 0
        // calibrated against a real Dock: each tile is its icon plus ~12pt, a ~25pt divider, ~15pt padding at each end
        let items = 1 + persistent.count + running + recents + others + 1
        let pitch = tile + 12
        let w = CGFloat(items) * pitch + 25 + (recents > 0 ? 25 : 0) + 30
        let barH = dockH - 6
        let bar = CGRect(x: (screen.frame.width - w) / 2, y: 3, width: w, height: barH)
        // where each icon should sit, walking left to right past the dividers
        var icons: [CGRect] = []
        var x = bar.minX + 15
        let side = tile * 0.86
        func place(_ n: Int) {
            for _ in 0..<n {
                icons.append(CGRect(x: x + pitch / 2 - side / 2, y: bar.midY - side / 2, width: side, height: side))
                x += pitch
            }
        }
        place(1 + persistent.count + running)
        if recents > 0 { x += 25; place(recents) }
        x += 25
        place(others + 1)
        _ = icons   // a guess is never good enough to put ice on: icons only come from Accessibility
        return DockInfo(bar: bar, icons: [])
    }
}

/// Where the icons on the desktop are (needs Accessibility).
/// A tiny diagnostic log at ~/Library/Logs/Hushfall.log (no personal data: counts and roles only).
enum Diag {
    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Hushfall.log")
    static func note(_ s: String) {
        let line = "\(Date()) \(s)\n"
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { try? line.write(to: url, atomically: true, encoding: .utf8) }
    }
}

enum DesktopIcons {
    private static var logged = false
    static func current(screenHeight H: CGFloat) -> [String: CGRect] {
        guard AX.trusted, let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else { return [:] }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        var out: [String: CGRect] = [:]
        func walk(_ e: AXUIElement, _ depth: Int) {
            for k in AX.kids(e) {
                let r = AX.role(k)
                if r == "AXWindow" || r == "AXMenuBar" { continue }   // only the desktop, never Finder windows or menus
                if r == "AXImage", let f = AX.frame(k), f.width > 16, f.width < 260 {
                    if !logged && out.count < 3 { Diag.note("desktop icon AX frame \(f)") }
                    let name = AX.attr(k, kAXTitleAttribute) as? String ?? AX.attr(k, kAXDescriptionAttribute) as? String ?? "\(f.minX),\(f.minY)"
                    // Finder reports the icon picture itself (the name label is separate)
                    let side = min(f.width, f.height) * 0.96
                    let icon = CGRect(x: f.midX - side / 2, y: f.minY + (min(f.width, f.height) - side) / 2, width: side, height: side)
                    out[name] = CGRect(x: icon.minX, y: H - icon.maxY, width: icon.width, height: icon.height)
                } else if depth < 4 {
                    walk(k, depth + 1)
                }
            }
        }
        walk(root, 0)
        if !logged {
            logged = true
            var roles: [String: Int] = [:]
            func census(_ e: AXUIElement, _ d: Int) {
                for k in AX.kids(e) { roles["\(d):\(AX.role(k))", default: 0] += 1; if d < 4 && AX.role(k) != "AXWindow" { census(k, d + 1) } }
            }
            census(root, 0)
            Diag.note("desktop icons found: \(out.count); Finder tree: \(roles.sorted { $0.key < $1.key })")
        }
        return out
    }
}

// MARK: - Ice art

enum IceArt {
    private typealias P = Paint

    /// Frost that has crept in over an icon: feathery crystals thick at the edges, thinning to a clear,
    /// faintly icy middle, with a soft cold glow along the rim and a couple of twinkles.
    static func glaze(_ s: CGFloat) -> CGImage {
        let pad: CGFloat = 4
        let size = CGSize(width: s + pad * 2, height: s + pad * 2)
        return P.image(size, scale: 2) { ctx in
            let r = CGRect(x: pad, y: pad, width: s, height: s)
            let shape = P.rounded(r, s * 0.24)
            ctx.saveGState()
            ctx.addPath(shape)
            ctx.clip()
            // a breath of cold over the whole icon
            ctx.addPath(shape)
            ctx.setFillColor(P.c(0xe4f4ff, 0.1))
            ctx.fillPath()
            // soft rime glow hugging the edge
            ctx.addPath(shape)
            ctx.setStrokeColor(P.c(0xffffff, 0.3))
            ctx.setLineWidth(s * 0.16)
            ctx.setShadow(offset: .zero, blur: s * 0.14, color: P.c(0xf4fbff, 1))
            ctx.strokePath()
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            // feathery crystals, densest at the edges and corners
            var g = SeededRNG(UInt64(s * 13 + 5))
            ctx.setLineCap(.round)
            for _ in 0..<Int(s * 5) {
                let side = Int(g.range(0, 3.999))
                let t = g.range(0, 1)
                let depth = s * 0.34 * pow(g.unit(), 2.2)
                var p: CGPoint
                var inward: CGFloat
                switch side {
                case 0: p = CGPoint(x: r.minX + t * s, y: r.minY + depth); inward = .pi / 2
                case 1: p = CGPoint(x: r.minX + t * s, y: r.maxY - depth); inward = -.pi / 2
                case 2: p = CGPoint(x: r.minX + depth, y: r.minY + t * s); inward = 0
                default: p = CGPoint(x: r.maxX - depth, y: r.minY + t * s); inward = .pi
                }
                let fade = 1 - depth / (s * 0.34)
                let a = inward + g.range(-0.9, 0.9)
                let len = g.range(1.2, 3.6) * (0.6 + fade * 0.6)
                ctx.setStrokeColor(P.c(g.unit() < 0.7 ? 0xffffff : 0xcfeaff, 0.25 + 0.55 * fade))
                ctx.setLineWidth(g.range(0.35, 0.7))
                let q = CGPoint(x: p.x + cos(a) * len, y: p.y + sin(a) * len)
                ctx.move(to: p); ctx.addLine(to: q)
                // little side barbs make it read as frost, not scratches
                let m = CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2)
                ctx.move(to: m); ctx.addLine(to: CGPoint(x: m.x + cos(a + 0.8) * len * 0.45, y: m.y + sin(a + 0.8) * len * 0.45))
                ctx.move(to: m); ctx.addLine(to: CGPoint(x: m.x + cos(a - 0.8) * len * 0.45, y: m.y + sin(a - 0.8) * len * 0.45))
                ctx.strokePath()
            }
            ctx.restoreGState()
            for (x, y, k) in [(0.8, 0.82, 1.0), (0.2, 0.2, 0.7)] as [(CGFloat, CGFloat, CGFloat)] {
                star(ctx, CGPoint(x: r.minX + s * x, y: r.minY + s * y), s * 0.06 * k)
            }
        }
    }

    /// Frost over the whole Dock pill: an icy rim, crystals creeping in from every edge, thick fern frost in the corners.
    /// `corners` draws only the late-forming corner ferns (a second layer that fades in after the rim).
    static func pill(_ size: CGSize, corners: Bool) -> CGImage {
        let pad: CGFloat = 3
        return P.image(CGSize(width: size.width + pad * 2, height: size.height + pad * 2), scale: 2) { ctx in
            let r = CGRect(x: pad, y: pad, width: size.width, height: size.height)
            let rad = min(size.height * 0.4, 26)
            let shape = P.rounded(r, rad)
            ctx.saveGState()
            ctx.addPath(shape)
            ctx.clip()
            var g = SeededRNG(corners ? 91 : 17)
            ctx.setLineCap(.round)
            func crystal(_ p: CGPoint, _ a: CGFloat, _ len: CGFloat, _ alpha: CGFloat) {
                ctx.setStrokeColor(P.c(g.unit() < 0.7 ? 0xffffff : 0xcfeaff, alpha))
                ctx.setLineWidth(g.range(0.4, 0.8))
                let q = CGPoint(x: p.x + cos(a) * len, y: p.y + sin(a) * len)
                ctx.move(to: p); ctx.addLine(to: q)
                for f in [0.35, 0.65] as [CGFloat] {
                    let m = CGPoint(x: p.x + (q.x - p.x) * f, y: p.y + (q.y - p.y) * f)
                    ctx.move(to: m); ctx.addLine(to: CGPoint(x: m.x + cos(a + 0.75) * len * 0.4, y: m.y + sin(a + 0.75) * len * 0.4))
                    ctx.move(to: m); ctx.addLine(to: CGPoint(x: m.x + cos(a - 0.75) * len * 0.4, y: m.y + sin(a - 0.75) * len * 0.4))
                }
                ctx.strokePath()
            }
            if !corners {
                // a cold, glassy sheen and a rime glow along the rim
                ctx.addPath(shape)
                ctx.setFillColor(P.c(0xdff2ff, 0.1))
                ctx.fillPath()
                ctx.addPath(shape)
                ctx.setStrokeColor(P.c(0xffffff, 0.55))
                ctx.setLineWidth(9)
                ctx.setShadow(offset: .zero, blur: 7, color: P.c(0xf2faff, 1))
                ctx.strokePath()
                ctx.setShadow(offset: .zero, blur: 0, color: nil)
                // crystals growing in from all four edges
                let per = (size.width + size.height) * 2
                for _ in 0..<Int(per * 1.6) {
                    let t = g.range(0, per)
                    let depth = 13 * pow(g.unit(), 2)
                    var p: CGPoint, inward: CGFloat
                    if t < size.width { p = CGPoint(x: r.minX + t, y: r.minY + depth); inward = .pi / 2 }
                    else if t < size.width * 2 { p = CGPoint(x: r.minX + t - size.width, y: r.maxY - depth); inward = -.pi / 2 }
                    else if t < size.width * 2 + size.height { p = CGPoint(x: r.minX + depth, y: r.minY + t - size.width * 2); inward = 0 }
                    else { p = CGPoint(x: r.maxX - depth, y: r.minY + t - size.width * 2 - size.height); inward = .pi }
                    let fade = 1 - depth / 13
                    crystal(p, inward + g.range(-0.9, 0.9), g.range(1.5, 4.2) * (0.6 + fade * 0.6), 0.25 + 0.55 * fade)
                }
                // a hard ice edge: a crisp bright line just inside the rim
                ctx.addPath(P.rounded(r.insetBy(dx: 1.2, dy: 1.2), rad - 1))
                ctx.setStrokeColor(P.c(0xffffff, 0.75))
                ctx.setLineWidth(1)
                ctx.strokePath()
            } else {
                // fern frost blooming from each corner
                func fern(_ p: CGPoint, _ a: CGFloat, _ len: CGFloat, _ depth: Int) {
                    guard depth > 0, len > 1.5 else { return }
                    let q = CGPoint(x: p.x + cos(a) * len, y: p.y + sin(a) * len)
                    ctx.move(to: p); ctx.addLine(to: q)
                    for i in 1...4 {
                        let t = CGFloat(i) / 5
                        let b = CGPoint(x: p.x + cos(a) * len * t, y: p.y + sin(a) * len * t)
                        fern(b, a + 0.85 + g.range(-0.15, 0.15), len * 0.4 * (1 - t * 0.4), depth - 1)
                        fern(b, a - 0.85 + g.range(-0.15, 0.15), len * 0.4 * (1 - t * 0.4), depth - 1)
                    }
                }
                ctx.setStrokeColor(P.c(0xffffff, 0.7))
                ctx.setLineWidth(0.6)
                let L = min(size.height * 0.62, 38)
                fern(CGPoint(x: r.minX + 3, y: r.minY + 3), 0.6, L, 3)
                fern(CGPoint(x: r.minX + 3, y: r.maxY - 3), -0.6, L * 0.8, 3)
                fern(CGPoint(x: r.maxX - 3, y: r.minY + 3), .pi - 0.6, L * 0.9, 3)
                fern(CGPoint(x: r.maxX - 3, y: r.maxY - 3), .pi + 0.6, L * 0.75, 3)
                ctx.strokePath()
                for _ in 0..<Int(size.width / 40) {
                    let x = g.range(r.minX + 20, r.maxX - 20)
                    let y = g.unit() < 0.5 ? r.minY + g.range(3, 9) : r.maxY - g.range(3, 9)
                    star(ctx, CGPoint(x: x, y: y), g.range(1.4, 2.6))
                }
            }
            ctx.restoreGState()
        }
    }

    static func star(_ ctx: CGContext, _ c: CGPoint, _ s: CGFloat) {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: c.x, y: c.y + s))
        p.addQuadCurve(to: CGPoint(x: c.x + s, y: c.y), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - s), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x - s, y: c.y), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + s), control: c)
        ctx.addPath(p)
        ctx.setFillColor(Paint.c(0xffffff, 0.95))
        ctx.fillPath()
    }

    /// A puffy little cap of snow that sits on top of a frozen icon.
    static func cap(_ w: CGFloat) -> CGImage {
        let h = max(6, w * 0.2)
        return P.image(CGSize(width: w + 6, height: h + 3), scale: 2) { ctx in
            var g = SeededRNG(UInt64(w * 7))
            let body = CGMutablePath()
            body.addRoundedRect(in: CGRect(x: 3, y: 1.5, width: w, height: h * 0.55), cornerWidth: h * 0.27, cornerHeight: h * 0.27)
            var x: CGFloat = 3 + h * 0.3
            while x < w + 3 - h * 0.3 {
                let r = h * g.range(0.32, 0.5)
                body.addEllipse(in: CGRect(x: x - r, y: 1.5 + h * 0.45 - r * 0.6, width: r * 2, height: r * 2))
                x += r * 1.25
            }
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -0.6), blur: 2, color: P.c(0x4d6aa8, 0.35))
            ctx.addPath(body)
            ctx.setFillColor(P.c(0xf4f8ff))
            ctx.fillPath()
            ctx.restoreGState()
            ctx.saveGState()
            ctx.addPath(body)
            ctx.clip()
            ctx.drawLinearGradient(P.gradient([P.c(0xffffff), P.c(0xdbe6f8)], [0.35, 1]),
                                   start: CGPoint(x: 0, y: h + 2), end: CGPoint(x: 0, y: 0), options: [])
            ctx.restoreGState()
            star(ctx, CGPoint(x: 3 + w * 0.7, y: 1.5 + h * 0.7), 1.3)
        }
    }

    /// A few glassy icicles hanging below.
    static func icicles(_ w: CGFloat) -> CGImage {
        let h = max(8, w * 0.26)
        return P.image(CGSize(width: w, height: h), scale: 2) { ctx in
            var g = SeededRNG(UInt64(w * 3 + 1))
            let n = max(2, Int(w / 16))
            for i in 0..<n {
                let cx = w * (CGFloat(i) + 0.5 + g.range(-0.2, 0.2)) / CGFloat(n)
                let len = h * g.range(0.45, 1.0)
                let half = g.range(1.6, 2.6)
                let p = CGMutablePath()
                p.move(to: CGPoint(x: cx - half, y: h))
                p.addQuadCurve(to: CGPoint(x: cx, y: h - len), control: CGPoint(x: cx - half * 0.3, y: h - len * 0.55))
                p.addQuadCurve(to: CGPoint(x: cx + half, y: h), control: CGPoint(x: cx + half * 0.3, y: h - len * 0.55))
                p.closeSubpath()
                ctx.saveGState()
                ctx.addPath(p)
                ctx.clip()
                ctx.drawLinearGradient(P.gradient([P.c(0xf6fcff, 0.95), P.c(0xb6defc, 0.75)], [0, 1]),
                                       start: CGPoint(x: cx - half, y: 0), end: CGPoint(x: cx + half, y: 0), options: [])
                ctx.restoreGState()
                ctx.addPath(p)
                ctx.setStrokeColor(P.c(0x8cc2ee, 0.55))
                ctx.setLineWidth(0.45)
                ctx.strokePath()
                ctx.move(to: CGPoint(x: cx - half * 0.35, y: h - 1)); ctx.addLine(to: CGPoint(x: cx - half * 0.1, y: h - len * 0.6))
                ctx.setStrokeColor(P.c(0xffffff, 0.9)); ctx.setLineWidth(0.5); ctx.strokePath()
            }
        }
    }

    static func drop() -> CGImage {
        P.image(CGSize(width: 5, height: 7), scale: 3) { ctx in
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 2.5, y: 6.8))
            p.addQuadCurve(to: CGPoint(x: 4.7, y: 2.3), control: CGPoint(x: 4.6, y: 4.4))
            p.addArc(center: CGPoint(x: 2.5, y: 2.3), radius: 2.2, startAngle: 0, endAngle: .pi, clockwise: true)
            p.addQuadCurve(to: CGPoint(x: 2.5, y: 6.8), control: CGPoint(x: 0.4, y: 4.4))
            ctx.addPath(p)
            ctx.setFillColor(P.c(0xcfeaff, 0.9))
            ctx.fillPath()
            P.soft(ctx, CGRect(x: 1.2, y: 2.2, width: 1.6, height: 2), P.c(0xffffff, 0.9), hard: 0.4)
        }
    }
}

// MARK: - Ice on icons

/// Icons slowly freeze over (a clear ice block, a snow cap, little icicles). Hover one and it thaws, dripping,
/// then it gently freezes again.
final class IceLayer: SKNode {
    private final class Ice {
        let node = SKNode()
        let glaze: SKSpriteNode
        let cap: SKSpriteNode
        let icicles: SKSpriteNode
        var rect: CGRect
        var p: CGFloat
        var dripIn: CGFloat = 1
        init(rect: CGRect, glaze: SKTexture, cap: SKTexture, icicles: SKTexture, start: CGFloat) {
            self.rect = rect
            self.glaze = SKSpriteNode(texture: glaze)
            self.cap = SKSpriteNode(texture: cap)
            self.icicles = SKSpriteNode(texture: icicles)
            self.cap.anchorPoint = CGPoint(x: 0.5, y: 0)
            self.icicles.anchorPoint = CGPoint(x: 0.5, y: 1)
            p = start
            node.addChild(self.icicles)
            node.addChild(self.glaze)
            node.addChild(self.cap)
        }
    }

    private var ices: [String: Ice] = [:]
    private var tex: [Int: (SKTexture, SKTexture, SKTexture)] = [:]
    private let dropTex = Paint.texture(IceArt.drop())
    private var drops: [(SKSpriteNode, CGFloat)] = []
    /// Seconds for an icon to freeze over completely.
    var freezeTime: CGFloat = 50

    private func textures(_ side: CGFloat) -> (SKTexture, SKTexture, SKTexture) {
        let k = Int((side / 4).rounded()) * 4
        if let t = tex[k] { return t }
        let s = CGFloat(k)
        let t = (Paint.texture(IceArt.glaze(s)), Paint.texture(IceArt.cap(s * 0.92)), Paint.texture(IceArt.icicles(s * 0.8)))
        tex[k] = t
        return t
    }

    func sync(_ rects: [String: CGRect]) {
        for (key, r) in rects {
            if let ice = ices[key] {
                if abs(ice.rect.width - r.width) > 3 { ices[key]?.node.removeFromParent(); ices[key] = nil }
                else { ice.rect = r; continue }
            }
            let t = textures(r.width)
            let ice = Ice(rect: r, glaze: t.0, cap: t.1, icicles: t.2, start: .random(in: 0...0.15))
            ice.glaze.size = CGSize(width: r.width + 8, height: r.width + 8)
            let capImgW = r.width * 0.92 + 6
            ice.cap.size = CGSize(width: capImgW, height: max(6, r.width * 0.92 * 0.2) + 3)
            ice.icicles.size = CGSize(width: r.width * 0.8, height: max(8, r.width * 0.8 * 0.26))
            addChild(ice.node)
            ices[key] = ice
        }
        for (key, ice) in ices where rects[key] == nil {
            ice.node.removeFromParent()
            ices[key] = nil
        }
    }

    func clear() { sync([:]) }

    func update(_ dt: CGFloat, cursor: CGPoint, enabled: Bool) {
        for ice in ices.values {
            let r = ice.rect
            let hovering = r.insetBy(dx: -6, dy: -6).contains(cursor)
            if !enabled { ice.p = max(0, ice.p - dt * 0.6) }
            else if hovering { ice.p = max(0, ice.p - dt * 0.8) }
            else { ice.p = min(1, ice.p + dt / freezeTime) }
            let p = ice.p
            func ramp(_ a: CGFloat, _ b: CGFloat) -> CGFloat { let t = max(0, min(1, (p - a) / (b - a))); return t * t * (3 - 2 * t) }
            ice.node.position = CGPoint(x: r.midX, y: r.midY)
            // frost creeps in from the edges
            ice.glaze.alpha = ramp(0.0, 0.6)
            ice.glaze.setScale(1.14 - 0.14 * ramp(0, 0.85))
            ice.cap.position = CGPoint(x: 0, y: r.height / 2 - 2.5)
            ice.cap.yScale = max(0.01, ramp(0.25, 0.9))
            ice.cap.alpha = 0
            ice.icicles.position = CGPoint(x: 0, y: -r.height / 2 + 3)
            ice.icicles.yScale = max(0.01, ramp(0.55, 1))
            ice.icicles.alpha = ramp(0.6, 0.8) * 0.85
            // melting: little drops fall from the icicles
            if hovering && p > 0.3 {
                ice.dripIn -= dt
                if ice.dripIn <= 0 {
                    ice.dripIn = .random(in: 0.12...0.3)
                    let d = SKSpriteNode(texture: dropTex, size: CGSize(width: 4, height: 5.6))
                    d.position = CGPoint(x: r.midX + .random(in: -r.width * 0.35...r.width * 0.35), y: r.minY + 1)
                    d.zPosition = 2
                    addChild(d)
                    drops.append((d, 0))
                }
            }
        }
        var i = 0
        while i < drops.count {
            var (d, v) = drops[i]
            v -= 520 * dt
            d.position.y += v * dt
            d.alpha -= dt * 1.4
            if d.alpha <= 0 || d.position.y < -10 { d.removeFromParent(); drops.remove(at: i); continue }
            drops[i] = (d, v)
            i += 1
        }
    }
}

/// The layer that floats just above the Dock: only the ice on Dock icons lives here.
final class DockFrostScene: SKScene {
    let ice = IceLayer()
    private var last: TimeInterval = 0
    var icons: [CGRect] = [] {
        didSet { ice.sync(Dictionary(uniqueKeysWithValues: icons.enumerated().map { ("d\($0.offset)", $0.element) })) }
    }
    private let rim = SKSpriteNode(), ferns = SKSpriteNode()
    private var frostP: CGFloat = 0
    /// Melting under the pointer, which is quick enough to need every frame.
    private(set) var restless = false
    private var pillSize = CGSize.zero
    /// Where the scene's zero is on the screen.
    var origin = CGPoint.zero
    /// The Dock pill (scene coordinates), or nil when the Dock is hidden.
    var bar: CGRect? {
        didSet {
            guard let b = bar else { rim.isHidden = true; ferns.isHidden = true; return }
            rim.isHidden = false; ferns.isHidden = false
            if abs(b.width - pillSize.width) > 2 || abs(b.height - pillSize.height) > 2 {
                pillSize = b.size
                let full = CGSize(width: b.width + 6, height: b.height + 6)
                rim.texture = Paint.texture(IceArt.pill(b.size, corners: false)); rim.size = full
                ferns.texture = Paint.texture(IceArt.pill(b.size, corners: true)); ferns.size = full
            }
            rim.position = CGPoint(x: b.midX, y: b.midY)
            ferns.position = rim.position
        }
    }

    func begin() {
        backgroundColor = .clear
        rim.zPosition = 1; ferns.zPosition = 2
        rim.alpha = 0; ferns.alpha = 0
        rim.isHidden = true; ferns.isHidden = true
        addChild(rim); addChild(ferns)
        addChild(ice)
    }

    override func update(_ currentTime: TimeInterval) {
        let dt = CGFloat(last == 0 ? 1.0 / 30 : min(0.2, currentTime - last))
        last = currentTime
        let m = NSEvent.mouseLocation
        let o = origin
        let c = CGPoint(x: m.x - o.x, y: m.y - o.y)
        let on = SnowSettings.shared.season == .winter && SnowSettings.shared.frostDock && !SnowSettings.shared.paused
        ice.update(dt, cursor: c, enabled: on)
        // the Dock frosts over slowly; pointing at it melts the frost away (and it creeps back after)
        let over = bar?.insetBy(dx: -4, dy: -4).contains(c) ?? false
        if !on || over { frostP = max(0, frostP - dt * 2.2) } else { frostP = min(1, frostP + dt / 45) }
        func ramp(_ a: CGFloat, _ b: CGFloat) -> CGFloat { let t = max(0, min(1, (frostP - a) / (b - a))); return t * t * (3 - 2 * t) }
        restless = over && frostP > 0
        rim.alpha += (ramp(0, 0.6) - rim.alpha) * min(1, dt * 8)
        ferns.alpha += (ramp(0.4, 1) - ferns.alpha) * min(1, dt * 8)
    }
}
