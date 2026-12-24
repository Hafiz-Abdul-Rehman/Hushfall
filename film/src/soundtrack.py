# soundtrack.py <a|b|c> <nature.npy> <out.wav>: three soundtracks for one film. Only voices, hands and water; no instruments. 84 beats a minute, cuts on beats.
# a  Breath    many people breathing one slow chord into the next. No beat at all
# b  Lullaby   one person humming somebody to sleep, rocking in threes, a heartbeat under it
# c  Drops     water drops that happen to be in tune, a slow soft pat, warm voices behind
import sys, wave, numpy as np
from functools import lru_cache
from score import SR, B, CUT, band, hz
rng = np.random.default_rng(11); N = int(60 * B * SR); M = 2 ** 18
MOUTH = {'m': [(260, 90, 1), (900, 200, .020), (2200, 300, .003)], 'u': [(330, 110, 1), (720, 150, .13), (2300, 300, .005)], 'a': [(520, 150, 1), (980, 190, .30), (2500, 350, .016)]}
@lru_cache(None)
def crowd(note, v, cents):
    """A roomful of people on one note: every overtone smeared as widely as they disagree about it. Loops without a seam."""
    f = np.fft.rfftfreq(M, 1 / SR); a = np.zeros(len(f)); f0 = hz(note)
    for k in range(1, int(min(30, 4200 / f0)) + 1):
        c = f0 * k; w = c * (2 ** (cents / 1200) - 1) + .25; g = sum(h / (1 + ((c - m) / b) ** 2) for m, b, h in MOUTH[v]); a += g * k ** -1.25 / np.sqrt(w) * np.exp(-.5 * ((f - c) / w) ** 2)
    # most of the room agrees and holds steady, the rest drift around them: without the first it warbles, without the second it is an organ
    held = np.zeros(len(f), complex); bins = [int(round(f0 * k * M / SR)) for k in range(1, int(min(30, 4200 / f0)) + 1)]; power = np.sqrt(np.sum(a ** 2)); tone = np.array([sum(h / (1 + ((f0 * k - m) / b) ** 2) for m, b, h in MOUTH[v]) * k ** -1.25 for k in range(1, len(bins) + 1)]); tone *= power / np.sqrt(np.sum(tone ** 2)); ph = rng.random(len(bins)) * 6.28
    out = []
    for side in (-1, 1):
        held[:] = 0; held[bins] = tone * np.exp(1j * (ph + side * .35 * np.sin(np.arange(len(bins)) * 1.7))); out.append(np.fft.irfft(held + .42 * a * np.exp(2j * np.pi * rng.random(len(f))), M))
    r = np.sqrt(np.mean(out[0] ** 2)); return np.stack(out, 1) / r
dry = np.zeros((N, 2)); wet = np.zeros((N, 2))
def add(x, beat, level, room):
    i = int(beat * B * SR); j = max(0, -i); i = max(0, i); n = min(len(x) - j, N - i)
    if n > 0: dry[i:i + n] += x[j:j + n] * level * (1 - .5 * room); wet[i:i + n] += x[j:j + n] * level * room
def hum(note, beat, beats, level, v='u', cents=22, attack=.9, release=1.2, room=.6, vib=0., scoop=0., early=.45):
    """The swell starts before the beat and is there when the beat is."""
    start = beat * B - attack * early; n = int((beats * B + attack * early + release) * SR); t = np.arange(n) / SR
    c = vib * np.sin(2 * np.pi * 4.7 * t + rng.random() * 6) * np.clip((t - .5) / .9, 0, 1) - scoop * np.exp(-t / .09); p = (np.cumsum(2 ** (c / 1200)) + rng.integers(M)) % M; i = p.astype(int); u = (p - i)[:, None]; T = crowd(note, v, cents); x = T[i] * (1 - u) + T[(i + 1) % M] * u
    e = np.sin(np.pi / 2 * np.clip(t / attack, 0, 1)) ** 2 * np.sin(np.pi / 2 * np.clip((t[-1] - t) / release, 0, 1)) ** 2; add(x * e[:, None] * .1, start / B, level * (hz(note) / 260) ** -.25, room)
