import type { Kind, Spot } from '../chapters'
import { clamp, lerp, rand, Spring } from './util'

/** The picture sheet: nine directions across; up, level, down, blinking, happy, moods going down. */
const COLS = 9, ROWS = 6, FW = 336, FH = 368, FEET = 0.1064 /* how far above the bottom of a frame the feet are */

export class Friend {
  x = 0; y = 0; vx = 0; vy = 0
  spot: Spot = { on: 'ground', x: 0.5 }
  mode: 'stand' | 'leap' | 'fly' | 'held' = 'stand'
  /** On the window right now, at this share of its width. */
  perch: number | null = null
  asleep = false
  size = 200
  squash = new Spring(1, 260, 13)
  tilt = new Spring(0, 130, 9)
  gx = new Spring(0, 60, 13); gy = new Spring(0, 60, 13)
  private hop: { t: number; d: number; x0: number; y0: number; to: () => [number, number]; h: number; last: boolean } | null = null
  private rest = 0; private blink = rand(1, 5); private happy = 0; private shock = 0; private wave = 0; private bored = rand(2, 6); private look: [number, number] = [0, 0]; private idle = rand(3, 9)
  private frame = ''
  depth = 0
  petted = 0

  constructor(readonly kind: Kind, readonly el: HTMLElement, readonly art: HTMLElement, readonly shade: HTMLElement) {}

  get head(): [number, number] { return [this.x, this.y - this.size * 0.5] }

  /** Go and stand somewhere else. */
  send(spot: Spot) { this.spot = spot; this.rest = rand(0, 0.5) }
  startle(from: number) { this.shock = rand(0.9, 1.5); this.wake(); if (this.mode === 'stand' && !this.hop) this.jump(rand(18, 34)); this.gx.to = from < this.x ? -0.8 : 0.8 }
  greet() { this.wave = 1.4; this.wake(); if (this.mode === 'stand' && !this.hop) this.jump(30) }
  cheer(t = 0.9) { this.happy = Math.max(this.happy, t) }
  wake() { this.nap = 0 }
  nap = 0
  private jump(h: number) { const x0 = this.x, y0 = this.y; this.hop = { t: 0, d: 0.42, x0, y0, to: () => [this.perch === null ? x0 : this.x, this.perch === null ? y0 : this.y], h, last: false }; this.mode = 'leap'; this.squash.v -= 3 }
  hold(x: number, y: number) { this.mode = 'held'; this.hop = null; this.perch = null; this.vx = this.vy = 0; this.wake(); this.x = x; this.y = y }
  /** Only a friend that somebody threw stays where it lands. The others go back to their place. */
  private thrown = false
  drop(vx: number, vy: number, thrown = false) { this.thrown = thrown; this.mode = 'fly'; this.vx = clamp(vx, -1500, 1500); this.vy = clamp(vy, -1500, 1200) }
  /** The window went from under it. */
  topple(vx: number) { if (this.perch === null || this.mode === 'held') return; this.thrown = false; this.perch = null; this.hop = null; this.mode = 'fly'; this.vx = vx * 0.3 + rand(-60, 60); this.vy = -rand(160, 260); this.shock = 1.3 }

