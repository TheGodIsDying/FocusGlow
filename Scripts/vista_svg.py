"""Draw high-DPI cursor strips with the image reference's glass shading.

The arrow is vector art. The glass rings are shaded per pixel by ``vista_ring``
and embedded in the same SVG, so the arrow of the working cursor is drawn on top.
"""

import base64
import math
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory

import vista_ring


# The supplied CUR is the 1x Normal Select reference. The fitted outline keeps
# the slopes of the original:
# 45° edges, a level shelf, a stalk one across for two down with a square end,
# and a short level foot at the lower left. Rasterized at 1x it reproduces the
# CUR to within antialiasing.
ARROW_PATH = ('M .55 .575 L 11.45 11.475 V 12.438 H 7.2 L 9.788 17.613 '
              'L 7.507 18.753 L 4.762 13.263 L 1.5 16.525 H .55 Z')
ARROW_OUTLINE = '#03061a'
ARROW_STROKE = .825
# White down to x + y = 12.6, then darkening along the 45° diagonal.
ARROW_GRADIENT = '''<linearGradient id="arrow-fill" gradientUnits="userSpaceOnUse" x1="6.286" y1="6.286" x2="13" y2="13">
  <stop stop-color="#fff"/><stop offset="1" stop-color="#d6d6d6"/>
</linearGradient>'''

# Centre, inner edge and outer edge of each glass ring, fitted to the alpha of
# the supplied bitmaps.
RINGS = {
    'working': ((15.02, 8.02), 4.88, 7.75),
    'wait': ((16.0, 16.0), 5.86, 9.76),
}
# The bitmap phase is the centroid of the light. Its whitest point, the glint,
# trails it by about 2° on average over the loop.
GLINT_LEAD = -1.9


def stops(values):
    return ''.join(f'<stop offset="{offset}" stop-color="{color}" stop-opacity="{alpha:.3f}"/>'
                   for offset, color, alpha in values)


def radial_gradient(identifier, center, radius, colors):
    return (f'<radialGradient id="{identifier}" gradientUnits="userSpaceOnUse" '
            f'cx="{center[0]:.3f}" cy="{center[1]:.3f}" r="{radius:.3f}">'
            f'{stops(colors)}</radialGradient>')


def sample_light(asset, frame, x, y):
    width, height = asset['width'], asset['height']
    x, y = x - .5, y - .5
    left, top = math.floor(x), math.floor(y)
    fx, fy = x - left, y - top
    level = 0.0
    for column, weight_x in ((left, 1 - fx), (left + 1, fx)):
        for row, weight_y in ((top, 1 - fy), (top + 1, fy)):
            if 0 <= column < width and 0 <= row < height:
                offset = ((frame * height + row) * width + column) * 4
                r, g, b = asset['pixels'][offset:offset + 3]
                level += (r * .60 + g * .28 + b * .12) * weight_x * weight_y
    return level


def highlight_angles(busy):
    """Recover the moving highlight phase from the existing bitmap animation."""
    (cx, cy), inner, outer = RINGS['wait']
    tube, half = (inner + outer) / 2, (outer - inner) / 2
    radii = [tube + half * across for across in (-.2, .15, .5)]
    rays = [(math.cos(i * math.tau / 72), math.sin(i * math.tau / 72)) for i in range(72)]
    levels = [
        [sum(sample_light(busy, frame, cx + x * radius, cy + y * radius) for radius in radii)
         for x, y in rays]
        for frame in range(busy['frameCount'])
    ]
    mean = [sum(samples) / len(levels) for samples in zip(*levels)]
    phases = []
    for row in levels:
        weights = [max(0, value - baseline) ** 2 for value, baseline in zip(row, mean)]
        x = sum(weight * ray[0] for weight, ray in zip(weights, rays))
        y = sum(weight * ray[1] for weight, ray in zip(weights, rays))
        phases.append(math.degrees(math.atan2(y, x)))
    return phases


def arrow_pixels(assets, role, margin=1):
    """1x pixels of a cursor covered by its arrow, grown by ``margin``."""
    arrow, asset = assets['arrow'], assets[role]
    dx = asset['hotspotX'] - arrow['hotspotX']
    dy = asset['hotspotY'] - arrow['hotspotY']
    width, height = asset['width'], asset['height']
    covered = set()
    for y in range(arrow['height']):
        for x in range(arrow['width']):
            if not arrow['pixels'][(y * arrow['width'] + x) * 4 + 3]:
                continue
            for oy in range(-margin, margin + 1):
                for ox in range(-margin, margin + 1):
                    tx, ty = x + dx + ox, y + dy + oy
                    if 0 <= tx < width and 0 <= ty < height:
                        covered.add(ty * width + tx)
    return covered


