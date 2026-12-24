import type { Fall } from '../chapters'
import { clamp, image, rand } from './util'

interface Bit { kind: Fall; x: number; y: number; vx: number; vy: number; z: number; size: number; a: number; spin: number; flip: number; flipV: number; art: number; floor: number; age: number; seed: number }
interface Gust { x: number; y: number; vx: number; vy: number; r: number; life: number; turn: number }
interface Drop { x: number; y: number; vx: number; vy: number; r: number; life: number; tint: string }
interface Ring { x: number; y: number; age: number; r: number }
interface Rest { x: number; art: number; size: number; a: number; squash: number; lift: number; kind: Fall }
interface Heart { x: number; y: number; vx: number; age: number; size: number }

/** Rises slowly, falls away quickly. */
function ease(s: Float32Array, h: Float32Array, dt: number) { const up = 1 - Math.exp(-dt * 1.6), down = 1 - Math.exp(-dt * 16); for (let i = 0; i < s.length; i++) s[i] += (h[i] - s[i]) * (h[i] > s[i] ? up : down) }

/** Something snow and leaves can lie on. It has its own height for every few pixels of its width. */
export class Ledge {
  /** How much lies there. */
  h: Float32Array
  /** What is drawn: it follows h softly, so a landing flake never makes the edge jump. */
  s: Float32Array
  rests: Rest[] = []
  x = 0; y = 0; angle = 0; w: number
  constructor(w: number, readonly most: number) { this.w = w; this.step = w / 130; this.h = new Float32Array(131); this.s = this.h.slice() }
  settle(dt: number) { ease(this.s, this.h, dt) }
  step = 4
  resize(w: number) {
    if (Math.abs(w - this.w) < 0.1) return
    for (const r of this.rests) r.x *= w / this.w
    this.w = w; this.step = w / 130
  }
  /** No more than this can lie here: as spring comes nearer, the snow goes. */
  cap(most: number) { for (let i = 0; i < this.h.length; i++) if (this.h[i] > most) this.h[i] = most }
  /** Height of the top edge on the page above local position lx. */
  top(lx: number) { return this.y + (lx - this.w / 2) * Math.sin(this.angle) }
  at(lx: number) { const i = clamp(lx / this.step, 0, this.s.length - 1.001), k = i | 0; return this.s[k] + (this.s[k + 1] - this.s[k]) * (i - k) }
  add(lx: number, amount: number) {
    const c = Math.round(lx / this.step), n = this.h.length
    for (let k = -5; k <= 5; k++) {
      const i = c + k
      if (i < 0 || i >= n) continue
      const edge = Math.sqrt(Math.min(1, Math.min(i, n - 1 - i) / 11)), room = this.most * edge * (0.72 + 0.28 * Math.sin(i * 0.17 + 1) * Math.sin(i * 0.071)) - this.h[i]
      if (room > 0) this.h[i] += Math.min(room, amount * Math.exp((-k * k) / 9) * (0.3 + room / this.most))
    }
  }
  fill(share: number) { for (let r = 0; r < 60; r++) for (let i = 0; i < this.h.length; i += 3) this.add(i * this.step, this.most * share * 0.06); this.s.set(this.h) }
  melt(by: number) { for (let i = 0; i < this.h.length; i++) this.h[i] = Math.max(0, this.h[i] - by) }
  get full() { let s = 0; for (const v of this.h) s += v; return s / this.h.length / this.most }
}

