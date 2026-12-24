import AppKit
import CoreText
import SwiftUI

/// Hushfall's own hand: Sour Gummy, a soft, puffy variable font (SIL Open Font License, see Resources/Fonts).
enum Lettering {
    private static let ready: Bool = {
        guard let url = Bundle.main.url(forResource: "SourGummy", withExtension: "ttf") else { return false }
        return CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }()

    static func font(_ size: CGFloat, _ weight: CGFloat) -> NSFont {
        _ = ready
        let axes: [NSNumber: NSNumber] = [0x77676874: NSNumber(value: Double(weight))]      // 'wght'
        let d = NSFontDescriptor(fontAttributes: [.family: "Sour Gummy", NSFontDescriptor.AttributeName(kCTFontVariationAttribute as String): axes])
        if let f = NSFont(descriptor: d, size: size), f.familyName == "Sour Gummy" { return f }
        let system = NSFont.systemFont(ofSize: size, weight: weight > 550 ? .semibold : .medium)
        return system.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? system
    }

    /// Lettering that lives inside the scene.
    static func image(_ text: String, size: CGFloat, weight: CGFloat) -> CGImage {
        let s = NSAttributedString(string: text, attributes: [.font: font(size, weight), .foregroundColor: NSColor.white])
        let line = CTLineCreateWithAttributedString(s), box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).insetBy(dx: -2, dy: -2)
        return Paint.image(box.size, scale: 3) { ctx in
            ctx.textPosition = CGPoint(x: -box.minX, y: -box.minY)
            CTLineDraw(line, ctx)
        }
    }
}

extension Font {
    static func gummy(_ size: CGFloat, _ weight: CGFloat = 500) -> Font { Font(Lettering.font(size, weight) as CTFont) }
}
