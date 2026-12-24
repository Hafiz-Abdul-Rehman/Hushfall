// desk <shot> <wide|tall> <takes folder> <out folder> <scale> <exposures> [still second...]
// Films the desk. Every frame is many exposures added up as light: the lens, the window, the lamp and the screen each move a little in between, which is where soft shadows and the soft background come from.
import AppKit
import SceneKit
import MetalKit

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments, name = args[1], tall = args[2] == "tall", takes = args[3], out = args[4], scale = CGFloat(Double(args[5])!), exposures = Int(args[6])!, stills = args.dropFirst(7).compactMap(Double.init)
let W = Int((tall ? 1080 : 1920) * scale) / 2 * 2, H = Int((tall ? 1920 : 1080) * scale) / 2 * 2
let device = MTLCreateSystemDefaultDevice()!, queue = device.makeCommandQueue()!

struct Eye { var from: V, at: V, lens: CGFloat, focus: V? = nil, open: CGFloat = 3 }       // lens is the angle from top to bottom
/// Light in the room: how much day is left, how far the lamp is up, how bright the screen is set.
struct Mood { var day: CGFloat = 1, lamp: CGFloat = 0, screen: CGFloat = 1, snow: CGFloat = 0, night: CGFloat = 0 }
struct Shot { var length: Double, take: String, start: Double, eye: (Set, CGFloat, Double) -> Eye, mood: (Double) -> Mood, over: CGFloat = 1 }

/// A camera that was already moving before the cut and is still moving after it.
func glide(_ u: CGFloat) -> CGFloat { u * 0.72 + 0.28 * u * u * (3 - 2 * u) }
func eye(_ a: Eye, _ b: Eye, _ u: CGFloat) -> Eye { let k = glide(u); return Eye(from: mix(a.from, b.from, k), at: mix(a.at, b.at, k), lens: mix(a.lens, b.lens, k), focus: mix(a.focus ?? a.at, b.focus ?? b.at, k), open: mix(a.open, b.open, k)) }
/// Looking at a place on the screen from `far` away, a little from one side.
func close(_ s: Set, _ x: CGFloat, _ y: CGFloat, far: CGFloat, side: CGFloat, up: CGFloat, lens: CGFloat, open: CGFloat) -> Eye {
    let p = s.spot(x, y), n = unit(s.spot(x, y, off: 10) - p), r = V(1, 0, 0), u = unit(cross(n, r) * 1)
    return Eye(from: p + unit(n + r * side + u * up) * far, at: p, lens: lens, focus: p, open: open)
}