  step(dt: number, w: { w: number; h: number; ground: number; win: { x: number; w: number; top: (lx: number) => number }; px: number; py: number; still: number; night: boolean; /** How fast the ground is passing under everybody, pixels a second. */ march: number; land: (f: Friend, hard: number) => void; aside: (x: number, size: number) => number }) {
    const homeX = this.spot.on === 'ground' ? w.aside(this.spot.x * w.w, this.size) : w.win.x + (this.spot.x - 0.5) * w.win.w
    const floor = w.ground + ((this.spot.z ?? 0.5) - 0.5) * w.h * 0.045
    this.depth = this.spot.on === 'window' && this.perch !== null ? 0.45 : (this.spot.z ?? 0.5)
    const onWin = (share: number): [number, number] => { const lx = share * w.win.w; return [w.win.x + (share - 0.5) * w.win.w, w.win.top(lx)] }

    if (this.hop) {
      const o = this.hop
      o.t += dt / o.d
      const t = Math.min(1, o.t), [tx, ty] = o.to(), e = t * t * (3 - 2 * t) * 0.3 + t * 0.7
      this.x = lerp(o.x0, tx, e); this.y = lerp(o.y0, ty, t) - 4 * o.h * t * (1 - t)
      if (t >= 1) { this.hop = null; this.mode = 'stand'; this.squash.v -= 4 + o.h * 0.03; this.rest = rand(0.03, 0.12); w.land(this, o.h > 60 ? 0.6 : 0.15); if (o.last) this.perch = this.spot.x }
    } else if (this.mode === 'fly') {
      this.vy += 1900 * dt; this.x += this.vx * dt; this.y += this.vy * dt
      this.tilt.to = clamp(this.vx * 0.0011, -0.6, 0.6)
      if (this.x < this.size * 0.25) { this.x = this.size * 0.25; this.vx = Math.abs(this.vx) * 0.55 }
      if (this.x > w.w - this.size * 0.25) { this.x = w.w - this.size * 0.25; this.vx = -Math.abs(this.vx) * 0.55 }
      const lx = this.x - (w.win.x - w.win.w / 2)
      if (this.vy > 0 && lx > 12 && lx < w.win.w - 12 && (this.thrown || this.spot.on === 'window')) {
        const top = w.win.top(lx)
        if (this.y >= top && this.y - this.vy * dt <= top + 14) { this.y = top; this.mode = 'stand'; this.perch = lx / w.win.w; this.spot = { on: 'window', x: this.perch }; this.squash.v -= 9; this.cheer(1.4); w.land(this, 0.7) }
      }
      if (this.mode === 'fly' && this.y >= floor) {
        this.y = floor
        const hard = clamp(this.vy / 1100)
        w.land(this, hard); this.squash.v -= 5 + hard * 9
        if (this.vy > 330) { this.vy *= -0.36; this.vx *= 0.6 } else { this.mode = 'stand'; this.vx = this.vy = 0; this.rest = rand(0.7, 1.6); this.cheer(1.1); if (this.thrown) this.spot = { on: 'ground', z: this.spot.z, x: clamp(this.x / w.w, 0.06, 0.94) } }
      }
    } else if (this.mode === 'held') {
      this.tilt.to = clamp(this.vx * 0.0012, -0.7, 0.7)
    } else {
      this.tilt.to = 0
      if (this.perch !== null && this.spot.on === 'window') { this.perch = lerp(this.perch, this.spot.x, 1 - Math.exp(-dt * 2)); [this.x, this.y] = onWin(this.perch) }
      else {
        if (this.perch !== null) { this.perch = null; this.rest = 0 }
        const far = homeX - this.x
        this.rest -= dt
        if (this.rest <= 0) {
          if (this.spot.on === 'window') {
            // close enough: up it goes. Otherwise hop along the ground first
            if (Math.abs(far) < w.win.w * 0.55 + 60) { const x0 = this.x, y0 = this.y; this.hop = { t: 0, d: 0.78, x0, y0, to: () => onWin(this.spot.x), h: 90 + Math.max(0, y0 - w.win.top(0)) * 0.22, last: true }; this.mode = 'leap'; this.squash.v -= 5; this.gx.to = Math.sign(far) * 0.6 }
            else this.step1(far, floor, w.march)
          } else if (Math.abs(far) > 7 || Math.abs(this.y - floor) > 3) this.step1(far, floor, w.march)
          // the ground is moving: walk along with it
          else if (Math.abs(w.march) > 70) this.step1(0, floor, w.march)
        }
      }
    }

    // where it looks
    const [hx, hy] = this.head, dx = w.px - hx, dy = w.py - hy, dist = Math.hypot(dx, dy)
    const walking = Math.abs(w.march) > 70 && this.perch === null && this.mode !== 'held'
    const travelling = this.hop && Math.abs(this.hop.to()[0] - this.hop.x0) > 6
    if (walking) { this.gx.to = Math.sign(w.march) * 0.8; this.gy.to = 0.1; this.tilt.to = this.mode === 'fly' ? this.tilt.to : clamp(w.march * 0.00006, -0.12, 0.12) }
    else if (travelling) { this.gx.to = Math.sign(this.hop!.to()[0] - this.hop!.x0) * 0.75; this.gy.to = 0 }
    else if (w.still < 3.2) { this.gx.to = clamp(dx / 330, -1, 1); this.gy.to = clamp(-dy / 260, -1, 1); this.bored = 0 }
    else { this.bored -= dt; if (this.bored <= 0) { this.look = [rand(-0.9, 0.9), rand(-0.4, 0.7)]; this.bored = rand(1.6, 4.5) } ;[this.gx.to, this.gy.to] = this.look }
    this.gx.step(dt); this.gy.step(dt); this.squash.step(dt); this.tilt.step(dt)

    // bored friends hop on the spot now and then; at night they drop off
    this.nap = w.night && !walking && this.mode === 'stand' && !this.hop && dist > this.size * 0.75 ? this.nap + dt : 0
    this.asleep = this.nap > 1.6 + (this.kind.length % 3)
    this.idle -= dt
    if (this.idle < 0) { this.idle = rand(5, 13); if (this.mode === 'stand' && !this.hop && !this.asleep && Math.abs(homeX - this.x) < 8) this.jump(rand(10, 22)) }
    this.blink -= dt; if (this.blink < -0.13) this.blink = rand(1.8, 5.5)
    this.happy -= dt; this.shock -= dt; this.wave -= dt
    this.paint(dt)
  }

