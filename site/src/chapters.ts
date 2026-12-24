export const DOWNLOAD = 'https://github.com/Hafiz-Abdul-Rehman/Hushfall/releases/download/v1.2.1/Hushfall-1.2.1.dmg'
export const CODE = 'https://github.com/Hafiz-Abdul-Rehman/Hushfall'

export type Fall = 'snow' | 'petals' | 'fireflies' | 'leaves' | 'rain'
export type Kind = 'button' | 'pebble' | 'puff' | 'maple' | 'mochi'
export const KINDS: Kind[] = ['button', 'pebble', 'puff', 'maple', 'mochi']
export const NAMES: Record<Kind, string> = { button: 'Button', pebble: 'Pebble', puff: 'Puff', maple: 'Maple', mochi: 'Mochi' }

/** Where a friend waits: on the ground at a share of the page's width, or on top of the window at a share of the window's. */
export type Spot = { on: 'ground' | 'window'; x: number; z?: number }

export interface Chapter {
  id: string
  name: string
  fall: Fall
  /** Page behind the scene while the pictures load. */
  sky: string
  /** How the light of this scene falls on the friends. */
  light: string
  /** The window: middle as a share of the width, gap under it, width. */
  win: { x: number; up: number; w: number }
  spots: Record<Kind, Spot>
  /** The same for a phone, where everybody has less room. */
  small: { up: number; spots: Record<Kind, Spot> }
}

const g = (x: number, z = 0): Spot => ({ on: 'ground', x, z })
const w = (x: number): Spot => ({ on: 'window', x })

export const CHAPTERS: Chapter[] = [
  {
    id: 'winter', name: 'Winter', fall: 'snow', sky: 'linear-gradient(#1d4a9c, #6f95d8 45%, #f0b9b4 62%, #dcdcf2 75%)', light: 'brightness(0.97) saturate(1.04)',
    win: { x: 0.5, up: -14, w: 520 },
    spots: { button: g(0.215, 0.7), pebble: w(0.2), puff: w(0.79), maple: g(0.76, 0.9), mochi: g(0.885, 0.4) },
    small: { up: 108, spots: { button: g(0.17, 0.5), pebble: w(0.18), puff: w(0.82), maple: g(0.5, 0.9), mochi: g(0.83, 0.5) } },
  },
  {
    id: 'spring', name: 'Spring', fall: 'petals', sky: 'linear-gradient(#8fb2e2, #cdd3ec 50%, #ffe0d8 66%, #97b875 76%)', light: 'brightness(1.03)',
    win: { x: 0.325, up: 20, w: 490 },
    spots: { button: g(0.085, 0.5), pebble: g(0.56, 0.8), puff: g(0.7, 0.4), maple: w(0.2), mochi: g(0.86, 0.7) },
    small: { up: 130, spots: { button: g(0.14, 0.4), pebble: g(0.39, 0.9), puff: g(0.64, 0.6), maple: w(0.18), mochi: g(0.88, 0.4) } },
  },
  {
    id: 'summer', name: 'Summer', fall: 'fireflies', sky: 'linear-gradient(#16235a, #3a4b8f 45%, #c17c92 60%, #2e5d50 78%)', light: 'brightness(0.72) saturate(0.95) hue-rotate(-6deg)',
    win: { x: 0.5, up: 226, w: 540 },
    spots: { button: g(0.3, 0.5), pebble: g(0.41, 0.9), puff: g(0.5, 0.5), maple: g(0.595, 0.9), mochi: g(0.7, 0.5) },
    small: { up: 150, spots: { button: g(0.12, 0.4), pebble: g(0.32, 0.9), puff: g(0.51, 0.4), maple: g(0.7, 0.9), mochi: g(0.89, 0.4) } },
  },
  {
    id: 'autumn', name: 'Autumn', fall: 'leaves', sky: 'linear-gradient(#7381b6, #d8a693 46%, #ffd096 62%, #9a7a3f 78%)', light: 'brightness(1.0) sepia(0.12) saturate(1.1)',
    win: { x: 0.66, up: 60, w: 500 },
    spots: { button: g(0.1, 0.4), pebble: g(0.23, 0.9), puff: g(0.35, 0.5), maple: w(0.24), mochi: w(0.74) },
    small: { up: 130, spots: { button: g(0.17, 0.4), pebble: g(0.5, 0.9), puff: g(0.83, 0.5), maple: w(0.2), mochi: w(0.78) } },
  },
  {
    id: 'rain', name: 'Rain', fall: 'rain', sky: 'linear-gradient(#26345f, #47588c 48%, #7a89b8 62%, #3f6f6b 78%)', light: 'brightness(0.8) saturate(0.86) hue-rotate(6deg)',
    win: { x: 0.29, up: 40, w: 480 },
    spots: { button: g(0.635, 0.5), pebble: w(0.72), puff: g(0.715, 0.9), maple: g(0.795, 0.55), mochi: g(0.56, 0.85) },
    small: { up: 176, spots: { button: g(0.3, 0.4), pebble: w(0.86), puff: g(0.5, 0.9), maple: g(0.7, 0.45), mochi: g(0.12, 0.8) } },
  },
  {
    id: 'night', name: 'Night', fall: 'snow', sky: 'linear-gradient(#0c1536, #22346d 50%, #6a70a8 64%, #aab6e6 78%)', light: 'brightness(0.74) saturate(0.88)',
    win: { x: 0.5, up: -12, w: 640 },
    spots: { button: g(0.12, 0.5), pebble: g(0.215, 0.9), puff: g(0.79, 0.9), maple: g(0.885, 0.5), mochi: w(0.17) },
    small: { up: 98, spots: { button: g(0.12, 0.4), pebble: g(0.31, 0.9), puff: g(0.51, 0.4), maple: g(0.7, 0.9), mochi: g(0.89, 0.4) } },
  },
]