let afternoon = Mood(day: 1, lamp: 0, screen: 0.86), near = Mood(day: 1, lamp: 0, screen: 0.74)
let shots: [String: Shot] = [
    "1": Shot(length: 3, take: "blank", start: 0, eye: { s, u, _ in tall
        ? eye(Eye(from: V(-30, 262, 840), at: V(-4, 128, 0), lens: 40, focus: s.spot(600, 500), open: 5), Eye(from: V(-22, 240, 700), at: V(-2, 122, 0), lens: 40, focus: s.spot(600, 500), open: 5), u)
        : eye(Eye(from: V(-60, 214, 700), at: V(40, 106, 0), lens: 30, focus: s.spot(600, 500), open: 5), Eye(from: V(-36, 198, 605), at: V(34, 104, 0), lens: 30, focus: s.spot(600, 500), open: 5), u) }, mood: { _ in afternoon }),
    "2": Shot(length: 3, take: "blank", start: 86.0 / 30, eye: { s, u, _ in tall
        ? eye(close(s, 546, 600, far: 262, side: -0.24, up: 0.02, lens: 40, open: 3.4), close(s, 532, 604, far: 248, side: -0.16, up: 0.02, lens: 40, open: 3.4), u)
        : eye(close(s, 640, 606, far: 210, side: -0.34, up: 0.03, lens: 25, open: 3.4), close(s, 606, 612, far: 195, side: -0.24, up: 0.03, lens: 25, open: 3.4), u) }, mood: { _ in near }),
    "3": Shot(length: 5.8, take: "snowman", start: 0.5, eye: { s, u, t in let k = smooth(0.3, 2.5, CGFloat(t)), x = mix(tall ? 430 : 420, tall ? 752 : 700, k)
        return tall ? eye(close(s, x, 150, far: 262, side: 0.26, up: 0.04, lens: 42, open: 3), close(s, x, 146, far: 240, side: 0.16, up: 0.04, lens: 42, open: 3), u)
            : eye(close(s, x, 96, far: 205, side: 0.28, up: 0.0, lens: 26, open: 3), close(s, x, 92, far: 180, side: 0.18, up: 0.0, lens: 26, open: 3), u) }, mood: { _ in Mood(day: 0.86, lamp: 0, screen: 0.74) }),
    "4": Shot(length: 3.6, take: "blank", start: 7, eye: { s, u, _ in tall
        ? eye(Eye(from: V(346, 200, 470), at: V(236, 66, 92), lens: 38, focus: s.mugAt + V(0, 56, 38), open: 6), Eye(from: V(322, 192, 456), at: V(231, 66, 92), lens: 38, focus: s.mugAt + V(0, 56, 38), open: 6), u)
        : eye(Eye(from: V(372, 168, 430), at: V(196, 62, 90), lens: 25, focus: s.mugAt + V(0, 56, 38), open: 6), Eye(from: V(342, 162, 424), at: V(186, 62, 90), lens: 25, focus: s.mugAt + V(0, 56, 38), open: 6), u) },
        mood: { t in let on = CGFloat(t < 1.3 ? 0 : 1 - 0.75 * exp(-(t - 1.3) * 16) * cos((t - 1.3) * 30)); return Mood(day: 0.62, lamp: on, screen: 0.8) }, over: 2.0),
    "5": Shot(length: 7.2, take: "seasons", start: 0, eye: { s, u, t in let k = smooth(4.55, 5.65, CGFloat(t))
        let a = tall ? close(s, 985, 420, far: 268, side: -0.24, up: 0.03, lens: 42, open: 3) : close(s, 940, 470, far: 258, side: -0.26, up: 0.03, lens: 28, open: 3)
        let b = tall ? close(s, 380, 170, far: 262, side: -0.12, up: 0.02, lens: 42, open: 3) : close(s, 400, 150, far: 232, side: -0.22, up: 0.02, lens: 28, open: 3)
        return Eye(from: mix(a.from, b.from, k), at: mix(a.at, b.at, k), lens: a.lens, focus: mix(a.at, b.at, k), open: 3) }, mood: { _ in Mood(day: 0.42, lamp: 1, screen: 0.76) }),
    "6": Shot(length: 4.6, take: "storm", start: 1.2, eye: { s, u, _ in tall
        ? eye(Eye(from: V(-215, 285, 610), at: V(-34, 92, 62), lens: 47, focus: s.spot(560, 470), open: 4), Eye(from: V(-192, 276, 580), at: V(-28, 92, 62), lens: 47, focus: s.spot(560, 470), open: 4), u)
        : eye(Eye(from: V(-330, 208, 510), at: V(-78, 86, 66), lens: 31, focus: s.spot(560, 470), open: 4), Eye(from: V(-300, 202, 494), at: V(-66, 86, 66), lens: 31, focus: s.spot(560, 470), open: 4), u) }, mood: { _ in Mood(day: 0.16, lamp: 0.42, screen: 0.9) }),
    "7": Shot(length: 6.2, take: "night", start: 0.9, eye: { s, u, _ in tall
        ? eye(close(s, 572, 520, far: 284, side: 0.10, up: 0.02, lens: 40, open: 2.6), close(s, 580, 536, far: 304, side: 0.02, up: 0.02, lens: 40, open: 2.6), u)
        : eye(close(s, 500, 520, far: 214, side: 0.20, up: 0.02, lens: 27, open: 2.6), close(s, 548, 520, far: 242, side: 0.08, up: 0.02, lens: 27, open: 2.6), u) }, mood: { _ in Mood(day: 0.03, lamp: 0.9, screen: 0.66, night: 1) }),
    "8": Shot(length: 4, take: "night", start: 7.1, eye: { s, u, t in let k = smooth(0.2, 2.9, CGFloat(t))
        return tall ? Eye(from: mix(V(40, 236, 560), V(52, 250, 500), glide(u)), at: mix(V(20, 176, 0), V(60, 352, -320), k), lens: 38, focus: mix(s.spot(620, 600), V(70, 300, -420), k), open: 7)
            : Eye(from: mix(V(66, 208, 520), V(84, 222, 470), glide(u)), at: mix(V(40, 178, 0), V(110, 330, -320), k), lens: 27, focus: mix(s.spot(620, 600), V(90, 300, -420), k), open: 7) },
        mood: { t in Mood(day: 0.03, lamp: 0.9, screen: 0.66, snow: smooth(1.3, 3.4, CGFloat(t)), night: 1) }),
    // the lamp goes off, and we go in
    "9": Shot(length: 3, take: "night", start: 10.4, eye: { s, u, t in let k = pow(smooth(0.75, 4.1, CGFloat(t)), 1.25) * 1.32
        let a = tall ? Eye(from: V(-26, 249, 752), at: V(-3, 168, 0), lens: 40, focus: s.spot(600, 560), open: 5) : Eye(from: V(-58, 224, 694), at: V(7, 129, 0), lens: 30, focus: s.spot(600, 560), open: 5)
        let b = tall ? close(s, 600, 400, far: 236, side: 0, up: 0, lens: 40, open: 3) : close(s, 600, 385, far: 292, side: 0, up: 0, lens: 30, open: 3)
        return Eye(from: mix(a.from, b.from, k), at: mix(a.at, b.at, k), lens: a.lens, focus: mix(s.spot(600, 560), b.at, k), open: mix(a.open, b.open, k)) }, mood: { t in Mood(day: 0.03, lamp: t < 0.7 ? 0.9 : 0.9 * exp(-(t - 0.7) * 22), screen: 0.66 + 0.14 * smooth(1.2, 2.8, CGFloat(t)), snow: 1, night: 1) }),
    // out in it, for the name
    "10": Shot(length: 4, take: "night", start: 14, eye: { s, u, _ in eye(Eye(from: V(170, 372, -350), at: V(150, tall ? 520 : 470, -1200), lens: tall ? 50 : 36, focus: V(160, 440, -1000), open: 2.6), Eye(from: V(170, 380, -350), at: V(150, tall ? 534 : 482, -1200), lens: tall ? 50 : 36, focus: V(160, 440, -1000), open: 2.6), u) }, mood: { _ in Mood(day: 0, lamp: 0, screen: 0, snow: 1, night: 0.5) }),
]
var shot = shots[name]!