/** The tops of the big letters, column by column, so that snow can lie on them too. */
export class Letters {
  runs: { x: number; tops: Float32Array; h: Float32Array; s: Float32Array }[] = []
  settle(dt: number) { for (const r of this.runs) ease(r.s, r.h, dt) }
  shown = 0
  measure(el: HTMLElement) {
    this.runs = []
    const box = el.getBoundingClientRect(), css = getComputedStyle(el), size = parseFloat(css.fontSize)
    if (!box.width) return
    for (const span of Array.from(el.querySelectorAll<HTMLElement>('[data-letter]'))) {
      const c = document.createElement('canvas'), w = Math.ceil(span.offsetWidth + 24), h = Math.ceil(size * 1.5)
      c.width = w; c.height = h
      const g = c.getContext('2d', { willReadFrequently: true })!
      g.font = `${css.fontWeight} ${size}px ${css.fontFamily}`
      g.textBaseline = 'alphabetic'
      const m = g.measureText(span.dataset.letter!), base = size
      g.fillText(span.dataset.letter!, 12, base)
      const px = g.getImageData(0, 0, w, h).data
      // the baseline inside the line box, from the font's own measures
      const line = span.offsetHeight, y0 = span.offsetTop + (line - (m.fontBoundingBoxAscent + m.fontBoundingBoxDescent)) / 2 + m.fontBoundingBoxAscent - base
      let tops: number[] = [], from = 0, last = -1
      const end = () => { if (tops.length > 7) this.runs.push({ x: span.offsetLeft - 12 + from, tops: Float32Array.from(tops), h: new Float32Array(tops.length), s: new Float32Array(tops.length) }); tops = []; last = -1 }
      for (let x = 0; x < w; x += 1) {
        let y = 0
        while (y < h && px[(y * w + x) * 4 + 3] < 140) y++
        if (y >= h) { end(); continue }
        if (last >= 0 && Math.abs(y - last) > size * 0.05) end()
        if (!tops.length) from = x
        tops.push(y + y0); last = y
      }
      end()
    }
  }
  /** Lands a flake. Page position of the letters is given, since they drift with the pointer. */
  land(x: number, y: number, py: number, ox: number, oy: number, amount: number) {
    for (const r of this.runs) {
      const i = Math.round(x - ox - r.x)
      if (i < 0 || i >= r.tops.length) continue
      const top = r.tops[i] + oy - r.s[i]
      if (py <= top + 2 && y >= top) { this.pile(r, i, amount); return true }
    }
    return false
  }
  private pile(r: { tops: Float32Array; h: Float32Array }, i: number, amount: number) {
    const n = r.h.length, most = Math.min(13, n * 0.2)
    for (let k = -9; k <= 9; k++) {
      const j = i + k
      if (j < 0 || j >= n) continue
      const slope = Math.abs(r.tops[Math.min(n - 1, j + 4)] - r.tops[Math.max(0, j - 4)]) / 8, edge = Math.min(1, Math.min(j, n - 1 - j) / 7), room = most * Math.sqrt(edge) * clamp(1.15 - slope) - r.h[j]
      if (room > 0) r.h[j] += Math.min(room, amount * Math.exp((-k * k) / 30))
    }
  }
  fill() { for (const r of this.runs) for (let n = 0; n < 26; n++) for (let i = 2; i < r.h.length; i += 6) this.pile(r, i, 0.45); for (const r of this.runs) r.s.set(r.h) }
  draw(g: CanvasRenderingContext2D, ox: number, oy: number, alpha: number) {
    if (alpha < 0.01) return
    g.globalAlpha = alpha
    for (const r of this.runs) {
      const n = r.s.length
      g.beginPath()
      for (let i = 0; i < n; i += 2) g.lineTo(ox + r.x + i, oy + r.tops[i] - r.s[i])
      for (let i = n - 1; i >= 0; i -= 2) g.lineTo(ox + r.x + i, oy + r.tops[i] + Math.min(5, r.s[i] * 0.55) + 0.5)
      g.closePath()
      g.fillStyle = '#c9d7f7'; g.fill()
      g.beginPath()
      for (let i = 0; i < n; i += 2) g.lineTo(ox + r.x + i, oy + r.tops[i] - r.s[i])
      for (let i = n - 1; i >= 0; i -= 2) g.lineTo(ox + r.x + i, oy + r.tops[i] + Math.min(2.5, r.s[i] * 0.2))
      g.closePath()
      g.fillStyle = '#ffffff'; g.fill()
    }
    g.globalAlpha = 1
  }
}

const PETALS = image('/art/petals.webp'), LEAVES = image('/art/leaves.webp')

function dot(size: number, blur: number, rgb: string) {
  const c = document.createElement('canvas'); c.width = c.height = size
  const g = c.getContext('2d')!, r = size / 2, k = g.createRadialGradient(r, r, r * (1 - blur) * 0.9, r, r, r)
  k.addColorStop(0, `rgba(${rgb},1)`); k.addColorStop(0.5, `rgba(${rgb},${0.55 + 0.3 * (1 - blur)})`); k.addColorStop(1, `rgba(${rgb},0)`)
  g.fillStyle = k; g.fillRect(0, 0, size, size)
  return c
}
/** One picture for every size: a big one squeezed into five pixels twinkles as it moves. */
const flakes = new Map<number, HTMLCanvasElement>()
function flake(px: number, blur: number) {
  const s = px < 24 ? Math.max(4, Math.ceil(px / 2) * 2) : Math.ceil(px / 8) * 8, k = s * 10 + blur
  let c = flakes.get(k)
  if (!c) flakes.set(k, (c = dot(s, [0.45, 0.75, 1][blur], ['255,255,255', '250,251,255', '244,247,255'][blur])))
  return c
}
const GLOW = dot(96, 1, '255,226,120'), CORE = dot(24, 0.6, '255,252,214')

