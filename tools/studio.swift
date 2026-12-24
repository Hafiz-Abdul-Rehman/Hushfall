// Hushfall's photo studio: a small path tracer that makes the app icon's snowman and the installer's snow.
//   swiftc -O tools/studio.swift -o build/studio
//   build/studio icon out.png [side] [samples]
//   build/studio snow marks.png out.png [width] [samples]
import AppKit
import Metal

let source = """
#include <metal_stdlib>
using namespace metal;

struct Shot { uint w, h, pass, scene; float aspect; uint top; };

// MARK: chance and noise
static uint stir(thread uint &s) { s = s * 747796405u + 2891336453u; uint x = ((s >> ((s >> 28) + 4u)) ^ s) * 277803737u; return (x >> 22) ^ x; }
static float rnd(thread uint &s) { return float(stir(s)) / 4294967296.0; }
static float grit(float3 p) { p = fract(p * 0.1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
static float soft(float3 p) {
    float3 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f);
    return mix(mix(mix(grit(i), grit(i + float3(1,0,0)), f.x), mix(grit(i + float3(0,1,0)), grit(i + float3(1,1,0)), f.x), f.y),
               mix(mix(grit(i + float3(0,0,1)), grit(i + float3(1,0,1)), f.x), mix(grit(i + float3(0,1,1)), grit(i + float3(1,1,1)), f.x), f.y), f.z);
}
static float cloud(float3 p) { return soft(p) * 0.5 + soft(p * 2.03 + 7) * 0.27 + soft(p * 4.1 + 3) * 0.15 + soft(p * 8.3 + 1) * 0.08; }

// MARK: shapes
static float egg(float3 p, float3 r) { float a = length(p / r), b = length(p / (r * r)); return a * (a - 1) / b; }
static float slab(float3 p, float3 b, float r) { float3 q = abs(p) - b + r; return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r; }
static float2x2 turn(float a) { float c = cos(a), s = sin(a); return float2x2(c, s, -s, c); }
static float cone(float3 p, float3 a, float3 b, float r1, float r2) {
    float3 ba = b - a, pa = p - a; float t = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return (length(pa - ba * t) - mix(r1, r2, t)) * 0.9;
}
// a curved stroke: the arc of a circle, open upward by default
static float stroke(float2 p, float radius, float half_) {
    p.x = abs(p.x); float2 e = float2(sin(half_), -cos(half_));
    float2 q = p - float2(0, radius);
    return (e.x * -q.y > -e.y * q.x) ? abs(length(q) - radius) : length(q - e * radius);
}
// interlocking yarn, one V per stitch
static float knit(float2 p) {
    float u = fract(p.x) - 0.5, v = fract(p.y), high = 0;
    for (int row = -1; row <= 1; row++) {
        float t = v - row, dx = (abs(u) - 0.09 - 0.26 * t) / 0.225, dy = (t - 0.47) / 0.78;
        float yarn = sqrt(max(0.0, 1 - dx * dx - dy * dy));
        high = max(high, yarn * (0.9 + 0.05 * sin(dx * 9 + dy * 8) + 0.1 * t));
    }
    return high;
}
static float rib(float a) { float f = fract(a) * 2 - 1; return sqrt(max(0.0, 1 - f * f * 0.96)); }

enum { SNOW = 1, HAT, BRIM, POM, SCARF, INK, CARROT, FRESH, CREAM };

// MARK: the snowman. The head is one unit in radius, at the origin.
static float2 closer(float2 a, float2 b) { return a.x < b.x ? a : b; }

static float2 snowman(float3 p) {
    float2 best = float2(1e9, 0);
    // body
    { float3 q = p - float3(0, -2.42, -0.05);
      best = closer(best, float2(egg(q, float3(1.62, 1.55, 1.5)) - 0.016 * cloud(p * 6) - 0.0022 * soft(p * 70), SNOW)); }
    // the head leans back a little, face to the falling snow
    float3 h = p; h.yz = turn(0.10) * h.yz; h.xy = turn(-0.07) * h.xy; h.xz = turn(0.13) * h.xz;
    float3 s = h / float3(1.08, 0.98, 1.0); float len = length(s);
    float skull = egg(h, float3(1.08, 0.98, 1.0));
    if (skull < 0.8) best = closer(best, float2(skull - 0.014 * cloud(h * 7) - 0.0022 * soft(h * 70), SNOW));
    if (h.z > 0 && skull < 1.0) {
        float2 f = float2(atan2(s.x, s.z), asin(clamp(s.y / len, -1.0, 1.0)));
        float lift = len - 1.0;
        float2 e = float2(abs(f.x) - 0.41, f.y + 0.045);
        best = closer(best, float2((length(float2(stroke(e, 0.195, 1.08), lift - 0.004)) - 0.050) * 0.8, INK));
        float2 m = float2(f.x, f.y + 0.45);
        best = closer(best, float2((length(float2(stroke(m, 0.150, 0.98), lift)) - 0.031) * 0.8, INK));
        float3 tip = float3(0.05, -0.27, 1.44);
        float nose = cone(h, float3(0, -0.20, 0.93), tip, 0.150, 0.052);
        nose -= 0.008 * sin(h.z * 34 + 2 * sin(h.x * 9));
        best = closer(best, float2(nose * 0.9, CARROT));
    }
    // beanie
    float3 b = h; b.xy = turn(0.10) * b.xy; b.yz = turn(0.13) * b.yz;
    if (b.y > -0.2) {
        float3 c = b - float3(0, 0.30, -0.02);
        float a = atan2(c.x, c.z), shell = egg(c, float3(1.15, 1.08, 1.10));
        float up = atan2(c.y, length(c.xz));
        float crown = shell;
        if (shell < 0.2) crown -= 0.085 * knit(float2(a * 30 / 6.28318, up * 7.6)) - 0.02;
        crown = max(crown, -c.y - 0.02);
        best = closer(best, float2(crown * 0.55, HAT));
        float2 r = float2(length(c.xz * float2(0.965, 1.0)), c.y - 0.03);
        float2 bq = abs(r - float2(1.09, 0)) - float2(0.085, 0.215) + 0.085;
        float band = length(max(bq, 0.0)) + min(max(bq.x, bq.y), 0.0) - 0.085;
        if (band < 0.2) band -= 0.055 * rib(a * 46 / 6.28318) * (0.75 + 0.25 * smoothstep(0.23, 0.1, abs(r.y)));
        best = closer(best, float2(band * 0.6, BRIM));
        // new snow that has come to rest up there
        float n = soft(c * 2.7 + 4.3) - 0.5 + 0.35 * (soft(c * 6.1) - 0.5);
        float lie = smoothstep(0.66, 1.02, up + n * 0.66 - c.x * 0.27);
        float drift = shell + 0.05 - 0.21 * sqrt(lie) - 0.016 * cloud(c * 7) * lie - 0.002 * soft(c * 70);
        best = closer(best, float2(drift * 0.55, FRESH));
        // pompom
        float3 q = c - float3(0.03, 1.36, 0); float d = length(q);
        float pom = d - 0.40;
        if (pom < 0.2) { float3 u = q / max(d, 0.001);
            float3 w = u + 0.10 * (float3(soft(q * 9), soft(q * 9 + 31), soft(q * 9 + 67)) - 0.5);
            float hair = soft(w * 17) * 0.55 + soft(w * 38 + 9) * 0.45; pom = d - 0.31 - 0.13 * hair - 0.05 * cloud(u * 5); }
        best = closer(best, float2(pom * 0.45, POM));
        float top = d - 0.425 - 0.05 * cloud(q * 5) - 0.002 * soft(q * 70), seat = q.y - 0.17 + 0.30 * (soft(q * 4.6 + 2) - 0.5) + 0.30 * q.x;
        { float k = 0.10, m = max(k - abs(top + seat), 0.0) / k; best = closer(best, float2((max(top, -seat) + m * m * k * 0.25) * 0.6, FRESH)); }
    }
    // scarf: two loose wraps and a tail
    for (int i = 0; i < 2; i++) {
        float3 q = p - float3(0, i == 0 ? -1.16 : -0.93, 0.02); q.xy = turn(i == 0 ? 0.07 : -0.09) * q.xy; q.yz = turn(i == 0 ? 0.05 : 0.12) * q.yz;
        float big = i == 0 ? 0.98 : 0.86, a = atan2(q.x, q.z);
        float2 r = float2(length(q.xz) - big, q.y); r.x *= 1.02; float2 e = r / float2(0.225, 0.175);
        float ring = (length(e) - 1) * 0.175;
        if (ring < 0.2) ring -= 0.052 * knit(float2(atan2(r.y / 0.175, r.x / 0.225) * 9 / 6.28318, a * 40 / 6.28318)) ;
        best = closer(best, float2(ring * 0.6, SCARF));
    }
    { float3 q = p - float3(-0.47, -1.62, 1.06); q.xy = turn(-0.16) * q.xy; q.yz = turn(-0.22) * q.yz;
      float tail = slab(q, float3(0.235, 0.62, 0.075), 0.07);
      if (tail < 0.2) tail -= 0.05 * knit(float2(q.x * 10.5, q.y * 7.6));
      best = closer(best, float2(tail * 0.6, SCARF)); }
    return best;
}

// MARK: a field of snow seen from above, with marks pressed into it
constexpr sampler clampLinear(filter::linear, address::clamp_to_edge);
static float field(float2 p, float aspect, texture2d<float> marks) {
    float3 q = float3(p.x, p.y, 0);
    float h = 0.25 * (soft(q * 1.25 + float3(3.2, 8.1, 0)) - 0.5) + 0.050 * (soft(q * 3.1 + 5) - 0.5) + 0.009 * soft(q * 11) + 0.0030 * soft(q * 27) + 0.0011 * soft(q * 90) + 0.0006 * soft(q * 210);
    float4 m = marks.sample(clampLinear, float2(p.x / (2 * aspect) + 0.5, 0.5 - p.y / 2));
    // r: how deep, g: the rim of snow pushed aside
    float rough = 0.8 + 0.4 * soft(q * 34);
    return h - 0.098 * m.r + 0.022 * m.g * rough;
}

struct Hit { float3 p, n; int m; };

static bool march(float3 o, float3 d, float far, constant Shot &shot, texture2d<float> marks, thread Hit &hit, bool shadow) {
    float t = 0.002;
    if (shot.scene == 1) {
        // straight down to just above the snow, then walk
        if (d.z >= 0 && o.z > 0.31) return false;
        if (o.z > 0.31) t = (0.31 - o.z) / d.z;
        for (int i = 0; i < 200; i++) {
            float3 p = o + d * t; float gap = p.z - field(p.xy, shot.aspect, marks);
            if (gap < 0.0004) { hit.p = p; hit.m = SNOW; break; }
            if (p.z > 0.32 || t > far || i == 199) return false;
            t += max(0.0006, gap * 0.45);
        }
        if (shadow) return true;
        float e = 0.0016; float2 q = hit.p.xy;
        hit.n = normalize(float3(field(q - float2(e, 0), shot.aspect, marks) - field(q + float2(e, 0), shot.aspect, marks),
                                 field(q - float2(0, e), shot.aspect, marks) - field(q + float2(0, e), shot.aspect, marks), 2 * e));
        return true;
    }
    for (int i = 0; i < 260; i++) {
        float3 p = o + d * t; float2 r = snowman(p);
        if (r.x < 0.0006 * (1 + t * 0.1)) {
            hit.p = p; hit.m = int(r.y);
            if (shadow) return true;
            float2 e = float2(1, -1) * 0.0011;
            hit.n = normalize(e.xyy * snowman(p + e.xyy).x + e.yyx * snowman(p + e.yyx).x + e.yxy * snowman(p + e.yxy).x + e.xxx * snowman(p + e.xxx).x);
            return true;
        }
        t += r.x;
        if (t > far) return false;
    }
    return false;
}

// MARK: light
struct Lamp { float3 dir, color; float spread; };
static Lamp lamp(int i, uint scene) {
    if (scene == 1) return i == 0 ? Lamp{normalize(float3(-0.80, 0.50, 0.30)), float3(1.0, 0.72, 0.53) * 84, 0.990}
                                  : Lamp{normalize(float3(0.55, 0.5, 0.65)), float3(0.42, 0.62, 1.0) * 0.85, 0.86};
    if (i == 0) return Lamp{normalize(float3(-0.78, 0.74, 0.50)), float3(1.0, 0.89, 0.76) * 15.5, 0.955};
    if (i == 1) return Lamp{normalize(float3(0.95, 0.32, -0.55)), float3(0.45, 0.70, 1.0) * 30, 0.955};
    return Lamp{normalize(float3(-0.9, 0.15, -0.65)), float3(1.0, 0.62, 0.48) * 9, 0.965};
}
static float3 sky(float3 d, uint scene) {
    if (scene == 1) return mix(float3(0.10, 0.16, 0.30), float3(0.055, 0.145, 0.36), saturate(d.z));
    float up = d.y * 0.5 + 0.5;
    return mix(float3(0.50, 0.47, 0.60), float3(0.60, 0.74, 1.0), smoothstep(0.1, 0.9, up)) * 0.52;
}
static float3 around(float3 n, float cosMax, thread uint &s) {
    float z = mix(cosMax, 1.0, rnd(s)), a = rnd(s) * 6.28318, r = sqrt(max(0.0, 1 - z * z));
    float3 t = normalize(abs(n.y) < 0.9 ? cross(n, float3(0,1,0)) : cross(n, float3(1,0,0)));
    return normalize(t * cos(a) * r + cross(n, t) * sin(a) * r + n * z);
}
static float3 scatter(float3 n, thread uint &s) { float a = rnd(s) * 6.28318, z = rnd(s) * 2 - 1, r = sqrt(1 - z * z); return normalize(n + float3(cos(a) * r, sin(a) * r, z) * 0.999); }

struct Look { float3 color; float gloss, rough, fuzz; };
static Look look(Hit h, uint scene, float aspect, texture2d<float> marks) {
    // pressed snow lets less light back out, and bluer
    if (scene == 1) return {mix(float3(0.86, 0.90, 0.97), float3(0.30, 0.47, 0.80), smoothstep(0.12, 0.75, marks.sample(clampLinear, float2(h.p.x / (2 * aspect) + 0.5, 0.5 - h.p.y / 2)).r)), 0, 1, 0};
    switch (h.m) {
        case SNOW: {
            float3 c = float3(0.93, 0.945, 0.97);
            float3 q = h.p; q.yz = turn(0.10) * q.yz; q.xy = turn(-0.07) * q.xy; q.xz = turn(0.13) * q.xz;
            if (q.z > 0 && length(q) < 1.25) {
                float2 f = float2(abs(atan2(q.x, q.z)) - 0.66, asin(clamp(q.y / length(q), -1.0, 1.0)) + 0.27) / float2(0.20, 0.135);
                c = mix(c, float3(0.98, 0.42, 0.38), 0.72 * exp(-dot(f, f)));
            }
            return {c, 0, 1, 0.12}; }
        case HAT: return {float3(0.70, 0.040, 0.050), 0, 1, 0.26};
        case BRIM: return {float3(0.76, 0.062, 0.055), 0, 1, 0.24};
        case POM: return {float3(0.95, 0.88, 0.77), 0, 1, 0.3};
        case SCARF: return {float3(0.020, 0.185, 0.215), 0, 1, 0.26};
        case INK: return {float3(0.035, 0.022, 0.032), 1, 0.22, 0};
        case CARROT: return {float3(0.96, 0.34, 0.055), 0.7, 0.32, 0};
        default: return {float3(0.95, 0.965, 0.985), 0, 1, 0.1};
    }
}

kernel void expose(texture2d<float, access::read_write> film [[texture(0)]], texture2d<float> marks [[texture(1)]],
                   constant Shot &shot [[buffer(0)]], uint2 place [[thread_position_in_grid]]) {
    uint2 at = place + uint2(0, shot.top);
    uint s = (at.x * 1973u + at.y * 9277u + shot.pass * 26699u) | 1u; stir(s); stir(s);
    float4 sum = 0;
    for (int one = 0; one < 4; one++) {
        float2 uv = (float2(at) + float2(rnd(s), rnd(s))) / float2(shot.w, shot.h) * 2 - 1; uv.y = -uv.y; uv.x *= shot.aspect;
        float3 o, d;
        if (shot.scene == 1) { o = float3(uv, 2); d = normalize(float3(0, 0, -1)); }
        else {
            // a long lens from slightly below, so the face looks up into the snow
            float3 eye = float3(0.0, -0.35, 11.5), aim = float3(0, 0.10, 0), f = normalize(aim - eye), r = normalize(cross(f, float3(0,1,0))), u = cross(r, f);
            o = eye; d = normalize(f + (r * uv.x + u * uv.y) * 0.170);
            o += d * 8;
        }
        float3 light = 0, tint = 1; float alpha = 0; bool mirror = false;
        for (int bounce = 0; bounce < 7; bounce++) {
            Hit h;
            if (!march(o, d, 12, shot, marks, h, false)) {
                if (bounce == 0) break;
                light += tint * sky(d, shot.scene);
                if (mirror) for (int i = 0; i < 2; i++) { Lamp l = lamp(i, shot.scene); light += tint * min(l.color, 12.0) * smoothstep(l.spread - 0.03, l.spread, dot(d, l.dir)); }
                break;
            }
            alpha = 1;
            Look k = look(h, shot.scene, shot.aspect, marks);
            float edge = 1 - saturate(dot(h.n, -d));
            if (k.gloss > 0 && rnd(s) < k.gloss * (0.045 + 0.7 * pow(edge, 5.0))) {
                d = normalize(reflect(d, h.n) + (scatter(h.n, s) - h.n) * k.rough * 0.35); o = h.p + h.n * 0.004; mirror = true; continue;
            }
            mirror = false;
            // wool and snow catch light at their edges, on fibres too fine to model
            float3 c = mix(k.color, sqrt(k.color) * 0.9 + 0.1, k.fuzz * pow(edge, 2.4));
            tint *= c;
            int lamps = shot.scene == 1 ? 2 : 3, i = min(lamps - 1, int(rnd(s) * lamps));
            Lamp l = lamp(i, shot.scene); float3 to = around(l.dir, l.spread, s);
            // light travels a little way into snow, so its shadows have no hard start
            float wrap = (h.m == SNOW || h.m == FRESH) ? 0.22 : 0.06, lit = saturate((dot(h.n, to) + wrap) / (1 + wrap));
            // the first sun reaches the top of the field and leaves the rest in blue shade
            if (shot.scene == 1 && i == 0) l.color *= smoothstep(-0.12, 0.72, h.p.y - 0.16 * h.p.x + 0.55 * (soft(float3(h.p.xy * 1.5 + 20, 0)) - 0.5));
            Hit x;
            if (lit > 0 && !march(h.p + h.n * 0.006, to, 7, shot, marks, x, true)) light += tint * l.color * lit * (2 * (1 - l.spread)) * float(lamps);
            if (bounce > 2) { float keep = max(tint.x, max(tint.y, tint.z)); if (rnd(s) > keep) break; tint /= keep; }
            o = h.p + h.n * 0.004; d = scatter(h.n, s);
        }
        sum += float4(min(light, 14.0) * alpha, alpha);
    }
    film.write(film.read(at) + sum / 4, at);
}
"""

