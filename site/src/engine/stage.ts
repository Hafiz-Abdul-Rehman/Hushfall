import { CHAPTERS, KINDS, type Fall, type Kind, type Spot } from '../chapters'
import { Sound } from './audio'
import { Friend } from './friends'
import { Garland } from './garland'
import { clamp, lerp, rand, smooth, Spring } from './util'
import { Letters, Weather } from './weather'

const N = CHAPTERS.length
interface Word { el: HTMLElement; letters: { el: HTMLElement; y: Spring; r: Spring; cx: number; cy: number; u: number }[]; snow: Letters | null; x: number }
/** Rests at each season and hurries between them. */
const dwell = (p: number) => { const i = Math.floor(p), f = p - i; return i + smooth((f - 0.26) / 0.48) }
/** Where there is no room above the window, everybody stands on the ground. */
const row = (from: number, step: number) => Object.fromEntries(KINDS.map((k, i) => [k, { on: 'ground', x: from + i * step, z: i % 2 ? 0.9 : 0.4 }])) as Record<Kind, Spot>
const SHORT = row(0.12, 0.192), LOW = row(0.07, 0.092)
const WIND: Record<Fall, number> = { snow: 0.22, petals: 0.34, fireflies: 0.05, leaves: 0.55, rain: 0.35 }
const TINT: Record<Fall, string> = { snow: '255,255,255', petals: '255,214,226', fireflies: '120,170,120', leaves: '226,140,62', rain: '222,234,255' }

export interface Parts {
  stage: HTMLElement; worlds: HTMLImageElement[]; nears: HTMLImageElement[]; back: HTMLCanvasElement; front: HTMLCanvasElement
  dark: HTMLElement; flash: HTMLElement; win: HTMLElement; winShade: HTMLElement; panels: HTMLElement[]; names: HTMLElement[]; words: HTMLElement[]; umbrella: HTMLElement; wire: SVGPathElement; bulbs: HTMLElement[]
  friends: Record<Kind, { el: HTMLElement; art: HTMLElement; shade: HTMLElement }>
}

export class Stage {
  weather = new Weather()
  sound = new Sound()
  friends: Friend[] = []
  chapter = 0
  onChapter: (i: number) => void = () => {}
  calm = matchMedia('(prefers-reduced-motion: reduce)').matches
  flashes = !this.calm
  private garland: Garland
  private raf = 0; private last = 0; private t = 0
  private w = 1; private h = 1; private small = false; /** A phone on its side: words on the left, window on the right. */ private low = false; private unit = 1; private ground = 1; private size = 200
  private bg: CanvasRenderingContext2D; private fg: CanvasRenderingContext2D; private dpr = 1
  private mx = new Spring(0, 40, 12); private my = new Spring(0, 40, 12)
  private px = -999; private py = -999; private pvx = 0; private pvy = 0; private moved = 0; private seen = 0
  // the window
  private wx = new Spring(0, 62, 11.5); private wb = new Spring(0, 62, 11.5); private wh = new Spring(280, 170, 24); private wa = new Spring(0, 90, 7); private winW = 500; private z = 1
  private pvw: [number, number] = [0, 0]
  private rough = 0
  // the umbrella
  private ub = new Spring(0, 90, 11); private ux = new Spring(0, 120, 16); private uxTo = 0.68; private umb = 400
  private words: Word[] = []; private capped = 0
  // the walk: where the page is in the year, 0 in winter to 5 at night, and how fast it is going
  p = 0; private vp = 0; private heights: number[] = []; private widths: number[] = []; private fits: number[] = []; private drop = { x: 0, b: 0, p: 0 }; private windy = 0
  private drag: { what: 'win' | 'umbrella' | Friend; dx: number; dy: number; id: number; far: number; at: number } | null = null
  private press: { x: number; y: number; at: number } | null = null
  private pour = 0.45; private gloom = 0; private nextBolt = 5; private pets = 0
  private off: (() => void)[] = []
  private slow = 0; private quality = 1
  private started = false

  constructor(private el: Parts) {
    this.bg = el.back.getContext('2d')!; this.fg = el.front.getContext('2d')!
    this.garland = new Garland(el.wire, el.bulbs)
    this.friends = KINDS.map(k => new Friend(k, el.friends[k].el, el.friends[k].art, el.friends[k].shade))
    this.resize()
    this.p = clamp(scrollY / this.unit, 0, N - 1)
    const c = CHAPTERS[this.chapter = Math.round(this.p)]
    this.wx.set(this.homeX()); this.wb.set(this.homeB()); this.wh.set(this.heights[this.chapter] || 280)
    this.weather.fall = c.fall; this.weather.wind = WIND[c.fall]; this.weather.fillSky()
    if (c.fall === 'snow') this.weather.ledge.fill(0.8)
    this.friends.forEach((f, i) => { f.send(this.spots()[f.kind]); const s = f.spot; f.x = s.on === 'ground' ? s.x * this.w : this.wx.x + (s.x - 0.5) * this.winW; f.y = this.calm ? this.ground : -120 - i * 210; if (!this.calm) f.drop(0, 0) })
    this.listen()
    this.onChapter(this.chapter)
  }

