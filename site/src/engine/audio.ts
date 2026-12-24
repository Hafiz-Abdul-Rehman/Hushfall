import type { Fall } from '../chapters'

/** The app's own sounds. Nothing is fetched until somebody asks to hear them. */
export class Sound {
  on = false
  private ctx?: AudioContext
  private loops: Record<string, GainNode> = {}
  private rolls: AudioBuffer[] = []
  private want: Record<string, number> = {}

  async toggle() {
    this.on = !this.on
    if (this.on && !this.ctx) {
      const ctx = (this.ctx = new AudioContext())
      const load = async (n: string) => ctx.decodeAudioData(await (await fetch(`/sound/${n}.m4a`)).arrayBuffer())
      const loop = async (n: string) => {
        const gain = ctx.createGain(), src = ctx.createBufferSource()
        gain.gain.value = 0
        src.buffer = await load(n)
        src.loop = true
        src.connect(gain).connect(ctx.destination)
        src.start()
        this.loops[n] = gain
        this.mix()
      }
      void Promise.all([loop('wind'), loop('rain'), load('near').then(b => (this.rolls[0] = b)), load('mid').then(b => (this.rolls[1] = b))]).catch(() => {})
    }
    if (this.on) void this.ctx?.resume()
    this.mix()
    return this.on
  }

  season(f: Fall, pour: number) {
    this.want = { wind: f === 'rain' ? 0.12 + pour * 0.2 : f === 'fireflies' ? 0.16 : 0.42, rain: f === 'rain' ? 0.35 + pour * 0.9 : 0 }
    this.mix()
  }

  private mix() {
    if (!this.ctx) return
    for (const n in this.loops) this.loops[n].gain.setTargetAtTime(this.on ? (this.want[n] ?? 0) : 0, this.ctx.currentTime, 0.6)
  }

  thunder(near: boolean, pan: number) {
    const b = this.rolls[near ? 0 : 1]
    if (!this.on || !this.ctx || !b) return
    const s = this.ctx.createBufferSource(), g = this.ctx.createGain(), p = this.ctx.createStereoPanner()
    s.buffer = b; g.gain.value = near ? 0.9 : 0.7; p.pan.value = pan
    s.connect(g).connect(p).connect(this.ctx.destination)
    s.start(this.ctx.currentTime + (near ? 0.06 : 1.1))
  }

  /** A small wooden tap: petting, landing, shaking a globe. */
  tap(pitch = 1) {
    if (!this.on || !this.ctx) return
    const t = this.ctx.currentTime, o = this.ctx.createOscillator(), g = this.ctx.createGain()
    o.frequency.setValueAtTime(520 * pitch, t); o.frequency.exponentialRampToValueAtTime(300 * pitch, t + 0.09)
    g.gain.setValueAtTime(0, t); g.gain.linearRampToValueAtTime(0.12, t + 0.004); g.gain.exponentialRampToValueAtTime(0.0008, t + 0.2)
    o.connect(g).connect(this.ctx.destination); o.start(t); o.stop(t + 0.22)
  }
}
