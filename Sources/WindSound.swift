import AVFoundation

/// The ambience: looped CC0 recordings of soft wind and a fireplace, with a synthesized wind as fallback.
final class WindSound {
    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode!
    private var running = false
    private var player: AVAudioPlayerNode?
    private var fire: AVAudioPlayerNode?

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
                // only a soft, low hush: the brown noise is smoothed again so nothing hisses
                let cut = 0.012 + 0.02 * self.gustNow
                self.hissL += (self.brownL - self.hissL) * cut
                self.hissR += (self.brownR - self.hissR) * cut
                self.bodyL += (self.hissL - self.bodyL) * 0.08
                self.bodyR += (self.hissR - self.bodyR) * 0.08
                let amp = self.level * (0.45 + 0.55 * self.gustNow) * 9
                left[f] = self.bodyL * amp
                right[f] = self.bodyR * amp
            }
            return noErr
        }
        // bundled CC0 recordings (OpenGameArt): a snowy wind bed and a soft fireplace, each looped seamlessly
        func loop(_ name: String) -> AVAudioPlayerNode? {
            guard let url = Bundle.main.url(forResource: name, withExtension: "m4a"),
                  let file = try? AVAudioFile(forReading: url),
                  let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                  (try? file.read(into: buf)) != nil else { return nil }
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: engine.mainMixerNode, format: file.processingFormat)
            p.scheduleBuffer(buf, at: nil, options: .loops)
            p.volume = 0
            return p
        }
        player = loop("ambience-wind")
        fire = loop("ambience-fire")
        if player != nil { return }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
    }

    private func white() -> Float {
        rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5
        return Float(rng) / Float(UInt32.max) * 2 - 1
    }

    func set(on: Bool, volume v: Double, fireplace: Bool = true) {
        volume = on ? Float(v) * 0.7 : 0
        player?.volume = on ? Float(v) * 0.9 : 0
        fire?.volume = on && fireplace ? Float(v) * 0.6 : 0
        if on && !running {
            running = (try? engine.start()) != nil
            if running { player?.play(); fire?.play() }
        } else if !on && running {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, self.volume == 0, self.running else { return }
                self.engine.pause()
                self.running = false
            }
        }
    }
}