  private at(k: number) { return CHAPTERS[clamp(k, 0, N - 1)] }
  private seats(k: number) { const c = this.at(k); return this.low ? LOW : !this.small ? c.spots : this.h < 700 ? SHORT : c.small.spots }
  private spots() { return this.seats(this.chapter) }
  /** Where the umbrella stands to begin with. */
  private get stand() { return this.low ? 0.255 : this.small ? 0.42 : 0.68 }
  /** Something every season has its own value for, on the way from one to the next. */
  private between(of: (k: number) => number, p = dwell(this.p)) { const i = Math.min(N - 1, Math.floor(p)); return lerp(of(i), of(Math.min(N - 1, i + 1)), p - i) }
  private wide(k: number) { return this.widths[k] }
  private homeX() { return this.small ? this.w / 2 : this.between(k => clamp((this.low ? 0.75 : this.at(k).win.x) * this.w, this.wide(k) / 2 + 24, this.w - this.wide(k) / 2 - 24)) }
  private up(k: number) { return this.low ? 14 : this.small ? this.at(k).small.up * clamp(this.h / 800, 0.8, 1.1) : this.at(k).win.up * clamp(this.h / 860, 0.75, 1.15) }
  private homeB() { return this.ground - this.between(k => this.up(k)) }
  /** On a phone the window is as large as the room between the words and the friends allows. */
  private measureWindow() {
    const head = this.small ? 41 : 43
    this.fits = this.el.panels.map((e, k) => {
      e.style.width = this.widths[k] + 'px'
      if (!this.small && !this.low) return 1
      const word = this.el.words[k], over = this.low ? 66 : word.offsetTop + word.offsetHeight + (Object.values(this.seats(k)).some(q => q.on === 'window') ? this.size * 0.6 : 4)
      const room = this.ground - this.up(k) - over - head
      let fit = 1
      for (let n = 0; n < 5 && e.offsetHeight * fit > room && fit > 0.74; n++) { fit = Math.max(0.74, fit * 0.94); e.style.width = this.widths[k] / fit + 'px' }
      return fit
    })
    this.heights = this.el.panels.map((e, k) => e.offsetHeight * this.fits[k] + head)
  }

  resize = () => {
    const { stage, back, front } = this.el
    this.w = stage.clientWidth; this.h = stage.clientHeight; this.small = this.w < 760; this.low = !this.small && this.h < 520
    this.unit = document.querySelector<HTMLElement>('[data-chapter]')?.offsetHeight || this.h
    this.dpr = Math.min(devicePixelRatio || 1, this.small ? 2 : 1.6) * this.quality
    for (const c of [back, front]) { c.width = Math.round(this.w * this.dpr); c.height = Math.round(this.h * this.dpr) }
    const near = clamp(this.w * 0.2, 190, this.h * 0.4)
    stage.style.setProperty('--near', near + 'px')
    this.ground = this.h - near * (this.small ? 0.47 : 0.34)
    this.size = this.small ? clamp(Math.min(this.w * 0.33, this.h * 0.165), 92, 150) : clamp(Math.min(this.h * 0.285, this.w * 0.17), this.low ? 96 : 150, 330)
    this.friends.forEach(f => f.resize(this.size * (f.kind === 'button' ? 1.02 : 1)))
    this.z = this.small ? 1 : clamp(Math.min(this.h / 860, this.w / 1440), 1, 1.45)
    stage.style.setProperty('--z', this.z.toFixed(3))
    this.widths = CHAPTERS.map(c => this.small ? Math.min(this.w - 28, 430) : Math.min(c.win.w * this.z, this.w * 0.46))
    this.measureWindow()
    this.winW = this.between(k => this.widths[k])
    this.weather.w = this.w; this.weather.h = this.h; this.weather.ground = this.ground; this.weather.small = this.small; this.weather.dpr = this.dpr
    this.weather.ledge.resize(this.winW)
    this.garland.resize(this.w, this.h)
    this.drop = { x: 0, b: 0, p: 0 }
    const uh = this.umb = this.size * (this.low ? 1.5 : this.small ? 1.72 : 2.08)
    this.el.umbrella.style.height = uh + 'px'; this.el.umbrella.style.width = uh * 900 / 780 + 'px'
    this.uxTo = this.stand
    this.measure()
  }