// MARK: What the Mac is showing
final class Reel {
    let w = 3600, h = 2250, texture: MTLTexture, task = Process(), pipe = Pipe(), small: MTLTexture; var bytes: Data, frame = -1, flash: [CGFloat]
    /// The colour of the light each part of the screen gives off, 12 by 8.
    var glow = [SIMD3<Float>](repeating: .zero, count: 96)
    init(_ take: String, from t: Double) {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: w, height: h, mipmapped: true); d.usage = [.shaderRead, .renderTarget]; texture = device.makeTexture(descriptor: d)!; small = texture
        bytes = Data(count: w * h * 4); flash = ((try? String(contentsOfFile: "\(takes)/\(take).flash", encoding: .utf8)) ?? "").split(separator: "\n").map { CGFloat(Double($0)!) }
        first = Int((t * 30).rounded())
        task.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg"); task.arguments = ["-loglevel", "error", "-ss", String(format: "%.4f", Double(first) / 30), "-i", "\(takes)/\(take).mkv", "-vf", "scale=in_color_matrix=bt709", "-f", "rawvideo", "-pix_fmt", "bgra", "-"]; task.standardOutput = pipe; task.standardError = FileHandle.nullDevice; try! task.run()
    }
    let first: Int
    func go(to n: Int) {
        while frame < n {
            var got = 0; let want = w * h * 4, f = pipe.fileHandleForReading.fileDescriptor
            let ok = bytes.withUnsafeMutableBytes { b -> Bool in while got < want { let k = read(f, b.baseAddress! + got, want - got); if k <= 0 { return false }; got += k }; return true }
            frame += 1; if !ok { return }
        }
        bytes.withUnsafeBytes { b in
            texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: b.baseAddress!, bytesPerRow: w * 4)
            let p = b.bindMemory(to: UInt8.self)
            for j in 0..<8 { for i in 0..<12 { var s = SIMD3<Float>.zero; for a in 0..<64 { let x = (i * 300) + (a % 8) * 36 + 18, y = (7 - j) * 281 + (a / 8) * 34 + 10, q = (y * w + x) * 4; s += SIMD3(pow(Float(p[q + 2]) / 255, 2.2), pow(Float(p[q + 1]) / 255, 2.2), pow(Float(p[q]) / 255, 2.2)) }; glow[j * 12 + i] = s / 64 } }
        }
        let c = queue.makeCommandBuffer()!, e = c.makeBlitCommandEncoder()!; e.generateMipmaps(for: texture); e.endEncoding(); c.commit()
    }
    func stop() { task.terminate() }
}

