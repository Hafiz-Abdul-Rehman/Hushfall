# nature.py <out.npy>: the weather under the music, and nothing else. Wind and hearth are the app's own recordings (Resources/Sounds, both real); rain and thunder are made in code, as they are in the app, and kept low.
import sys, os, subprocess, numpy as np
from score import SR, B, CUT, band
rng = np.random.default_rng(24); N = int(60 * B * SR); t = np.arange(N) / SR / B; mix = np.zeros((N, 2)); here = os.path.dirname(os.path.abspath(__file__))
def real(name, start):
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-stream_loop', '3', '-i', f'{here}/../../Resources/Sounds/ambience-{name}.m4a', '-ss', str(start), '-t', str(N / SR + 1), '-ar', str(SR), '-ac', '2', '-f', 'f32le', '-'], capture_output=True, check=True).stdout
    x = np.frombuffer(raw, '<f4').reshape(-1, 2)[:N].astype(float); return x / np.sqrt(np.mean(x ** 2))
def curve(p): q = np.interp(t, [a for a, _ in p], [b for _, b in p]); return q[:, None]
def soften(x, hz): f = np.fft.rfftfreq(N, 1 / SR); return np.stack([np.fft.irfft(np.fft.rfft(x[:, c]) / (1 + (f / hz) ** 2) ** .75, N) for c in (0, 1)], 1)
mix += soften(real('wind', 2), 2600) * curve([(0, .5), (4, .55), (14, .45), (15, .25), (18, .25), (27, .35), (28.5, .8), (31, .6), (33, .25), (39, .25), (41.5, .8), (44, .55), (48, .5), (57, .4), (60, 0)]) * .060
mix += soften(real('fire', 1), 3800) * curve([(0, 0), (31, 0), (34, .8), (40, .8), (42, .25), (44, .7), (47, .6), (49, 0), (60, 0)]) * .030
rain = np.stack([band(rng.standard_normal(N), 300, 2600) for _ in 'lr'], 1); rain /= np.sqrt(np.mean(rain ** 2)); mix += rain * np.sin(np.pi / 2 * np.clip(curve([(27.4, 0), (29, 1), (31, 1), (33, 0)]), 0, 1)) ** 2 * .020
n = int(6.5 * SR); q = np.arange(n) / SR; walk = np.interp(q * 2.2, np.arange(20), rng.random(20)); boom = np.stack([band(np.cumsum(rng.standard_normal(n)), 34, 210) for _ in 'lr'], 1); boom /= np.sqrt(np.mean(boom ** 2)); boom *= (np.clip(q / .5, 0, 1) ** 1.5 * np.exp(-q / 1.7) * (.5 + .8 * walk))[:, None]
i = int(29.1 * B * SR); mix[i:i + n] += boom[:N - i] * .055
np.save(sys.argv[1], mix.astype('f4'))