  /** Finds the letters of the big words, and the tops of them where snow will lie. */
  private measure() {
    const first = !this.words.length
    this.words = this.el.words.map((el, k) => {
      const all = Array.from(el.querySelectorAll<HTMLElement>('[data-letter]')), old = this.words[k]
      return {
        el, x: 1e9, snow: CHAPTERS[k].fall === 'snow' ? new Letters() : null,
        letters: all.map((s, i) => {
          const l = old?.letters[i], y = l?.y ?? new Spring(0, 150, 11), r = l?.r ?? new Spring(0, 120, 9)
          // the name comes down with the friends
          if (first && k === 0 && !this.calm) { y.x = -this.h * 0.46 - i * 46; r.x = rand(-0.5, 0.5) }
          return { el: s, y, r, cx: s.offsetLeft + s.offsetWidth / 2, cy: s.offsetTop + s.offsetHeight / 2, u: all.length > 1 ? i / (all.length - 1) : 0.5 }
        }),
      }
    })
    void document.fonts.load('800 80px "Sour Gummy Variable"').then(() => {
      for (const w of this.words) {
        for (const l of w.letters) { l.cx = l.el.offsetLeft + l.el.offsetWidth / 2; l.cy = l.el.offsetTop + l.el.offsetHeight / 2 }
        if (w.snow) { w.snow.measure(w.el); w.snow.fill() }
      }
      this.measureWindow()
    })
  }

  /** One frame, so that the page has its shape before anything on it moves. */
  settle() { this.advance(0.001) }

  /** Shows every season once, too faint to see, so that the first real visit has nothing left to unpack. */
  private async prime() {
    for (let k = 1; k < N; k++) {
      for (const e of [this.el.worlds[k], this.el.nears[k]]) {
        for (let n = 0; n < 80 && !e.getAttribute('src'); n++) await new Promise(r => setTimeout(r, 50))
        await e.decode().catch(() => {})
        const veil = e.parentElement!
        // both ways it is going to be shown: cut in from the side, and then whole
        const cut = e === this.el.worlds[k] && !veil.classList.contains('front')
        veil.classList.add('prime')
        if (cut) { veil.classList.add('front'); await new Promise(r => setTimeout(r, 110)); if (k !== Math.floor(this.p) + 1) veil.classList.remove('front') }
        await new Promise(r => setTimeout(r, 110))
        veil.classList.remove('prime')
      }
    }
  }

  start() { if (!this.started) { this.started = true; setTimeout(() => void this.prime(), 900); this.last = performance.now(); this.raf = requestAnimationFrame(this.tick) } }
  destroy() { cancelAnimationFrame(this.raf); this.off.forEach(f => f()) }

  setPour(v: number) { this.pour = v; this.mix() }
  private mix() { this.sound.season(CHAPTERS[this.chapter].fall, this.pour) }
  async toggleSound() { const on = await this.sound.toggle(); this.mix(); return on }
  go(i: number) { this.garland.ring(i); scrollTo({ top: clamp(i, 0, N - 1) * this.unit, behavior: this.calm ? 'auto' : 'smooth' }) }
  call(k: Kind) { const f = this.friends.find(f => f.kind === k)!; f.greet(); f.cheer(2); for (let i = 0; i < 3; i++) setTimeout(() => this.weather.love(f.x, f.y - this.size * 0.75), i * 130); this.sound.tap(1.1 + KINDS.indexOf(k) * 0.12) }
  /** For people who would rather press a button than drag. */
  rattle() { let n = 0; const hit = () => { this.wx.v += (n % 2 ? -1 : 1) * 1500; this.wb.v -= 260; this.rough = 1; this.sound.tap(0.7); if (++n < 5) setTimeout(hit, 110) }; hit() }

  strike(x: number, y: number) {
    const near = y > this.ground * 0.72 || Math.abs(x - this.w / 2) < this.w * 0.2
    if (this.flashes) this.weather.strike(x, Math.min(y, this.ground), near)
    this.sound.thunder(near, clamp((x / this.w) * 2 - 1, -0.8, 0.8))
    if (near) { this.friends.forEach(f => { if (Math.abs(f.x - x) < this.w * 0.34) f.startle(x) }); this.weather.puff(x, y, 0.7); if (y > this.ground * 0.9) this.weather.burst(x, this.ground, 26, TINT.rain, 1.4) }
  }