// MARK: The room and its lights
let view = NSImage(contentsOfFile: "\(takes)/outside.png")!.cgImage(forProposedRect: nil, context: nil, hints: nil)!, viewNight = NSImage(contentsOfFile: "\(takes)/outside-night.png")!.cgImage(forProposedRect: nil, context: nil, hints: nil)!, room = Set(view: shots[name]!.mood(0).night > 0 ? viewNight : view), root = room.scene.rootNode
func light(_ type: SCNLight.LightType, _ map: CGFloat) -> SCNNode {
    let l = SCNLight(); l.type = type; l.castsShadow = true; l.shadowMode = .forward; l.shadowMapSize = CGSize(width: map, height: map); l.shadowSampleCount = 1; l.shadowRadius = 1; l.shadowBias = 1.2; l.automaticallyAdjustsShadowProjection = false; l.shadowColor = NSColor(white: 0, alpha: 1)
    let n = SCNNode(); n.light = l; root.addChildNode(n); return n
}
let day = light(.directional, 2048), sky = light(.directional, 2048), lampLight = light(.spot, 2048), screenLight = light(.spot, 1024), bounce = SCNNode()
day.light!.orthographicScale = 620; day.light!.zNear = 1; day.light!.zFar = 3000
for l in [day, sky] { l.light!.shadowSampleCount = 12; l.light!.shadowRadius = 14 }; lampLight.light!.shadowSampleCount = 6; lampLight.light!.shadowRadius = 5
sky.light!.orthographicScale = 640; sky.light!.zNear = 1; sky.light!.zFar = 2600
lampLight.light!.spotInnerAngle = 70; lampLight.light!.spotOuterAngle = 128; lampLight.light!.zNear = 8; lampLight.light!.zFar = 1600; lampLight.light!.attenuationStartDistance = 60; lampLight.light!.attenuationEndDistance = 1250; lampLight.light!.attenuationFalloffExponent = 2
screenLight.light!.spotInnerAngle = 60; screenLight.light!.spotOuterAngle = 160; screenLight.light!.zNear = 1; screenLight.light!.zFar = 900; screenLight.light!.attenuationStartDistance = 20; screenLight.light!.attenuationEndDistance = 560; screenLight.light!.attenuationFalloffExponent = 2; screenLight.light!.shadowBias = 0.6
bounce.light = SCNLight(); bounce.light!.type = .ambient; root.addChildNode(bounce)
let halo = SCNNode(); halo.light = SCNLight(); halo.light!.type = .omni; halo.light!.attenuationStartDistance = 30; halo.light!.attenuationEndDistance = 700; halo.light!.attenuationFalloffExponent = 2; root.addChildNode(halo)
// what the shiny things have to reflect: a dim room with one tall window in it
room.scene.lightingEnvironment.contents = drawn(2048, 1024) { c in
    c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [hex(0x33291f).cgColor, hex(0x3a434a).cgColor, hex(0x59666e).cgColor, hex(0x6f7c84).cgColor] as CFArray, locations: [0, 0.45, 0.6, 1])!, start: .zero, end: CGPoint(x: 0, y: 1024), options: [])
    // the window in front of us and a big soft light high behind the camera
    c.setShadow(offset: .zero, blur: 50, color: hex(0xeaf2f8).cgColor); c.setFillColor(hex(0xffffff).cgColor); for x in [900, 1040] as [CGFloat] { c.fill(CGRect(x: x, y: 540, width: 126, height: 300)) }
    c.setShadow(offset: .zero, blur: 120, color: hex(0xf4f1ea).cgColor); c.setFillColor(hex(0xf2f0ea).cgColor); for x in [-40, 1700] as [CGFloat] { c.fill(CGRect(x: x, y: 700, width: 400, height: 130)) }
}
let camera = SCNNode(); camera.camera = SCNCamera(); camera.camera!.zNear = 8; camera.camera!.zFar = 5000; root.addChildNode(camera)

