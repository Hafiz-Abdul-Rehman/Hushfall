export const clamp = (v: number, a = 0, b = 1) => Math.max(a, Math.min(b, v))
export const lerp = (a: number, b: number, t: number) => a + (b - a) * t
export const smooth = (t: number) => { t = clamp(t); return t * t * (3 - 2 * t) }
export const rand = (a: number, b: number) => a + Math.random() * (b - a)
export const pick = <T,>(a: T[]) => a[(Math.random() * a.length) | 0]

/** A damped spring. Everything that moves by itself on this page moves on one of these. */
export class Spring {
  v = 0
  constructor(public x: number, public k = 120, public c = 14, public to = x) {}
  step(dt: number) {
    this.v += ((this.to - this.x) * this.k - this.v * this.c) * dt
    this.x += this.v * dt
    return this.x
  }
  set(x: number) { this.x = this.to = x; this.v = 0 }
}

export function image(src: string) {
  const i = new Image()
  i.decoding = 'async'
  i.src = src
  return i
}