  private listen() {
    const on = <K extends keyof WindowEventMap>(k: K, f: (e: WindowEventMap[K]) => void, o?: AddEventListenerOptions) => { addEventListener(k, f, o); this.off.push(() => removeEventListener(k, f, o)) }
    on('resize', () => { if (this.el.stage.clientWidth !== this.w || this.el.stage.clientHeight !== this.h) this.resize() })
    on('pointermove', e => {
      const now = performance.now(), dt = Math.max(0.006, (now - this.moved) / 1000)
      if (now - this.moved < 120) { this.pvx = lerp(this.pvx, (e.clientX - this.px) / dt, 0.5); this.pvy = lerp(this.pvy, (e.clientY - this.py) / dt, 0.5) } else this.pvx = this.pvy = 0
      this.px = e.clientX; this.py = e.clientY; this.moved = now; this.seen = this.t
      this.mx.to = (e.clientX / this.w) * 2 - 1; this.my.to = (e.clientY / this.h) * 2 - 1
      if (!this.drag || this.drag.what === 'umbrella') this.weather.stir(this.px, this.py, this.pvx, this.pvy)
      if (this.drag) this.drag.far += Math.hypot(e.movementX, e.movementY)
      if (!this.drag && e.pointerType === 'mouse') this.stroke()
    }, { passive: true })
    on('pointerdown', e => {
      if (e.button) return
      this.px = e.clientX; this.py = e.clientY; this.moved = performance.now(); this.seen = this.t; this.pvx = this.pvy = 0
      const t = e.target as HTMLElement
      if (!(t instanceof Element) || t.closest('button,a,input,label,[data-nodrag]')) return
      const at = performance.now(), start = (what: 'win' | 'umbrella' | Friend, x: number, y: number) => { this.drag = { what, dx: x - this.px, dy: y - this.py, id: e.pointerId, far: 0, at }; document.documentElement.dataset.holding = '' ; e.preventDefault() }
      const who = t.closest<HTMLElement>('[data-friend]')
      if (who) { const f = this.friends.find(f => f.kind === who.dataset.friend)!; start(f, f.x, f.y) }
      else if (t.closest('[data-grip]') || (e.pointerType === 'mouse' && t.closest('[data-window]'))) start('win', this.wx.x, this.wb.x)
      else if (t.closest('[data-umbrella]')) start('umbrella', this.ux.x, 0)
      else if (t.closest('[data-stage]') && !t.closest('[data-window]')) this.press = { x: this.px, y: this.py, at }
    })
    const up = (e: PointerEvent, lost: boolean) => {
      delete document.documentElement.dataset.holding
      const d = this.drag, q = this.press; this.drag = this.press = null
      const quiet = performance.now() - this.moved > 90
      if (d) {
        if (d.what === 'win') { this.drop = { x: this.wx.to - this.homeX(), b: Math.min(this.wb.to, this.ground + 16) - this.homeB(), p: this.p } }
        else if (d.what !== 'umbrella') {
          const f = d.what
          if (f.mode === 'held') f.drop(quiet ? 0 : this.pvx, quiet ? 0 : this.pvy, true)
          else { f.cheer(1.6); f.greet(); this.weather.love(f.x, f.y - this.size * 0.75); this.sound.tap(1.3) }
        }
      } else if (q && !lost && Math.hypot(e.clientX - q.x, e.clientY - q.y) < 14) {
        const held = performance.now() - q.at
        if (CHAPTERS[this.chapter].fall === 'rain' && held > 300) this.strike(e.clientX, e.clientY)
        else { this.weather.puff(e.clientX, e.clientY, clamp(0.7 + held / 700, 0.7, 1.8)); if (e.clientY > this.ground - 40) this.weather.burst(e.clientX, e.clientY, 18, TINT[CHAPTERS[this.chapter].fall], 1.2); this.sound.tap(0.8) }
      }
    }
    on('pointerup', e => up(e, false)); on('pointercancel', e => up(e, true))
    const leave = () => { this.seen = -99 }
    document.addEventListener('pointerleave', leave); this.off.push(() => document.removeEventListener('pointerleave', leave))
    const vis = () => { cancelAnimationFrame(this.raf); if (!document.hidden && this.started) { this.last = performance.now(); this.raf = requestAnimationFrame(this.tick) } }
    document.addEventListener('visibilitychange', vis); this.off.push(() => document.removeEventListener('visibilitychange', vis))
  }