def chords(rows, level, **k):
    for i, (a, b, notes) in enumerate(rows):
        for q, n in enumerate(notes): hum(n, a, b - a, level * (1 if q else .85) / len(notes) ** .5, **k)
def place(x, pan): return np.stack([x * np.cos((pan + 1) * np.pi / 4), x * np.sin((pan + 1) * np.pi / 4)], 1) * 1.41
def heart(k=1.):
    n = int(.7 * SR); t = np.arange(n) / SR; ph = 2 * np.pi * np.cumsum(54 + 16 * np.exp(-t / .05)) / SR * k; x = (np.sin(ph) + .42 * np.sin(2 * ph) + .16 * np.sin(3 * ph)) * np.exp(-t / .16) * np.sin(np.pi / 2 * np.clip(t / .016, 0, 1)) ** 2; return x * .30
def brush():                   # a sleeve over snow
    n = int(.34 * SR); t = np.arange(n) / SR; return band(rng.standard_normal(n), 700, 2600) * np.sin(np.pi * np.clip(t / .30, 0, 1)) ** 2 * np.exp(-t / .12) * .22
def drop(note, beat, level, pan=0., echo=.36):
    f0 = hz(note); n = int(1.3 * SR); t = np.arange(n) / SR; tau = .30 * (620 / f0) ** .5; f = f0 * (1 - .20 * np.exp(-t / .007)); ph = 2 * np.pi * np.cumsum(f) / SR
    x = np.sin(ph) * np.exp(-t / tau) + .07 * np.sin(2 * ph) * np.exp(-t / (tau * .35)); x *= np.sin(np.pi / 2 * np.clip(t / .005, 0, 1)) ** 2 * .22 * (hz(74) / f0) ** .35
    for k in range(4): add(place(x, pan * (-1) ** k * (1 if k == 0 else .9)), beat + .75 * k, 1.9 * level * echo ** k, .45 + .12 * k)
G2, A2, B2, C3, D3, E3, Fs3, G3, A3, B3, C4, Cs4, D4, E4, Fs4, G4, A4, B4, Cs5, D5, E5, Fs5, G5, A5, B5, D6 = 43, 45, 47, 48, 50, 52, 54, 55, 57, 59, 60, 61, 62, 64, 66, 67, 69, 71, 73, 74, 76, 78, 79, 81, 83, 86
# the harmony follows the day: alone, warm, tender, seasons turning, the shadow of the storm, home
DAY = [(0, 4, [D3, A3]), (4, 8, [D3, A3, E4, Fs4]), (8, 11, [G2, D3, B3, Fs4]), (11, 14, [D3, A3, D4, Fs4]), (14, 18, [B2, Fs3, A3, D4]), (18, 19, [G2, D3, B3]), (19, 21, [D3, A3, Fs4]), (21, 23, [G2, D3, B3, A4]), (23, 25, [B2, Fs3, D4, A4]), (25, 28, [G2, D3, A3, B3]), (28, 32, [E3 - 12, B2, G3, Fs4]), (32, 36, [G2, D3, B3, Fs4]), (36, 40, [D3, A3, E4, Fs4]), (40, 44, [G2, D3, A3, B3, Fs4]), (44, 48, [A2, E3, A3, D4]), (48, 58, [D3 - 12, D3, A3])]
FRIENDS = [D4, E4, Fs4, A4, D5]
def breath():
    chords(DAY, 1.0, v='u', cents=26, attack=1.7, release=2.1, room=.85, early=.6)
    for a, n, l in ((4, Fs4, 2), (6, E4, 1.8), (11, A4, 2.4), (15, Fs4, 2.6), (19, A4, 1.8), (21, B4, 1.8), (23, A4, 1.8), (25, Fs4, 2.6), (34, A3, 1.8), (36, Fs4, 1.8), (38, E4, 1.6), (40, A4, 1.9), (42, B4, 1.8)): hum(n, a, l, .34, 'a', 16, 1.0, 1.7, .95, vib=5)
    for a, n, l in ((40, D5, 3.4), (56, Fs4, 2.0)): hum(n, a, l, .16, 'a', 24, 1.6, 2.0, 1.)
    for i, n in enumerate(FRIENDS): hum(n, 50 + i, 8.0 - i, .36, 'a' if i > 1 else 'u', 20, .34, 2.0, .85, early=.3)