/// Snow outside, between the glass and the trees.
struct Fall { var x, y, z, v, s, p: CGFloat }
var dice = SeededRNG(77)
let flakes = (0..<860).map { _ in Fall(x: dice.range(-900, 1200), y: dice.range(0, 1500), z: -430 - pow(dice.unit(), 1.5) * 760, v: dice.range(46, 82), s: dice.range(1.6, 4.4), p: dice.range(0, 6.3)) }
let fluff: SCNMaterial = { let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = drawn(64, 64) { c in c.drawRadialGradient(CGGradient(colorsSpace: nil, colors: [hex(0xffffff, 1).cgColor, hex(0xffffff, 0.75).cgColor, hex(0xffffff, 0).cgColor] as CFArray, locations: [0, 0.45, 1])!, startCenter: CGPoint(x: 32, y: 32), startRadius: 0, endCenter: CGPoint(x: 32, y: 32), endRadius: 32, options: []) }; m.blendMode = .alpha; m.writesToDepthBuffer = false; return m }()
let flakeNodes = flakes.map { f -> SCNNode in let n = SCNNode(geometry: SCNPlane(width: f.s * (name == "10" ? 1.05 : 1.7), height: f.s * (name == "10" ? 1.05 : 1.7))); n.geometry!.materials = [fluff]; n.castsShadow = false; root.addChildNode(n); return n }

let only = ProcessInfo.processInfo.environment["ONLY"]
func set(_ t: Double, _ m: Mood, flash: CGFloat) {
    defer { if let only { for (n, l) in [("day", day), ("sky", sky), ("lamp", lampLight), ("halo", halo), ("bounce", bounce)] where !only.contains(n) { l.light!.intensity = 0 }; if !only.contains("env") { room.scene.lightingEnvironment.intensity = 0 }; if only.contains("clear") { day.light!.castsShadow = false } } }
    let cool = hex(0xc3d6ea), dusk = hex(0x7d9bd0)
    day.light!.color = m.night > 0 ? dusk : cool; day.light!.intensity = 2500 * m.day + 110 * m.night; sky.light!.color = m.night > 0 ? hex(0x7f93c4) : hex(0xb9c9da); sky.light!.intensity = 300 * m.day + 26 * m.night + 10
    lampLight.light!.color = hex(0xffc288); lampLight.light!.intensity = 130000 * m.lamp; halo.light!.color = hex(0xffb877); halo.light!.intensity = 8000 * m.lamp
    bounce.light!.color = m.lamp > 0.1 ? hex(0xc9a88e) : hex(0x9fb0c0); bounce.light!.intensity = 46 * m.day + 26 * m.lamp + 7
    room.scene.lightingEnvironment.intensity = 0.80 * m.day + 0.20 * m.lamp + 0.07
    room.glass.diffuse.intensity = m.screen; room.bulb.diffuse.intensity = 0.12 + 2.6 * m.lamp
    room.outside.diffuse.intensity = 1.25 * m.day * (m.night > 0 ? 0 : 1) + 0.55 * m.night; room.inner.emission.intensity = 0.9 * m.lamp
    room.under.emission.intensity = 0.022 * (1 - m.day) + 0.002; for l in room.letters { l.emission.intensity = 0.25 + 0.75 * (1 - m.day) }
    for (i, n) in room.steam.childNodes.enumerated() { let k = CGFloat((t * 0.17 + Double(grit(i, 5))).truncatingRemainder(dividingBy: 1)), s = 0.35 + 1.0 * k
        n.position = V(7 * sin(k * 5 + CGFloat(i)) * k + 9 * (grit(i, 2) - 0.5), 4 + 92 * k, 6 * (grit(i, 9) - 0.5)); n.scale = V(s, s * 1.5, s); n.opacity = sin(CGFloat.pi * pow(k, 0.7)) * (0.055 * m.lamp + 0.045 * m.day + 0.008) }
    fluff.diffuse.intensity = m.night > 0 ? 0.62 : 1; let c = camera.presentation.position
    for (i, f) in flakes.enumerated() { let n = flakeNodes[i], y = f.y - CGFloat(t) * f.v; var q = y.truncatingRemainder(dividingBy: 1500); if q < 0 { q += 1500 }
        // each one starts on its own, so the first few come alone
        let there = m.snow > 0 ? smooth(0, 0.12, m.snow - 0.88 * CGFloat(i) / CGFloat(flakes.count)) : 0
        n.isHidden = there <= 0; n.opacity = there; n.position = V(f.x + 26 * sin(CGFloat(t) * 0.8 + f.p) - CGFloat(t) * 9, q - 60, f.z); n.eulerAngles.y = atan2(c.x - n.position.x, c.z - n.position.z) }
}