  /** Rubbing a friend with the pointer. */
  private stroke() {
    for (const f of this.friends) {
      const [hx, hy] = f.head, dx = (this.px - hx) / (this.size * 0.3), dy = (this.py - hy) / (this.size * 0.42)
      if (dx * dx + dy * dy > 1) continue
      f.wake(); f.petted += Math.min(40, Math.hypot(this.pvx, this.pvy) * 0.016)
      f.tilt.v += clamp(this.pvx, -800, 800) * 0.0009
      if (f.petted > 95) { f.petted = 0; f.cheer(1.3); this.weather.love(f.x, f.y - this.size * 0.78); f.squash.v -= 1.6; if (++this.pets % 2) this.sound.tap(1.35) }
    }
  }

  private tick = (now: number) => {
    this.raf = requestAnimationFrame(this.tick)
    const raw = (now - this.last) / 1000; this.last = now
    const dt = clamp(raw, 0.001, 0.034)
    // a machine that cannot keep up gets fewer pixels, not fewer frames
    this.slow = lerp(this.slow, raw > 0.024 && raw < 0.2 ? 1 : 0, 0.02)
    if (this.slow > 0.75 && this.quality > 0.55) { this.quality -= 0.2; this.slow = 0; const keep = this.drop; this.resize(); this.drop = keep }
    this.advance(dt)
    this.pvx *= 1 - dt * 7; this.pvy *= 1 - dt * 7
  }

  /** For checking the page without waiting for it. */
  skip(seconds: number) { for (let s = 0; s < seconds; s += 1 / 60) this.advance(1 / 60) }

  private advance(dt: number) {
    this.t += dt
    this.scroll(dt); this.window(dt); this.umbrella(dt); this.cast(dt); this.sky(dt); this.write(dt)
    if (!this.ready) { this.ready = true; this.el.stage.dataset.ready = '' }
  }

  private scroll(dt: number) {
    // the page follows the wheel the way a sledge follows a rope: no steps, and it glides to a stop
    const goal = clamp(scrollY / this.unit, 0, N - 1), was = this.p
    this.p = this.calm ? goal : lerp(this.p, goal, 1 - Math.exp(-dt * 7.5))
    if (Math.abs(goal - this.p) < 0.0004) this.p = goal
    const moved = this.p - was; this.vp = lerp(this.vp, moved / dt, 1 - Math.exp(-dt * 14))
    const p = this.p, i = Math.min(N - 1, Math.floor(p)), f = p - i
    if (moved) this.weather.travel(moved * this.w)
    this.windy = lerp(this.windy, clamp(this.vp * 1.4, -1.6, 1.6), 1 - Math.exp(-dt * 5))
    this.mx.step(dt); this.my.step(dt)
    const sx = this.calm ? 0 : this.mx.x, sy = this.calm ? 0 : this.my.x
    // the seasons lie side by side. Trees far away pass slowly, the hills we walk on pass quickly
    const edge = lerp(1.02, -0.3, lerp(f, smooth(f), 0.55)) * this.w
    for (let k = 0; k < N; k++) {
      const show = k === i || (k === i + 1 && f > 0), cut = k === i + 1, d = p - k
      for (const e of [this.el.worlds[k], this.el.nears[k]]) { const veil = e.parentElement!, seen = show ? 'visible' : 'hidden'; if (veil.style.visibility !== seen) veil.style.visibility = seen }
      if (!show) continue
      const far = this.el.worlds[k], veil = far.parentElement!, slide = cut ? edge : 0
      if (veil.classList.contains('front') !== cut) veil.classList.toggle('front', cut)
      veil.style.transform = `translate3d(${slide.toFixed(1)}px,0,0)`
      far.style.transform = `translate3d(${(-sx * 9 - slide - d * 0.095 * this.w).toFixed(1)}px,${(-sy * 5).toFixed(1)}px,0)`
      this.el.nears[k].parentElement!.style.transform = `translate3d(${(-d * this.w - sx * 15).toFixed(1)}px,${(Math.max(0, -sy) * 3).toFixed(1)}px,0)`
    }
    const c = Math.round(p)
    this.weather.fall = this.at(i).fall; this.weather.next = this.at(i + 1).fall; this.weather.blend = f
    if (c !== this.chapter) {
      this.chapter = c
      this.friends.forEach(q => { if (!(this.drag && this.drag.what === q)) q.send(this.spots()[q.kind]) })
      this.el.stage.dataset.season = CHAPTERS[c].id
      this.mix(); this.garland.ring(c)
      this.nextBolt = rand(2.4, 4)
      this.onChapter(c)
    }
    // between two places on the ground the friends walk with the scroll
    const from = this.seats(i), to = this.seats(i + 1)
    if (Math.abs(moved) > 0.00002) for (const q of this.friends) {
      const a = from[q.kind], b = to[q.kind]
      if (a.on === 'ground' && b.on === 'ground' && q.spot.on === 'ground' && q.mode !== 'held' && q.mode !== 'fly') q.spot = { on: 'ground', x: lerp(a.x, b.x, smooth(f)), z: lerp(a.z ?? 0.5, b.z ?? 0.5, smooth(f)) }
    }
    this.away = smooth((Math.abs(p - c) - 0.05) / 0.2)
    this.garland.glow(p)
  }
  private away = 0
  private ready = false