func save(_ image: CGImage, _ path: String) { try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path)) }

let args = CommandLine.arguments
let snow = args[1] == "snow"
let out = args[snow ? 3 : 2]
let w = Int(args.count > (snow ? 4 : 3) ? args[snow ? 4 : 3] : "1024")!, passes = max(1, Int(args.count > (snow ? 5 : 4) ? args[snow ? 5 : 4] : "128")! / 4)

let device = MTLCreateSystemDefaultDevice()!, queue = device.makeCommandQueue()!
let options = MTLCompileOptions(); options.mathMode = .fast
let library = try! device.makeLibrary(source: source, options: options)
let state = try! device.makeComputePipelineState(function: library.makeFunction(name: "expose")!)

var marks: MTLTexture
var aspect: Float = 1
func texture(_ w: Int, _ h: Int, _ f: MTLPixelFormat) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false); d.usage = [.shaderRead, .shaderWrite]; d.storageMode = .shared
    return device.makeTexture(descriptor: d)!
}
if snow {
    let img = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: args[2])))!.cgImage!
    marks = texture(img.width, img.height, .rgba16Unorm); aspect = Float(img.width) / Float(img.height)
    var px = [UInt16](repeating: 0, count: img.width * img.height * 4)
    let c = CGContext(data: &px, width: img.width, height: img.height, bitsPerComponent: 16, bytesPerRow: img.width * 8, space: img.colorSpace!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue)!
    c.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
    marks.replace(region: MTLRegionMake2D(0, 0, img.width, img.height), mipmapLevel: 0, withBytes: px, bytesPerRow: img.width * 8)
} else { marks = texture(4, 4, .rgba8Unorm) }