// MARK: The camera
let fast = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: W, height: H, mipmapped: false); fast.usage = [.renderTarget, .shaderRead]; fast.storageMode = .private
let frameTexture = device.makeTexture(descriptor: fast)!
let deep = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: W, height: H, mipmapped: false); deep.usage = .renderTarget; deep.storageMode = .private; let depth = device.makeTexture(descriptor: deep)!
let keep = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: W, height: H, mipmapped: false); keep.usage = [.shaderRead, .shaderWrite]; keep.storageMode = .private; let sum = device.makeTexture(descriptor: keep)!
let glowD = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: W / 4, height: H / 4, mipmapped: false); glowD.usage = [.shaderRead, .shaderWrite]; glowD.storageMode = .private; let g1 = device.makeTexture(descriptor: glowD)!, g2 = device.makeTexture(descriptor: glowD)!
let lastD = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: W, height: H, mipmapped: false); lastD.usage = [.shaderWrite]; lastD.storageMode = .shared; let last = device.makeTexture(descriptor: lastD)!
let library = try! device.makeLibrary(source: """
#include <metal_stdlib>
using namespace metal;
kernel void gather(texture2d<float, access::read> a [[texture(0)]], texture2d<float, access::read_write> s [[texture(1)]], constant float &first [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
    float3 c = min(max(a.read(p).rgb, 0.0), 6.0); s.write(float4(first > 0.5 ? c : s.read(p).rgb + c, 1), p); }
kernel void hot(texture2d<float, access::read> s [[texture(0)]], texture2d<float, access::write> o [[texture(1)]], constant float &k [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
    float3 c = 0; for (uint y = 0; y < 4; y++) for (uint x = 0; x < 4; x++) c += s.read(p * 4 + uint2(x, y)).rgb * k; c /= 16; float l = dot(c, float3(0.3, 0.59, 0.11)); o.write(float4(c * smoothstep(0.75, 2.2, l), 1), p); }
kernel void blur(texture2d<float, access::sample> s [[texture(0)]], texture2d<float, access::write> o [[texture(1)]], constant float2 &d [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
    constexpr sampler q(filter::linear, address::clamp_to_edge); float2 z = float2(o.get_width(), o.get_height()), u = (float2(p) + 0.5) / z; float3 c = 0; float n = 0;
    for (int i = -24; i <= 24; i++) { float w = exp(-float(i * i) / 200.0); c += s.sample(q, u + d * float(i) / z).rgb * w; n += w; } o.write(float4(c / n, 1), p); }
float3 film(float3 x) { x *= 1.12; return saturate((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14)); }
struct Look { float k, bloom, seed, warm; };
kernel void develop(texture2d<float, access::read> s [[texture(0)]], texture2d<float, access::sample> g [[texture(1)]], texture2d<float, access::write> o [[texture(2)]], constant Look &l [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
    constexpr sampler q(filter::linear, address::clamp_to_edge); float2 z = float2(o.get_width(), o.get_height()), u = (float2(p) + 0.5) / z;
    float3 c = s.read(p).rgb * l.k + g.sample(q, u).rgb * l.bloom; float2 e = u - 0.5; c *= 1 - 0.55 * smoothstep(0.12, 0.62, dot(e, e) * 1.25);
    // highlights roll off and keep their colour; the shadows lean a little to blue
    float3 f = film(c); float y = dot(f, float3(0.3, 0.59, 0.11)); f = mix(float3(y), f, 1.05); f = pow(f, 1 / 2.2); f += (1 - y) * (1 - y) * float3(0.004, 0.008, 0.020);
    float h = fract(sin(dot(float2(p) + l.seed * 17.3, float2(12.9898, 78.233))) * 43758.5453) + fract(sin(dot(float2(p) + l.seed * 5.1, float2(39.346, 11.135))) * 24634.6345) - 1; f += h * 0.0085; o.write(float4(f, 1), p); }
""", options: nil)
func kernel(_ n: String) -> MTLComputePipelineState { try! device.makeComputePipelineState(function: library.makeFunction(name: n)!) }
let gather = kernel("gather"), hot = kernel("hot"), blur = kernel("blur"), develop = kernel("develop")
func run(_ c: MTLCommandBuffer, _ k: MTLComputePipelineState, _ t: [MTLTexture], _ b: UnsafeRawPointer, _ n: Int, _ size: MTLTexture) { let e = c.makeComputeCommandEncoder()!; e.setComputePipelineState(k); for (i, x) in t.enumerated() { e.setTexture(x, index: i) }; e.setBytes(b, length: n, index: 0); e.dispatchThreads(MTLSize(width: size.width, height: size.height, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)); e.endEncoding() }
let renderer = SCNRenderer(device: device, options: nil); renderer.scene = room.scene; renderer.pointOfView = camera; renderer.autoenablesDefaultLighting = false
room.scene.background.contents = NSColor.black