export class Weather {
  bits: Bit[] = []
  gusts: Gust[] = []
  drops: Drop[] = []
  rings: Ring[] = []
  hearts: Heart[] = []
  letters = new Letters()
  ledge = new Ledge(520, 17)
  fall: Fall = 'snow'
  /** The next season on the way in, and how far in it is, 0 to 1. */
  next: Fall = 'snow'
  blend = 0
  wind = 0.25
  amount = 0.5
  /** 0 drizzle, 1 storm. Only rain listens. */
  pour = 0.5
  w = 1; h = 1; ground = 1
  t = 0
  small = false
  dpr = 1
  night = false
  /** An umbrella: a dome rain cannot get through. */
  dome: { x: number; y: number; r: number } | null = null
  private bolt: { pts: number[][]; age: number } | null = null
  flash = 0
  /** How deep the window sits in the snow, 0 to 1, and the middle of its bottom edge. */
  sunk = 0
  foot: [number, number] = [0, 0]
  private owe: Partial<Record<Fall, number>> = {}

  /** How much of the air belongs to this season right now. */
  share(k: Fall) { return (this.fall === k ? 1 - this.blend : 0) + (this.next === k ? this.blend : 0) }
  count(fall: Fall) {
    const k = this.small ? 0.5 : clamp((this.w * this.h) / 1_300_000, 0.7, 1.4), a = 0.35 + this.amount * 1.3
    switch (fall) {
      case 'snow': return 260 * k * a
      case 'petals': return 110 * k * a
      case 'leaves': return 74 * k * a
      case 'fireflies': return 58 * k
      case 'rain': return (130 + 620 * this.pour) * k
    }
  }

  private born(anywhere: boolean, k: Fall = this.fall): Bit {
    const z = Math.pow(Math.random(), 1.5), x = rand(-0.15, 1.15) * this.w
    const size = k === 'snow' ? 3 + z * 9 + (z > 0.93 ? 12 : 0) : k === 'petals' ? 11 + z * 17 : k === 'leaves' ? 17 + z * 27 : k === 'fireflies' ? 3 + z * 4 : 0.7 + z * 1.3
    return {
      kind: k, x, y: anywhere ? rand(-0.05, 0.95) * this.ground : k === 'fireflies' ? rand(0.25, 0.95) * this.ground : rand(-90, -20), vx: 0, vy: k === 'rain' ? 700 : 20, z, size,
      a: rand(0, 6.28), spin: rand(-1.6, 1.6), flip: rand(0, 6.28), flipV: rand(1.2, 3.4) * (Math.random() < 0.5 ? -1 : 1), art: (Math.random() * (k === 'petals' ? 6 : 8)) | 0,
      floor: this.ground + (z - 0.35) * this.h * 0.1, age: 0, seed: Math.random() * 100,
    }
  }
  /** The page travels sideways, and the air stays where it was: near flakes pass faster than far ones. */
  travel(dx: number) { for (const b of this.bits) b.x -= dx * (0.25 + b.z * 0.85); for (const r of this.rings) r.x -= dx; for (const d of this.drops) d.x -= dx * 0.9 }
  fillSky() { const n = this.count(this.fall); while (this.bits.length < n) this.bits.push(this.born(true)) }

  /** The pointer drags the air with it. */
  stir(x: number, y: number, vx: number, vy: number) {
    const sp = Math.hypot(vx, vy)
    if (sp < 60) return
    this.gusts.push({ x, y, vx: clamp(vx, -900, 900) * 0.55, vy: clamp(vy, -900, 900) * 0.55, r: 90 + Math.min(90, sp * 0.06), life: 1, turn: rand(-1, 1) })
    if (this.gusts.length > 22) this.gusts.shift()
  }
  /** Air thrown out in every direction. */
  puff(x: number, y: number, power: number) {
    for (let i = 0; i < 8; i++) { const a = (i / 8) * 6.283; this.gusts.push({ x: x + Math.cos(a) * 46, y: y + Math.sin(a) * 46, vx: Math.cos(a) * 430 * power, vy: Math.sin(a) * 430 * power - 60, r: 80 + 60 * power, life: 1, turn: 0 }) }
    while (this.gusts.length > 26) this.gusts.shift()
  }

