"""Draw high-DPI cursor strips with the image reference's glass shading."""

import math
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory


# The Normal Select example in Microsoft's mouse guide and the supplied CUR
# both have one-pixel diagonal steps and a level shelf. Keep the slopes exact.
ARROW_PATH = ('M .5 .5 l 11 11 v 1 H 7.25 '
              'L 9.55 17.42 Q 9.67 17.70 9.38 17.84 L 7.77 18.53 '
              'Q 7.50 18.63 7.37 18.32 L 5 13 l -4.5 4.5 Z')
ARROW_GRADIENT = '''<linearGradient id="arrow-fill" gradientUnits="userSpaceOnUse" x1="1" y1="3" x2="10" y2="18">
  <stop stop-color="#fff"/><stop offset=".58" stop-color="#f8f9fa"/>
  <stop offset="1" stop-color="#c0c1c3"/>
</linearGradient>'''

# Centers and radii match the supplied bitmaps. The silver, teal, and cyan
# values were sampled from the generated high-resolution reference.
RINGS = {
    'working': ((14.85, 8.25), 8.48),
    'wait': ((16.1, 15.55), 10.78),
}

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
    (cx, cy), radius = RINGS['wait']
    rays = [(math.cos(i * math.tau / 72), math.sin(i * math.tau / 72)) for i in range(72)]
    levels = [
        [sum(sample_light(busy, frame, cx + x * radius * sample, cy + y * radius * sample)
             for sample in (.69, .75, .81)) for x, y in rays]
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


def highlight_trail(center, radius):
    # Overlapping tangent-aligned gradients feather both edges of the reflection.
    # It fades and narrows along the bevel for 130° behind the clockwise head.
    core_stops = stops(((0, '#e3fff7', .96), (.35, '#bdfff1', .84),
                        (.70, '#74f3dc', .40), (1, '#50e8d2', 0)))
    wash_stops = stops(((0, '#20f0d0', .97), (.45, '#0ee8cb', .91),
                        (.78, '#16d5bc', .60), (1, '#24c6b6', 0)))
    gradients = (f'<radialGradient id="trail-core">{core_stops}</radialGradient>'
                 f'<radialGradient id="trail-wash">{wash_stops}</radialGradient>')
    cx, cy = center

    def light(gradient, angle, radial_width, tangent_width, opacity):
        return (f'<ellipse transform="rotate({angle:.2f} {cx} {cy})" '
                f'cx="{cx + .805 * radius:.4f}" cy="{cy}" '
                f'rx="{radial_width * radius:.4f}" ry="{tangent_width * radius:.4f}" '
                f'fill="url(#{gradient})" fill-opacity="{opacity:.3f}"/>')

    wash, core = [], []
    for step in range(1, 23):
        t = step / 22
        angle = -130 * (1 - t)
        fade = min(1, t * 2.8)
        wash.append(light('trail-wash', angle, .122 + .079 * t, .31, .64 * fade))
        core.append(light('trail-core', angle, .022 + .093 * t, .17 + .08 * t, (.23 + .43 * t) * fade))
    return gradients, ''.join(wash + core)


def ring_shape(role):
    center, radius = RINGS[role]
    cx, cy = center

    def contour(r):
        return (f'M {cx + r:.3f} {cy} A {r:.3f} {r:.3f} 0 1 1 {cx - r:.3f} {cy} '
                f'A {r:.3f} {r:.3f} 0 1 1 {cx + r:.3f} {cy} Z')

    def band(gradient, inner, outer):
        path = contour(radius * outer) + ' ' + contour(radius * inner)
        return f'<path d="{path}" fill-rule="evenodd" fill="url(#{gradient})"/>'

    bevel = radial_gradient('bevel', center, radius, (
        (.53, '#35626c', .34), (.61, '#477783', 1), (.75, '#7497a6', 1),
        (.81, '#99b8c1', 1), (.91, '#537a85', 1), (.95, '#274b56', .84), (1, '#274b56', 0),
    ))
    silver = radial_gradient('silver', (cx - radius * .11, cy - radius * .71), radius * 1.10, (
        (0, '#dcecf3', .69), (.36, '#bfd8e4', .59), (.72, '#88b4c7', .30), (1, '#88b4c7', 0),
    ))
    shade = radial_gradient('shade', (cx + radius * .83, cy + radius * .25), radius * 1.08, (
        (0, '#14504c', .74), (.48, '#14504c', .45), (1, '#14504c', 0),
    ))
    glow = radial_gradient('glow', (cx + radius * .77, cy), radius * 1.02, (
        (0, '#09ddbb', .92), (.39, '#28d3c1', .78), (.71, '#11b7a6', .33), (1, '#11b7a6', 0),
    ))
    trail_gradients, trail = highlight_trail(center, radius)
    glint = radial_gradient('glint', (cx + radius * .80, cy), radius * .39, (
        (0, '#fbffff', .99), (.23, '#e4fffb', .88), (.56, '#a3f7ed', .53), (1, '#5ae2d2', 0),
    ))
    fixed = band('bevel', .53, .972) + band('silver', .59, .94) + band('shade', .58, .94)
    moving = band('glow', .56, .945) + trail + band('glint', .60, .943)
    return bevel + silver + shade + glow + trail_gradients + glint, fixed, moving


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


def svg_strip(role, assets, phases):
    asset = assets[role]
    height = asset['height']
    definitions = [ARROW_GRADIENT] if role != 'wait' else []
    if role != 'arrow':
        gradients, fixed, moving = ring_shape(role)
        definitions.append(gradients)
    groups = []
    for frame in range(asset['frameCount']):
        ring = ''
        if role != 'arrow':
            (cx, cy), _ = RINGS[role]
            phase = phases[frame % len(phases)]
            ring = f'{fixed}<g transform="rotate({phase:.3f} {cx} {cy})">{moving}</g>'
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
                     f'<path d="{ARROW_PATH}" fill="none" stroke="#1a2029" '
                     f'stroke-width=".92" stroke-linejoin="round"/></g>')
        groups.append(f'<g transform="translate(0 {frame * height})">{ring}{arrow}</g>')
    return '<defs>' + ''.join(definitions) + '</defs>' + '\n'.join(groups)


def write_scaled_strips(assets, directory):
    directory.mkdir(parents=True, exist_ok=True)
    phases = highlight_angles(assets['wait'])
    with TemporaryDirectory(prefix='focusglow-vectors-') as temporary:
        work = Path(temporary)
        for role, asset in assets.items():
            content = svg_strip(role, assets, phases)
            width = asset['width']
            height = asset['height'] * asset['frameCount']

            def document(scale):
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
