// The wallpaper on the Mac in the film: a lake in the hills on a winter evening, painted layer by layer from the back.
//   swiftc -O wallpaper.swift -o wall && ./wall out.png
import AppKit
struct Dice { var s: UInt64; mutating func u() -> CGFloat { s = s &* 6364136223846793005 &+ 1442695040888963407; return CGFloat((s >> 33) & 0xffffff) / 16777215 }; mutating func r(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * u() } }
func grit(_ x: Int, _ y: Int) -> CGFloat { var h = UInt64(bitPattern: Int64(x &* 374_761_393 &+ y &* 668_265_263)); h = (h ^ (h >> 13)) &* 1_274_126_177; return CGFloat((h ^ (h >> 16)) & 0xffff) / 65535 }
func noise(_ x: CGFloat, _ y: CGFloat) -> CGFloat { let i = floor(x), j = floor(y); var u = x - i, v = y - j; u = u * u * (3 - 2 * u); v = v * v * (3 - 2 * v); let a = Int(i), b = Int(j)
    return (grit(a, b) * (1 - u) + grit(a + 1, b) * u) * (1 - v) + (grit(a, b + 1) * (1 - u) + grit(a + 1, b + 1) * u) * v }
func ridge(_ x: CGFloat, _ s: CGFloat, _ rough: CGFloat) -> CGFloat { var a: CGFloat = 0, k: CGFloat = 1, f = x, n: CGFloat = 0; for i in 0..<7 { a += (1 - abs(2 * noise(f + s, CGFloat(i) * 7 + s) - 1)) * k; n += k; k *= rough; f *= 2.03 }; return a / n }
func c(_ h: UInt32, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
func mix(_ a: UInt32, _ b: UInt32, _ t: CGFloat) -> UInt32 { var o: UInt32 = 0; for s in [UInt32(16), 8, 0] { let x = CGFloat(a >> s & 255), y = CGFloat(b >> s & 255); o |= UInt32(max(0, min(255, x + (y - x) * t))) << s }; return o }
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func grad(_ k: [(CGFloat, CGColor)]) -> CGGradient { CGGradient(colorsSpace: space, colors: k.map { $0.1 } as CFArray, locations: k.map { $0.0 })! }

let W: CGFloat = 1200, H: CGFloat = 750, K: CGFloat = 3
let g = CGContext(data: nil, width: Int(W * K), height: Int(H * K), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
g.scaleBy(x: K, y: K)
let all = CGRect(x: 0, y: 0, width: W, height: H), shore: CGFloat = 262, sun = CGPoint(x: 905, y: 318)
// evening sky: a little warmth left behind the hills
g.drawLinearGradient(grad([(0, c(0xf4cfa2)), (0.16, c(0xe9bd9b)), (0.36, c(0xaab0ae)), (0.62, c(0x648794)), (1, c(0x2c4c60))]), start: CGPoint(x: 0, y: shore + 10), end: CGPoint(x: 0, y: H), options: [.drawsBeforeStartLocation])
g.saveGState(); g.translateBy(x: sun.x, y: sun.y); g.scaleBy(x: 1.7, y: 1); g.drawRadialGradient(grad([(0, c(0xffe3b4, 0.75)), (0.4, c(0xffd3a0, 0.28)), (1, c(0xffd3a0, 0))]), startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 330, options: []); g.restoreGState()
var d = Dice(s: 5)
// long thin clouds, lit from below
for _ in 0..<13 { let y = d.r(430, 700), x = d.r(-60, W), w = d.r(150, 420), warm = max(0, 1 - (y - 420) / 260)
    for _ in 0..<26 { let r = d.r(20, 60), p = CGPoint(x: x + d.r(-w, w) * 0.6, y: y + d.r(-5, 5)); g.saveGState(); g.translateBy(x: p.x, y: p.y); g.scaleBy(x: 3.4, y: 0.17); let q = mix(0x9db4b8, 0xf3cdaa, warm); g.drawRadialGradient(grad([(0, c(q, 0.07)), (1, c(q, 0))]), startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: r, options: []); g.restoreGState() } }
for _ in 0..<60 { let y = d.r(600, 745), r = d.r(0.35, 0.95); g.setFillColor(c(0xfdf3e0, d.r(0.12, 0.6) * (y - 590) / 155)); g.fillEllipse(in: CGRect(x: d.r(0, W), y: y, width: r * 2, height: r * 2)) }

// mountains, each range paler than the one before it
func mountains(_ base: CGFloat, _ tall: CGFloat, _ f: CGFloat, _ seed: CGFloat, _ body: UInt32, _ snow: UInt32, _ mist: UInt32, line: CGFloat) {
    func top(_ x: CGFloat) -> CGFloat { base + tall * pow(ridge(x / f, seed, 0.47), 2.1) }
    let p = CGMutablePath(); p.move(to: CGPoint(x: -5, y: base - 60)); for x in stride(from: -5 as CGFloat, through: W + 5, by: 0.5) { p.addLine(to: CGPoint(x: x, y: top(x))) }; p.addLine(to: CGPoint(x: W + 5, y: base - 60)); p.closeSubpath()
    g.saveGState(); g.addPath(p); g.clip(); g.drawLinearGradient(grad([(0, c(mist)), (0.5, c(mix(mist, body, 0.75))), (1, c(body))]), start: CGPoint(x: 0, y: base - 6), end: CGPoint(x: 0, y: base + tall * 0.75), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    // snow lies on the faces that look at the light, and the ribs of the hill run down and away from the top
    func rib(_ x: CGFloat, _ d: CGFloat) -> CGFloat { let w = x + 9 * (noise(x / 26, d / 30 + seed) - 0.5) + d * 0.30 * (noise(x / 150, seed) - 0.5) * 2; return noise(w / 17, d / 95 + seed) * 0.62 + noise(w / 7.3, d / 40 + seed) * 0.28 + noise(w / 2.9, d / 16) * 0.10 }
    let step: CGFloat = 1 / 3
    for x in stride(from: 0 as CGFloat, through: W, by: step) { let t = top(x), all = t - base; guard all > 4 else { continue }
        let lean = (top(x + 9) - top(x - 9)) / 18
        var y = t; while y > base { let d = t - y, q = d / tall, f = (rib(x + 1.3, d) - rib(x - 1.3, d)) * 9 - lean * 0.55 + 0.12
            let lit = max(0, min(1, f * 1.5 + 0.35)), high = max(0, min(1, (y - base) / tall * 2.3 - 0.35 + (noise(x / 9, y / 9) - 0.5) * 0.7)), cover = high * (1 - 0.45 * min(1, q * 1.4)) * line
            g.setFillColor(c(mix(mix(body, 0x3f6070, 0.25), snow, lit), (0.25 + 0.65 * lit) * cover)); g.fill(CGRect(x: x, y: y, width: step, height: step * 1.5)); y -= step * 1.5 } }
    g.restoreGState()
}
g.setShouldAntialias(false)
mountains(shore + 26, 330, 330, 31.3, 0x86a0a8, 0xf6dcc0, 0xe6c6a6, line: 1)
mountains(shore + 10, 215, 260, 77.4, 0x5c7f8b, 0xe5d3c2, 0xc3b6a4, line: 0.9)
g.setShouldAntialias(true)
func fog(_ y: CGFloat, _ h: CGFloat, _ q: UInt32, _ a: CGFloat) { g.drawLinearGradient(grad([(0, c(q, 0)), (0.5, c(q, a)), (1, c(q, 0))]), start: CGPoint(x: 0, y: y - h), end: CGPoint(x: 0, y: y + h), options: []) }
fog(shore + 26, 46, 0xe9cdb0, 0.5)

/// A fir with a little snow on its shoulders.
func fir(_ x: CGFloat, _ y: CGFloat, _ h: CGFloat, _ tone: UInt32, _ frost: UInt32, _ a: CGFloat) {
    let tiers = Int(9 + h / 16), wide = h * d.r(0.15, 0.2), lean = d.r(-0.012, 0.012) * h
    g.setFillColor(c(tone)); g.fill(CGRect(x: x - h * 0.011, y: y - 1, width: h * 0.022, height: h * 0.3))
    for i in 0..<tiers { let k = CGFloat(i) / CGFloat(tiers), yy = y + h * (0.07 + 0.90 * k), w = wide * pow(1 - k, 0.86) * d.r(0.84, 1.14) + h * 0.006, droop = h * 0.055 * (1 - k * 0.6), up = h * 1.75 / CGFloat(tiers), cx = x + lean * k
        for side in [-1, 1] as [CGFloat] {
            let p = CGMutablePath(), ww = w * d.r(0.86, 1.1); p.move(to: CGPoint(x: cx, y: yy + up)); p.addQuadCurve(to: CGPoint(x: cx + side * ww, y: yy - droop * d.r(0.6, 1.2)), control: CGPoint(x: cx + side * ww * 0.28, y: yy + up * 0.28))
            let n = max(3, Int(ww / 2.1)); for j in 1...n { let q = 1 - CGFloat(j) / CGFloat(n), px = cx + side * ww * q; p.addLine(to: CGPoint(x: px + side * ww / CGFloat(n) * 0.35, y: yy - droop * q + d.r(-0.028, 0.004) * h * (0.4 + q))); p.addLine(to: CGPoint(x: px, y: yy - droop * q * 0.7 + h * 0.012)) }
            p.closeSubpath(); g.setFillColor(c(mix(tone, 0x000814, d.r(0, 0.16)))); g.addPath(p); g.fillPath()
            if a > 0 { let s = CGMutablePath(); s.move(to: CGPoint(x: cx + side * ww * 0.1, y: yy + up * 0.62)); s.addQuadCurve(to: CGPoint(x: cx + side * ww * 0.94, y: yy - droop * 0.55), control: CGPoint(x: cx + side * ww * 0.34, y: yy + up * 0.3)); s.addQuadCurve(to: CGPoint(x: cx + side * ww * 0.1, y: yy + up * 0.4), control: CGPoint(x: cx + side * ww * 0.36, y: yy + up * 0.08)); s.closeSubpath(); g.setFillColor(c(frost, a * (side > 0 ? 1 : 0.6) * d.r(0.7, 1))); g.addPath(s); g.fillPath() }
        } }
}
func woods(_ n: Int, _ y: (CGFloat) -> CGFloat, _ h: ClosedRange<CGFloat>, _ tone: UInt32, _ frost: UInt32, _ a: CGFloat, _ keep: (CGFloat) -> CGFloat) { for i in 0..<n { let x = W * (CGFloat(i) + d.u()) / CGFloat(n); if d.u() < keep(x) { fir(x, y(x), d.r(h.lowerBound, h.upperBound) * (0.65 + 0.7 * noise(x / 70, 4)), tone, frost, a) } } }
// the far shore
woods(300, { shore + 9 + 9 * noise($0 / 130, 2) }, 17...34, 0x5b7c86, 0xdccbb8, 0.22, { _ in 1 }); fog(shore + 14, 26, 0xd9c3ac, 0.42)
woods(170, { shore + 1 + 8 * noise($0 / 110, 8) }, 26...52, 0x3c606c, 0xd5cbbf, 0.34, { x in 0.35 + noise(x / 90, 5) }); fog(shore + 3, 17, 0xcdbfae, 0.4)

// the lake, frozen and smooth enough to keep the light
g.saveGState(); g.clip(to: CGRect(x: 0, y: 0, width: W, height: shore)); g.drawLinearGradient(grad([(0, c(0xe3c4a4)), (0.22, c(0xb0b5b0)), (0.6, c(0x7b9aa4)), (1, c(0x5d808d))]), start: CGPoint(x: 0, y: shore), end: CGPoint(x: 0, y: 70), options: [.drawsAfterEndLocation])
for _ in 0..<520 { let y = shore - pow(d.u(), 1.6) * 170, w = d.r(14, 120) * (1 + (shore - y) / 90); g.setFillColor(c(d.u() < 0.5 ? 0xf3ddc3 : 0x4f7482, d.r(0.03, 0.13))); g.fillEllipse(in: CGRect(x: d.r(-60, W), y: y, width: w, height: d.r(0.5, 1.9))) }
g.saveGState(); g.translateBy(x: sun.x, y: shore - 26); g.scaleBy(x: 1, y: 0.42); g.drawRadialGradient(grad([(0, c(0xffe2b6, 0.62)), (1, c(0xffe2b6, 0))]), startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 200, options: []); g.restoreGState(); g.restoreGState()

// our side: banks of blue snow with the evening on their edges
func bank(_ y: @escaping (CGFloat) -> CGFloat, _ hi: UInt32, _ lo: UInt32, _ depth: CGFloat) {
    let p = CGMutablePath(); p.move(to: CGPoint(x: -5, y: -5)); for x in stride(from: -5 as CGFloat, through: W + 5, by: 1) { p.addLine(to: CGPoint(x: x, y: y(x))) }; p.addLine(to: CGPoint(x: W + 5, y: -5)); p.closeSubpath()
    g.saveGState(); g.addPath(p); g.clip()
    for x in stride(from: 0 as CGFloat, to: W, by: 1) { let t = y(x), s = y(x + 6) - y(x - 6), k = max(0, min(1, 0.55 - s * 0.055)); g.drawLinearGradient(grad([(0, c(mix(lo, hi, 0.35 + 0.65 * k))), (0.12, c(mix(lo, hi, 0.2 + 0.4 * k))), (1, c(lo))]), start: CGPoint(x: x, y: t), end: CGPoint(x: x, y: t - depth), options: [.drawsAfterEndLocation]); _ = 0; g.saveGState(); g.restoreGState() }
    g.restoreGState()
}
func hillA(_ x: CGFloat) -> CGFloat { 168 + 62 * pow(max(0, (x - 640) / 560), 1.25) + 9 * sin(x / 88) * 0.6 + 40 * pow(max(0, (330 - x) / 330), 1.5) }
func hillB(_ x: CGFloat) -> CGFloat { 112 + 34 * pow(max(0, (420 - x) / 420), 1.2) + 12 * sin(x / 170 + 1) + 5 * sin(x / 61) }
/// One column at a time, so the light can follow the slope.
func slope(_ y: (CGFloat) -> CGFloat, _ hi: UInt32, _ lo: UInt32, _ depth: CGFloat) { for i in 0..<Int(W * K) { let x = CGFloat(i) / K, t = y(x), s = y(x + 7) - y(x - 7), k = max(0, min(1, 0.5 + s * 0.05 + (x - 500) / 2600)); g.saveGState(); g.clip(to: CGRect(x: x, y: 0, width: 1 / K, height: t)); g.drawLinearGradient(grad([(0, c(mix(lo, hi, 0.5 + 0.5 * k))), (0.1, c(mix(lo, hi, 0.25 + 0.35 * k))), (1, c(lo))]), start: CGPoint(x: x, y: t), end: CGPoint(x: x, y: t - depth), options: [.drawsAfterEndLocation]); g.restoreGState() } }
g.setShouldAntialias(false); slope(hillA, 0xe9d8c6, 0x6f909d, 120); g.setShouldAntialias(true)
// the cabin, with somebody home
let home = CGPoint(x: 1016, y: hillA(1016) - 6)
func poly(_ q: [(CGFloat, CGFloat)], _ col: CGColor) { let p = CGMutablePath(); p.addLines(between: q.map { CGPoint(x: home.x + $0.0, y: home.y + $0.1) }); p.closeSubpath(); g.setFillColor(col); g.addPath(p); g.fillPath() }
for (dx, h) in [(-62, 78), (-47, 104), (58, 112), (76, 84), (92, 122), (-84, 66), (118, 96), (142, 128), (168, 104)] as [(CGFloat, CGFloat)] { fir(home.x + dx, hillA(min(W, home.x + dx)) - 3, h, 0x2c4f5b, 0xdfd6cb, 0.5) }
g.drawRadialGradient(grad([(0, c(0xffc074, 0.55)), (1, c(0xffc074, 0))]), startCenter: CGPoint(x: home.x - 8, y: home.y + 10), startRadius: 0, endCenter: CGPoint(x: home.x - 8, y: home.y + 10), endRadius: 74, options: [])
poly([(-33, -4), (17, -4), (17, 22), (-8, 45), (-33, 22)], c(0x4c3a36)); poly([(17, -4), (43, 1), (43, 25), (17, 22)], c(0x382d30))
for i in 0..<6 { let y = CGFloat(i) * 4.3 - 1; poly([(-33, y), (17, y), (17, y + 0.6), (-33, y + 0.6)], c(0x2c2227, 0.7)) }
poly([(-40, 16), (-8, 47), (-8, 54), (-45, 19)], c(0xf0e2d2)); poly([(-8, 47), (24, 17), (47, 21), (18, 55), (-8, 54)], c(0xb9c3c6)); poly([(-8, 54), (18, 55), (16, 57), (-6, 57)], c(0xf5e8d8))
poly([(22, 44), (30, 42), (30, 63), (22, 63)], c(0x54433f)); poly([(20.5, 62), (31.5, 62), (31.5, 66), (20.5, 66)], c(0xefe4d8))
for (x, y, w, h) in [(-27, 5, 13, 13), (0, 5, 12, 13)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] { poly([(x, y), (x + w, y), (x + w, y + h), (x, y + h)], c(0xffcf83)); poly([(x + w / 2 - 0.5, y), (x + w / 2 + 0.5, y), (x + w / 2 + 0.5, y + h), (x + w / 2 - 0.5, y + h)], c(0x5a4038)); poly([(x, y + h / 2 - 0.4), (x + w, y + h / 2 - 0.4), (x + w, y + h / 2 + 0.4), (x, y + h / 2 + 0.4)], c(0x5a4038)) }
poly([(-12, 25), (-4, 25), (-4, 32), (-12, 32)], c(0xffd694)); poly([(-11, -4), (-3, -4), (-3, 13), (-11, 13)], c(0x7d3b33))
for i in 0..<46 { let k = CGFloat(i) / 46, p = CGPoint(x: home.x + 26 + k * 46 + 9 * sin(k * 7), y: home.y + 68 + k * 120), r = 4 + 22 * k; g.drawRadialGradient(grad([(0, c(0xe9e1d8, 0.085 * (1 - k))), (1, c(0xe9e1d8, 0))]), startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: []) }
// light from the windows lying on the snow
g.saveGState(); g.translateBy(x: home.x - 10, y: home.y - 16); g.scaleBy(x: 1.5, y: 0.34); g.drawRadialGradient(grad([(0, c(0xffc67c, 0.75)), (1, c(0xffc67c, 0))]), startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 46, options: []); g.restoreGState()
// trees on the left, a small stand of them
for (x, h) in [(18, 150), (52, 196), (92, 128), (128, 168), (163, 104), (196, 82), (-6, 188)] as [(CGFloat, CGFloat)] { fir(x, hillA(x) - 5, h, 0x2b4d59, 0xdcd6cd, 0.46) }
g.setShouldAntialias(false); slope(hillB, 0xc9d0d0, 0x5b7d8c, 110); g.setShouldAntialias(true)
for (x, h) in [(1172, 74), (1192, 102), (232, 34), (258, 24)] as [(CGFloat, CGFloat)] { fir(x, hillB(x) - 3, h, 0x274653, 0xdcdcd8, 0.55) }
// footsteps up to the door
for i in 0..<34 { let k = CGFloat(i) / 33, x = 800 + 200 * k + 26 * sin(k * 5), y = 120 + (home.y - 18 - 120) * pow(k, 0.8), z = 3.4 - 2.3 * k; g.setFillColor(c(0x4d7080, 0.5)); g.fillEllipse(in: CGRect(x: x + (i % 2 == 0 ? z * 0.8 : -z * 0.8), y: y, width: z * 1.3, height: z * 0.55)) }
g.drawLinearGradient(grad([(0, c(0x22404f, 0.42)), (1, c(0x22404f, 0))]), start: .zero, end: CGPoint(x: 0, y: 120), options: [])
// night: the same place with the light gone, except at the cabin
let night = CommandLine.arguments.count > 2
// the tooth of the paper
let n = Int(W * K) * Int(H * K); let px = g.data!.bindMemory(to: UInt8.self, capacity: n * 4), row = g.bytesPerRow
DispatchQueue.concurrentPerform(iterations: Int(H * K)) { y in for x in 0..<Int(W * K) { let q: CGFloat = (grit(x, y) - 0.5) * 5 + (noise(CGFloat(x) / 5, CGFloat(y) / 5) - 0.5) * 7; let dx = CGFloat(x) / K - home.x + 8, dy = H - CGFloat(y) / K - home.y - 2, near = exp(-(dx * dx / 2600 + dy * dy / 900)), up = 1 - CGFloat(y) / (H * K)
    for k in 0..<3 { let i = y * row + x * 4 + k; px[i] = UInt8(max(0, min(255, (night ? CGFloat(px[i]) * (near + (1 - near) * [0.30, 0.42, 0.60][k] * (0.86 + 0.25 * (1 - abs(up - 0.4) * 2))) : CGFloat(px[i])) + q))) } } }
try! NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