  burst(x: number, y: number, n: number, tint = '255,255,255', up = 1) {
    for (let i = 0; i < n && this.drops.length < 260; i++) this.drops.push({ x: x + rand(-8, 8), y, vx: rand(-150, 150), vy: -rand(40, 230) * up, r: rand(0.8, 3), life: 1, tint })
  }
  love(x: number, y: number) { this.hearts.push({ x: x + rand(-16, 16), y, vx: rand(-14, 14), age: 0, size: rand(11, 19) }) }

  strike(x: number, y: number, near: boolean) {
    const pts: number[][] = []
    const line = (ax: number, ay: number, bx: number, by: number, width: number, deep: number) => {
      let p = [[ax, ay], [bx, by]], sway = Math.hypot(bx - ax, by - ay) * 0.16
      for (let n = 0; n < 7; n++) {
        const o = [p[0]]
        for (let i = 1; i < p.length; i++) { const [px, py] = p[i - 1], [qx, qy] = p[i], d = Math.hypot(qx - px, qy - py) || 1, k = rand(0.35, 0.65), off = rand(-0.5, 0.5) * sway; o.push([px + (qx - px) * k - ((qy - py) / d) * off, py + (qy - py) * k + ((qx - px) / d) * off], p[i]) }
        p = o; sway *= 0.55
      }
      p.forEach(([x1, y1], i) => pts.push([x1, y1, width * (1 - (0.65 * i) / p.length), i === 0 ? 1 : 0]))
      if (deep) for (let b = 0; b < 4 + deep; b++) { const i = (rand(0.12, 0.75) * p.length) | 0, r = Math.hypot(bx - ax, by - ay) * rand(0.12, 0.32), a = rand(0.35, 1) * (Math.random() < 0.5 ? -1 : 1); line(p[i][0], p[i][1], p[i][0] + Math.sin(a) * r, p[i][1] + Math.cos(a) * r, width * 0.45, 0) }
    }
    line(x + rand(-0.12, 0.12) * this.w, -20, x, y, near ? 4.4 : 2.6, 1)
    this.bolt = { pts, age: 0 }
  }

  /** The window moved: what lies on it comes loose. */
  shake(vx: number, vy: number, force: number) {
    const L = this.ledge
    if (force <= 0) return
    const left = L.x - L.w / 2
    for (let i = 0; i < L.h.length; i++) {
      if (L.h[i] > 1.5 && Math.random() < force * 0.16 && this.bits.length < 700) {
        const take = Math.min(L.h[i], rand(2, 6)), lx = i * L.step
        for (let k = -2; k <= 2; k++) if (i + k >= 0 && i + k < L.h.length) L.h[i + k] = Math.max(0, L.h[i + k] - take * (1 - Math.abs(k) * 0.3))
        const b = this.born(false); b.kind = 'snow'; b.x = left + lx; b.y = L.top(lx) - 8; b.vx = vx * 0.35 + rand(-50, 50); b.vy = -rand(10, 120) + vy * 0.2; b.size = rand(4, 11); b.z = rand(0.5, 0.9); b.age = -0.5
        this.bits.push(b)
      }
    }
    L.rests = L.rests.filter(r => {
      if (Math.random() > force * 0.3) return true
      this.loosen(r, left, vx * 0.4, 1)
      return false
    })
  }

  private loosen(r: Rest, left: number, vx: number, kick: number) {
    const b = this.born(false)
    b.kind = r.kind; b.art = r.art; b.size = r.size; b.a = r.a; b.x = left + r.x; b.y = this.ledge.top(r.x) - r.size * 0.3; b.vx = vx + rand(-60, 60); b.vy = -rand(40, 200) * kick; b.z = 0.7; b.age = -0.7
    this.bits.push(b)
  }

