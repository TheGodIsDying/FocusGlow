"""Fit the vector Normal Select arrow (vista_svg.ARROW_PATH) to the 1x Aero arrow in the FocusGlow repo.

Usage: python3 -B Scripts/focusglow-arrow-fit.py [project-directory]
Requires NumPy. Prints the fitted outline vertices, stroke width and fill gradient.
"""
import argparse
import importlib.util
import math
import sys
from pathlib import Path
from zipfile import ZipFile

import numpy as np

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('project', nargs='?', type=Path, default=Path(__file__).resolve().parents[1])
repo = parser.parse_args().project
sys.path.insert(0, str(repo / 'Scripts'))
spec = importlib.util.spec_from_file_location('prep', repo / 'Scripts/prepare-vista-pointers.py')
prep = importlib.util.module_from_spec(spec)
spec.loader.exec_module(prep)
with ZipFile(repo / 'Resources/VistaCursors.zip') as archive:
    _, raw = prep.cursor(archive.read('windows vista arrow.cur'))
target = np.frombuffer(raw, np.uint8).reshape(32, 32, 4).astype(float)[:22, :15] / 255  # premultiplied

NAVY = np.array([0x03, 0x06, 0x1a]) / 255
SS = 12
ys, xs = np.mgrid[0:22 * SS, 0:15 * SS]
PX = (xs + .5) / SS
PY = (ys + .5) / SS


def outline(p):
    """Centre-line polygon of the arrow outline, with every slope locked."""
    lx, ty, rx, sy, sx, h, cap, q, bx = p['lx'], p['ty'], p['rx'], p['sy'], p['sx'], p['h'], p['cap'], p['q'], p['bx']
    v0 = (lx, ty)
    v1 = (rx, ty + (rx - lx))                 # 45° right edge
    v2 = (rx, sy)                             # step down to the shelf
    v3 = (sx, sy)                             # level shelf
    v4 = (sx + h / 2, sy + h)                 # stalk, one across for two down
    v5 = (v4[0] - 2 * cap / math.sqrt(5), v4[1] + cap / math.sqrt(5))   # square end of the stalk
    # Stalk's left side runs up from v5 with the same slope until it meets the
    # 45° lower-left edge x + y = q.
    k = (v5[0] + v5[1] - q) / 1.5
    v6 = (v5[0] - k / 2, v5[1] - k)
    v7 = (bx, q - bx)                         # 45° lower-left edge
    v8 = (lx, v7[1])                          # short level foot
    return [v0, v1, v2, v3, v4, v5, v6, v7, v8]


def inside(poly):
    n = len(poly)
    c = np.zeros(PX.shape, bool)
    for i in range(n):
        (x1, y1), (x2, y2) = poly[i], poly[(i + 1) % n]
        crosses = ((y1 > PY) != (y2 > PY)) & (PX < (x2 - x1) * (PY - y1) / (y2 - y1 + 1e-12) + x1)
        c ^= crosses
    return c


def distance(poly):
    d = np.full(PX.shape, np.inf)
    n = len(poly)
    for i in range(n):
        (x1, y1), (x2, y2) = poly[i], poly[(i + 1) % n]
        vx, vy = x2 - x1, y2 - y1
        t = np.clip(((PX - x1) * vx + (PY - y1) * vy) / (vx * vx + vy * vy + 1e-12), 0, 1)
        d = np.minimum(d, np.hypot(PX - x1 - t * vx, PY - y1 - t * vy))
    return d


def fill_color(p):
    s = PX + PY
    t = np.clip((s - p['g0']) / (p['g1'] - p['g0']), 0, 1)
    v = 1 - (1 - p['gend']) * t
    return np.stack([v, v, v], -1)


def render(p):
    poly = outline(p)
    fill = inside(poly).astype(float)
    stroke = (distance(poly) <= p['w'] / 2).astype(float)
    color = fill_color(p)
    # Fill then an opaque navy stroke on top, premultiplied.
    rgb = color * (fill * (1 - stroke))[..., None] + NAVY * stroke[..., None]
    a = np.maximum(fill, stroke)
    out = np.concatenate([rgb, a[..., None]], -1)
    return out.reshape(22, SS, 15, SS, 4).mean(axis=(1, 3))


def loss(p):
    d = render(p) - target
    return float((d ** 2).sum())


# Fill gradient from interior pixels: opaque, neutral, and away from the outline.
tgt = target * 255
pure = []
for y in range(22):
    for x in range(15):
        r, g, b, a = tgt[y, x]
        if a > 254 and abs(r - g) < 1.5 and abs(g - b) < 1.5:
            near = tgt[max(0, y - 1):y + 2, max(0, x - 1):x + 2]
            if (near[..., 3] > 254).all() and (near[..., :3].mean(-1) > 200).all():
                pure.append((x + y + 1.0, r))
pure = np.array(pure)
ramp = pure[pure[:, 0] > 12]
slope, icept = np.polyfit(ramp[:, 0], ramp[:, 1], 1)
g0 = (255 - icept) / slope
print(f'fill: {len(pure)} pure pixels; white until s={g0:.2f}, slope {slope:.2f}/unit; value at s=26: {icept + slope * 26:.1f}')
params = dict(lx=0.45, ty=0.5, rx=11.5, sy=12.4, sx=7.25, h=4.9, cap=2.6, q=18.0, bx=1.5, w=0.85,
              g0=g0, g1=26.0, gend=(icept + slope * 26) / 255)
FIXED = {'g0', 'g1', 'gend'}
steps = dict(lx=.1, ty=.1, rx=.1, sy=.1, sx=.1, h=.2, cap=.2, q=.1, bx=.2, w=.05)
step_scale = 1.0
best = loss(params)
for it in range(60):
    improved = False
    for name in params:
        if name in FIXED:
            continue
        for sign in (1, -1):
            trial = dict(params)
            trial[name] += sign * steps[name]
            e = loss(trial)
            if e < best:
                best, params, improved = e, trial, True
    if not improved:
        steps = {k: v / 2 for k, v in steps.items()}
        step_scale /= 2
        if step_scale < 1 / 64:
            break
model = render(params)
on_white = lambda img: img[..., :3] + (1 - img[..., 3:4])
diff = np.abs(on_white(model) - on_white(target)).max(-1) * 255
print('fitted:', {k: round(v, 3) for k, v in params.items()})
print('outline vertices:', [(round(x, 3), round(y, 3)) for x, y in outline(params)])
print(f'on white: mean largest-channel error {diff.mean():.2f}, pixels > 24: {(diff > 24).sum()}, > 64: {(diff > 64).sum()}')

off = on_white(target) * 255
mod = on_white(model) * 255
print('\npixels differing by more than 24 (x, y): official -> fitted, official alpha')
for y in range(22):
    for x in range(15):
        if diff[y, x] > 24:
            print(f'  ({x:2d},{y:2d}) {tuple(int(v) for v in off[y, x])} -> {tuple(int(v) for v in mod[y, x])}  a={int(target[y, x, 3] * 255)}')