  private window(dt: number) {
    const held = this.drag?.what === 'win', { win, winShade, panels, names } = this.el
    if (held) {
      this.wx.k = this.wb.k = 520; this.wx.c = this.wb.c = 34
      this.wx.to = clamp(this.px + this.drag!.dx, this.winW * 0.2, this.w - this.winW * 0.2)
      this.wb.to = clamp(this.py + this.drag!.dy, this.wh.x + 74, this.ground + 60)
    } else {
      this.wx.k = this.wb.k = 62; this.wx.c = this.wb.c = 11.5
      const keep = 1 - smooth(Math.abs(this.p - this.drop.p) / 0.45)
      this.wx.to = this.homeX() + this.drop.x * keep; this.wb.to = this.homeB() + this.drop.b * keep
    }
    const [ox, oy] = this.pvw
    // two smaller steps keep the stiff springs steady on slow frames
    for (let i = 0; i < 2; i++) { this.wx.step(dt / 2); this.wb.step(dt / 2) }
    const q = dwell(this.p)
    this.wh.to = this.between(k => this.heights[k]); this.wh.k = 320; this.wh.c = 34; this.wh.step(dt)
    const wide = this.between(k => this.widths[k])
    if (Math.abs(wide - this.winW) > 0.05 || !this.ready) { this.winW = wide; win.style.width = wide.toFixed(1) + 'px'; this.weather.ledge.resize(wide) }
    // what the window says goes by inside it, like a view from a train
    panels.forEach((e, k) => {
      const d = k - q, near = Math.abs(d) < 0.999, seen = near ? 'visible' : 'hidden'
      if (e.style.visibility !== seen) e.style.visibility = names[k].style.visibility = seen
      if (!near) return
      e.style.transform = `translate3d(${((this.winW - this.widths[k]) / 2 + d * (this.winW + 60)).toFixed(1)}px,0,0) scale(${this.fits[k].toFixed(3)})`; e.style.setProperty('--d', d.toFixed(3))
      names[k].style.transform = `translate3d(${(d * 90).toFixed(1)}px,0,0)`; names[k].style.opacity = clamp(1 - Math.abs(d) * 2).toFixed(2)
    })
    this.pvw = [this.wx.v, this.wb.v]
    const jolt = Math.hypot(this.wx.v - ox, this.wb.v - oy) / dt
    this.rough = Math.max(this.rough - dt * 2.4, held ? clamp((jolt - 7000) / 26000) : 0)
    const force = Math.max(this.rough, held ? 0 : clamp((jolt - 9000) / 60000) * 0.6)
    if (force > 0.05) this.weather.shake(this.wx.v, this.wb.v, force)
    if (this.rough > 0.42) this.friends.forEach(f => f.topple(this.wx.v))
    this.wa.to = clamp(this.wx.v * 0.00009 - this.vp * 0.035, -0.13, 0.13); this.wa.step(dt)
    const air = clamp((this.ground - this.wb.x) / 60), float = this.calm ? 0 : Math.sin(this.t * 0.9) * 4 * air, tilt = this.wa.x + (this.calm ? 0 : Math.sin(this.t * 0.63) * 0.004 * air), bottom = this.wb.x + float, top = bottom - this.wh.x
    win.style.height = this.wh.x.toFixed(1) + 'px'
    win.style.transform = `translate3d(${(this.wx.x - this.winW / 2).toFixed(1)}px,${top.toFixed(1)}px,0) rotate(${tilt.toFixed(4)}rad)`
    const lift = clamp((this.ground - bottom) / 320)
    winShade.style.transform = `translate3d(${(this.wx.x - this.winW * 0.55).toFixed(1)}px,${(this.ground - 14).toFixed(1)}px,0) scale(${(1 - lift * 0.25).toFixed(3)},1)`
    winShade.style.width = this.winW * 1.1 + 'px'; winShade.style.opacity = (0.75 - lift * 0.5).toFixed(2)
    const L = this.weather.ledge
    L.x = this.wx.x; L.y = top; L.angle = tilt
    this.weather.sunk = CHAPTERS[this.chapter].fall === 'snow' ? (1 - clamp((this.ground - bottom) / 26)) * (1 - this.away) : 0
    this.weather.foot = [this.wx.x, bottom]
  }