  private air(x: number, y: number) {
    let vx = this.wind * 90 + Math.sin(y * 0.004 + this.t * 0.6) * 22 * (0.4 + Math.abs(this.wind)) + Math.sin(x * 0.003 - this.t * 0.35) * 14, vy = Math.sin(x * 0.006 + this.t * 0.8) * 10
    for (const q of this.gusts) {
      const dx = x - q.x, dy = y - q.y, d = (dx * dx + dy * dy) / (q.r * q.r)
      if (d > 4) continue
      const k = Math.exp(-d) * Math.min(1, q.life)
      vx += (q.vx - dy * q.turn * 1.6) * k; vy += (q.vy + dx * q.turn * 1.6) * k
    }
    return [vx, vy]
  }

  step(dt: number, ox: number, oy: number, lettersOn: boolean, px: number, py: number) {
    this.t += dt
    for (const q of this.gusts) { q.life -= dt * 0.95; q.x += q.vx * dt * 0.5; q.y += q.vy * dt * 0.5; q.vx *= 1 - dt * 1.1; q.vy *= 1 - dt * 1.1 }
    this.gusts = this.gusts.filter(q => q.life > 0)
    // new ones come at the rate that keeps the sky as full as it should be
    const both: [Fall, number][] = this.next === this.fall ? [[this.fall, 1]] : [[this.fall, 1 - this.blend], [this.next, this.blend]]
    for (const [k, share] of both) {
      const want = this.count(k) * share, have = this.bits.reduce((n, b) => n + (b.kind === k ? 1 : 0), 0)
      if (have >= want) continue
      this.owe[k] = (this.owe[k] ?? 0) + dt * (want * (k === 'rain' ? 2.2 : k === 'fireflies' ? 0.8 : 0.34) + (want - have) * 0.5)
      while (this.owe[k]! > 1) { this.owe[k]!--; const b = this.born(false, k); if (share < 1 && Math.random() < 0.6) b.x = rand(0.45, 1.2) * this.w; this.bits.push(b) }
    }
    const L = this.ledge, left = L.x - L.w / 2, storm = this.fall === 'rain' || this.next === 'rain' ? this.pour : 0
    this.bits = this.bits.filter(b => this.move(b, dt, L, left, ox, oy, lettersOn, storm, px, py))
    const white = this.share('snow')
    if (white < 0.8) L.cap(17 * white * 1.25)
    L.settle(dt); this.letters.settle(dt)
    // last season's leaves do not stay for long
    L.rests = L.rests.filter(r => { if (Math.random() > (0.7 - this.share(r.kind)) * dt * 6) return true; this.loosen(r, left, this.wind * 160, 0.5); return false })
    for (const d of this.drops) { d.vy += 620 * dt; d.x += d.vx * dt; d.y += d.vy * dt; d.life -= dt * 2 }
    this.drops = this.drops.filter(d => d.life > 0 && d.y < this.h)
    for (const r of this.rings) r.age += dt * 1.7
    this.rings = this.rings.filter(r => r.age < 1)
    for (const q of this.hearts) { q.age += dt * 0.75; q.y -= (46 - 20 * q.age) * dt; q.x += (q.vx + Math.sin(q.age * 9) * 12) * dt }
    this.hearts = this.hearts.filter(q => q.age < 1)
    if (this.bolt && (this.bolt.age += dt) > 0.9) this.bolt = null
    const a = this.bolt?.age ?? 9
    // the stroke, one weaker stroke after it, and no more: faster flicker makes some people ill
    this.flash = a > 1 ? 0 : Math.min(1, Math.max(Math.exp(-a / 0.08), a > 0.2 ? 0.55 * Math.exp(-(a - 0.2) / 0.12) : 0) + 0.2 * Math.exp(-a / 0.35))
  }

