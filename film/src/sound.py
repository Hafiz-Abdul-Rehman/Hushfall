# sound.py <out.wav>: the natural sounds, made from noise the way wind, snow and rain are, under the voices and hands of score.py. Everything sits where it is seen.
import sys, numpy as np, score
SR = 48000; rng = np.random.default_rng(24)
at = np.array(score.CUT) * score.B; L = np.diff(at); total = at[-1]; N = int(total * SR); t = np.arange(N) / SR
def band(x, lo, hi, soft=0.35):      # smooth-edged filter, done in one go
    f = np.fft.rfftfreq(len(x), 1 / SR); g = np.ones_like(f); lf = np.log2(np.maximum(f, 1))
    if lo: g *= 1 / (1 + np.exp(-(lf - np.log2(lo)) / soft * 3))
    if hi: g *= 1 / (1 + np.exp((lf - np.log2(hi)) / soft * 3))
    return np.fft.irfft(np.fft.rfft(x) * g, len(x))
def white(n): return rng.standard_normal(n)
def unit(x): return x / (np.max(np.abs(x)) + 1e-9)
def rms(x): return x / (np.sqrt(np.mean(x * x)) + 1e-9)
def slow(n, hz):                     # a value that wanders between 0 and 1
    k = int(n / SR * hz) + 4; p = rng.random(k); x = np.arange(n) / SR * hz; i = x.astype(int); u = x - i; u = u * u * (3 - 2 * u); return p[i] * (1 - u) + p[i + 1] * u
def ramp(points): return np.interp(t, [p[0] for p in points], [p[1] for p in points])
mix = np.zeros((N, 2))
def bed(x, level, env, wide=0.5):    # two takes of the same thing, so it surrounds you
    for c in (0, 1): mix[:, c] += x[c] * level * env
def put(x, when, level, pan=0.0):
    i = int(when * SR); n = min(len(x), N - i)
    if n > 0: mix[i:i + n, 0] += x[:n] * level * np.sqrt((1 - pan) / 2) * 1.41; mix[i:i + n, 1] += x[:n] * level * np.sqrt((1 + pan) / 2) * 1.41

# the room, barely there
bed([rms(band(white(N), 60, 420, 0.8)) for _ in 'lr'], 0.0032, ramp([(0, 0), (0.6, 1), (total - 2.2, 1), (total, 0.0)]))
# wind: a low breath with a hollow part that comes and goes
def wind():
    g = 0.35 + 0.65 * slow(N, 0.35) * (0.6 + 0.4 * slow(N, 0.9)); a = rms(band(white(N), 110, 520, 0.6)) * g
    for f, h in ((390, 0.22), (610, 0.13)): a += rms(band(white(N), f * 0.86, f * 1.16, 0.12)) * slow(N, 0.45) ** 2 * h
    return a
E = ramp([(0, 0.0), (1.2, 0.42), (at[3], 0.5), (at[3] + 0.5, 0.2), (at[4], 0.24), (at[5], 0.30), (at[5] + 0.6, 0.9), (at[6] - 0.1, 0.7), (at[6] + 0.8, 0.26), (at[7], 0.26), (at[7] + 1.6, 0.95), (at[8], 0.62), (at[8] + 3, 0.34), (total - 0.4, 0.0), (total, 0)])
bed([wind(), wind()], 0.036, E)

def grains(n, rate, lo, hi, size=(0.002, 0.012), env=None):      # snow and dry leaves are thousands of tiny breaks
    x = np.zeros(n); count = rng.poisson(rate * n / SR)
    for _ in range(count):
        i = int(rng.random() * n); a = 1 if env is None else np.interp(i / n, np.linspace(0, 1, len(env)), env)
        m = int(rng.uniform(*size) * SR); k = np.exp(-np.arange(m) / (m * 0.22)) * white(m) * rng.random() ** 2.4 * a; e = min(n, i + m); x[i:e] += k[:e - i]
    x = band(x, lo, hi, 0.5); k = 3.2 * np.sqrt(np.mean(x * x)) + 1e-9; return np.tanh(x / k) * k      # no single grain jumps out
def thud(lo=70, hi=260, d=0.16): n = int(d * 3 * SR); q = np.arange(n) / SR; return unit(band(white(n) * np.exp(-q / (d * 0.33)) * np.minimum(1, q / 0.004), lo, hi, 0.5))
def pat(): n = int(0.4 * SR); return unit(thud(80, 300, 0.12)[:n] if len(thud(80, 300, 0.12)) >= n else np.pad(thud(80, 300, 0.12), (0, n))[:n]) * 0.7 + unit(grains(n, 900, 900, 5200, env=[1, 0.35, 0.1, 0])) * 0.5

