# score.py: the voices and the hands. No instruments: people humming, a frame drum, fingers, palms, and snow underfoot, written to the ten scenes. 84 beats a minute.
import numpy as np
SR = 48000; B = 60 / 84; rng = np.random.default_rng(7)
CUT = [0, 4, 8, 14, 18, 28, 32, 40, 44, 48, 60]                       # in beats
def hz(n): return 440 * 2 ** ((n - 69) / 12)
def smooth(x, n): k = np.hanning(n | 1); return np.convolve(np.pad(x, n // 2 + 1, 'edge'), k / k.sum(), 'same')[n // 2 + 1:n // 2 + 1 + len(x)]
# how a mouth shapes the sound: centre, width, height of each resonance
MOUTH = {'m': [(255, 90, 1.0), (1050, 220, .050), (2200, 300, .018)], 'u': [(330, 90, 1.0), (760, 130, .24), (2350, 260, .020)], 'o': [(430, 100, 1.0), (840, 130, .42), (2500, 260, .035)], 'a': [(640, 120, 1.0), (1080, 150, .55), (2600, 260, .07)]}
def shape(f, v, size):
    g = np.zeros_like(f)
    for c, w, h in MOUTH[v]: g += h / (1 + ((f - c * size) / (w * size)) ** 2)
    return g
def voice(note, beats, v='m', to=None, slide=None, seed=0, size=1.0, attack=.16, release=.34, breath=.018):
    """One person holding one note: a little late, a little flat at first, never quite steady."""
    r = np.random.default_rng(seed * 977 + int(note * 10)); d = beats * B + release; n = int(d * SR); t = np.arange(n) / SR
    drift = smooth(r.standard_normal(n // 480 + 3), 25); drift = np.interp(t * 100, np.arange(len(drift)), drift); shake = r.uniform(5.0, 5.7)
    cents = -38 * np.exp(-t / .07) + 26 * drift + 15 * np.clip((t - .35) / .7, 0, 1) * np.sin(2 * np.pi * shake * t + r.uniform(0, 6)) + r.uniform(-5, 5)
    if slide is not None: cents = cents + 100 * (slide - note) * (1 - np.clip(t / .13, 0, 1)) ** 2
    f0 = hz(note) * 2 ** (cents / 1200); ph = 2 * np.pi * np.cumsum(f0) / SR; x = np.zeros(n); open_ = np.clip(t / max(.5, beats * B * .55), 0, 1)
    for k in range(1, int(min(40, 5200 / hz(note))) + 1):
        f = f0 * k; g = shape(f, v, size)
        if to: g = g * (1 - open_) + shape(f, to, size) * open_
        x += g * k ** -1.05 * np.sin(ph * k + r.uniform(0, 6.28))
    x *= 1 + .05 * np.interp(t * 100, np.arange(len(drift)), smooth(r.standard_normal(len(drift)), 9)) * 3
    air = band(r.standard_normal(n), 500, 3200) * breath * (1 + 2.2 * np.exp(-t / .10))
    env = np.minimum(1, t / attack) ** 1.4 * np.clip((d - t) / release, 0, 1) ** 1.6
    x = x / (np.sqrt(np.mean(x * x)) + 1e-9); return (x + air * 6) * env * .12
def band(x, lo, hi):
    f = np.fft.rfftfreq(len(x), 1 / SR); lf = np.log2(np.maximum(f, 1)); g = 1 / (1 + np.exp(-(lf - np.log2(lo)) * 7)) / (1 + np.exp((lf - np.log2(hi)) * 7)); return np.fft.irfft(np.fft.rfft(x) * g, len(x))
class Tape:
    def __init__(s, seconds): s.n = int(seconds * SR); s.dry = np.zeros((s.n, 2)); s.wet = np.zeros((s.n, 2))
    def put(s, x, beat, level, pan=0., room=.3):
        i = int(beat * B * SR); j = max(0, -i); i = max(0, i); m = min(len(x) - j, s.n - i)
        if m <= 0: return
        for c, g in ((0, np.cos((pan + 1) * np.pi / 4)), (1, np.sin((pan + 1) * np.pi / 4))): s.dry[i:i + m, c] += x[j:j + m] * level * g * 1.41 * (1 - room * .4); s.wet[i:i + m, c] += x[j:j + m] * level * g * 1.41 * room
def choir(T, notes, beat, beats, level, v='m', to=None, people=3, room=.5, attack=.3, release=.6, spread=.7):
    for q, note in enumerate(notes):
        for p in range(people):
            r = np.random.default_rng(q * 31 + p * 7 + int(beat * 10)); T.put(voice(note, beats, v, to, seed=q * 13 + p + int(beat), size=r.uniform(.93, 1.10), attack=attack * r.uniform(.8, 1.3), release=release), beat + r.uniform(-.02, .035), level / people ** .6, spread * np.sin(q * 2.1 + p * 2.6), room)
# hands
def dum(deep=1., d=.62):       # the flat of the hand on a skin
    n = int(d * SR); t = np.arange(n) / SR; k = rng.uniform(.985, 1.015); f = (82 + 46 * np.exp(-t / .028)) * k * (1 if deep <= 1 else .84); x = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / (.15 * deep))
    for m, a, l in ((1.59, .34, .09), (2.14, .24, .07), (2.65, .13, .05), (3.5, .08, .03)): x += a * np.sin(2 * np.pi * np.cumsum(f) / SR * m + m) * np.exp(-t / l)
    x += .50 * band(rng.standard_normal(n) * np.exp(-t / .011), 180, 1500) ; return x * np.minimum(1, t / .0015) * .55
def tek():                     # fingertips near the rim
    n = int(.22 * SR); t = np.arange(n) / SR; k = rng.uniform(.96, 1.05); x = sum(a * np.sin(2 * np.pi * f * k * t + f) * np.exp(-t / l) for f, a, l in ((372, .5, .035), (596, .42, .028), (815, .26, .02), (1190, .16, .014))); return (x + .9 * band(rng.standard_normal(n) * np.exp(-t / .009), 900, 4600)) * np.minimum(1, t / .0008) * .34
def snap():
    n = int(.20 * SR); t = np.arange(n) / SR; k = rng.uniform(.92, 1.08); e = np.exp(-t / .013) + .35 * np.exp(-np.abs(t - .0105) / .0025) + .10 * np.exp(-t / .06); return band(rng.standard_normal(n) * e, 1250 * k, 3300 * k) * .75
def clap():
    n = int(.26 * SR); t = np.arange(n) / SR; e = sum(np.where(t >= o, np.exp(-(t - o) / l), 0) for o, l in ((0, .005), (.011, .005), (.021, .032))); return band(rng.standard_normal(n) * e, 750, 2600) * .42
def crunch():                  # one step in snow, where a shaker would be
    n = int(.13 * SR); x = np.zeros(n)
    for _ in range(46): i = int(rng.random() ** 1.5 * n * .8); m = int(rng.uniform(.001, .005) * SR); e = min(n, i + m); x[i:e] += (np.exp(-np.arange(m) / (m * .25)) * rng.standard_normal(m))[:e - i] * rng.random() ** 2
    return band(x, 1700, 7000) * .55 * np.hanning(2 * n)[n:] ** .4
def leaf():                    # a dry leaf turned over
    n = int(.17 * SR); t = np.arange(n) / SR; x = np.zeros(n)
    for _ in range(30): i = int(rng.random() * n * .85); m = int(rng.uniform(.0006, .003) * SR); e = min(n, i + m); x[i:e] += (np.exp(-np.arange(m) / (m * .25)) * rng.standard_normal(m))[:e - i] * rng.random() ** 2
    return band(x, 2600, 9500) * .6 * np.sin(np.pi * np.clip(t / .17, 0, 1)) ** .6
SW = .57                       # the second half of each beat comes a little late
D3, E3, Fs3, G3, A3, B3, D4, E4, Fs4, G4, A4, B4, D5 = 50, 52, 54, 55, 57, 59, 62, 64, 66, 67, 69, 71, 74
def write():
    T = Tape(60 * B + .6); hum = lambda note, b, l, lev=.60, v='m', **k: T.put(voice(note, l, v, seed=int(b * 8) + 3, **k), b, lev, .02, .42); tune = lambda rows, lev=.60, v='m', **k: [hum(n, b, l, lev, v, slide=(rows[i - 1][0] if i and rows[i - 1][1] + rows[i - 1][2] > b - .1 else None), **k) for i, (n, b, l) in enumerate(rows)]
    # 1  an empty letter: somebody hums two notes and stops. She lands on the second beat
    tune([(A3, .5, 1.4), (Fs3, 2, 1.7)], .52); T.put(snap(), 2.0, .30, -.2, .5); T.put(dum(), 2.0, .30, 0, .3); T.put(snap(), 3, .16, .25, .5)
    # 2  hop, hop: fingers answer her
    tune([(A3, 4, .85), (B3, 5, .85), (D4, 6, 1.7)], .56); choir(T, [D3, A3], 4, 3.9, .22, people=2)
    for b, f, l, p in ((4, dum, .34, 0), (4 + SW, snap, .15, .35), (5, snap, .32, -.25), (6, dum, .30, 0), (6 + SW, snap, .15, .3), (7, snap, .34, -.25), (7 + SW, snap, .20, .35)): T.put(f(), b, l, p, .4)
    # 3  the snowball: hands that hurry as it rolls, one beat of nothing, and it is standing
    choir(T, [D3, A3, Fs4], 8, 2.7, .24, people=2); tune([(Fs4, 8, .9), (E4, 9, .9), (D4, 10, .85)], .50)
    for i, b in enumerate(np.concatenate([[8, 8.5, 9, 9.5], np.arange(10, 10.8, .25)])): T.put(tek() if i % 2 else dum(.7), b, .15 + .026 * i, .2 * (-1) ** i, .3)
    T.put(dum(1.2), 11, .52, 0, .35); T.put(clap(), 11, .34, .1, .5); choir(T, [G3, B3, D4, G4], 11, 2.8, .30, 'm', 'o', people=2, attack=.10)
    for b, f, l, p in ((11 + SW, crunch, .30, .3), (12, clap, .34, -.1), (12 + SW, dum, .26, 0), (12.8, tek, .16, .3), (13, dum, .34, 0), (13.5, snap, .24, .3)): T.put(f(), b, l, p, .4)
    tune([(B3, 11.5, .5), (D4, 12, .9), (E4, 13, .9)], .50)
    # 4  coffee: everything waits. One breath, one low note; the lamp is the only beat
    choir(T, [A3 - 12, E3, A3], 14.05, 3.6, .30, 'm', 'u', people=3, attack=.7, release=.9); hum(Fs4, 15.0, 2.4, .46, 'm', to='u', attack=.35)
    # 5  the seasons: the harmony turns when a globe is picked, and each one brings its own hands. Snow underfoot, then fingers, then palms, then dry leaves
    for q, (a, n, root, ch) in enumerate([(18, 1, D3, [Fs3, A3]), (19, 2, B3 - 12, [Fs3, D4]), (21, 2, G3 - 12, [G3, B3, D4]), (23, 2, A3 - 12, [G3, A3, E4]), (25, 2, D3, [A3, D4, Fs4]), (27, 1, G3 - 12, [B3, D4])]):
        choir(T, [root] + ch, a, n - .12, .22 + .02 * min(q, 4), 'm' if q < 2 else 'u', 'u' if q < 2 else 'o', people=2, attack=.09, release=.25); T.put(dum(), a, .50 if 1 <= q <= 3 else .40, 0, .28)
        for k in range(n):
            if k: T.put(dum(.8), a + k + SW, .26, 0, .28)
            for h in (0, SW):
                at = a + k + h; off = h > 0
                if q == 0: T.put(crunch(), at, .30 if off else .20, .35, .2)
                if q == 1: T.put(snap(), at, .17 if off else .30, -.35 if off else .15, .5)
                if q == 2: T.put(clap() if not off else snap(), at, .32 if not off else .15, .1 if not off else -.4, .45)
                if q >= 3: T.put(leaf(), at, .34 if off else .24, .4 * (-1) ** (k + off), .3)
            if q == 2: T.put(tek(), a + k + .79, .15, -.3, .35)
            if q == 4: T.put(snap(), a + k + SW, .13, -.3, .5)
    tune([(A3, 18, .9), (D4, 19, .9), (E4, 20, .5), (Fs4, 20.57, .4), (G4, 21, .9), (Fs4, 22, .5), (D4, 22.57, .4), (E4, 23, 1.4), (Fs4, 24.57, .4), (Fs4, 25, .5), (E4, 25.57, .4), (D4, 26, .9), (B3, 27, .9)], .56, 'u')
    # 6  the storm: the big skin, struck with the lightning, and nothing sweet over it
    for b, l in ((29, 1.05), (30.57, .40), (31, .55)): T.put(dum(1.9, 1.3), b, l, 0, .55)
    for i, b in enumerate(np.arange(28, 29, .25)): T.put(tek(), b, .10 + .05 * i, .3 * (-1) ** i, .5)
    choir(T, [B3 - 12, Fs3, B3], 28, 3.7, .32, 'm', 'o', people=3, attack=.25); choir(T, [D4], 29, 2.6, .20, 'u', people=3, attack=.05)
    # 7  the letter: the two notes from the start come back, and this time they go on
    tune([(A3, 32.5, 1.4), (Fs3, 34, .9), (A3, 35, .9), (D4, 36, 1.8), (Fs4, 38, .9), (E4, 39, .95)], .62)
    for a, ch in ((33, [D3, A3]), (35, [B3 - 12, Fs3, D4]), (37, [G3 - 12, D3, B3]), (39, [A3 - 12, E3, B3])): choir(T, ch, a, 1.9 if a < 39 else .95, .20 + .012 * (a - 33), people=2, attack=.35, release=.5)
    for b in (36, 38): T.put(dum(.9), b, .26, 0, .35); T.put(snap(), b + 1, .17, .2, .5); T.put(crunch(), b + SW, .13, .4, .3)
    # 8  it is snowing outside: mouths open, everybody
    choir(T, [G3 - 12, D3, G3, B3, D4, Fs4, A4], 40, 3.8, .30, 'u', 'a', people=3, attack=.5, release=.7); tune([(A4, 40, 1.9), (Fs4, 42, .9), (E4, 43, .9)], .50, 'o')
    T.put(dum(1.4), 40, .55, 0, .5); T.put(dum(), 42, .34, 0, .4); T.put(clap(), 41, .24, 0, .6); T.put(clap(), 43, .26, 0, .6)
    # 9  the lamp goes off: one voice left, and we go in
    hum(D4, 44, .8, .52, release=.12); choir(T, [A3 - 12, E3, A3, E4], 45.4, 2.6, .28, 'm', 'a', people=3, attack=1.3, release=.10)
    for i, b in enumerate((47, 47.25, 47.5, 47.75)): T.put(tek(), b, .10 + .05 * i, -.2 + .13 * i, .4)
    # 10  the name: a hand and a voice for each friend, until the chord is whole; then they rock it to sleep
    T.put(dum(1.4), 48, .58, 0, .4); choir(T, [D3 - 12 + 12, A3], 48, 7.4, .26, 'm', 'u', people=3, attack=.2)
    for i, (n, v) in enumerate(((D4, 'o'), (A3, 'o'), (E4, 'o'), (Fs4, 'o'), (A4, 'a'))): b = 50 + i; T.put(dum(.9), b, .44, 0, .3); T.put(snap(), b, .26, .3 * (-1) ** i, .45); choir(T, [n], b, 7.4 - i - 1.0, .24, 'u', v, people=2, attack=.04, release=.8)
    T.put(clap(), 54, .30, 0, .5)
    for a in (55, 57): T.put(dum(.9), a, .34, 0, .3); T.put(snap(), a + 1, .24, .15, .5); T.put(crunch(), a + SW, .16, .4, .3); T.put(crunch(), a + 1 + SW, .16, .4, .3)
    choir(T, [D3, A3, D4, Fs4], 56.4, 2.6, .30, 'u', 'm', people=3, attack=.5, release=1.0); tune([(A3, 55, .9), (B3, 56, .5), (D4, 56.57, 2.4)], .52, release=1.1)
    # a small warm room around them
    n = int(1.5 * SR); t = np.arange(n) / SR; out = T.dry.copy()
    for c in (0, 1):
        ir = band(rng.standard_normal(n) * np.exp(-t / .30), 200, 4200) * np.minimum(1, t / .012); ir /= np.sqrt(np.sum(ir * ir)); m = T.n + n; out[:, c] += .62 * np.fft.irfft(np.fft.rfft(T.wet[:, c], m) * np.fft.rfft(ir, m), m)[:T.n]
    return out
if __name__ == '__main__':
    import sys, wave
    x = write(); print('peak %.2f' % np.abs(x).max()); x = np.tanh(x / np.abs(x).max() * 1.2) * .8; w = wave.open(sys.argv[1], 'wb'); w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes((x * 32767).astype('<i2').tobytes())
    for i in range(10): q = x[int(CUT[i] * B * SR):int(CUT[i + 1] * B * SR)].mean(1); print('scene', i + 1, 'average %.1f loudest %.1f' % (20 * np.log10(np.sqrt(np.mean(q * q))), 20 * np.log10(np.abs(q).max())))