  private move(b: Bit, dt: number, L: Ledge, left: number, ox: number, oy: number, lettersOn: boolean, storm: number, px: number, py: number) {
    b.age += dt
    const [ax, ay] = this.air(b.x, b.y), py0 = b.y
    if (b.kind === 'fireflies') {
      const s = b.seed, dx = px - b.x, dy = py - b.y, d = Math.hypot(dx, dy) || 1, pull = d < 300 ? (d > 60 ? 60 : -50) * (1 - d / 300) : 0
      b.vx += (Math.sin(this.t * 0.7 + s) * 30 + Math.sin(this.t * 1.9 + s * 3) * 22 + ax * 0.35 + (dx / d) * pull * 2 - b.vx) * dt * 1.8
      b.vy += (Math.cos(this.t * 0.6 + s * 2) * 24 + Math.sin(this.t * 1.3 + s) * 16 + ay * 0.35 + (dy / d) * pull * 2 - b.vy) * dt * 1.8
      b.x += b.vx * dt; b.y += b.vy * dt
      if (b.y > this.ground) b.vy -= 90 * dt
      return this.fall === 'fireflies' || (this.next === 'fireflies' && this.blend > 0.05) ? b.x > -80 && b.x < this.w + 80 && b.y > -80 : (b.size *= 1 - dt * 1.2) > 0.6
    }
    if (b.kind === 'rain') {
      const slant = (this.wind * 190 + (this.wind < 0 ? -1 : 1) * storm * (150 + 80 * Math.sin(this.t * 0.8))) * (0.6 + 0.5 * b.z)
      b.vx += (slant + ax * 0.5 - b.vx) * dt * 4; b.vy += (760 + 620 * b.z + storm * 220 - b.vy) * dt * 3
    } else {
      const drag = b.kind === 'snow' ? 2.2 : 2.8, sink = b.kind === 'snow' ? 26 + 62 * b.z : 44 + 38 * b.z, sway = b.kind === 'snow' ? 8 : 52
      const side = Math.sin(b.flip) * sway
      b.vx += (ax * (0.5 + b.z * 0.7) + side - b.vx) * dt * drag
      b.vy += (ay * 0.8 + sink * (b.kind === 'snow' ? 1 : 0.62 + 0.6 * Math.abs(Math.sin(b.flip))) - b.vy) * dt * drag
      b.flip += b.flipV * dt * (1 + Math.min(3, Math.abs(ax) / 160)); b.a += (b.spin + b.vx * 0.006) * dt
    }
    b.x += b.vx * dt; b.y += b.vy * dt
    // what the scroll has carried off the page comes round again only if its season is still here
    const over = b.x < -0.25 * this.w - 60 ? 1 : b.x > 1.25 * this.w + 60 ? -1 : 0, mine = over || b.kind !== this.fall ? this.share(b.kind) : 1
    if (over) { if (Math.random() > mine * 1.2) return false; b.x += over * this.w * 1.4 }
    if (mine === 0 && b.kind !== 'rain' && (b.size *= 1 - dt * 1.3) < 3) return false
    const near = b.z > 0.28
    if (near && b.age > 0) {
      if (this.dome && b.kind === 'rain') {
        const dx = (b.x - this.dome.x) / this.dome.r
        if (Math.abs(dx) < 1) { const y = this.dome.y - Math.sqrt(1 - dx * dx) * this.dome.r * 0.56; if (py0 <= y + 6 && b.y >= y) { this.burst(b.x, y, 1, '222,234,255', 0.5); return false } }
      }
      const lx = b.x - left
      if (lx > 3 && lx < L.w - 3) {
        const top = L.top(lx) - L.at(lx) * 0.8
        if (py0 <= top + 5 && b.y >= top && b.vy > 0) {
          if (b.kind === 'snow') { L.add(lx, b.size * 0.16); return false }
          if (b.kind === 'rain') { this.burst(b.x, top, Math.random() < 0.6 ? 2 : 1, '222,234,255', 0.7); return false }
          const mine = L.rests.length
          if (mine < (this.small ? 16 : 34)) { L.rests.push({ x: lx, art: b.art, size: b.size, a: b.a, squash: rand(0.35, 0.6), lift: rand(0, 5), kind: b.kind }); return false }
        }
      }
      if (lettersOn && b.kind === 'snow' && this.letters.land(b.x, b.y, py0, ox, oy, b.size * 0.13)) return false
    }
    if (b.y > b.floor) {
      if (b.kind === 'rain') { if (b.z > 0.25) { this.rings.push({ x: b.x, y: b.floor, age: 0, r: 7 + b.z * 15 }); if (Math.random() < 0.4) this.burst(b.x, b.floor, 2, '222,234,255', 0.55) } return false }
      // what has landed lies there for a moment and then is gone
      b.y = b.floor; b.vx = 0; b.vy = 0; b.age = Math.max(b.age, 1000) + dt
      return b.age < (b.kind === 'snow' ? 1000.4 : 1004)
    }
    if (b.age > 1000) b.age = 1
    return true
  }

