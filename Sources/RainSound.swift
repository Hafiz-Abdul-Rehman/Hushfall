import AVFoundation

/// The sound of rain and thunder, made here rather than recorded. Everything is worked out once, away from the main thread, and
/// then only played, so it costs next to nothing while it goes on.
enum RainSound {
    static let rate = 32_000.0
    static let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!

    private struct Noise {
        var s: UInt32
        mutating func next() -> Float { s ^= s << 13; s ^= s >> 17; s ^= s << 5; return Float(s) / Float(UInt32.max) * 2 - 1 }
        mutating func unit() -> Float { (next() + 1) / 2 }
    }
    /// How much a one-pole filter follows its input at this cutoff.
    private static func pole(_ hz: Float) -> Float { 1 - exp(-2 * .pi * hz / Float(rate)) }

    private static func buffer(_ l: [Float], _ r: [Float]) -> AVAudioPCMBuffer {
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(l.count))!
        b.frameLength = AVAudioFrameCount(l.count)
        l.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: l.count) }
        r.withUnsafeBufferPointer { b.floatChannelData![1].update(from: $0.baseAddress!, count: r.count) }
        return b
    }

    /// Rain that can go round for ever. Far drops are a soft hush; near ones are heard one by one, each a tiny bubble ringing as it closes.
    static func rain(heavy: Bool, seconds: Double = 11) -> AVAudioPCMBuffer {
        let n = Int(seconds * rate), over = Int(1.2 * rate), all = n + over
        var out = [[Float](repeating: 0, count: all), [Float](repeating: 0, count: all)]
        for c in 0..<2 {
            var g = Noise(s: UInt32(7_919 * (c + 1) + (heavy ? 104_729 : 0)))
            var low: Float = 0, soft: Float = 0, soft2: Float = 0, body: Float = 0, swell: Float = 0
            let cut = pole(heavy ? 420 : 900), top = pole(heavy ? 2_300 : 2_700), deep = pole(170), slow = pole(0.7)
            for i in 0..<all {
                let w = g.next()
                low += (w - low) * cut
                soft += (w - low - soft) * top; soft2 += (soft - soft2) * top
                body += (w - body) * deep
                swell += (g.next() - swell) * slow
                out[c][i] = soft2 * (heavy ? 0.20 : 0.075) * (1 + swell * 14) + body * (heavy ? 0.34 : 0.05)
            }
        }
        var g = Noise(s: heavy ? 65_537 : 31_337)
        for _ in 0..<Int((heavy ? 210 : 46) * Double(all) / rate) {
            let start = Int(g.unit() * Float(all - 1)), pan = g.unit(), size = pow(g.unit(), 3)
            // big drops ring lower and longer
            let pitch = 900 + 3_800 * (1 - size) * (0.5 + 0.5 * g.unit()), ring = 0.0025 + 0.011 * size, loud = (0.012 + 0.10 * size) * (heavy ? 0.75 : 1)
            let count = min(all - start, Int(ring * 7 * Float(rate)))
            var phase: Float = 0, thud: Float = 0
            for i in 0..<count {
                let t = Float(i) / Float(rate), fade = exp(-t / ring) * min(1, t / 0.0006)
                phase += 2 * .pi * pitch * (1 + t * 9) / Float(rate)
                thud += (g.next() - thud) * 0.35
                let v = (sin(phase) * 0.6 + thud * 0.7) * fade * loud
                out[0][start + i] += v * (1 - pan * 0.8); out[1][start + i] += v * (0.2 + pan * 0.8)
            }
        }
        // the end runs into the beginning
        for c in 0..<2 {
            for i in 0..<over { let k = Float(i) / Float(over); out[c][i] = out[c][i] * sqrt(k) + out[c][n + i] * sqrt(1 - k) }
            out[c].removeLast(over)
        }
        level(&out, to: heavy ? 0.085 : 0.05)
        return buffer(out[0], out[1])
    }

    private static func level(_ out: inout [[Float]], to rms: Float) {
        let sum = out.reduce(Float(0)) { $0 + $1.reduce(0) { $0 + $1 * $1 } }, k = rms / max(1e-6, sqrt(sum / Float(out[0].count * 2)))
        for c in 0..<2 { for i in out[c].indices { out[c][i] = tanh(out[c][i] * k) } }
    }

    /// One roll of thunder. The channel is kilometres long, so its sound arrives in pieces: a crack if it is near, then the rest of it
    /// rolling in from farther and farther away, lower and lower.
    static func thunder(distance: Float, seed: UInt32) -> AVAudioPCMBuffer {
        var g = Noise(s: (seed &* 2_654_435_761) | 1)
        let near = 1 - distance, length = 7 + 3 * distance + 2 * g.unit(), n = Int(length * Float(rate))
        // when each stretch of the channel is heard, and how strongly
        var claps: [(at: Float, size: Float, rise: Float, fall: Float)] = [(0, 1, 0.012 + 0.35 * distance, 0.5 + 0.5 * distance)]
        for _ in 0..<(11 + Int(g.unit() * 7)) {
            let at = pow(g.unit(), 1.25) * length * 0.7
            claps.append((at, (0.35 + 0.65 * g.unit()) * exp(-at / 3.8), 0.04 + 0.22 * g.unit() + 0.2 * distance, 0.35 + 0.9 * g.unit()))
        }
        let cracks = (0..<5).map { _ in g.unit() * 0.22 }
        // the strength is worked out in short steps; between them it moves in a straight line
        let hop = 64, marks = (0...(n / hop + 1)).map { k -> Float in
            let t = Float(k * hop) / Float(rate)
            return claps.reduce(Float(0)) { sum, c in t < c.at ? sum : sum + c.size * (1 - exp(-(t - c.at) / c.rise)) * exp(-(t - c.at) / c.fall) }
                * min(1, (length - t) / 2.2)
        }
        var out = [[Float](repeating: 0, count: n), [Float](repeating: 0, count: n)]
        for c in 0..<2 {
            var h = Noise(s: seed &* 31 &+ UInt32(c * 977 + 5) | 1), a: Float = 0, b: Float = 0, deep: Float = 0, dc: Float = 0, snap: Float = 0, k: Float = 0
            for i in 0..<n {
                let t = Float(i) / Float(rate)
                if i % hop == 0 { k = pole(70 + 60 * near + 1_500 * near * near * exp(-t / 0.35) + 260 * near * exp(-t / 1.6)) }
                let w = h.next(), u = Float(i % hop) / Float(hop), e = marks[i / hop] * (1 - u) + marks[i / hop + 1] * u
                a += (w - a) * k; b += (a - b) * k
                deep += (w - deep) * 0.012
                var v = (b * 1.5 / sqrt(k) + deep * 3.2) * e
                if near > 0.45, t < 0.5 {
                    snap += (w - snap) * 0.5
                    for at in cracks where t >= at { v += (w - snap) * exp(-(t - at) / 0.018) * (near - 0.45) * 2.4 }
                }
                dc += (v - dc) * 0.004
                out[c][i] = v - dc
            }
        }
        let peak = max(out[0].map(abs).max()!, out[1].map(abs).max()!), k = (0.92 - 0.5 * distance) / max(1e-6, peak) * 1.35
        for c in 0..<2 { for i in 0..<n { out[c][i] = tanh(out[c][i] * k) } }
        return buffer(out[0], out[1])
    }
}
