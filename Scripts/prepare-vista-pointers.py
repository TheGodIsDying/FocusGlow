#!/usr/bin/env python3
"""Build the Vista pointer strips from the source archive and the high-DPI SVGs."""

import math
import plistlib
import struct
import subprocess
import sys
from pathlib import Path
from zipfile import ZipFile

from vista_svg import write_scaled_strips


CURSOR_FRAME_LIMIT = 24


def require(valid, message):
    if not valid:
        raise ValueError(message)


def cursor(data):
    require(struct.unpack_from('<3H', data) == (0, 2, 1), 'Expected a single-image CUR')
    width, height, _, _, x, y, size, offset = struct.unpack_from('<4B2H2I', data, 6)
    require(width == height == 32 and x < width and y < height, 'Expected a 32 × 32 cursor with a valid hotspot')
    require(offset >= 22 and offset + size <= len(data), 'Invalid CUR image bounds')
    dib = data[offset:offset + size]
    header = struct.unpack_from('<IiiHHI', dib)
    require(header == (40, width, height * 2, 1, 32, 0), 'Expected a 32-bit uncompressed CUR bitmap')
    mask_stride = ((width + 31) // 32) * 4
    mask_start = 40 + width * height * 4
    require(len(dib) == mask_start + mask_stride * height, 'Invalid CUR bitmap or mask size')

    pixels = bytearray()
    for row in reversed(range(height)):
        for col in range(width):
            offset = 40 + (row * width + col) * 4
            b, g, r, alpha = dib[offset:offset + 4]
            mask = dib[mask_start + row * mask_stride + col // 8]
            if mask & (0x80 >> (col % 8)):
                alpha = 0
            pixels.extend(((r * alpha + 127) // 255, (g * alpha + 127) // 255, (b * alpha + 127) // 255, alpha))
    return dict(width=width, height=height, hotspotX=x, hotspotY=y), bytes(pixels)


def chunks(data):
    start = 0
    while start < len(data):
        kind, count = struct.unpack_from('<4sI', data, start)
        end = start + 8 + count
        start, payload_start = end + count % 2, start + 8
        require(start <= len(data), 'Invalid RIFF chunk length')
        yield kind, data[payload_start:end]


def animated_cursor(data):
    riff, length, form = struct.unpack_from('<4sI4s', data)
    require(riff == b'RIFF' and length + 8 == len(data) and form == b'ACON', 'Invalid ANI header')
    entries = list(chunks(data[12:]))
    attributes = dict(entries)
    header, source_frames, steps, _, _, _, _, default_rate, flags = struct.unpack('<9I', attributes[b'anih'])
    require(header == 36 and flags & 1 and 1 < steps <= CURSOR_FRAME_LIMIT, 'Unsupported ANI frame count or format')
    strips = next(payload[4:] for kind, payload in entries if kind == b'LIST' and payload.startswith(b'fram'))
    records = list(chunks(strips))
    require(len(records) == source_frames and all(kind == b'icon' for kind, _ in records), 'ANI frame list mismatch')
    frames = [cursor(payload) for _, payload in records]
    sequence = struct.unpack(f'<{steps}I', attributes[b'seq ']) if b'seq ' in attributes else range(steps)
    require(all(index < source_frames for index in sequence), 'ANI frame index out of bounds')
    durations = struct.unpack(f'<{steps}I', attributes[b'rate']) if b'rate' in attributes else (default_rate,) * steps
    require(len(set(durations)) == 1 and durations[0] > 0, 'Expected a constant ANI frame duration')
    descriptor = frames[0][0]
    require(all(frame[0] == descriptor for frame in frames), 'ANI frames must share a size and hotspot')
    pixels = b''.join(frames[index][1] for index in sequence)
    return dict(descriptor, frameCount=steps, frameDuration=durations[0] / 60, pixels=pixels)


def arrow_coverage(arrow, working):
    dx = working['hotspotX'] - arrow['hotspotX']
    dy = working['hotspotY'] - arrow['hotspotY']
    width = arrow['width']
    return {(x + dx, y + dy) for y in range(arrow['height']) for x in range(width)
            if arrow['pixels'][(y * width + x) * 4 + 3]}


def rotated_motion(frame, width, height, x, y, center, cosine, sine):
    cx, cy = center
    px = cx + cosine * (x - cx) + sine * (y - cy)
    py = cy + cosine * (y - cy) - sine * (x - cx)
    column, row = math.floor(px), math.floor(py)
    if not (0 <= column < width - 1 and 0 <= row < height - 1):
        return (0, 0, 0)
    fx, fy = px - column, py - row
    top = (row * width + column) * 4
    bottom = top + width * 4
    return tuple((1 - fy) * (frame[top + ch] * (1 - fx) + frame[top + 4 + ch] * fx)
                 + fy * (frame[bottom + ch] * (1 - fx) + frame[bottom + 4 + ch] * fx)
                 for ch in range(3))


def spinner_turn(left, right, width, height, center, ring_pixels):
    # Match the moving highlights in consecutive frames, including across the loop seam.
    def alignment_error(angle):
        cosine, sine = math.cos(angle), math.sin(angle)
        error = 0
        for x, y, offset in ring_pixels:
            moved = rotated_motion(left, width, height, x, y, center, cosine, sine)
            error += sum((moved[ch] - right[offset + ch]) ** 2 for ch in range(3))
        return error

    return min(map(math.radians, range(-8, 29, 2)), key=alignment_error)


def blend_arrow_reflection(result, first, second, fraction, stride, protected):
    for x, y in protected:
        offset = y * stride + x * 4
        fixed_alpha = result[offset + 3]
        sampled_alpha = (1 - fraction) * first[offset + 3] + fraction * second[offset + 3]
        if not (fixed_alpha and sampled_alpha):
            continue
        # Keep the shape fixed while the reflected color moves along the edge of the arrow.
        for channel in range(3):
            color = (1 - fraction) * first[offset + channel] + fraction * second[offset + channel]
            result[offset + channel] = min(fixed_alpha, round(fixed_alpha * color / sampled_alpha))


def resample_spinner(asset, region, center, protected=()):
    count = asset['frameCount']
    if count == CURSOR_FRAME_LIMIT:
        return asset

    canvas_width = asset['width']
    stride = canvas_width * 4
    frame_bytes = stride * asset['height']
    frames = [asset['pixels'][i:i + frame_bytes] for i in range(0, len(asset['pixels']), frame_bytes)]
    x0, y0, x1, y1 = region
    width, height = x1 - x0, y1 - y0
    pivot = center[0] - x0, center[1] - y0
    crop = [b''.join(frame[y * stride + x0 * 4:y * stride + x1 * 4] for y in range(y0, y1))
            for frame in frames]
    rotating_pixels = [(x, y, (y * width + x) * 4) for y in range(height) for x in range(width)
                       if (x + x0, y + y0) not in protected]
    opaque_ring = [point for point in rotating_pixels if all(frame[point[2] + 3] >= 160 for frame in crop)]
    require(opaque_ring, 'Could not locate the spinner inside the Vista cursor')
    # Rotate only the changes from the average. The ring outline and base shading stay in place.
    reference = [sum(values) / count for values in zip(*crop)]
    motion = []
    for frame in crop:
        delta = [0] * len(reference)
        for _, _, offset in rotating_pixels:
            delta[offset:offset + 3] = [frame[offset + ch] - reference[offset + ch] for ch in range(3)]
        motion.append(delta)

    turns = [spinner_turn(motion[i], motion[(i + 1) % count], width, height, pivot, opaque_ring)
             for i in range(count)]
    rebuilt = []
    for target in range(CURSOR_FRAME_LIMIT):
        i, remainder = divmod(target * count, CURSOR_FRAME_LIMIT)
        fraction = remainder / CURSOR_FRAME_LIMIT
        next_i = (i + 1) % count
        start = turns[i] * fraction
        end = turns[i] * (fraction - 1)
        start_cos, start_sin = math.cos(start), math.sin(start)
        end_cos, end_sin = math.cos(end), math.sin(end)
        result = bytearray(frames[0])
        for x, y, offset in rotating_pixels:
            target_offset = (y + y0) * stride + (x + x0) * 4
            if remainder == 0:
                result[target_offset:target_offset + 4] = crop[i][offset:offset + 4]
                continue
            alpha = round(crop[i][offset + 3] * (1 - fraction) + crop[next_i][offset + 3] * fraction)
            if alpha == 0:
                result[target_offset:target_offset + 4] = b'\0' * 4
                continue
            left = rotated_motion(motion[i], width, height, x, y, pivot, start_cos, start_sin)
            right = rotated_motion(motion[next_i], width, height, x, y, pivot, end_cos, end_sin)
            color = [max(0, min(alpha, round(reference[offset + ch] + (1 - fraction) * left[ch] + fraction * right[ch])))
                     for ch in range(3)]
            result[target_offset:target_offset + 4] = bytes([*color, alpha])
        blend_arrow_reflection(result, frames[i], frames[next_i], fraction, stride, protected)
        rebuilt.append(bytes(result))

    return dict(asset, frameCount=CURSOR_FRAME_LIMIT, pixels=b''.join(rebuilt),
                frameDuration=asset['frameDuration'] * count / CURSOR_FRAME_LIMIT)


def prepare(source, destination, vectors):
    with ZipFile(source) as archive:
        def read(name):
            require(0 < archive.getinfo(name).file_size <= 512_000, f'Invalid asset size for {name}')
            return archive.read(name)

        arrow, pixels = cursor(read('windows vista arrow.cur'))
        assets = {
            'arrow': dict(arrow, frameCount=1, frameDuration=0, pixels=pixels),
            'working': animated_cursor(read('windows vista working background.ani')),
            'wait': animated_cursor(read('windows vista busy.ani')),
        }
    # Coordinates are in the supplied 32-pixel cursor canvases, with padding around the rings.
    protected = arrow_coverage(assets['arrow'], assets['working'])
    assets['working'] = resample_spinner(assets['working'], (4, 0, 26, 19), (14.35, 7.75), protected)
    assets['wait'] = resample_spinner(assets['wait'], (3, 2, 30, 29), (15.9, 15.0))
    write_scaled_strips(assets, vectors)
    destination.write_bytes(plistlib.dumps(assets, fmt=plistlib.FMT_BINARY))


if __name__ == '__main__':
    try:
        prepare(Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]))
    except (OSError, ValueError, KeyError, IndexError, StopIteration, struct.error, subprocess.CalledProcessError) as error:
        sys.exit(f'Could not prepare the Vista pointer assets. {error}')
