import { clamp, lerp, Spring } from './util'

/** A string of lights hung across the top of the page. It is a rope: wind and the pointer both move it. */
export class Garland {
  private p: { x: number; y: number; ox: number; oy: number }[] = []
  private swing: Spring[] = []
  private n = 28
  private w = 0
  private sag = 0
  private rest = 0
  constructor(readonly path: SVGPathElement, readonly bulbs: HTMLElement[]) { this.swing = bulbs.map(() => new Spring(0, 60, 2.6)) }

  resize(w: number, h: number) {
    this.w = w; this.sag = clamp(h * 0.075, 34, 66)
    const len = w + 24 + (8 / 3) * (this.sag * this.sag) / w
    this.rest = len / (this.n - 1)
    this.p = Array.from({ length: this.n }, (_, i) => { const t = i / (this.n - 1), x = lerp(-12, w + 12, t), y = 6 + this.sag * 4 * t * (1 - t); return { x, y, ox: x, oy: y } })
  }

  step(dt: number, t: number, wind: number, px: number, py: number, pvx: number, pvy: number) {
    const p = this.p, n = p.length
    if (!n) return
    const sub = 2, d = dt / sub
    for (let s = 0; s < sub; s++) {
      for (let i = 1; i < n - 1; i++) {
        const a = p[i], near = Math.exp(-((a.x - px) ** 2 + (a.y + 14 - py) ** 2) / 3200)
        const vx = (a.x - a.ox) * 0.986, vy = (a.y - a.oy) * 0.986
        a.ox = a.x; a.oy = a.y
        const ax = wind * 60 * Math.sin(t * 1.1 + i * 0.35) + pvx * near * 2.2, ay = 900 + wind * 160 * Math.sin(t * 1.7 + i * 0.5) + pvy * near * 2.2
        a.x += vx + ax * d * d; a.y += vy + ay * d * d
      }
      for (let k = 0; k < 14; k++) for (let i = 0; i < n - 1; i++) {
        const a = p[i], b = p[i + 1], dx = b.x - a.x, dy = b.y - a.y, l = Math.hypot(dx, dy) || 1, f = (l - this.rest) / l, wa = i === 0 ? 0 : 1, wb = i === n - 2 ? 0 : 1, sum = wa + wb || 1
        a.x += dx * f * (wa / sum); a.y += dy * f * (wa / sum); b.x -= dx * f * (wb / sum); b.y -= dy * f * (wb / sum)
      }
    }
    let s = `M${p[0].x.toFixed(1)} ${p[0].y.toFixed(1)}`
    for (let i = 1; i < n - 1; i++) s += `Q${p[i].x.toFixed(1)} ${p[i].y.toFixed(1)} ${((p[i].x + p[i + 1].x) / 2).toFixed(1)} ${((p[i].y + p[i + 1].y) / 2).toFixed(1)}`
    this.path.setAttribute('d', s)
    const small = this.w < 700, from = small ? 0.09 : 0.2, to = small ? 0.91 : 0.8
    this.bulbs.forEach((b, i) => {
      const u = lerp(from, to, i / (this.bulbs.length - 1)) * (n - 1), k = u | 0, f = u - k, x = lerp(p[k].x, p[k + 1].x, f), y = lerp(p[k].y, p[k + 1].y, f), q = this.swing[i]
      const near = Math.exp(-((x - px) ** 2 + (y + 24 - py) ** 2) / 2600)
      q.v += (-pvx * near * 0.05 - wind * 1.6 * Math.sin(t * 1.3 + i * 1.7)) * dt
      q.step(dt); q.x = clamp(q.x, -1, 1)
      b.style.transform = `translate3d(${x.toFixed(1)}px,${y.toFixed(1)}px,0) rotate(${q.x.toFixed(3)}rad)`
    })
  }
  /** Each lamp is as bright as its season is near. */
  glow(p: number) { this.bulbs.forEach((b, i) => { const v = clamp(1 - Math.abs(p - i) * 1.5).toFixed(2); if (b.dataset.v !== v) { b.dataset.v = v; b.style.setProperty('--on', v) } }) }
  ring(i: number) { if (this.swing[i]) this.swing[i].v += 3.4 }
}