def lullaby():
    third = 1 / 3
    rows = [(0, 4, [G2, D3]), (4, 8, [G2, D3, B3]), (8, 11, [C3, G3, E4]), (11, 14, [G2, D3, B3]), (14, 18, [E3 - 12, B2, G3]), (18, 19, [C3, G3]), (19, 21, [G2, D3, B3]), (21, 23, [E3 - 12, B2, G3]), (23, 25, [C3, G3, E4]), (25, 28, [G2, D3, B3]), (28, 32, [E3 - 12, B2, G3]), (32, 36, [G2, D3, B3]), (36, 38, [C3, G3, E4]), (38, 40, [G2, D3, B3]), (40, 42, [E3 - 12, B2, G3]), (42, 44, [D3, A3, Fs3]), (44, 48, [G2, D3, B3]), (48, 52, [G2, D3]), (52, 54, [C3, G3]), (54, 57, [G2, D3, B3]), (57, 58, [D3, A3]), (58, 59, [G2, D3, B3])]
    chords(rows, .62, v='m', cents=20, attack=1.0, release=1.4, room=.6)
    tune = [(.5, 1.4, D4), (2, 1.8, B3), (4, 1, D4), (5, 2 * third, E4), (5 + 2 * third, third, D4), (6, 1.9, B3), (8, 1, B3), (9, 2 * third, C4), (9 + 2 * third, third, D4), (10, 1, E4), (11, 2.6, D4), (15, 2.6, G4), (18, 2 * third, D4), (18 + 2 * third, third, E4), (19, 5 * third, G4), (20 + 2 * third, third, Fs4), (21, 5 * third, E4), (22 + 2 * third, third, D4), (23, 1, C4), (24, 2 * third, D4), (24 + 2 * third, third, E4), (25, 2.7, D4), (29, 2.6, E3), (32.5, 1.4, D4), (34, 1, B3), (35, 2 * third, C4), (35 + 2 * third, third, D4), (36, 1, E4), (37, 2 * third, D4), (37 + 2 * third, third, B3), (38, 1.8, G3), (40, 5 * third, G4), (41 + 2 * third, third, Fs4), (42, 2 * third, E4), (42 + 2 * third, 4 * third, D4), (44, 3, B3), (50, 1, G3), (51, 1, B3), (52, 1, C4), (53, 1, E4), (54, 1.9, D4), (56, 2 * third, C4), (56 + 2 * third, third, B3), (57, 1, A3), (58, 1.2, G3)]
    for a, l, n in tune: hum(n, a, l, .80, 'm', 7, .15 if l < .9 else .24, .30 if l < 1.2 else .7, .42, vib=11, scoop=22, early=.45); hum(n, a, l, .22, 'u', 24, .35, .8, .9)
    for a in list(range(4, 13, 2)) + [18, 19, 21, 23, 25, 27] + list(range(33, 40, 2)) + [40, 42] + list(range(50, 55)) + [56, 58]: add(place(heart(), 0), a, .55, .25)
    for a in (28, 29, 31): add(place(heart(.8), 0), a, .85 if a == 29 else .5, .5)