struct Shot { var w, h, pass, scene: UInt32; var aspect: Float; var top: UInt32 }
let h = Int((Float(w) / aspect).rounded()), film = texture(w, h, .rgba32Float)
film.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: [Float](repeating: 0, count: w * h * 4), bytesPerRow: w * 16)
let began = Date()
for pass in 0..<passes {
    // in strips, so the rest of the Mac stays responsive
    for strip in stride(from: 0, to: h, by: 24) {
        autoreleasepool {
            let b = queue.makeCommandBuffer()!, e = b.makeComputeCommandEncoder()!
            var shot = Shot(w: UInt32(w), h: UInt32(h), pass: UInt32(pass), scene: snow ? 1 : 0, aspect: aspect, top: UInt32(strip))
            e.setComputePipelineState(state); e.setTexture(film, index: 0); e.setTexture(marks, index: 1); e.setBytes(&shot, length: MemoryLayout<Shot>.stride, index: 0)
            e.dispatchThreads(MTLSize(width: w, height: min(24, h - strip), depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 8, depth: 1))
            e.endEncoding(); b.commit(); b.waitUntilCompleted()
            if let error = b.error { fatalError("\(error)") }
            usleep(1500)
        }
    }
}
var px = [Float](repeating: 0, count: w * h * 4)
film.getBytes(&px, bytesPerRow: w * 16, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
/// A soft shoulder: highlights roll off instead of clipping, and colours keep their hue.
func tone(_ x: Float) -> Float { let v = max(0, x) * (snow ? 0.84 : 0.80); return v < 0.55 ? v : 0.55 + 0.45 * (1 - exp(-(v - 0.55) / 0.45)) }
func encode(_ v: Float) -> Float { v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055 }
var bytes = [UInt8](repeating: 0, count: w * h * 4)
for i in 0..<(w * h) {
    let n = Float(passes), a = min(1, px[i * 4 + 3] / n)
    for c in 0..<3 { bytes[i * 4 + c] = UInt8(max(0, min(255, (a > 0.001 ? encode(tone(px[i * 4 + c] / n / a)) : 0) * a * 255 + 0.5))) }
    bytes[i * 4 + 3] = UInt8(a * 255 + 0.5)
}
let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
save(ctx.makeImage()!, out)
print("\(w)×\(h), \(passes * 4) samples, \(String(format: "%.1f", Date().timeIntervalSince(began))) s")
