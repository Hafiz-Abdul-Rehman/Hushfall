# title.py <out folder>: the name for the last scene. Letters stood up in the snow, each with its own snow on top, and the bank they stand in. Three pixels to a point.
import sys, json, os, numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
from scipy.ndimage import gaussian_filter as soft, gaussian_filter1d as soft1, minimum_filter1d as lowest
out = sys.argv[1]; face = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../Resources/Fonts/SourGummy.ttf'); K = 3; W, H = 1200 * K, 750 * K
def hexa(v): return np.array([(v >> 16) & 255, (v >> 8) & 255, v & 255]) / 255.
def font(pt, w): f = ImageFont.truetype(face, int(pt * K)); f.set_variation_by_axes([100, w]); return f
def save(rgb, a, name): Image.fromarray((np.dstack([np.clip(rgb, 0, 1), np.clip(a, 0, 1)]) * 255 + 0.5).astype('u1'), 'RGBA').save(f'{out}/{name}.png')
def wander(n, step, seed): r = np.random.default_rng(seed).random(int(n / step) + 4); return soft1(np.interp(np.arange(n) / step, np.arange(len(r)), r), step * 0.35)
def make(tag, em, base, cx, rest, tag_pt, url_pt, tag_y, url_y, left, right, near):
    f = font(em, 700); word = 'Hushfall'; track = em * 0.012 * K; xs = []; x = 0
    for i, ch in enumerate(word): xs.append(x); x = f.getlength(word[:i + 1]) + track * (i + 1)
    x0 = cx * K - (x - track) / 2; by = H - base * K; info = {'letters': [], 'spots': []}; glow = np.zeros((H, W), 'f4'); T = em * 0.075 * K
    for i, ch in enumerate(word):
        m = Image.new('L', (W, H)); ImageDraw.Draw(m).text((x0 + xs[i], by), 'll' if i == 6 else ch, font=f, fill=255, anchor='ls'); a = np.asarray(m, 'f4') / 255; glow = np.maximum(glow, a)
        ys, xx = np.where(a > 0.5); L, R, U, D = xx.min(), xx.max(), ys.min(), ys.max(); p = int(T * 2.2); l, r, u, d = L - p, R + p, U - p, D + 6; a = a[u:d, l:r]; h, w = a.shape
        ink = a > 0.5; has = ink.any(0); top = np.where(has, ink.argmax(0), h)
        if i == 6: q = np.where(has)[0]; gap = ~has & (np.arange(w) > q[0]) & (np.arange(w) < q[-1]); top = np.where(gap, U - u + int(em * 0.03 * K), top); has = has | gap      # snow has closed the space between the two l's
        slope = np.abs(np.gradient(soft1(np.where(has, top, 0).astype('f4'), 1.0))); keep = has & (slope < 1.5)
        th = T * keep * (0.72 + 0.6 * wander(w, 16, 40 + i)) * np.clip(1.25 - slope, 0.15, 1); th = soft1(th, em * 0.018 * K); drip = th * (0.30 + 0.55 * wander(w, 11, 90 + i)); yy = np.arange(h)[:, None]
        # it lies across a round shoulder instead of following it, and hangs over the side a little
        crown = lowest(np.where(has, top, h), int(em * 0.17 * K)); lie = has & (top - crown < T * 1.5); crown = np.where(lie, crown, top); crown = soft1(crown.astype('f4'), em * 0.012 * K)
        cap = ((yy > np.minimum(crown + (top - crown) * 0.45, top) - th) & (yy < np.maximum(crown + drip * 1.5, top + drip * 0.5)) & has & (keep | lie)).astype('f4'); cap = soft(cap, em * 0.020 * K); cap = np.clip((cap - 0.30) / 0.12, 0, 1)
        q = np.clip((yy - U + u) / (D - U), 0, 1)[..., None]; body = hexa(0xfff3dc) * (1 - q) + hexa(0xeccfa0) * q; edge = soft(a, 2.2 * K); body = body * (0.90 + 0.10 * np.clip((edge - 0.5) * 2, 0, 1))[..., None]
        under = np.roll(soft(cap, 1.6 * K), int(2.2 * K), 0) * (1 - cap); body = body * (1 - 0.34 * under[..., None]) + hexa(0x5a6a94) * 0.20 * under[..., None]        # the snow's own shadow
        rise = np.clip((yy - (top - th)) / (th + drip + 1e-3), 0, 1); snow = hexa(0xfbfdff) * (1 - rise[..., None]) + hexa(0xa9bfe4) * rise[..., None]; al = np.maximum(a, cap)
        save(body * (1 - cap[..., None]) + snow * cap[..., None], al, f'{tag}-{i}'); info['letters'].append([l / K, (H - d) / K, w / K, h / K])
        if i == 7: info['letters'][-1] = [0, -400, 1, 1]
        info['spots'].append([(L + R) / 2 / K, (H - U) / K + em * 0.035, (R - L) / K])
    g = soft(glow, 16 * K) * 0.55 + soft(glow, 5 * K) * 0.30; save(np.ones((H, W, 1)) * hexa(0xffc98a), g * 0.62, f'{tag}-glow')
    # the bank
    X = np.arange(W) / K; Y = (H - np.arange(H))[:, None] / K; grain = soft(np.random.default_rng(3).standard_normal((H, W)), 1.0)[..., None]; im = np.zeros((H, W, 3)); a = np.zeros((H, W)); mid = np.exp(-((X - cx) / (em * 2.3)) ** 2)
    foot = soft1((glow[int(by - em * 0.05 * K)] > 0.5).astype('f4'), 5 * K); w = (right - left)
    for j, (drop, tilt, amp, bright) in enumerate([(0, 0.0, 9, 1.0), (near[0], 0.075, 15, 0.84), (near[1], -0.095, 17, 0.70)]):      # one drift in front of the other
        line = base * (1 - drop) + em * 0.045 + (X - cx) * tilt * (0.5 if w < 500 else 0.36) + amp * np.sin((X - cx) / w * 5.2 + j * 2.3 + 0.6) * (j > 0) + (wander(W, 190, 7 + j) - 0.5) * amp + (wander(W, 24, 18 + j) - 0.5) * 1.8
        if j == 0: line = line - (1 - mid) * rest + foot * em * 0.03
        smooth = soft1(line, 22 * K); dep = line - Y; deep = np.clip(smooth - Y, 0, None); m = np.clip(dep * K * 0.5 + 0.5, 0, 1)[..., None]; v = (1 - np.exp(-deep / (base * 0.30)))[..., None]
        c = (hexa(0x9db6dd) * (1 - v) + hexa(0x32508a) * v) * bright * np.array([1 - 0.10 * j, 1 - 0.04 * j, 1]) + 0.13 * np.exp(-np.clip(dep, 0, None) / 1.6)[..., None]
        if j == 0: warm = np.exp(-((X - cx) / (em * 1.9)) ** 2) * np.exp(-deep / (em * 0.24)); c = c + hexa(0xffa858) * 0.34 * warm[..., None]
        c = c * (1 + 0.05 * grain); im = im * (1 - m) + c * m; a = np.maximum(a, m[..., 0])
        if j == 0: ground = line
    info['ground'] = [float(ground[int(x * K)]) for x in range(1200)]
    save(im, a, f'{tag}-bank')
    for name, rows in (('line', [('A little weather for your Mac.', tag_pt, 560, tag_y, 1)]), ('url', [('hushfall.web.app', url_pt, 460, url_y, .72)])):
        t = Image.new('L', (W, H)); [ImageDraw.Draw(t).text((600 * K, H - y * K), s, font=font(pt, w), fill=int(255 * k), anchor='ms') for s, pt, w, y, k in rows]; save(np.ones((H, W, 1)) * hexa(0xfff4e0), np.asarray(t, 'f4') / 255, f'{tag}-{name}')
    json.dump(info, open(f'{out}/{tag}.json', 'w'))
make('title', 176, 196, 600, 26, 30, 17, 104, 70, 0, 1200, (.25, .80))
make('titletall', 79, 300, 624, 10, 24, 14.5, 218, 187, 389, 811, (.50, .76))
