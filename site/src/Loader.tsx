import { useEffect, useRef } from 'react'
import { clamp, image, lerp, rand, smooth, Spring } from './engine/util'

const LIGHTS = ['#8fd0ff', '#ff9dbd', '#ffd84f', '#ff8b3d', '#7f95ff', '#c49bff']
/** Sizes on the shelf, in the units the set was built in: the glass is 50 across the middle and its centre is 72 up. */
const GLASS = 50, MIDDLE = 72

/**
 * The page is inside a snow globe on a shelf at night, and it really is: what you see through the glass is the
 * page, made small. Each of the six lamps on the base is a sixth of what has arrived. Then somebody shakes the
 * globe and we go in through the glass.
 */
export default function Loader({ wait, stage, onOpen, onDone }: { wait: string[]; stage: () => HTMLElement | undefined; onOpen: () => void; onDone: () => void }) {
  const ref = useRef<HTMLCanvasElement>(null)

  useEffect(() => {
    const el = ref.current!, g = el.getContext('2d')!, calm = matchMedia('(prefers-reduced-motion: reduce)').matches
    let raf = 0, real = 0, gone = false
    const total = wait.length + 1, arrived = () => { real += 1 / total }
    for (const src of wait) { const i = image(src); i.decode().then(arrived, arrived) }
    document.fonts.load('800 80px "Sour Gummy Variable"').then(arrived, arrived)
    // a picture that never comes must not keep anybody outside
    const late = setTimeout(() => { real = 1 }, 9000)

    if (calm) {
      el.style.background = '#2b2550'
      const look = setInterval(() => { if (real > 0.99) { clearInterval(look); onOpen(); el.classList.add('fade'); setTimeout(onDone, 520) } }, 60)
      return () => { clearInterval(look); clearTimeout(late) }
    }

    const small = innerWidth < 760, set = image(`/art/globe-set${small ? '-s' : ''}.webp`), base = image('/art/globe-base.webp'), glass = image('/art/globe-glass.webp'), puff = image('/art/globe-friend.webp')
    const ready = (i: HTMLImageElement) => i.complete && i.naturalWidth > 0
    const dpr = Math.min(devicePixelRatio || 1, small ? 2 : 1.6)
    let w = 1, h = 1
    const fit = () => { w = innerWidth; h = innerHeight; el.width = w * dpr; el.height = h * dpr }
    fit(); addEventListener('resize', fit)
    const flakes = Array.from({ length: 120 }, () => { const a = rand(0, 6.283), d = Math.sqrt(Math.random()) * 0.95; return { x: Math.cos(a) * d, y: Math.sin(a) * d, vx: 0, vy: 0, z: rand(0.35, 1) } })
    const lit = LIGHTS.map(() => new Spring(0, 130, 11)), rock = new Spring(0, 150, 7)
    let shown = 0, fade = 0, stir = 0.5, last = performance.now(), t = 0, end = -1, open = false, shakes = 0, blink = 1.1, size = 1, pace = 0, landed = false
    const SHAKE = 0.5, DIVE = 1.15

    if (small) stage()?.classList.add('in-globe')
    const poke = (e: PointerEvent) => { rock.v += clamp(e.movementX, -40, 40) * 0.012; stir = Math.min(1.6, stir + Math.abs(e.movementX) * 0.004) }
    addEventListener('pointermove', poke, { passive: true })

    const frame = (now: number) => {
      raf = requestAnimationFrame(frame)
      const dt = clamp((now - last) / 1000, 0.001, 0.05); last = now; t += dt
      if (ready(set) && ready(base) && ready(glass)) fade = Math.min(1, fade + dt * 2.4)
      // never quicker than the eye can follow, never ahead of what has really arrived
      if (fade > 0.6) shown = Math.min(shown + dt * 1.05, real + 0.001, 1)
      lit.forEach((s, i) => { s.to = shown >= (i + 1) / 6 - 0.002 ? 1 : 0; s.step(dt) })
      if (shown > 0.998 && real > 0.99 && end < 0 && lit[5].x > 0.9) end = 0
      if (end >= 0) {
        end += dt
        // somebody shakes it
        if (shakes < 4 && end > shakes * 0.11) { rock.v += (shakes % 2 ? -1 : 1) * (shakes ? 3.4 : 2.2); stir = 2.2; shakes++ }
      }
      rock.step(dt); stir = lerp(stir, 0.35, dt * 0.9); blink -= dt; if (blink < -0.13) blink = rand(1.4, 3)

      const k = clamp((end - SHAKE) / DIVE), go = k < 0.5 ? 4 * k ** 3 : 1 - (2 - 2 * k) ** 3 / 2
      // U pixels to one unit of the set. The camera goes to the middle of the glass and then through it
      const U0 = Math.min(h / (small ? 260 : 176), w / 272), R0 = GLASS * U0, far = Math.hypot(w, h) * 0.5 * 1.12 / R0
      const zoom = Math.exp(Math.log(far) * go), U = U0 * zoom, R = R0 * zoom
      // the page always fills the glass. When it reaches its own size it goes a touch past it and settles, as a camera does
      const need = (r: number) => Math.max((2 * r) / w, (2 * r) / h) * 1.04
      const s0 = need(R0), fill = need(R)
      if (fill < 1 && !landed) { pace = (fill - size) / dt; size = fill } else if (end >= 0) { landed = true; const n = 4; for (let q = 0; q < n; q++) { pace += ((1 - size) * 150 - pace * 25) * (dt / n); size += pace * (dt / n) } size = Math.max(1, size) }
      const gy0 = h * (small ? 0.46 : 0.45), cx = w / 2, cy = lerp(gy0, h / 2, clamp(Math.log(size / s0) / Math.log(1 / s0))), floor = cy + MIDDLE * U, X = (u: number) => cx + u * U, Y = (u: number) => floor - u * U
      const tilt = rock.x * 0.09 * (1 - go), warm = lit.reduce((a, s) => a + clamp(s.x), 0) / 6

      // the page, made small, sits behind the hole that is cut for the glass
      const page = stage()
      if (page) {
        page.style.transform = `translate3d(${(cx - w / 2 + Math.sin(tilt) * MIDDLE * U).toFixed(2)}px,${(cy - h / 2).toFixed(2)}px,0) rotate(${tilt.toFixed(4)}rad) scale(${size.toFixed(5)})`
      }

      g.setTransform(dpr, 0, 0, dpr, 0, 0); g.globalAlpha = 1
      g.fillStyle = '#2b2550'; g.fillRect(0, 0, w, h)
      if (ready(set)) {
        const tall = small ? 500 : 240, ih = tall * U, iw = (ih * set.naturalWidth) / set.naturalHeight, grow = Math.max(1, (w * 1.02) / iw)
        g.globalAlpha = fade; g.drawImage(set, cx - (iw * grow) / 2, Y(62) - ih / 2 - ((grow - 1) * ih) / 2, iw * grow, ih * grow); g.globalAlpha = 1
      }
      if (small) { const b = g.createLinearGradient(0, Y(-24), 0, Y(-60)); b.addColorStop(0, 'rgba(32,25,66,0)'); b.addColorStop(1, '#201942'); g.fillStyle = b; g.fillRect(0, Y(-24), w, h) }
      // evening gathers in the corners
      const v = g.createRadialGradient(cx, cy, R * 0.9, cx, cy, Math.max(w, h) * 0.75 * Math.sqrt(zoom)); v.addColorStop(0, 'rgba(20,14,48,0)'); v.addColorStop(1, 'rgba(20,14,48,.72)'); g.fillStyle = v; g.fillRect(0, 0, w, h)
      if (go < 0.92) {
        const pool = (x: number, y: number, rx: number, ry: number, c: string, a: number) => { g.save(); g.translate(x, y); g.scale(1, ry / rx); const q = g.createRadialGradient(0, 0, 0, 0, 0, rx); q.addColorStop(0, `rgba(${c},${a})`); q.addColorStop(0.45, `rgba(${c},${a * 0.5})`); q.addColorStop(1, `rgba(${c},0)`); g.fillStyle = q; g.fillRect(-rx, -rx, rx * 2, rx * 2); g.restore() }
        g.save(); g.globalCompositeOperation = 'screen'; pool(cx, Y(2), 150 * U, 34 * U, '255,190,140', 0.5 * warm * fade); pool(cx, cy, 128 * U, 118 * U, '150,170,255', 0.34 * warm * fade); g.restore()
        pool(X(8), Y(-1), 74 * U, 11 * U, '30,12,30', 0.75 * fade); pool(X(-84), Y(-3), 36 * U, 7 * U, '30,12,30', 0.7 * fade)
      }

      g.save(); g.translate(cx, floor); g.rotate(tilt); g.translate(-cx, -floor)
      // the glass: a hole down to the page, then what is in front of the page
      g.globalCompositeOperation = 'destination-out'; g.fillStyle = '#000'; g.globalAlpha = fade; g.beginPath(); g.arc(cx, cy, R * 0.985, 0, 6.2832); g.fill(); g.globalCompositeOperation = 'source-over'
      g.save(); g.beginPath(); g.arc(cx, cy, R * 0.985, 0, 6.2832); g.clip()
      g.globalAlpha = 1; g.fillStyle = `rgba(20,16,54,${(0.86 * (1 - smooth(warm)) * (1 - go)).toFixed(3)})`; g.fillRect(cx - R, cy - R, R * 2, R * 2)
      const still = 1 - smooth((k - 0.25) / 0.5)
      if (still > 0.01) for (const f of flakes) {
        const d = Math.hypot(f.x, f.y) || 1, spin = stir * 1.5
        f.vx += ((-f.y / d) * spin * d + Math.sin(t * 1.3 + f.z * 40) * 0.12 * (0.4 + stir) - f.vx) * dt * 3
        f.vy += ((f.x / d) * spin * d * 0.8 + 0.14 * f.z + Math.cos(t * 1.7 + f.z * 60) * 0.2 * stir - f.vy) * dt * 3
        f.x += f.vx * dt; f.y += f.vy * dt
        const o = Math.hypot(f.x, f.y); if (o > 0.96) { if (f.y > 0 && stir < 0.7) { const a = rand(3.5, 5.9); f.x = Math.cos(a) * 0.93; f.y = Math.sin(a) * 0.93 } else { f.x *= 0.955 / o; f.y *= 0.955 / o } }
        g.globalAlpha = still * fade * (0.35 + 0.65 * f.z) * (0.45 + 0.55 * warm); g.fillStyle = '#fff'; g.beginPath(); g.arc(cx + f.x * R, cy + f.y * R, (0.45 + f.z * 0.75) * U, 0, 6.2832); g.fill()
      }
      g.restore()
      const shell = 1 - smooth((go - 0.72) / 0.26)
      g.globalAlpha = fade * shell; if (ready(glass)) g.drawImage(glass, cx - R * 1.0, cy - R * 1.0, R * 2, R * 2)
      if (ready(base) && go < 0.9) {
        g.globalAlpha = fade; const bh = 56 * U, bw = (bh * 900) / 420; g.drawImage(base, cx - bw / 2, Y(20) - bh / 2, bw, bh)
        // six lamps, one for each season on the string
        lit.forEach((s, i) => {
          const a = (i - 2.5) * 0.36, x = X(Math.sin(a) * 44), y = Y(15 - 3.6 * Math.cos(a) * 1), wide = 0.45 + 0.55 * Math.cos(a), on = clamp(s.x, 0, 1.25), r = 3.1 * U
          g.globalAlpha = fade; g.fillStyle = '#4a1a1c'; g.beginPath(); g.ellipse(x, y, r * 1.32 * wide, r * 1.32, 0, 0, 6.2832); g.fill()
          g.fillStyle = '#6d5a63'; g.beginPath(); g.ellipse(x, y, r * wide, r, 0, 0, 6.2832); g.fill()
          if (on > 0.01) {
            g.globalCompositeOperation = 'screen'; const q = g.createRadialGradient(x, y, 0, x, y, r * 4.6); q.addColorStop(0, LIGHTS[i]); q.addColorStop(1, 'rgba(0,0,0,0)'); g.globalAlpha = fade * 0.62 * Math.min(1, on); g.fillStyle = q; g.fillRect(x - r * 5, y - r * 5, r * 10, r * 10); g.globalCompositeOperation = 'source-over'
            g.globalAlpha = fade * Math.min(1, on); g.fillStyle = LIGHTS[i]; g.beginPath(); g.ellipse(x, y, r * wide * (0.7 + 0.3 * on), r * (0.7 + 0.3 * on), 0, 0, 6.2832); g.fill()
            g.fillStyle = 'rgba(255,255,255,.85)'; g.beginPath(); g.ellipse(x - r * 0.18, y - r * 0.22, r * 0.45 * wide, r * 0.42, 0, 0, 6.2832); g.fill()
          }
        })
      } else if (go < 0.9) g.globalAlpha = 1
      g.restore(); g.globalAlpha = 1

      if (ready(puff) && go < 0.85) {
        const f = end >= 0 ? 2 : blink < 0 ? 1 : 0, fh = 94 * U, fw = (fh * 560) / 612, hop = end >= 0 ? Math.abs(Math.sin(end * 10)) * 5 * U * Math.max(0, 1 - end * 1.1) : 0, breath = 1 + Math.sin(t * 2.4) * 0.008
        g.save(); g.globalAlpha = fade; g.translate(X(-84), Y(-3) - hop); g.rotate(0.03 + rock.x * 0.02); g.scale(1, breath); g.drawImage(puff, f * 560, 0, 560, 612, -fw / 2, -fh * (0.5 + 41 / 94), fw, fh); g.restore()
      }

      if (end > SHAKE + DIVE * 0.4 && !open) { open = true; page?.classList.remove('in-globe'); onOpen() }
      if (k >= 1 && landed && size < 1.0015 && !gone) { gone = true; cancelAnimationFrame(raf); if (page) page.style.transform = ''; onDone() }
    }
    raf = requestAnimationFrame(frame)
    if (import.meta.env.DEV) (window as any).roll = (sec: number) => { for (let q = 0; q < sec && !gone; q += 1 / 60) { cancelAnimationFrame(raf); frame(last + 1000 / 60) } }
    return () => { const page = stage(); if (page) { page.style.transform = ''; page.classList.remove('in-globe') } cancelAnimationFrame(raf); clearTimeout(late); removeEventListener('resize', fit); removeEventListener('pointermove', poke) }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  return <canvas className="loader" ref={ref} role="status" aria-label="Loading Hushfall" />
}
