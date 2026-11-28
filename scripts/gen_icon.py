#!/usr/bin/env python3
"""Generează iconița neon 1024x1024 (doar stdlib). Rulează: python scripts/gen_icon.py"""
import math
import struct
import sys
import zlib
from pathlib import Path

SIZE = 1024
OUT = Path(__file__).resolve().parent.parent / "App/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png"


def lerp(a, b, t):
    return a + (b - a) * t


def pixel(x, y):
    nx, ny = x / SIZE, y / SIZE
    # fundal: gradient diagonal indigo → negru
    t = (nx + ny) / 2
    r, g, b = lerp(40, 5, t), lerp(10, 5, t), lerp(90, 25, t)
    # inel neon (cyan → magenta pe unghi)
    dx, dy = x - SIZE / 2, y - SIZE / 2
    dist = math.hypot(dx, dy)
    ring = abs(dist - SIZE * 0.30)
    angle = (math.atan2(dy, dx) + math.pi) / (2 * math.pi)
    # „arc” de buget: un segment estompat, cu margini netede
    gap = math.exp(-((angle - 0.74) / 0.07) ** 4)
    glow = (math.exp(-(ring / 26) ** 2) + 0.35 * math.exp(-(ring / 90) ** 2)) * (1 - 0.8 * gap)
    hue = 0.5 - 0.5 * math.cos(angle * 2 * math.pi)  # ciclic, fără cusătură
    cr, cg, cb = lerp(0, 255, hue), lerp(240, 60, hue), lerp(255, 220, hue)
    r, g, b = r + cr * glow, g + cg * glow, b + cb * glow
    # punct central
    core = math.exp(-(dist / 60) ** 2)
    r, g, b = r + 255 * core * 0.9, g + 255 * core * 0.9, b + 255 * core
    return tuple(max(0, min(255, int(v))) for v in (r, g, b))


def main():
    raw = bytearray()
    for y in range(SIZE):
        raw.append(0)
        for x in range(SIZE):
            raw.extend(pixel(x, y))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_bytes(png)
    print(f"wrote {OUT} ({len(png)} bytes)")


if __name__ == "__main__":
    sys.exit(main())