def drops():
    chords(DAY, .72, v='u', cents=30, attack=1.4, release=1.8, room=.8)
    top = lambda notes: sorted({n + 12 * k for n in notes for k in range(0, 4) if D4 + 5 <= n + 12 * k <= B5 - 2})
    r = np.random.default_rng(5)
    for a, b, notes in DAY:
        if a >= 48 or a == 0: continue
        T = top(notes); quiet = a in (14, 32, 36, 44); fig = [0, 2, 1, 3, 2, 4, 3, 1]
        for k in range(int((b - a) * 2)):
            if quiet and k % 4: continue
            if not quiet and k % 8 in (5, 7): continue
            drop(T[fig[k % 8] % len(T)], a + k / 2 + r.uniform(-.008, .012), (.62 if k % 2 == 0 else .42) * (1 if k else 1.2), .55 * np.sin(k * 1.9 + a))
    for a, n in ((.5, A4), (2, D5), (3, Fs5)): drop(n, a, .75, .3 * np.sin(a))
    pent = [B4, D5, E5, Fs5, A5, B5]                                   # the storm rains in tune, never in time
    for k in range(34): u = r.random(); drop(pent[r.integers(6)], 28.1 + 3.7 * u, r.uniform(.10, .30) * (1.1 - .6 * u), r.uniform(-.9, .9), .2)
    for i, n in enumerate((D5, E5, Fs5, A5, D6)): drop(n, 50 + i, 1.0, .5 * np.sin(i * 2.2)); hum(FRIENDS[i], 50 + i, 7.5 - i, .24, 'u', 26, .5, 2., .9, early=.3)
    for a, n in ((55, A5), (56, Fs5), (56.5, E5), (57, D5), (58, A4)): drop(n, a, .60, .4 * np.sin(a * 2))
    for a in [4, 6, 8, 10, 11, 13, 18, 19, 21, 23, 25, 27, 40, 42, 50, 52, 54, 56]: add(place(heart(), 0), a, .55, .2)
    for a in [5, 7, 9, 12, 20, 22, 24, 26, 41, 43, 51, 53, 55, 57]: add(place(brush(), .15), a, .42, .5)
    add(place(heart(.8), 0), 29, .9, .5)
{'a': breath, 'b': lullaby, 'c': drops}[sys.argv[1]]()
# a big, dark, gentle room; the highest sounds go first
n = int(3.6 * SR); t = np.arange(n) / SR; out = dry
for c in (0, 1):
    ir = sum(band(rng.standard_normal(n), lo, hi) * np.exp(-t / d) * g for lo, hi, d, g in ((160, 600, .95, 1), (600, 1800, .75, .8), (1800, 4200, .35, .35))) * np.clip((t - .02) / .06, 0, 1); ir /= np.sqrt(np.sum(ir ** 2)); m = N + n
    out[:, c] += .75 * np.fft.irfft(np.fft.rfft(wet[:, c], m) * np.fft.rfft(ir, m), m)[:N]
t = np.arange(N) / SR; f = np.fft.rfftfreq(N, 1 / SR)
for c in (0, 1): out[:, c] = np.fft.irfft(np.fft.rfft(out[:, c]) / (1 + (f / 4200) ** 2) ** .5 * np.clip((f - 28) / 14, 0, 1), N)
nat = np.load(sys.argv[2])[:N]; nat = np.pad(nat, ((0, N - len(nat)), (0, 0))); rms = lambda x: np.sqrt(np.mean(x ** 2)); out *= .1 / rms(out); mix = out + nat * .030 / rms(nat)
mix *= (np.clip(t / .15, 0, 1) * np.sin(np.pi / 2 * np.clip((t[-1] - t) / 1.6, 0, 1)) ** 2)[:, None]; mix *= .5 / np.abs(mix).max()
w = wave.open(sys.argv[3], 'wb'); w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes((mix * 32767).astype('<i2').tobytes()); w.close(); print(sys.argv[1], 'written')
