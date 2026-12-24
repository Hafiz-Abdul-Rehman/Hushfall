import { useCallback, useEffect, useRef, useState, type ReactNode } from 'react'
import { CHAPTERS, CODE, DOWNLOAD, KINDS, NAMES, type Kind } from './chapters'
import { Stage, type Parts } from './engine/stage'
import Loader from './Loader'

const WORDS = ['Hushfall', 'Say hello', 'Stay a while', 'Shake it off', 'Let it pour', 'Good night']
/** Letter size that fills one line of a phone. */
const FIT = [23.5, 21.5, 16.6, 17, 18.6, 18.2]
const ABOUT: Record<Kind, string> = {
  button: 'Button is the snowman, and always the first to throw a snowball.',
  pebble: 'Pebble is the penguin, and never takes the headphones off.',
  puff: 'Puff is the bunny. Purple sweater, purple bow.',
  maple: 'Maple is the fox who rolls the biggest snowballs.',
  mochi: 'Mochi is the bear. Usually the first one asleep.',
}
const pic = (n: string) => `/art/${n}${innerWidth * Math.min(devicePixelRatio, 2) < 1300 ? '-s' : ''}.webp`
const file = (id: string) => (id === 'rain' ? 'storm' : id)

function Get({ children = 'Download for Mac' }: { children?: ReactNode }) {
  return <a className="get" href={DOWNLOAD}>{children}</a>
}

function Spring({ stage }: { stage: () => Stage | null }) {
  const [who, setWho] = useState<Kind | null>(null)
  return (
    <>
      <p>{who ? ABOUT[who] : 'Five friends live on your desktop. They walk along the tops of your windows and nap when things are quiet.'}</p>
      <div className="faces">
        {KINDS.map(k => (
          <button key={k} aria-pressed={who === k} onClick={() => { setWho(k); stage()?.call(k) }}>
            <i style={{ backgroundImage: `url(${pic('friend-' + k)})` }} />
            {NAMES[k]}
          </button>
        ))}
      </div>
      <small>Rub one to pet it. Or pick it up and throw it.</small>
    </>
  )
}

function Rain({ stage }: { stage: () => Stage | null }) {
  const [v, setV] = useState(45)
  const [flash, setFlash] = useState(() => !matchMedia('(prefers-reduced-motion: reduce)').matches)
  useEffect(() => { stage()?.setPour(v / 100) }, [v, stage])
  return (
    <>
      <p>From a drizzle to a storm. Press and hold on the sky, then let go, to call lightning.</p>
      <label className="pour">
        <span className="sr">How hard it rains</span>
        <input type="range" min="0" max="100" value={v} onChange={e => setV(+e.target.value)} style={{ '--v': v + '%' } as React.CSSProperties} aria-valuetext={v < 30 ? 'Drizzle' : v < 70 ? 'Rain' : 'Storm'} />
        <span className="marks" aria-hidden="true"><b data-on={v < 30}>Drizzle</b><b data-on={v >= 30 && v < 70}>Rain</b><b data-on={v >= 70}>Storm</b></span>
      </label>
      <label className="tick"><input type="checkbox" checked={flash} onChange={e => { setFlash(e.target.checked); const s = stage(); if (s) s.flashes = e.target.checked }} />Lightning flashes</label>
    </>
  )
}

function Inside({ i, stage }: { i: number; stage: () => Stage | null }) {
  switch (CHAPTERS[i].id) {
    case 'winter': return <><p className="lead">Weather for your Mac desktop, and five small friends who live in it.</p><div className="row"><Get /><small>Free, for macOS 14<br />or later.</small></div></>
    case 'spring': return <Spring stage={stage} />
    case 'summer': return <><p className="lead">A season goes by behind your work.</p><p>No goals, no streaks, no notifications. Hold still for a moment and the fireflies come to you.</p></>
    case 'autumn': return <><p>Grab this window and give it a good shake. On your Mac, leaves and snow settle on your real windows, and slide off when you move them.</p><button className="soft" onClick={() => stage()?.rattle()}>Shake it for me</button></>
    case 'rain': return <Rain stage={stage} />
    default: return (
      <>
        <div className="row"><p className="lead">Bring them home.</p><Get /></div>
        <ol>
          <li>Open the DMG and drag Hushfall to Applications.</li>
          <li>Open it. Your Mac blocks it the first time, because Apple has not notarized it.</li>
          <li>Go to System Settings, then Privacy &amp; Security, and click <b>Open Anyway</b>.</li>
        </ol>
        <small>Free, for macOS 14 or later. It makes no network requests, and <a href={CODE}>the code is open to read</a>.</small>
      </>
    )
  }
}

function Words({ i, on }: { i: number; on: (e: HTMLElement | null) => void }) {
  const Tag = i ? 'h2' : 'h1'
  return (
    <Tag ref={on} data-season={CHAPTERS[i].id} className={`words ${i ? '' : 'name'}`} aria-label={WORDS[i]} style={{ '--fit': FIT[i] + 'vw' } as React.CSSProperties}>
      {WORDS[i].split(' ').map((w, k) => <span className="word" key={k} aria-hidden="true">{[...w].map((c, j) => <span data-letter={c} key={j}>{c}</span>)}</span>)}
    </Tag>
  )
}

