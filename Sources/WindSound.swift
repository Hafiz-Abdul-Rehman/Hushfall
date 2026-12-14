import AVFoundation

/// Soft winter wind, synthesized live (no audio files): filtered noise that swells with the gusts.
final class WindSound {
    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode!
    private var running = false

    /// Set from the main thread; read on the audio thread. Plain floats are fine for a smooth ambience.
    var volume: Float = 0
    var gust: Float = 0.5

    private var level: Float = 0
    private var gustNow: Float = 0.5
    private var brownL: Float = 0, brownR: Float = 0
    private var hissL: Float = 0, hissR: Float = 0
    private var bodyL: Float = 0, bodyR: Float = 0
    private var rng: UInt32 = 22_222

    init() {
        let out = engine.outputNode.inputFormat(forBus: 0)
        let rate = out.sampleRate > 0 ? out.sampleRate : 44_100
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else { return }
        source = AVAudioSourceNode(format: format) { [unowned self] _, _, frames, abl -> OSStatus in
            let bufs = UnsafeMutableAudioBufferListPointer(abl)
            let left = bufs[0].mData!.assumingMemoryBound(to: Float.self)
            let right = bufs.count > 1 ? bufs[1].mData!.assumingMemoryBound(to: Float.self) : left
            for f in 0..<Int(frames) {
                self.level += (self.volume - self.level) * 0.00008
                self.gustNow += (self.gust - self.gustNow) * 0.00004
                let wl = self.white(), wr = self.white()
                self.brownL = (self.brownL + 0.02 * wl) / 1.02
                self.brownR = (self.brownR + 0.02 * wr) / 1.02
                // a gentle airy layer whose brightness follows the gusts
                let cut = 0.02 + 0.06 * self.gustNow
                self.hissL += (wl - self.hissL) * cut
                self.hissR += (wr - self.hissR) * cut
                self.bodyL += (self.hissL - self.bodyL) * 0.25
                self.bodyR += (self.hissR - self.bodyR) * 0.25
                let amp = self.level * (0.35 + 0.65 * self.gustNow)
                left[f] = (self.brownL * 2.6 + self.bodyL * 0.55) * amp
                right[f] = (self.brownR * 2.6 + self.bodyR * 0.55) * amp
            }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
    }

    private func white() -> Float {
        rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5
        return Float(rng) / Float(UInt32.max) * 2 - 1
    }

    func set(on: Bool, volume v: Double) {
        volume = on ? Float(v) * 0.9 : 0
        if on && !running {
            running = (try? engine.start()) != nil
        } else if !on && running {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, self.volume == 0, self.running else { return }
                self.engine.pause()
                self.running = false
            }
        }
    }
}
