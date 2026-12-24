import AVFoundation

/// The ambience: looped CC0 recordings of soft wind and a fireplace, with a synthesized wind as fallback, and rain and thunder.
final class WindSound {
    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode!
    private var running = false
    private var player: AVAudioPlayerNode?
    private var fire: AVAudioPlayerNode?
    private var showers: [AVAudioPlayerNode] = [], making = false          // light rain, heavy rain
    private var rolls: [AVAudioPlayerNode] = [], turn = 0
    private var on = false, loud: Float = 0, hearth: Float = 0
    private var rain: Float = 0, storm: Float = 0

    /// Set from the main thread; read on the audio thread. Plain floats are fine for a smooth ambience.
    var volume: Float = 0
    var gust: Float = 0.5 {
        didSet { if storm > 0, abs(gust - heard) > 0.03 { heard = gust; player?.volume = windLevel } }
    }
    private var heard: Float = 0.5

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
        for _ in 0..<2 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: engine.mainMixerNode, format: RainSound.format)
            rolls.append(p)
        }
        if player != nil { return }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
    }

    private func white() -> Float {
        rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5
        return Float(rng) / Float(UInt32.max) * 2 - 1
    }

    func set(on: Bool, volume v: Double, fireplace: Bool = true) {
        self.on = on
        loud = Float(v)
        hearth = fireplace ? 1 : 0
        gather()
        mix()
        if on && !running {
            running = (try? engine.start()) != nil
            if running { ([player, fire] + showers).forEach { $0?.play() } }
        } else if !on && running {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, self.volume == 0, self.running else { return }
                self.engine.pause()
                self.running = false
            }
        }
    }

    /// Under rain the wind steps back; in a storm it comes and goes with the gusts you see.
    private var windLevel: Float {
        guard on else { return 0 }
        return loud * (storm > 0 ? 0.45 + 0.55 * heard : (rain > 0 ? 0.3 : 0.9))
    }

    private func mix() {
        volume = on ? loud * 0.7 : 0
        player?.volume = windLevel
        fire?.volume = on ? loud * 0.6 * hearth : 0
        guard showers.count == 2 else { return }
        let k = on && rain > 0 ? loud : 0
        showers[0].volume = k * 1.5 * (1 - 0.6 * max(0, rain - 0.4) / 0.6)
        showers[1].volume = k * 1.5 * max(0, rain - 0.25) / 0.75
    }

    /// How hard it is raining, 0 to 1, and whether there is a storm.
    func weather(rain: Float, storm: Bool) {
        guard rain != self.rain || (storm ? 1 : 0) != self.storm else { return }
        self.rain = rain
        self.storm = storm ? 1 : 0
        gather()
        mix()
    }

    /// The rain is only made once someone can hear it, and let go of when it stops.
    private func gather() {
        if on, rain > 0, showers.isEmpty, !making {
            making = true
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let made = [RainSound.rain(heavy: false), RainSound.rain(heavy: true)]
                DispatchQueue.main.async { self?.begin(made) }
            }
        } else if !on || rain == 0, !showers.isEmpty {
            let done = showers
            showers = []
            done.forEach { $0.stop(); engine.detach($0) }
        }
    }

    private func begin(_ made: [AVAudioPCMBuffer]) {
        making = false
        guard on, rain > 0, showers.isEmpty else { return }
        showers = made.map { sound in
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: engine.mainMixerNode, format: RainSound.format)
            p.scheduleBuffer(sound, at: nil, options: .loops)
            p.volume = 0
            if running { p.play() }
            return p
        }
        mix()
    }

    /// Thunder that is heard after its lightning, by as much as it is far away.
    func thunder(_ s: Storm.Strike) {
        guard on, loud > 0 else { return }
        let due = DispatchTime.now() + s.delay
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let sound = RainSound.thunder(distance: Float(s.distance), seed: UInt32(truncatingIfNeeded: s.seed))
            DispatchQueue.main.asyncAfter(deadline: due) {
                guard let self, self.on, self.running, Storm.on else { return }
                let p = self.rolls[self.turn]
                self.turn = 1 - self.turn
                p.volume = self.loud * 1.6
                p.pan = Float(s.x - 0.5) * 1.1
                p.scheduleBuffer(sound, at: nil, options: .interrupts)
                p.play()
            }
        }
    }
}
