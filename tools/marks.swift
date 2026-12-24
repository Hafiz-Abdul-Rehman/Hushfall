// What a fingertip writes in the installer's snow: red is how deep, green is the rim it pushes up.
//   swiftc -O tools/marks.swift -o build/marks && build/marks out.png
import AppKit
import CoreImage

let size = CGSize(width: 660, height: 440), k: CGFloat = 3
let url = URL(fileURLWithPath: "Resources/Fonts/SourGummy.ttf")
let base = (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as! [CTFontDescriptor])[0]
func font(_ s: CGFloat, _ weight: CGFloat) -> CTFont {
    CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes(base, [kCTFontVariationAttribute: [0x77676874: weight]] as CFDictionary), s, nil)
}
func layer(_ draw: (CGContext) -> Void) -> CIImage {
    let c = CGContext(data: nil, width: Int(size.width * k), height: Int(size.height * k), bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(.black); c.fill(CGRect(x: 0, y: 0, width: 4000, height: 4000))
    c.scaleBy(x: k, y: k); c.setFillColor(.white); c.setStrokeColor(.white)
    draw(c)
    return CIImage(cgImage: c.makeImage()!, options: [.colorSpace: NSNull()])
}
func word(_ s: String, _ f: CTFont, at p: CGPoint, in c: CGContext, kern: CGFloat = 0) {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f, .kern: kern, .foregroundColor: NSColor.white]))
    let box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    c.textPosition = CGPoint(x: p.x - box.midX, y: p.y); CTLineDraw(line, c)
}
let mark = layer { c in
    word("Hushfall", font(74, 420), at: CGPoint(x: 330, y: 325), in: c, kern: 1.5)
    // the way in: a finger drawn from the app to the folder
    c.setLineCap(.round); c.setLineJoin(.round); c.setLineWidth(9)
    c.move(to: CGPoint(x: 268, y: 216)); c.addCurve(to: CGPoint(x: 388, y: 217), control1: CGPoint(x: 306, y: 203), control2: CGPoint(x: 350, y: 228)); c.strokePath()
    c.move(to: CGPoint(x: 370, y: 236)); c.addLine(to: CGPoint(x: 390, y: 217)); c.addLine(to: CGPoint(x: 369, y: 200)); c.strokePath()
}
// Pebble has been past already
let steps = layer { c in
    for i in 0..<15 {
        let t = CGFloat(i) / 14, x = 398 + t * 290, y = 34 + 74 * t * t + 7 * sin(t * 7)
        let turn = atan2(74 * 2 * t + 49 * cos(t * 7), 290)
        c.saveGState(); c.translateBy(x: x, y: y); c.rotate(by: turn)
        c.addEllipse(in: CGRect(x: -6, y: (i % 2 == 0 ? 5.5 : -5.5) - 3.6, width: 12, height: 7.2)); c.fillPath()
        c.restoreGState()
    }
}
func blur(_ i: CIImage, _ r: CGFloat) -> CIImage { i.clampedToExtent().applyingGaussianBlur(sigma: r * k).cropped(to: i.extent) }
func weigh(_ i: CIImage, r: CGFloat, g: CGFloat) -> CIImage {
    i.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: r, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: g, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0)])
}
func add(_ a: CIImage, _ b: CIImage) -> CIImage { a.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: b]) }
let deep = add(weigh(blur(mark, 1.7), r: 0.92, g: 0), weigh(blur(steps, 1.1), r: 0.42, g: 0))
let rim = add(weigh(blur(mark, 5), r: 0, g: 1.5), weigh(blur(steps, 2.6), r: 0, g: 0.8))
let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
let image = context.createCGImage(add(deep, rim), from: mark.extent, format: .RGBA16, colorSpace: CGColorSpaceCreateDeviceRGB())!
try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