T = lambda shot, take_time, start: at[shot - 1] + take_time - start
# Puff comes down on the letter
put(pat(), at[0] + 2 * score.B, 0.12, 0.0)
for k in range(3): put(unit(grains(int(0.12 * SR), 500, 900, 4800, env=[1, 0.4, 0])), T(2, (2.92, 3.65, 4.45)[k], 2.867), 0.075, -0.15 - k * 0.03)
# the snowball: snow giving way under it, louder as it goes faster and grows
a, b = T(3, 0.75, 0.637), T(3, 2.85, 0.637); n = int((b - a) * SR)
put(rms(grains(n, 1500, 500, 4200, (0.002, 0.016), [0, 0.35, 0.8, 1, 1, 0.8, 0.3, 0])) * (0.65 + 0.35 * np.sin(np.cumsum(np.linspace(3.2, 4.6, n)) / SR * 2 * np.pi) ** 2), a, 0.024, 0.05)
put(rms(band(white(n), 90, 380, 0.6)) * np.interp(np.linspace(0, 1, n), [0, 0.4, 0.8, 1], [0, 1, 1, 0]), a, 0.010, 0.05)
put(pat(), at[2] + 3 * score.B, 0.13, 0.12)
# the lamp
def click(f): n = int(0.05 * SR); q = np.arange(n) / SR; return unit(band(white(n) * np.exp(-q / 0.0035), f * 0.5, f * 2, 0.4)) + 0.5 * unit(band(white(n) * np.exp(-q / 0.012), 180, 600, 0.4))
for w, f, g in ((at[3], 2300, 0.11), (at[8], 1900, 0.10)): put(click(f), w + score.B - 0.02, g, -0.35); put(click(f * 0.75), w + score.B + 0.05, g / 2, -0.35)
# the globe is picked, then leaves
for k in range(3): put(unit(band(white(int(0.09 * SR)) * np.exp(-np.arange(int(0.09 * SR)) / SR / 0.014), 260, 1500, 0.4)), at[4] + (1 + 2 * k) * score.B, 0.034, 0.25)
n = int(3.6 * SR); put(rms(grains(n, 520, 1900, 9000, (0.001, 0.007), [0, 0.25, 0.5, 0.9, 1, 0.75, 0.5, 0.2, 0])), at[4] + 3.6, 0.013, -0.1)
# rain, and thunder that is a long way off
R = ramp([(at[5] - 0.25, 0), (at[5] + 0.25, 1), (at[6] - 0.15, 1), (at[6] + 0.9, 0)])
bed([rms(band(white(N), 500, 7800, 0.9)) * (0.85 + 0.15 * slow(N, 3)) for _ in 'lr'], 0.0125, R)
bed([rms(grains(N, 210, 900, 6500, (0.001, 0.006))) for _ in 'lr'], 0.0085, R)
def thunder(d, bright):
    n = int(d * SR); q = np.arange(n) / SR; x = np.cumsum(white(n)); x = band(x - np.mean(x), 28, 150, 0.6); e = np.minimum(1, q / 0.07) * np.exp(-q / (d * 0.28)) * (0.45 + 0.9 * slow(n, 3.1)); y = rms(x) * e
    return y + rms(band(white(n), 120, bright, 0.7)) * np.exp(-q / (d * 0.13)) * np.minimum(1, q / 0.03) * (0.3 + 0.7 * slow(n, 9)) * 0.5
put(thunder(4.2, 420), at[5] - 0.1, 0.016, 0.35); put(thunder(5.2, 900), at[5] + score.B + 0.05, 0.050, -0.25)
# keys: a finger, a cap, the bottom
def key(): n = int(0.11 * SR); q = np.arange(n) / SR; k = rng.uniform(0.85, 1.15); return (unit(band(white(n) * np.exp(-q / 0.0045), 900 * k, 3200 * k, 0.4)) * 0.55 + unit(band(white(n) * np.exp(-q / 0.016), 130 * k, 420 * k, 0.4))) * rng.uniform(0.75, 1.05)
for i, k in enumerate([1.2, 1.38, 1.62, 1.95, 2.1, 2.24, 2.46, 2.6, 2.76, 3.08, 3.24, 3.36, 3.55, 3.7, 3.86, 4.3]): put(key(), T(7, k, 1.1), 0.085 if i < 15 else 0.070, 0.1 * np.sin(i * 2.1))
# everybody who lands on the name brings a little snow down
for k in range(5): put(pat(), at[9] + (2 + k) * score.B, 0.10 if k == 1 else 0.075, 0.25 * np.sin(k * 2.2))
# a small room gives a little back
n = int(0.5 * SR); q = np.arange(n) / SR
for c in (0, 1): ir = band(white(n) * np.exp(-q / 0.085), 180, 4200, 0.6); ir = ir / np.sqrt(np.sum(ir * ir)); m = np.fft.irfft(np.fft.rfft(mix[:, c], N + n) * np.fft.rfft(ir, N + n), N + n)[:N]; mix[:, c] += 0.16 * m
fade = np.minimum(1, t / 0.25) * np.minimum(1, (total - t) / 0.6); mix *= fade[:, None]
print('peak %.3f  loudness about %.1f dB' % (np.abs(mix).max(), 20 * np.log10(np.sqrt(np.mean(mix ** 2)))))
# the voices and hands carry it; the weather steps back while they do
m = score.write()[:N]; m = np.pad(m, ((0, N - len(m)), (0, 0))); m *= np.minimum(1, (total - t) / 0.9)[:, None]
sfx = mix * 3.0; env = np.convolve(np.abs(m).max(1)[::480], np.hanning(41) / np.hanning(41).sum(), 'same'); duck = np.interp(np.arange(N) / 480, np.arange(len(env)), env); sfx /= (1 + 1.6 * duck)[:, None]
db = lambda q: 20 * np.log10(np.sqrt(np.mean(q ** 2)) + 1e-9)
for i in range(len(L)): a, b = int(at[i] * SR), int(at[i + 1] * SR); print('scene %2d  voices and hands %.1f  weather and objects %.1f' % (i + 1, db(m[a:b]), db(sfx[a:b])))
mix = m * 1.15 + sfx; mix = np.tanh(mix * 1.45) * 0.80
import wave
w = wave.open(sys.argv[1], 'wb'); w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes((np.clip(mix, -1, 1) * 32767).astype('<i2').tobytes()); w.close()
