# -*- coding: utf-8 -*-
"""Generates the app and tray icons (desktop/assets/*.png).

Pure standard library: draws three timing rows on a dark rounded square,
the middle row highlighted -- the Relative overlay in miniature.

    python tools/make_icons.py
"""
import os
import struct
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.normpath(os.path.join(HERE, "..", "desktop", "assets"))

BACKGROUND = (20, 22, 27)
ROW = (120, 128, 141)
ACCENT = (255, 194, 71)
SAMPLES = 4  # supersampling per axis for smooth edges


def inside_rounded_rect(x, y, left, top, right, bottom, radius):
    if x < left or x >= right or y < top or y >= bottom:
        return False
    cx = min(max(x, left + radius), right - radius)
    cy = min(max(y, top + radius), bottom - radius)
    return (x - cx) ** 2 + (y - cy) ** 2 <= radius ** 2


def render(size):
    shapes = [((0.0, 0.0, 1.0, 1.0, 0.2), BACKGROUND)]
    for index, color in enumerate((ROW, ACCENT, ROW)):
        top = 0.24 + index * 0.2
        shapes.append(((0.2, top, 0.8, top + 0.12, 0.045), color))

    rows = []
    for py in range(size):
        row = bytearray([0])  # PNG filter type: none
        for px in range(size):
            r = g = b = a = 0
            for sy in range(SAMPLES):
                for sx in range(SAMPLES):
                    x = (px + (sx + 0.5) / SAMPLES) / size
                    y = (py + (sy + 0.5) / SAMPLES) / size
                    hit = None
                    for rect, color in shapes:
                        if inside_rounded_rect(x, y, *rect):
                            hit = color
                    if hit:
                        r += hit[0]
                        g += hit[1]
                        b += hit[2]
                        a += 255
            n = SAMPLES * SAMPLES
            covered = max(a // 255, 1)
            row += bytes((r // covered, g // covered, b // covered, a // n))
        rows.append(bytes(row))
    return b"".join(rows)


def chunk(kind, data):
    body = kind + data
    return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)


def write_png(path, size):
    header = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)  # 8-bit RGBA
    png = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) +
           chunk(b"IDAT", zlib.compress(render(size), 9)) + chunk(b"IEND", b""))
    with open(path, "wb") as handle:
        handle.write(png)
    print("wrote %s (%dx%d)" % (path, size, size))


if __name__ == "__main__":
    os.makedirs(ASSETS, exist_ok=True)
    write_png(os.path.join(ASSETS, "icon.png"), 256)
    write_png(os.path.join(ASSETS, "tray.png"), 32)
