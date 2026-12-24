# outside.py <out folder>: what is behind the glass. A white field, a dark line of pines, more of them lost in the haze; the lens takes the detail away.
import sys, numpy as np
from PIL import Image, ImageDraw, ImageFilter
W, H = 2400, 1600; out = sys.argv[1]
def noise(w, h, cells, seed):
    a = np.random.default_rng(seed).random((max(2, int(cells * h / w)) + 1, cells + 1)); return np.asarray(Image.fromarray((a * 255).astype('u1')).resize((w, h), Image.BICUBIC)) / 255.
def cloud(seed, base=3): return sum(noise(W, H, base * 2 ** k, seed + k) * 0.5 ** k for k in range(6)) / 1.97
def pines(seed, foot, tall, count, spread):
    r = np.random.default_rng(seed); m = Image.new('L', (W, H), 0); d = ImageDraw.Draw(m); snow = Image.new('L', (W, H), 0); e = ImageDraw.Draw(snow)
    for _ in range(count):
        x = r.uniform(-60, W + 60); stand = 0.55 + 0.45 * np.sin(x / 330. + seed) ** 2; h = tall * stand * r.uniform(0.55, 1.15); y = foot + r.uniform(-1, 1) * spread; half = h * r.uniform(0.11, 0.16); lean = r.uniform(-0.02, 0.02) * h
        d.line([(x, y), (x + lean, y - h)], fill=255, width=max(1, int(h * 0.018))); n = int(h / 5)
        for i in range(n):       # each branch hangs its own way
            k = i / n; yy = y - h * 0.10 - h * 0.9 * k
            for s in (-1, 1):
                L = half * (1 - k) ** 0.85 * r.uniform(0.55, 1.12); a = (x + lean * k, yy); b = (x + lean * k + s * L, yy + L * r.uniform(0.18, 0.42)); w = max(2, int(h * 0.016)); d.line([a, b], fill=255, width=w)
                if r.random() < 0.38: e.line([(a[0] + s * L * 0.3, yy + L * 0.06 - w * .5), (b[0], b[1] - w * .5)], fill=int(r.uniform(90, 230)), width=max(1, w // 2))
    f = lambda i: np.asarray(i.filter(ImageFilter.GaussianBlur(1.2))) / 255.
    return f(m)[..., None], f(snow)[..., None]
def scene(sky_top, sky_low, far, near, ground, frost, name, soft, lights):
    y = np.linspace(0, 1, H)[:, None, None]; c = np.array; im = c(sky_top) * (1 - y) + c(sky_low) * y; im = np.repeat(im, W, 1) * (0.94 + 0.12 * cloud(3)[..., None])
    layers = [(11, 850, 210, 420, 14, 0.18), (23, 900, 330, 300, 18, 0.42), (31, 980, 520, 130, 26, 0.74), (47, 1130, 830, 16, 60, 1.0)]
    for seed, foot, tall, count, spread, k in layers:
        haze = im.copy(); g = np.clip((np.arange(H)[:, None] - foot + 26 * noise(W, H, 5, seed + 90) * 2) / 26, 0, 1)[..., None]; land = c(ground) * (0.90 + 0.13 * cloud(seed + 60)[..., None]); land = land * (0.5 + 0.5 * k) + c(sky_low) * (0.5 - 0.5 * k); im = im * (1 - g) + land * g
        t, s = pines(seed, foot + 14, tall, count, spread); col = c(far) * (1 - k) + c(near) * k; im = im * (1 - t) + col * t; im = im * (1 - s * k * 0.85) + c(frost) * s * k * 0.85
    pic = Image.fromarray((np.clip(im, 0, 1) * 255).astype('u1')).filter(ImageFilter.GaussianBlur(soft))
    if lights:                   # someone else is home as well
        a = np.asarray(pic).astype(float) / 255; g = Image.new('RGB', (W, H)); d = ImageDraw.Draw(g)
        for x, yy, r, v in lights: d.ellipse([x - r, yy - r, x + r, yy + r], fill=(int(255 * v), int(176 * v), int(92 * v)))
        b = np.asarray(g.filter(ImageFilter.GaussianBlur(3))) / 255. + 0.55 * np.asarray(g.filter(ImageFilter.GaussianBlur(26))) / 255.; pic = Image.fromarray((np.clip(a + b, 0, 1) * 255).astype('u1'))
    pic.save(f'{out}/{name}.png')
scene((.80, .84, .87), (.92, .93, .93), (.72, .77, .80), (.36, .43, .46), (.93, .945, .955), (.90, .93, .95), 'outside', 15, None)
scene((.16, .20, .29), (.30, .35, .45), (.23, .28, .37), (.035, .05, .075), (.38, .44, .55), (.34, .40, .51), 'outside-night', 13, [(1392, 940, 10, 1), (1530, 922, 6, .6), (1052, 902, 7, .55)])