  draw(back: CanvasRenderingContext2D, front: CanvasRenderingContext2D, ox: number, oy: number, letters: number) {
    for (const g of [back, front]) g.clearRect(0, 0, this.w, this.h)
    if (this.bolt) this.drawBolt(back)
    this.letters.draw(back, ox, oy, letters)
    back.strokeStyle = 'rgba(225,238,255,.5)'
    for (const r of this.rings) { back.globalAlpha = (1 - r.age) * 0.6; back.lineWidth = 1.2; back.beginPath(); back.ellipse(r.x, r.y, r.r * (0.3 + r.age), r.r * (0.3 + r.age) * 0.3, 0, 0, 6.283); back.stroke() }
    for (const b of this.bits) this.drawBit(b.z < 0.45 ? back : front, b)
    this.drawLedge(front)
    if (this.sunk > 0.02) this.drawDrift(front)
    for (const d of this.drops) { front.globalAlpha = Math.min(1, d.life * 1.6) * 0.9; front.fillStyle = `rgb(${d.tint})`; front.beginPath(); front.arc(d.x, d.y, d.r, 0, 6.283); front.fill() }
    for (const q of this.hearts) {
      const s = q.size * Math.min(1, q.age * 6)
      front.globalAlpha = Math.min(1, (1 - q.age) * 2.4); front.fillStyle = '#ff8f9c'
      front.save(); front.translate(q.x, q.y); front.rotate(Math.sin(q.age * 7) * 0.2); front.beginPath(); front.moveTo(0, s * 0.4); front.bezierCurveTo(-s * 0.75, -s * 0.15, -s * 0.4, -s * 0.72, 0, -s * 0.28); front.bezierCurveTo(s * 0.4, -s * 0.72, s * 0.75, -s * 0.15, 0, s * 0.4); front.fill(); front.restore()
    }
    back.globalAlpha = front.globalAlpha = 1
  }

  private drawBit(g: CanvasRenderingContext2D, b: Bit) {
    if (b.kind === 'snow') {
      const big = b.size > 14, s = b.size * (big ? 1.5 : 1.15)
      g.globalAlpha = (big ? 0.42 : 0.5 + 0.5 * b.z) * (b.age > 1000 ? 1 - (b.age - 1000) / 0.4 : 1)
      g.drawImage(flake(s * this.dpr, big ? 2 : b.size > 8 ? 1 : 0), b.x - s / 2, b.y - s / 2, s, s)
    } else if (b.kind === 'rain') {
      const l = 0.021 * (0.7 + b.z * 0.6)
      g.globalAlpha = 0.2 + 0.42 * b.z + this.flash * 0.3; g.strokeStyle = '#e4efff'; g.lineWidth = b.size; g.lineCap = 'round'
      g.beginPath(); g.moveTo(b.x, b.y); g.lineTo(b.x - b.vx * l, b.y - b.vy * l); g.stroke()
    } else if (b.kind === 'fireflies') {
      const k = 0.35 + 0.65 * Math.pow(0.5 + 0.5 * Math.sin(this.t * 1.7 + b.seed * 9), 1.6), s = b.size * 13
      g.globalCompositeOperation = 'lighter'
      g.globalAlpha = k * 0.6; g.drawImage(GLOW, b.x - s / 2, b.y - s / 2, s, s)
      g.globalAlpha = k; g.drawImage(CORE, b.x - b.size, b.y - b.size, b.size * 2, b.size * 2)
      g.globalCompositeOperation = 'source-over'
    } else this.leaf(g, b.kind, b.art, b.x, b.y, b.size, b.a, b.age > 1000 ? 0.32 : Math.cos(b.flip), b.age > 1000 ? clamp(1004 - b.age) : 1)
  }

  private leaf(g: CanvasRenderingContext2D, kind: Fall, art: number, x: number, y: number, size: number, a: number, squash: number, alpha: number) {
    const img = kind === 'petals' ? PETALS : LEAVES
    if (!img.complete || !img.naturalWidth) return
    const s = img.naturalHeight / 2, k = Math.abs(squash) < 0.12 ? 0.12 : Math.abs(squash)
    g.globalAlpha = alpha
    g.save(); g.translate(x, y); g.rotate(a * 0.35); g.scale(1, k); g.rotate(a)
    g.drawImage(img, art * s, squash < 0 ? s : 0, s, s, -size / 2, -size / 2, size, size)
    g.restore()
  }