func breathe(_ e: Eye, _ t: Double) -> Eye { var e = e; let k = length(e.at - e.from) / 600, x = CGFloat(t); e.from = e.from + V(sin(x * 0.9 + 1) * 1.1 + sin(x * 2.3) * 0.35, sin(x * 1.2 + 4) * 0.8 + sin(x * 2.9 + 2) * 0.25, 0) * k; e.at = e.at + V(sin(x * 0.7) * 0.5, sin(x * 1.05 + 1) * 0.45, 0) * k; return e }
func film(_ e: Eye, _ reel: Reel, _ m: Mood, _ n: Int, flash: CGFloat) {
    let axis = unit(e.at - e.from), right = unit(cross(axis, V(0, 1, 0))), up = cross(right, axis), f = e.focus ?? e.at, d = f - e.from, gap = d.x * axis.x + d.y * axis.y + d.z * axis.z
    let z = 1 / tan(e.lens * CGFloat.pi / 360), aspect = CGFloat(W) / CGFloat(H), near: CGFloat = 8, far: CGFloat = 5000; var rng = SeededRNG(5)
    let count = Int(CGFloat(exposures) * shot.over)
    for i in 0..<count { autoreleasepool {
        let a = CGFloat(i) * 2.39996, r = sqrt((CGFloat(i) + 0.5) / CGFloat(count)), dx = cos(a) * r * e.open, dy = sin(a) * r * e.open
        SCNTransaction.begin(); SCNTransaction.disableActions = true
        camera.position = e.from + right * dx + up * dy; camera.look(at: camera.position + axis, up: V(0, 1, 0), localFront: V(0, 0, -1))
        var p = SCNMatrix4Identity; p.m11 = z / aspect; p.m22 = z; p.m33 = -(far + near) / (far - near); p.m34 = -1; p.m43 = -2 * far * near / (far - near); p.m44 = 0
        p.m31 = -p.m11 * dx / gap + (rng.unit() - 0.5) * 2 / CGFloat(W); p.m32 = -p.m22 * dy / gap + (rng.unit() - 0.5) * 2 / CGFloat(H); camera.camera!.projectionTransform = p
        // daylight comes from the whole of the window
        let b = CGFloat(i) * 0.61803; let wx = b.truncatingRemainder(dividingBy: 1), wy = (CGFloat(i) * 0.7548777).truncatingRemainder(dividingBy: 1)
        let side = (wx - 0.42) * 1.5, rise = 0.20 + 0.78 * wy, sun = unit(V(side, rise, -1)); day.position = V(0, 40, 60) + sun * 1300; day.look(at: V(0, 40, 60), up: V(0, 1, 0), localFront: V(0, 0, -1))
        let high = 0.25 + 0.75 * wy, flat = sqrt(1 - high * high), q = a * 1.7 + 1, toward = V(cos(q) * flat, high, sin(q) * flat * 0.8 + 0.5); if name == "4" { let w = unit(V(-1.0 + 0.5 * cos(q), 0.62 + 0.3 * high, 0.55 + 0.5 * sin(q))); sky.position = w * 1100; sky.light!.intensity = 780 * m.day + 420 * m.lamp; sky.light!.color = m.lamp > 0.3 ? hex(0xf3d9bd) : hex(0xb9c9da) } else { sky.position = toward * 1100 }; sky.look(at: V(0, 0, 60), up: V(0.01, 1, 0.02), localFront: V(0, 0, -1))
        let bulb = room.root.convertPosition(V(0, -42, 0), from: room.lampHead) + V(cos(a) * r * 24, (wy - 0.5) * 20, sin(a) * r * 24), aim = room.root.convertPosition(V(0, -300, 0), from: room.lampHead)
        lampLight.position = bulb; lampLight.look(at: aim, up: V(0, 0, 1), localFront: V(0, 0, -1)); halo.position = bulb
        // each part of the screen lights the desk with its own colour
        let sx = min(11, Int(wx * 12)), sy = min(7, Int(wy * 8)), c = reel.glow[sy * 12 + sx], top = max(0.001, CGFloat(max(c.x, c.y, c.z)))
        screenLight.position = room.spot(wx * 1200, wy * 750, off: 1.5); screenLight.look(at: room.spot(wx * 1200, wy * 750, off: 60) + V(0, -34, 0), up: V(0, 1, 0), localFront: V(0, 0, -1))
        func un(_ v: Float) -> CGFloat { pow(CGFloat(v) / top, 1 / 2.2) }
        screenLight.light!.color = NSColor(srgbRed: un(c.x), green: un(c.y), blue: un(c.z), alpha: 1); screenLight.light!.intensity = 1500 * top * m.screen * (1 + 6 * flash)
        SCNTransaction.commit(); SCNTransaction.flush()
        let pass = MTLRenderPassDescriptor(); pass.colorAttachments[0].texture = frameTexture; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store; pass.depthAttachment.texture = depth; pass.depthAttachment.loadAction = .clear; pass.depthAttachment.clearDepth = 1; pass.depthAttachment.storeAction = .dontCare
        let cb = queue.makeCommandBuffer()!; renderer.render(atTime: 0, viewport: CGRect(x: 0, y: 0, width: W, height: H), commandBuffer: cb, passDescriptor: pass)
        var first: Float = i == 0 ? 1 : 0; run(cb, gather, [frameTexture, sum], &first, 4, sum); cb.commit(); if i % 4 == 3 { cb.waitUntilCompleted() }
    } }
    let cb = queue.makeCommandBuffer()!; var k = 1 / Float(count); run(cb, hot, [sum, g1], &k, 4, g1)
    let wide = Float(H) / 1080 * 1.1; var dx = SIMD2<Float>(wide, 0), dy = SIMD2<Float>(0, wide); run(cb, blur, [g1, g2], &dx, 8, g2); run(cb, blur, [g2, g1], &dy, 8, g1)
    var look = (k, Float(0.10), Float(n % 97), Float(0)); run(cb, develop, [sum, g1, last], &look, 16, last); cb.commit(); cb.waitUntilCompleted()
}