  private umbrella(dt: number) {
    const rain = CHAPTERS[this.chapter].fall === 'rain', e = this.el.umbrella
    if (this.drag?.what === 'umbrella') this.uxTo = clamp((this.px + this.drag.dx) / this.w, 0.12, 0.88)
    // it stands on the hill, comes in with it, and opens on the way
    const d = this.p - 4, open = clamp(1.6 - Math.abs(d) * 1.35)
    this.ub.to = open; this.ub.step(dt); this.ux.to = this.uxTo * this.w - d * this.w; if (!this.ux.x || Math.abs(this.ux.to - this.ux.x) > this.w) this.ux.set(this.ux.to)
    this.ux.k = Math.abs(this.vp) > 0.02 ? 900 : 120; this.ux.c = Math.abs(this.vp) > 0.02 ? 60 : 16; this.ux.step(dt / 2); this.ux.step(dt / 2)
    const s = clamp(this.ub.x, 0, 1.2), uh = this.umb, depth = Math.abs(d) > 0.1 ? '19' : ''
    // on its way past, it goes behind the window
    if (e.style.zIndex !== depth) e.style.zIndex = depth
    e.style.visibility = s > 0.02 ? 'visible' : 'hidden'
    const top = this.ground + 12 - uh * 0.877
    if (s > 0.02) e.style.transform = `translate3d(${(this.ux.x - (uh * 900) / 780 / 2).toFixed(1)}px,${top.toFixed(1)}px,0) rotate(${(clamp(this.ux.v * 0.00005, -0.12, 0.12) + (this.calm ? 0 : Math.sin(this.t * 1.1) * 0.008)).toFixed(4)}rad) scale(${(0.25 + 0.75 * s).toFixed(3)},${s.toFixed(3)})`
    this.weather.dome = s > 0.7 ? { x: this.ux.x, y: top + uh * 0.33, r: uh * 0.531 } : null
    if (rain && Math.abs(d) < 0.06) {
      const by = this.uxTo - this.stand, home = this.spots()
      for (const f of this.friends) { const h = home[f.kind]; if (h.on === 'ground' && f.spot.on === 'ground' && f.mode !== 'held') f.spot = { ...f.spot, x: clamp(h.x + by, 0.04, 0.96) } }
    }
  }

  private cast(dt: number) {
    const L = this.weather.ledge, still = this.t - this.seen, left = () => L.x - L.w / 2, fall = CHAPTERS[this.chapter].fall
    const top = (lx: number) => L.top(lx) - L.at(clamp(lx, 0, L.w)) * 0.55 + 3
    if (this.drag && this.drag.what instanceof Friend) {
      const f = this.drag.what
      if (f.mode !== 'held' && this.drag.far > 7) f.hold(f.x, f.y)
      if (f.mode === 'held') { const tx = this.px, ty = this.py + this.size * 0.68, k = 1 - Math.exp(-dt * 22); f.vx = this.pvx; f.x = lerp(f.x, tx, k); f.y = lerp(f.y, ty, k) }
    }
    const world = {
      w: this.w, h: this.h, ground: this.ground, win: { x: left() + L.w / 2, w: L.w, top }, px: this.px, py: this.py, still, night: this.chapter === N - 1, march: this.vp * this.w,
      // nobody stands in front of what the window says
      aside: (x: number, size: number) => {
        const half = L.w / 2 + size * 0.27, d = x - L.x
        if (this.small || this.drag?.what === 'win' || this.wb.to < this.ground - size * 0.8 || Math.abs(d) >= half) return x
        const l = L.x - half, r = L.x + half, side = d < 0 ? l : r
        return side > size * 0.25 && side < this.w - size * 0.25 ? side : side === l ? r : l
      },
      land: (f: Friend, hard: number) => {
        const on = f.perch !== null
        if (hard > 0.3) { this.weather.burst(f.x, f.y - 4, Math.round(6 + hard * 18), TINT[on && fall === 'fireflies' ? 'snow' : fall], 0.5 + hard * 0.7); this.sound.tap(0.75) }
        else if (fall === 'rain' && !on) this.weather.burst(f.x, f.y - 2, 4, TINT.rain, 0.5)
        else if (fall === 'snow' && !on) this.weather.burst(f.x, f.y - 2, 3, TINT.snow, 0.35)
        if (on) { this.wb.v += 60 + hard * 240; this.wa.v += ((f.x - L.x) / L.w) * hard * 0.9 }
      },
    }
    for (const f of this.friends) {
      f.shadowY = this.ground + ((f.spot.z ?? 0.5) - 0.5) * this.h * 0.045
      f.step(dt, world)
      const z = String(f.mode === 'held' ? 60 : f.perch !== null ? 21 : 30 + Math.round(f.depth * 10))
      if (f.el.style.zIndex !== z) f.el.style.zIndex = z
    }
  }

