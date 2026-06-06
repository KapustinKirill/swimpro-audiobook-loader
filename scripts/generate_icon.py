#!/usr/bin/env python3
import math
import os
import struct
import subprocess
import sys
import zlib
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
ICONSET = ROOT / "Assets" / "AppIcon.iconset"
ICNS = ROOT / "Assets" / "AppIcon.icns"


def png_chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)


def write_png(path, width, height, rgba):
    rows = []
    stride = width * 4
    for y in range(height):
        rows.append(b"\x00" + rgba[y * stride : (y + 1) * stride])
    data = b"".join(rows)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + png_chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
        + png_chunk(b"IDAT", zlib.compress(data, 9))
        + png_chunk(b"IEND", b"")
    )
    path.write_bytes(png)


def clamp(value, low=0, high=255):
    return max(low, min(high, int(value)))


def rounded_rect_alpha(x, y, w, h, radius):
    cx = min(max(x, radius), w - radius)
    cy = min(max(y, radius), h - radius)
    distance = math.hypot(x - cx, y - cy)
    return 1.0 if distance <= radius else max(0.0, 1.0 - (distance - radius))


def inside_triangle(px, py, ax, ay, bx, by, cx, cy):
    def sign(x1, y1, x2, y2, x3, y3):
        return (x1 - x3) * (y2 - y3) - (x2 - x3) * (y1 - y3)

    d1 = sign(px, py, ax, ay, bx, by)
    d2 = sign(px, py, bx, by, cx, cy)
    d3 = sign(px, py, cx, cy, ax, ay)
    has_neg = d1 < 0 or d2 < 0 or d3 < 0
    has_pos = d1 > 0 or d2 > 0 or d3 > 0
    return not (has_neg and has_pos)


def render(size):
    scale = size / 1024.0
    pixels = bytearray(size * size * 4)

    for y in range(size):
        for x in range(size):
            nx = x / max(1, size - 1)
            ny = y / max(1, size - 1)
            alpha = rounded_rect_alpha(x, y, size, size, 210 * scale)
            if alpha <= 0:
                continue

            # Deep blue to pool-teal background.
            r = 18 + 24 * nx
            g = 86 + 116 * ny
            b = 174 + 54 * (1 - ny)

            # Soft diagonal light.
            glow = max(0, 1 - math.hypot(nx - 0.25, ny - 0.16) / 0.72)
            r += 48 * glow
            g += 68 * glow
            b += 38 * glow

            # Book pages.
            page_x = 246 * scale
            page_y = 250 * scale
            page_w = 532 * scale
            page_h = 458 * scale
            if page_x <= x <= page_x + page_w and page_y <= y <= page_y + page_h:
                local_x = (x - page_x) / page_w
                local_y = (y - page_y) / page_h
                curve = abs(local_x - 0.5) * 0.16
                if 0.04 + curve <= local_y <= 0.96 - curve:
                    r, g, b = 238, 247, 252
                    if abs(local_x - 0.5) < 0.018:
                        r, g, b = 196, 220, 232
                    for line in (0.25, 0.37, 0.49, 0.61):
                        if abs(local_y - line) < 0.012 and abs(local_x - 0.5) > 0.055:
                            r, g, b = 92, 142, 172

            # Audio/play mark.
            if inside_triangle(
                x,
                y,
                436 * scale,
                374 * scale,
                436 * scale,
                590 * scale,
                618 * scale,
                482 * scale,
            ):
                r, g, b = 0, 132, 159

            # Water wave across the lower part.
            wave_y = 742 * scale + math.sin((x / size) * math.pi * 4.2) * 24 * scale
            if abs(y - wave_y) < 18 * scale or y > wave_y + 18 * scale:
                mix = 0.78 if y > wave_y + 18 * scale else 0.9
                r = r * (1 - mix) + 42 * mix
                g = g * (1 - mix) + 219 * mix
                b = b * (1 - mix) + 208 * mix

            idx = (y * size + x) * 4
            pixels[idx : idx + 4] = bytes((clamp(r), clamp(g), clamp(b), clamp(alpha * 255)))

    return bytes(pixels)


def main():
    output = Path(sys.argv[1]) if len(sys.argv) > 1 else ICNS
    ICONSET.mkdir(parents=True, exist_ok=True)

    specs = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024),
    ]

    for filename, size in specs:
        write_png(ICONSET / filename, size, size, render(size))

    output.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(["iconutil", "-c", "icns", str(ICONSET), "-o", str(output)], check=True)
    print(output)


if __name__ == "__main__":
    main()