let reel = Reel(shot.take, from: shot.start); room.glass.diffuse.contents = reel.texture
var bytes = [UInt8](repeating: 0, count: W * H * 4)
func frame(_ n: Int) { let t = Double(n) / 30, u = CGFloat(t / shot.length), m = shot.mood(t); reel.go(to: n); let at = reel.first + n, fl = at < reel.flash.count ? reel.flash[at] : 0
    SCNTransaction.begin(); SCNTransaction.disableActions = true; set(t + Double(Int(name)!) * 7, m, flash: fl); SCNTransaction.commit(); film(breathe(shot.eye(room, u, t), t), reel, m, n, flash: fl); last.getBytes(&bytes, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0) }
if stills.isEmpty {
    let p = Process(), i = Pipe(), t0 = Date(); p.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
    p.arguments = ["-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "\(W)x\(H)", "-r", "30", "-i", "-", "-c:v", "libx264", "-preset", "fast", "-crf", "12", "-pix_fmt", "yuv420p", "-vf", "scale=out_color_matrix=bt709:out_range=tv", "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "\(out)/\(args[2])-\(name).mp4"]
    p.standardInput = i; try! p.run()
    for n in 0..<Int((shot.length * 30).rounded()) { frame(n); try! i.fileHandleForWriting.write(contentsOf: Data(bytes)); if n % 30 == 0 { print(args[2], name, n, Int(Date().timeIntervalSince(t0)), "s") } }
    try! i.fileHandleForWriting.close(); p.waitUntilExit(); print(args[2], name, "done", Int(Date().timeIntervalSince(t0)), "s")
} else { for t in stills { let t0 = Date(); frame(Int(t * 30)); let c = CGContext(data: &bytes, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(args[2])-\(name)-\(t).png")); print(name, t, String(format: "%.1f s", Date().timeIntervalSince(t0))) } }
reel.stop(); exit(0)
