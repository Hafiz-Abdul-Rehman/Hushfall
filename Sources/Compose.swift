import AppKit

/// Draws a character as a still picture: the menu panel portraits, the app icon and preview sheets.
enum Compose {
    static func draw(_ rig: Rig, in ctx: CGContext, feet: CGPoint, scale: CGFloat, mouth: Mouth = .smile, happy: Bool = false, shadow: Bool = true) {
        let parts = rig.parts.filter { !$0.hidden && (shadow || $0.name != "shadow") }.sorted { $0.z < $1.z }
        for p in parts {
            var img = p.image
            if p.name == "mouth", let m = rig.mouths[mouth] { img = m }
            var size = p.size
            if happy, p.name == "eyeL" || p.name == "eyeR" {
                img = rig.eyeHappy
                size = CGSize(width: CGFloat(img.width) / Paint.scale, height: CGFloat(img.height) / Paint.scale)
            }
            ctx.saveGState()
            ctx.translateBy(x: feet.x + p.pos.x * scale, y: feet.y + p.pos.y * scale)
            ctx.rotate(by: p.rot)
            let w = size.width * scale, h = size.height * scale
            ctx.interpolationQuality = .high
            ctx.draw(img, in: CGRect(x: -p.anchor.x * w, y: -p.anchor.y * h, width: w, height: h))
            ctx.restoreGState()
        }
    }

    static func portrait(_ rig: Rig, side: CGFloat, happy: Bool = false) -> NSImage {
        let pad: CGFloat = 4
        let artH = rig.height + 4
        let artW = max(rig.halfWidth * 2 + 20, artH)
        let k = (side - pad * 2) / max(artH, artW)
        let img = Paint.image(CGSize(width: side, height: side)) { ctx in
            draw(rig, in: ctx, feet: CGPoint(x: side / 2 - 1 * k, y: pad + 1), scale: k, mouth: happy ? .grin : .smile, happy: happy)
        }
        return NSImage(cgImage: img, size: NSSize(width: side, height: side))
    }

    /// Writes a preview of the original painted cast to a PNG (used while crafting the art).
    static func sheet(to path: String) {
        let rigs = [Art.button(), Art.pebble(), Art.puff()]
        let k: CGFloat = 5
        let img = Paint.image(CGSize(width: 640, height: 420), scale: 2) { ctx in
            ctx.drawLinearGradient(Paint.gradient([Paint.c(0x9fb8e8), Paint.c(0x2b3d72)], [0, 1]),
                                   start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 420), options: [])
            for (i, r) in rigs.enumerated() {
                draw(r, in: ctx, feet: CGPoint(x: 110 + CGFloat(i) * 210, y: 60), scale: k, mouth: i == 1 ? .grin : .smile, happy: i == 2)
            }
        }
        let rep = NSBitmapImageRep(cgImage: img)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
