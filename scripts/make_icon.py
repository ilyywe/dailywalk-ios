#!/usr/bin/env python3
"""Generate a 1024x1024 AppIcon: deep-teal to green gradient with a white footprint-ish mark."""
import math, os, struct, zlib

SIZE = 1024

def chunk(tag, data):
    c = struct.pack(">I", len(data)) + tag + data
    c += struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    return c

def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

top = (10, 84, 92)      # deep teal
bottom = (52, 199, 123) # fresh green

rows = []
for y in range(SIZE):
    t = y / (SIZE - 1)
    base = lerp(top, bottom, t)
    row = bytearray()
    for x in range(SIZE):
        # soft radial highlight upper-left
        d = math.hypot(x - 300, y - 240) / 900.0
        glow = max(0.0, 1.0 - d) ** 2 * 46
        r = min(255, base[0] + int(glow))
        g = min(255, base[1] + int(glow))
        b = min(255, base[2] + int(glow))
        # footprint: two ellipses (sole + heel) tilted, plus toe dots
        px, py = x - 512, y - 540
        ang = math.radians(-18)
        rx = px * math.cos(ang) - py * math.sin(ang)
        ry = px * math.sin(ang) + py * math.cos(ang)
        inside = False
        if (rx / 150.0) ** 2 + ((ry + 40) / 235.0) ** 2 < 1.0:
            inside = True
        if (rx / 118.0) ** 2 + ((ry - 300) / 130.0) ** 2 < 1.0:
            inside = True
        for tx, ty, tr in [(-150, -330, 52), (-52, -378, 58), (52, -384, 54), (148, -352, 46), (228, -292, 38)]:
            if (rx - tx) ** 2 + (ry - ty) ** 2 < tr * tr:
                inside = True
        if inside:
            r, g, b = 255, 255, 255
        row += bytes((r, g, b))
    rows.append(b"\x00" + bytes(row))

png = b"\x89PNG\r\n\x1a\n"
png += chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0))
png += chunk(b"IDAT", zlib.compress(b"".join(rows), 6))
png += chunk(b"IEND", b"")

out = os.path.join(os.path.dirname(__file__), "..", "DailyWalk", "Assets.xcassets", "AppIcon.appiconset")
os.makedirs(out, exist_ok=True)
with open(os.path.join(out, "AppIcon1024.png"), "wb") as f:
    f.write(png)
with open(os.path.join(out, "Contents.json"), "w") as f:
    f.write('{"images":[{"filename":"AppIcon1024.png","idiom":"iphone","scale":"1x","size":"1024x1024"}],"info":{"author":"xcode","version":1}}')
print("icon written")
