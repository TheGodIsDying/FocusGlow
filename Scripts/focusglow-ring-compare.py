"""Compare the FocusGlow busy ring shading with the reference image (frame 0).

Requires NumPy and Pillow. Pass the original 674 × 584 reference crop.
"""
import argparse
import math
from pathlib import Path

import numpy as np
from PIL import Image

import vista_ring

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('reference', type=Path, help='reference image with the ring centred at (337, 287)')
parser.add_argument('--head', type=float, default=150)
parser.add_argument('--output', type=Path, help='save a side-by-side comparison')
args = parser.parse_args()
HEAD = args.head
STEP = 2  # render at half resolution for speed

ref = Image.open(args.reference).convert('RGB')
reference_pixels = np.asarray(ref, dtype=float)
W, H = ref.size
cx, cy, ri, ro = 337.0, 287.0, 154.0, 256.0
tube, half = (ro + ri) / 2, (ro - ri) / 2
w, h = W // STEP, H // STEP
model = np.full((h, w, 3), 255.0)
mask = np.zeros((h, w), bool)
for py in range(h):
    y = (py + .5) * STEP - cy
    for px in range(w):
        x = (px + .5) * STEP - cx
        d = math.hypot(x, y)
        cov = min(1.0, max(0.0, (d - ri) / STEP + .5), max(0.0, (ro - d) / STEP + .5))
        if cov <= 0:
            continue
        u = max(-1.0, min(1.0, (d - tube) / half))
        theta = math.degrees(math.atan2(y, x)) % 360
        c = np.array(vista_ring.shade(theta, u, y / ro, HEAD)) * 255
        model[py, px] = c * cov + 255 * (1 - cov)
        mask[py, px] = cov >= 1 and abs(u) < .92
refs = np.asarray(ref.resize((w, h), Image.LANCZOS)).astype(float)
err = np.abs(model - refs)
rmse = math.sqrt(((model - refs)[mask] ** 2).mean())
print(f'RMSE over ring interior: {rmse:.1f} (0-255)')

# Same colour table as the reference analysis.
us = [-0.8, -0.5, -0.2, 0.0, 0.2, 0.5, 0.8]
print('theta ' + ' '.join(f'{u:>15}' for u in us) + '   (model/ref)')
for theta in range(0, 360, 15):
    cells = []
    for u in us:
        r = tube + u * half
        x = cx + r * math.cos(math.radians(theta)); y = cy + r * math.sin(math.radians(theta))
        m = np.array(vista_ring.shade(theta, u, (y - cy) / ro, HEAD)) * 255
        rr = reference_pixels[int(round(y)) - 2:int(round(y)) + 3, int(round(x)) - 2:int(round(x)) + 3].reshape(-1, 3).mean(0)
        cells.append('%02x%02x%02x/%02x%02x%02x' % (*[int(v) for v in m], *[int(v) for v in rr]))
    print(f'{theta:5d} ' + ' '.join(cells))

if args.output:
    sheet = np.concatenate([refs, model, np.clip(255 - err * 3, 0, 255)], axis=1)
    Image.fromarray(sheet.astype(np.uint8)).save(args.output)
