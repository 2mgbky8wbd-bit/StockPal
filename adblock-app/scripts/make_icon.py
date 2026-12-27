#!/usr/bin/env python3
"""用标准库生成 1024x1024 图标 PNG（奶油底 + 橙色盾牌 + 白色对勾），不依赖 Pillow。"""
import struct
import zlib
import os

SIZE = 1024
OUT = os.path.join(os.path.dirname(__file__), "..",
                   "AdBlockTroll/Assets.xcassets/AppIcon.appiconset/icon-1024.png")


def inside_shield(x, y):
    # 盾牌：上宽下尖，用抛物线近似
    cx, top, bottom, half_w = 512, 200, 860, 300
    if y < top or y > bottom:
        return False
    t = (y - top) / (bottom - top)
    width = half_w * (1 - 0.85 * t * t) if t > 0.45 else half_w
    return abs(x - cx) <= width


def inside_check(x, y):
    # 对勾：两段粗线
    def dist_to_segment(px, py, x1, y1, x2, y2):
        dx, dy = x2 - x1, y2 - y1
        t = max(0.0, min(1.0, ((px - x1) * dx + (py - y1) * dy) / (dx * dx + dy * dy)))
        cx, cy = x1 + t * dx, y1 + t * dy
        return ((px - cx) ** 2 + (py - cy) ** 2) ** 0.5
    return (dist_to_segment(x, y, 380, 530, 480, 640) < 42 or
            dist_to_segment(x, y, 480, 640, 670, 400) < 42)


def main():
    rows = []
    for y in range(SIZE):
        row = bytearray([0])  # filter type none
        for x in range(SIZE):
            if inside_check(x, y):
                r, g, b = 255, 255, 255
            elif inside_shield(x, y):
                r, g, b = 229, 126, 34
            else:
                r, g, b = 255, 248, 237
            row += bytes((r, g, b))
        rows.append(bytes(row))
    raw = b"".join(rows)

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(raw, 6))
           + chunk(b"IEND", b""))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "wb") as f:
        f.write(png)
    print("icon written:", OUT, len(png), "bytes")


if __name__ == "__main__":
    main()