  private step1(far: number, floor: number, march: number) {
    const pace = clamp(Math.abs(march) / 1400), reach = Math.min(Math.abs(far), this.size * rand(0.28, 0.4) * (1 + pace)), x0 = this.x, y0 = this.y, x1 = x0 + Math.sign(far) * reach
    this.hop = { t: 0, d: rand(0.27, 0.34) * (1 - pace * 0.3), x0, y0, to: () => [x1, floor], h: this.size * rand(0.1, 0.16) * (1 + pace * 0.5), last: false }
    this.mode = 'leap'; this.squash.v += 2.4
  }

  private breath = rand(0, 6)
  private paint(dt: number) {
    this.breath += dt * (this.asleep ? 1.5 : 2.3)
    const col = clamp(Math.round(4 + this.gx.x * 4), 0, 8)
    let c = col, r = this.gy.x > 0.42 ? 0 : this.gy.x < -0.42 ? 2 : 1
    if (this.mode === 'held') { c = 4; r = 5 }
    else if (this.shock > 0) { c = Math.round(clamp((this.gx.x + 1) / 2) * 2); r = 5 }
    else if (this.asleep) { c = 3; r = 5 }
    else if (this.wave > 0) { c = 5 + (Math.floor(this.wave * 9) % 4); r = 5 }
    else if (this.happy > 0) r = 4
    else if (this.blink < 0) r = 3
    const f = c + ',' + r
    if (f !== this.frame) { this.frame = f; this.art.style.backgroundPosition = `${(c / (COLS - 1)) * 100}% ${(r / (ROWS - 1)) * 100}%` }
    const s = clamp(this.squash.x, 0.62, 1.32) + Math.sin(this.breath) * (this.asleep ? 0.02 : 0.009), h = this.size, w = (h * FW) / FH, air = this.perch === null ? clamp((this.shadowY - this.y) / 160) : 0
    this.el.style.transform = `translate3d(${(this.x - w / 2).toFixed(1)}px,${(this.y - h * (1 - FEET)).toFixed(1)}px,0) rotate(${this.tilt.x.toFixed(3)}rad) scale(${(1 / Math.sqrt(s)).toFixed(3)},${s.toFixed(3)})`
    this.shade.style.transform = `translate3d(${(this.x - w / 2).toFixed(1)}px,${(this.shadowY - w * 0.11).toFixed(1)}px,0) scale(${(1 - air * 0.45).toFixed(3)})`
    this.shade.style.opacity = this.perch !== null ? '0' : (0.55 * (1 - air * 0.8)).toFixed(2)
  }
  shadowY = 0
  resize(size: number) {
    this.size = size
    const w = (size * FW) / FH
    for (const e of [this.el]) { e.style.width = w + 'px'; e.style.height = size + 'px' }
    this.shade.style.width = w + 'px'; this.shade.style.height = w * 0.22 + 'px'
  }
}
