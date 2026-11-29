"""Per-pixel shading for the glass busy ring.

The ring is treated as a torus seen along its axis. Each pixel gets the
surface normal of the tube under it, so the shading can follow the round
cross-section: a bright crest, darker rims, and a reflection of a soft light
box above the viewer. The fixed lighting stays in place while the light inside
the glass rotates clockwise, as in the original animation.

Angles are in degrees, measured clockwise on screen from the positive x axis
(0° is the right side, 90° the bottom). ``u`` is the position across the tube,
from -1 on the inner rim to +1 on the outer rim.

The shading model was shaped against a high-resolution reference of the busy
ring. Its colours at 1x come from the original Vista frames instead: the build
transfers the model's detail onto those frames (see ``render_frames``), so the
2x and 5x art averages to the original colours while keeping the crisp light
box reflection, glint, contour and round cross-section.
"""

import math
import struct
import zlib


def _rgb(value):
    return tuple(int(value[i:i + 2], 16) / 255 for i in (1, 3, 5))


def _mix(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def _screen(base, light):
    return tuple(1 - (1 - x) * (1 - y) for x, y in zip(base, light))


def _scale(color, factor):
    return tuple(x * factor for x in color)


def _gradient(stops, t):
    if t <= stops[0][0]:
        return stops[0][1]
    for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
        if t <= t1:
            f = (t - t0) / (t1 - t0)
            f = f * f * (3 - 2 * f)
            return _mix(c0, c1, f)
    return stops[-1][1]


# Glass colour by height in the ring, from the top (-1) to the bottom (+1):
# silver-blue above, a dark teal band just below the middle, aqua below. The
# crest of the tube, its inner rim and its outer rim each have their own colour.
CREST = [(t, _rgb(c)) for t, c in (
    (-1.00, '#d4e1ea'), (-0.55, '#b9cdd8'), (-0.30, '#84a5ab'),
    (-0.12, '#5d8786'), (0.03, '#285552'), (0.35, '#3a8a84'), (1.00, '#62aea7'),
)]
RIM_IN = [(t, _rgb(c)) for t, c in (
    (-1.00, '#7591ab'), (-0.60, '#7197ac'), (-0.30, '#5a8790'),
    (-0.10, '#3f6c70'), (0.03, '#264f4e'), (0.35, '#2c766e'), (1.00, '#3f9c8f'),
)]
RIM_OUT = [(t, _rgb(c)) for t, c in (
    (-1.00, '#7591ab'), (-0.60, '#7197ac'), (-0.30, '#5a8790'),
    (-0.10, '#3f6c70'), (0.03, '#264f4e'), (0.35, '#2c766e'), (1.00, '#3f9c8f'),
)]
# The thin, deep contour along the outer edge of Aero glass: blue at the top,
# dark teal at the sides, deep teal at the bottom.
OUTLINE = [(t, _rgb(c)) for t, c in (
    (-1.00, '#0b629c'), (-0.60, '#1b5f86'), (-0.30, '#164a5a'),
    (-0.10, '#0b3c44'), (0.03, '#04363d'), (0.35, '#06574e'), (1.00, '#057e6a'),
)]
# Where the contour takes over, across the outer half of the tube.
OUTLINE_EDGE = (0.6, 1.0)
# Colour of the glass lit from inside, from its rims to the middle of the tube.
# It replaces the glass colour, so the light stays aqua over the silver top.
GLOW_RIM = _rgb('#58cebd')
GLOW_BODY = _rgb('#62e4d3')
# Light gathered along the thickest part of the tube.
GLOW_CORE = _rgb('#9cf7ed')
GLINT = _rgb('#ffffff')
# Light the inner rim picks up from the far side of the ring.
INNER_LIGHT = _rgb('#5b9aa3')

# A soft light box 23° above the viewer. Its reflection lands on the outer side
# of the crest at the top and on the inner side at the bottom, and it cannot
# reach the left and right sides, which reflect the dark room instead.
BOX_HEIGHT = -0.39
BOX_WIDTH = 0.30
BOX_DEPTH = (0.085, 0.22)

# The light inside the glass, in degrees behind the glint at its head: a soft
# leading edge, full strength for the first 75°, then a fade that ends at 158°.
GLOW_LEAD = 14.0
GLOW_START = -10.0
GLOW_FADE = (75.0, 158.0)
# How completely the inner light replaces the glass colour at full strength.
GLOW_MIX = 0.97
# The white glint at the head: reach ahead of and behind the head in degrees,
# half-width across the tube, and strength.
GLINT_REACH = (11.0, 30.0)
GLINT_WIDTH = 0.55
GLINT_STRENGTH = 0.97

# Shadow on the outer flank (everywhere, and extra on the left and right),
# darkening of the right side away from the light box, and the light box
# reflection strength at the top and its loss toward the bottom.
SIDE_SHADOW = (0.04, 0.26)
RIGHT_SHADE = 0.13
INNER_STRENGTH = 0.40
BOX_STRENGTH = (0.94, 0.48)


def _smooth(edge0, edge1, x):
    t = min(1.0, max(0.0, (x - edge0) / (edge1 - edge0)))
    return t * t * (3 - 2 * t)


def fixed_shading(theta, u, height):
    """Colour of the glass without the moving light, and the light box reflection."""
    angle = math.radians(theta)
    z = math.sqrt(max(0.0, 1 - u * u))
    nx, ny = u * math.cos(angle), u * math.sin(angle)
    # Mirror direction of the view ray (the viewer looks along -z).
    rx, ry = 2 * z * nx, 2 * z * ny
    # Round cross-section: the crest colour gives way to the rim colour. The
    # crest leans toward the light: outward at the top, inward at the bottom.
    s = math.sin(angle)
    crest = -0.15 * s
    rim = _smooth(0.06, 0.98, abs(u - crest)) ** 1.15
    color = _mix(_gradient(CREST, height), _gradient(RIM_OUT if u > crest else RIM_IN, height), rim)
    # The outer flank turns away from the light box. Its shadow is deepest on
    # the left and right, where the flank faces the dark sides of the room.
    side = abs(math.cos(angle))
    shade = 1 - (SIDE_SHADOW[0] + SIDE_SHADOW[1] * side * side) * math.exp(-((u - 0.56) / 0.24) ** 2)
    shade *= 1 - 0.10 * _smooth(0.45, 0.9, abs(rx))
    # The light box is a little to the left, so the right side is darker.
    shade *= 1 - RIGHT_SHADE * _smooth(0.0, 1.0, math.cos(angle))
    color = _scale(color, shade)
    # The deep contour where the glass edge turns away from the viewer.
    color = _mix(color, _gradient(OUTLINE, height), _smooth(OUTLINE_EDGE[0], OUTLINE_EDGE[1], u))
    # The inner rim catches light from the far side of the ring.
    inner = max(0.0, -u - 0.45) / 0.55
    color = _screen(color, _scale(INNER_LIGHT, INNER_STRENGTH * side * inner * inner))
    # Sharp upper edge, soft lower edge fading toward the horizon.
    depth = BOX_DEPTH[0] if ry < BOX_HEIGHT else BOX_DEPTH[1]
    width = BOX_WIDTH * (1 - 0.45 * _smooth(-0.3, 0.6, height))
    box = math.exp(-(rx / width) ** 2 - ((ry - BOX_HEIGHT) / depth) ** 2)
    # The lower half sees the box through more glass, so its reflection is softer.
    strength = BOX_STRENGTH[0] - BOX_STRENGTH[1] * _smooth(-0.3, 0.6, height)
    return color, box * strength


def glow_profile(behind):
    """Strength of the inner light at ``behind`` degrees behind its head."""
    if behind < GLOW_START:
        return math.exp(-((behind - GLOW_START) / GLOW_LEAD) ** 2)
    return 1 - _smooth(GLOW_FADE[0], GLOW_FADE[1], behind)


def moving_shading(color, box, u, behind):
    """Light the glass from inside, then add the surface reflections."""
    glow = glow_profile(behind)
    if glow > 0.001:
        # Light inside the glass is strongest where the tube is thickest.
        lit = _mix(GLOW_BODY, GLOW_RIM, _smooth(0.2, 1.0, abs(u + 0.08)))
        lit = _mix(lit, GLOW_CORE, math.exp(-((u + 0.1) / 0.26) ** 2))
        color = _mix(color, lit, GLOW_MIX * glow)
    color = _screen(color, _scale(GLINT, box))
    # White glint at the head.
    reach = GLINT_REACH[0] if behind < 0 else GLINT_REACH[1]
    glint = math.exp(-(behind / reach) ** 2 - ((u + 0.15) / GLINT_WIDTH) ** 2)
    if glint > 0.001:
        color = _screen(color, _scale(GLINT, GLINT_STRENGTH * glint))
    return color


def shade(theta, u, height, head):
    behind = (head - theta + 180) % 360 - 180
    color, box = fixed_shading(theta, u, height)
    return moving_shading(color, box, u, behind)


def _byte(value):
    return max(0, min(255, round(value * 255)))


# Rounds of back-projection when the 1x art supplies the colours, and how far
# (in points) the art's soft edge may reach beyond the modelled tube.
DETAIL_ROUNDS = 2
EDGE_SLACK = 0.25


def _neighbour_weight(scale):
    """Side weight of the 1x blur that box-averaging a bilinear upsample applies."""
    offsets = [(i + .5) / scale - .5 for i in range(scale)]
    return sum(o for o in offsets if o > 0) / scale


def _blur(img, side, box, weight):
    """Separable [w, 1 - 2w, w] blur of a premultiplied 1x image inside ``box``."""
    x0, y0, x1, y1 = box
    centre = 1 - 2 * weight
    out = list(img)
    for axis in (1, side):
        src, out = out, list(out)
        for y in range(y0, y1):
            for x in range(x0, x1):
                i = (y * side + x) * 4
                back = i - axis * 4 if (x > 0 if axis == 1 else y > 0) else i
                ahead = i + axis * 4 if (x < side - 1 if axis == 1 else y < side - 1) else i
                for ch in range(4):
                    out[i + ch] = centre * src[i + ch] + weight * (src[back + ch] + src[ahead + ch])
    return out


def render_frames(side, scale, center, outer, inner, heads, art=None, ignore=()):
    """PNG images of ``side`` × ``side`` points, one per head angle.

    The fixed glass shading is computed once per pixel. Each frame then adds the
    inner light, whose head is at the given angle.

    With ``art``, a premultiplied 1x RGBA frame for each head, the ring keeps the
    procedural detail but takes its colours and coverage at 1x from the art:
    the difference between the art and the model as seen at 1x is back-projected
    and upsampled onto the model. ``ignore`` lists 1x pixels (y * side + x) that
    belong to other artwork, such as the arrow of the working pointer.
    """
    size = side * scale
    cx, cy = center[0] * scale, center[1] * scale
    ro, ri = outer * scale, inner * scale
    tube, half = (ro + ri) / 2, (ro - ri) / 2
    pixels = []
    for py in range(size):
        y = py + .5 - cy
        for px in range(size):
            x = px + .5 - cx
            d = math.hypot(x, y)
            coverage = min(1.0, max(0.0, d - ri + .5), max(0.0, ro - d + .5))
            if coverage <= 0:
                continue
            u = max(-1.0, min(1.0, (d - tube) / half))
            theta = math.degrees(math.atan2(y, x)) % 360
            color, box = fixed_shading(theta, u, y / ro)
            pixels.append(((py * size + px) * 4, coverage, u, theta, color, box))

    if art is not None:
        # 1x region around the ring with room for the art's soft edge and the blur.
        reach = outer + EDGE_SLACK + DETAIL_ROUNDS + 1
        box = (max(0, int(center[0] - reach)), max(0, int(center[1] - reach)),
               min(side, int(center[0] + reach) + 1), min(side, int(center[1] + reach) + 1))
        weight = _neighbour_weight(scale)
        skip = set(ignore)

        def taps(start, stop):
            out = []
            for k in range(start * scale, stop * scale):
                t = (k + .5) / scale - .5
                low = math.floor(t)
                out.append((k, min(side - 1, max(0, low)), min(side - 1, max(0, low + 1)), t - low))
            return out
        columns, rows = taps(box[0], box[2]), taps(box[1], box[3])
        # Crisp coverage of the tube widened by EDGE_SLACK: the art's soft edge
        # may not spill past it as a halo.
        rs, rl = (inner - EDGE_SLACK) * scale, (outer + EDGE_SLACK) * scale
        limit = {}
        for gy, *_ in rows:
            for gx, *_ in columns:
                d = math.hypot(gx + .5 - cx, gy + .5 - cy)
                limit[gy * size + gx] = min(1.0, max(0.0, min(d - rs + .5, rl - d + .5)))

    frames = []
    for index, head in enumerate(heads):
        data = [0.0] * (size * size * 4)
        for offset, coverage, u, theta, color, glare in pixels:
            lit = moving_shading(color, glare, u, (head - theta + 180) % 360 - 180)
            data[offset] = lit[0] * coverage
            data[offset + 1] = lit[1] * coverage
            data[offset + 2] = lit[2] * coverage
            data[offset + 3] = coverage
        if art is not None:
            target = art[index]
            residual = [0.0] * (side * side * 4)
            for y in range(box[1], box[3]):
                for x in range(box[0], box[2]):
                    if y * side + x in skip:
                        continue
                    i = (y * side + x) * 4
                    for ch in range(4):
                        total = 0.0
                        for sy in range(y * scale, (y + 1) * scale):
                            row = (sy * size + x * scale) * 4 + ch
                            total += sum(data[row:row + scale * 4:4])
                        residual[i + ch] = target[i + ch] / 255 - total / (scale * scale)
            lift = residual
            for _ in range(DETAIL_ROUNDS):
                blurred = _blur(lift, side, box, weight)
                lift = [e + d - b for e, d, b in zip(lift, residual, blurred)]
            # Upsample the lift: horizontally once per 1x row, then between rows.
            spread = {}
            for y in range(max(0, box[1] - 1), min(side, box[3] + 1)):
                line = []
                for _, left, right, t in columns:
                    a, b = (y * side + left) * 4, (y * side + right) * 4
                    line.extend(lift[a + ch] * (1 - t) + lift[b + ch] * t for ch in range(4))
                spread[y] = line
            for gy, top, bottom, t in rows:
                upper, lower = spread[top], spread[bottom]
                base = (gy * size + columns[0][0]) * 4
                for k in range(len(upper)):
                    data[base + k] += upper[k] * (1 - t) + lower[k] * t
                for gx, *_ in columns:
                    i = (gy * size + gx) * 4
                    alpha = min(1.0, max(0.0, data[i + 3]))
                    edge = min(alpha, limit[gy * size + gx])
                    keep = edge / alpha if alpha > 1e-6 else 0.0
                    for ch in range(3):
                        data[i + ch] = min(alpha, max(0.0, data[i + ch])) * keep
                    data[i + 3] = edge
        out = bytearray(size * size * 4)
        for i in range(0, len(data), 4):
            alpha = data[i + 3]
            if alpha <= 0:
                continue
            out[i:i + 4] = bytes((_byte(data[i] / alpha), _byte(data[i + 1] / alpha),
                                  _byte(data[i + 2] / alpha), _byte(alpha)))
        stride = size * 4
        frames.append(png(size, [out[row:row + stride] for row in range(0, len(out), stride)]))
    return frames


def png(size, rows):
    """Encode square straight-alpha RGBA rows as an sRGB PNG."""
    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
    raw = b''.join(b'\0' + row for row in rows)
    return (b'\x89PNG\r\n\x1a\n'
            + chunk(b'IHDR', struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0))
            + chunk(b'sRGB', b'\0')
            + chunk(b'IDAT', zlib.compress(raw, 9))
            + chunk(b'IEND', b''))