  private sky(dt: number) {
    const c = CHAPTERS[this.chapter], W = this.weather, rain = c.fall === 'rain'
    W.amount = this.calm ? 0.12 : 0.5
    const wind = WIND[c.fall] * (1 + 0.45 * Math.sin(this.t * 0.23) + 0.25 * Math.sin(this.t * 0.61)) * (rain ? 0.5 + this.pour * 1.8 : 1)
    W.wind = lerp(W.wind, this.calm ? wind * 0.3 : wind - this.windy, dt * 2.2)
    W.pour = this.pour; W.night = this.chapter === N - 1
    if (rain && this.pour > 0.7 && this.away < 0.4) { this.nextBolt -= dt; if (this.nextBolt < 0) { this.nextBolt = rand(4.5, 9) - this.pour * 1.5; this.strike(rand(0.05, 0.95) * this.w, this.ground * rand(0.45, 0.74)) } }
    const hold = this.press && rain ? clamp((performance.now() - this.press.at) / 700) : 0
    this.gloom = lerp(this.gloom, rain ? smooth((this.pour - 0.35) / 0.65) * 0.4 + hold * 0.22 : 0, dt * (hold ? 5 : 1.6))
    this.el.dark.style.opacity = this.gloom.toFixed(3)
    const word = this.words[this.chapter], [ox, oy] = this.wordAt(word, this.chapter)
    if (word?.snow) W.letters = word.snow
    W.step(dt, ox, oy, !!word?.snow && this.capped > 0.6, this.px, this.py)
    this.el.flash.style.opacity = (W.flash * 0.42).toFixed(3)
    for (const g of [this.bg, this.fg]) { g.setTransform(this.dpr, 0, 0, this.dpr, 0, 0); g.imageSmoothingQuality = 'medium' }
    W.draw(this.bg, this.fg, ox, oy, word?.snow ? this.capped : 0)
    this.garland.step(dt, this.t, this.calm ? 0 : Math.abs(W.wind) + Math.abs(this.windy) * 0.8, this.px, this.py, this.pvx, this.pvy)
  }

  private wordAt(w: Word | undefined, k: number): [number, number] {
    if (!w) return [0, 0]
    const m = this.calm ? 0 : 1, d = this.p - k
    return [w.el.offsetLeft - this.mx.x * 5 * m - Math.sign(d) * Math.pow(Math.abs(d), 1.5) * this.w * 1.78, w.el.offsetTop - this.my.x * 3 * m]
  }

  /** The words hang in the sky and pass like everything else. Each letter leaves and arrives a little after the one before it. */
  private write(dt: number) {
    this.words.forEach((word, k) => {
      const d = this.p - k, near = Math.abs(d) < 0.92, seen = near ? 'visible' : 'hidden'
      if (word.el.style.visibility !== seen) word.el.style.visibility = seen
      if (!near) return
      const [x, y] = this.wordAt(word, k), snow = !!word.snow, a = Math.abs(d), side = Math.sign(d)
      word.el.style.transform = `translate3d(${(x - word.el.offsetLeft).toFixed(1)}px,${(y - word.el.offsetTop).toFixed(1)}px,0)`
      let calm = a < 0.03
      for (const l of word.letters) {
        // the last letter waits longest on the way out, and the first arrives first
        const lag = side > 0 ? l.u : 1 - l.u, e = smooth(a / 0.62), wave = Math.sin(e * 3.1416 * (0.7 + lag * 0.9)), sx = side * lag * e * this.w * 0.15, sy = this.calm ? 0 : wave * this.h * (0.03 + 0.09 * lag), turn = this.calm ? 0 : side * e * (0.12 + lag * 0.5)
        const dx = x + l.cx - this.px, dy = y + l.cy - this.py, q = Math.hypot(dx, dy), reach = 170, push = q < reach && !snow && !this.calm ? (1 - q / reach) ** 2 : 0
        l.y.to = -push * 34; l.r.to = push * clamp(dx / 90, -1, 1) * 0.28 - this.vp * 0.05
        l.y.step(dt); l.r.step(dt)
        if (Math.abs(l.y.x) > 0.6 || Math.abs(l.y.v) > 12) calm = false
        l.el.style.transform = `translate(${sx.toFixed(1)}px,${(l.y.x + sy).toFixed(1)}px) rotate(${(l.r.x + turn).toFixed(4)}rad)`
      }
      if (k === this.chapter) this.capped = clamp(this.capped + (snow && calm ? dt * 1.5 : -dt * 7))
    })
  }
}