def ring_images(role, assets, scale, heads):
    """Embedded ring frames for one backing scale, coloured like the 1x art."""
    asset = assets[role]
    side = asset['height']
    center, inner, outer = RINGS[role]
    size = side * side * 4
    art = [asset['pixels'][i * size:(i + 1) * size] for i in range(asset['frameCount'])]
    ignore = arrow_pixels(assets, role) if role == 'working' else ()
    frames = vista_ring.render_frames(side, scale, center, outer, inner, heads, art, ignore)
    return [f'<image x="0" y="0" width="{side}" height="{side}" preserveAspectRatio="none" '
            f'href="data:image/png;base64,{base64.b64encode(frame).decode("ascii")}"/>'
            for frame in frames]


def arrow_reflection(arrow, working, frame, dx, dy):
    data = working['pixels']
    width, height = working['width'], working['height']
    positions = []
    for y in range(arrow['height']):
        for x in range(arrow['width']):
            offset = (y * arrow['width'] + x) * 4
            if arrow['pixels'][offset + 3] < 192 or arrow['pixels'][offset] < 70:
                continue
            row, column = y + dy, x + dx
            if not (0 <= row < height and 0 <= column < width):
                continue
            start = ((frame * height + row) * width + column) * 4
            r, g, _, alpha = data[start:start + 4]
            if alpha:
                positions.append((x + .5, y + .5, max(0, (g - r) / alpha)))
    total = sum(level ** 3 for _, _, level in positions)
    if total < .00001:
        return ''
    cx = sum(x * level ** 3 for x, _, level in positions) / total
    cy = sum(y * level ** 3 for _, y, level in positions) / total
    peak = sorted((level for _, _, level in positions), reverse=True)[:5]
    opacity = min(.72, sum(peak) / len(peak) / .72)
    return radial_gradient(f'arrow-reflection-{frame}', (cx, cy), 6.4, (
        (0, '#16d889', opacity), (.43, '#40dfad', opacity * .50), (1, '#40dfad', 0),
    ))


def svg_strip(role, assets, heads, scale):
    asset = assets[role]
    height = asset['height']
    definitions = [ARROW_GRADIENT] if role != 'wait' else []
    rings = []
    if role != 'arrow':
        if asset['width'] != height:
            raise ValueError(f'Expected a square {role} cursor canvas')
        rings = ring_images(role, assets, scale, heads[:asset['frameCount']])
    groups = []
    for frame in range(asset['frameCount']):
        ring = rings[frame] if rings else ''
        arrow = ''
        if role != 'wait':
            dx = asset['hotspotX'] - assets['arrow']['hotspotX']
            dy = asset['hotspotY'] - assets['arrow']['hotspotY']
            reflection = ''
            if role == 'working':
                gradient = arrow_reflection(assets['arrow'], asset, frame, dx, dy)
                if gradient:
                    definitions.append(gradient)
                    reflection = f'<path d="{ARROW_PATH}" fill="url(#arrow-reflection-{frame})"/>'
            arrow = (f'<g transform="translate({dx} {dy})">'
                     f'<path d="{ARROW_PATH}" fill="url(#arrow-fill)"/>{reflection}'
                     f'<path d="{ARROW_PATH}" fill="none" stroke="{ARROW_OUTLINE}" '
                     f'stroke-width="{ARROW_STROKE}" stroke-linejoin="miter"/></g>')
        groups.append(f'<g transform="translate(0 {frame * height})">{ring}{arrow}</g>')
    return '<defs>' + ''.join(definitions) + '</defs>' + '\n'.join(groups)


def glint_heads(busy):
    """Head angle of the inner light in each frame, turning clockwise at an even pace.

    The phase measured from the bitmap jitters by several degrees per frame, so
    only its first frame anchors the loop.
    """
    count = busy['frameCount']
    start = highlight_angles(busy)[0] + GLINT_LEAD
    return [start + 360 * frame / count for frame in range(count)]


def write_scaled_strips(assets, directory):
    directory.mkdir(parents=True, exist_ok=True)
    heads = glint_heads(assets['wait'])
    with TemporaryDirectory(prefix='focusglow-vectors-') as temporary:
        work = Path(temporary)
        for role, asset in assets.items():
            width = asset['width']
            height = asset['height'] * asset['frameCount']

            def document(scale):
                content = svg_strip(role, assets, heads, scale)
                return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{width * scale}" '
                        f'height="{height * scale}" viewBox="0 0 {width} {height}">\n{content}\n</svg>\n')

            (directory / f'{role}.svg').write_text(document(1), encoding='utf-8')
            asset['scaledStrips'] = []
            for scale in (2, 5):
                image = work / f'{role}-{scale}x.svg'
                png = image.with_suffix('.png')
                image.write_text(document(scale), encoding='utf-8')
                subprocess.run(['/usr/bin/sips', '-s', 'format', 'png', image, '--out', png],
                               check=True, stdout=subprocess.DEVNULL)
                asset['scaledStrips'].append(dict(scale=scale, png=png.read_bytes()))