export default function App() {
  const [i, setI] = useState(0)
  const [sound, setSound] = useState(false)
  const [near, setNear] = useState(0)
  const [loading, setLoading] = useState(true)
  const stage = useRef<Stage | null>(null)
  const el = useRef<Record<string, any>>({ worlds: [], nears: [], bulbs: [], panels: [], names: [], words: [], friends: {} }).current
  const get = useCallback(() => stage.current, [])

  useEffect(() => {
    const s = (stage.current = new Stage(el as Parts))
    s.onChapter = setI
    setI(s.chapter)
    s.settle()
    if (import.meta.env.DEV) {
      ;(window as any).stage = s
      // ?still=8 shows the page as it is after eight seconds, for taking the picture that links share
      const still = Number(new URLSearchParams(location.search).get('still'))
      if (still) { setLoading(false); setNear(9); setTimeout(() => { s.start(); s.skip(still) }, 1500) }
    }
    return () => s.destroy()
  }, [el])

  const part = (k: string) => (e: any) => { if (e) el[k] = e }
  const next = CHAPTERS[i + 1]
  // the friends start falling the moment the snowball bursts; the other seasons load after that
  const open = useCallback(() => { stage.current?.start(); setNear(9) }, [])
  const done = useCallback(() => setLoading(false), [])
  return (
    <>
      <div className="stage" data-stage data-season={CHAPTERS[i].id} ref={part('stage')} style={{ background: CHAPTERS[i].sky }}>
        {CHAPTERS.map((c, k) => <div key={c.id} className="veil far"><img className="world" alt="" draggable={false} decoding="async" ref={e => { el.worlds[k] = e }} src={k <= near ? pic('world-' + file(c.id)) : undefined} /></div>)}
        <div className="dark" ref={part('dark')} />
        <div className="flash" ref={part('flash')} />
        {CHAPTERS.map((c, k) => <Words key={c.id} i={k} on={e => { if (e) el.words[k] = e }} />)}
        <canvas ref={part('back')} />
        {CHAPTERS.map((c, k) => <div key={c.id} className="veil close"><img className="near" alt="" draggable={false} decoding="async" ref={e => { el.nears[k] = e }} src={k <= near ? pic('near-' + file(c.id)) : undefined} /></div>)}
        <div className="shade" ref={part('winShade')} />
        {KINDS.map(k => <div key={k} className="shade" ref={e => { (el.friends[k] ??= {}).shade = e }} />)}
        <img className="umbrella" data-umbrella alt="" draggable={false} src="/art/umbrella.webp" ref={part('umbrella')} />

        <section className="win" data-window ref={part('win')}>
          <header data-grip><i /><i /><i />{CHAPTERS.map((c, k) => <span key={c.id} aria-hidden={k !== i} ref={e => { el.names[k] = e }}>{c.name}</span>)}</header>
          {CHAPTERS.map((c, k) => <div className="inside" key={c.id} inert={k !== i} ref={e => { el.panels[k] = e }}><Inside i={k} stage={get} /></div>)}
        </section>

        {KINDS.map(k => (
          <div key={k} className="friend" ref={e => { (el.friends[k] ??= {}).el = e }}>
            <div className="art" role="img" aria-label={NAMES[k]} ref={e => { el.friends[k].art = e }} style={{ backgroundImage: `url(${pic('friend-' + k)})`, filter: CHAPTERS[i].light }} />
            <div className="hit" data-friend={k} />
          </div>
        ))}
        <canvas ref={part('front')} />

        <nav aria-label="Seasons">
          <svg aria-hidden="true"><path ref={part('wire')} /></svg>
          {CHAPTERS.map((c, k) => (
            <button key={c.id} className={`bulb ${c.id}`} aria-current={k === i ? 'true' : undefined} ref={e => { el.bulbs[k] = e }} onClick={() => stage.current?.go(k)}>
              <i /><span>{c.name}</span>
            </button>
          ))}
        </nav>

        <button className="sound" aria-pressed={sound} onClick={async () => setSound(await stage.current!.toggleSound())}>
          <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 9.5v5h3.4L12 18.6V5.4L7.4 9.5z" />{sound ? <path className="wave" d="M15 9a4.4 4.4 0 0 1 0 6M17.6 6.4a8 8 0 0 1 0 11.2" /> : <path className="wave" d="M15.6 9.6l4.8 4.8M20.4 9.6l-4.8 4.8" />}</svg>
          <span>{sound ? 'Sound on' : 'Sound off'}</span>
        </button>
        {next && <button className="next" onClick={() => stage.current?.go(i + 1)}>{i === 0 ? 'Scroll for spring' : `${next.name} is next`}<svg viewBox="0 0 16 16" aria-hidden="true"><path d="M8 2.5v10M3.8 8.6L8 12.8l4.2-4.2" /></svg></button>}
      </div>
      {loading && <Loader wait={[pic('world-winter'), pic('near-winter'), ...KINDS.map(k => pic('friend-' + k))]} stage={() => el.stage} onOpen={open} onDone={done} />}
      <main>{CHAPTERS.map(c => <div key={c.id} data-chapter id={c.id} />)}</main>
    </>
  )
}