  private drawLedge(g: CanvasRenderingContext2D) {
    const L = this.ledge, n = L.s.length, st = L.step
    // without this the snow is as faint as the last flake that was drawn
    g.globalAlpha = 1
    g.save(); g.translate(L.x, L.y); g.rotate(L.angle); g.translate(-L.w / 2, 0)
    let any = false
    let most = 0
    for (const v of L.s) most = Math.max(most, v)
    // a first dusting has no thickness of its own, or it would be a line across the window
    const body = clamp((most - 1) / 7)
    any = most > 0.8
    if (any) {
      const path = (up: number, down: number, thin: number) => {
        // the window's corners are round, and the snow follows them down
        const base = (x: number) => { const d = 20 - Math.min(x, L.w - x, 20); return 20 - Math.sqrt(400 - d * d) }
        g.beginPath()
        for (let i = 1; i < n - 1; i++) { const x = clamp(i * st, 3, L.w - 3); g.lineTo(x, base(x) + 1.5 * body - L.s[i] * up) }
        for (let i = n - 2; i >= 1; i--) { const x = clamp(i * st, 3, L.w - 3), e = Math.min(1, Math.min(i, n - 1 - i) / 7); g.lineTo(x, base(x) + 2 * body + (Math.min(11, L.s[i] * 0.5) * (0.45 + 0.55 * Math.sin(i * 0.31) * Math.sin(i * 0.113 + 2)) * down + thin) * e) }
        g.closePath()
      }
      g.shadowColor = `rgba(70,60,120,${0.35 * body})`; g.shadowBlur = 9; g.shadowOffsetY = 4
      // a phone's window has a low header, and the snow must not hang over its name
      const hang = this.small ? 0.35 : 1
      path(1, hang, 3 * body); g.fillStyle = '#bccbf2'; g.fill()
      g.shadowColor = 'transparent'
      const k = g.createLinearGradient(0, -L.most, 0, 8); k.addColorStop(0, '#ffffff'); k.addColorStop(0.7, '#f3f6ff'); k.addColorStop(1, '#d5dffa')
      path(1, 0.55 * hang, 0); g.fillStyle = k; g.fill()
    }
    for (const r of L.rests) this.leaf(g, r.kind, r.art, r.x, -r.size * 0.12 - r.lift, r.size, r.a, r.squash, 1)
    g.restore()
  }

  /** Snow that has blown up against the foot of the window. */
  private drawDrift(g: CanvasRenderingContext2D) {
    const [cx, y] = this.foot, w = this.ledge.w * 0.5 + 46, n = 40, high = 30 * this.sunk
    g.save(); g.translate(cx, y + 4)
    g.beginPath(); g.moveTo(-w, 16)
    for (let i = 0; i <= n; i++) { const u = (i / n) * 2 - 1, e = Math.pow(1 - u * u, 0.7), side = 0.35 + 0.65 * Math.abs(u) ** 1.5; g.lineTo(u * w, 12 - high * e * (side + 0.22 * Math.sin(u * 5 + 1) + 0.1 * Math.sin(u * 13))) }
    g.lineTo(w, 16); g.quadraticCurveTo(0, 44, -w, 16); g.closePath()
    const k = g.createLinearGradient(0, -high, 0, 26), [a, b] = this.night ? ['214,222,255', '158,172,238'] : ['250,246,255', '216,208,240']
    k.addColorStop(0, `rgba(${a},1)`); k.addColorStop(0.5, `rgba(${b},1)`); k.addColorStop(1, `rgba(${b},0)`)
    g.globalAlpha = this.sunk; g.fillStyle = k; g.fill(); g.restore(); g.globalAlpha = 1
  }

  private drawBolt(g: CanvasRenderingContext2D) {
    const { pts } = this.bolt!
    g.lineCap = g.lineJoin = 'round'
    for (const [extra, colour, alpha] of [[16, '#8ea6ff', 0.16], [6, '#c4d1ff', 0.4], [0, '#ffffff', 1]] as [number, string, number][]) {
      g.strokeStyle = colour; g.globalAlpha = alpha * this.flash
      for (let i = 1; i < pts.length; i++) { if (pts[i][3]) continue; g.lineWidth = pts[i][2] + extra * (pts[i][2] / 4); g.beginPath(); g.moveTo(pts[i - 1][0], pts[i - 1][1]); g.lineTo(pts[i][0], pts[i][1]); g.stroke() }
    }
    g.globalAlpha = 1
  }
}
