"""Draws Resources/AppIcon.png (1024x1024): a white chat bubble with a play button on a pink-violet gradient.
Pure Python (no PIL): signed-distance shapes, antialiased, written with zlib.  python3 -I scripts/make-icon.py OUT"""
import math, struct, sys, zlib

N = 1024


def rrect(px, py, cx, cy, hw, hh, r):
    qx, qy = abs(px - cx) - hw + r, abs(py - cy) - hh + r
    return math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - r


def tri(px, py, a, b, c):
    # signed distance to triangle (negative inside)
    def seg(p, a, b):
        ex, ey = b[0] - a[0], b[1] - a[1]
        wx, wy = p[0] - a[0], p[1] - a[1]
        t = max(0, min(1, (wx * ex + wy * ey) / (ex * ex + ey * ey)))
        return math.hypot(wx - ex * t, wy - ey * t)
    p = (px, py)
    d = min(seg(p, a, b), seg(p, b, c), seg(p, c, a))
    def side(p, a, b):
        return (b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0])
    s1, s2, s3 = side(p, a, b), side(p, b, c), side(p, c, a)
    inside = (s1 >= 0 and s2 >= 0 and s3 >= 0) or (s1 <= 0 and s2 <= 0 and s3 <= 0)
    return -d if inside else d


def cov(d):
    return max(0.0, min(1.0, 0.5 - d))


def mix(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


PINK, VIOLET, WHITE, INK = (254, 44, 85), (110, 40, 200), (255, 255, 255), (24, 20, 32)
rows = []
for y in range(N):
    row = bytearray([0])
    for x in range(N):
        t = (x + y) / (2 * N)
        col = mix(PINK, VIOLET, t)
        glow = max(0.0, 1 - math.hypot(x - 300, y - 250) / 700) * 0.18
        col = mix(col, WHITE, glow)
        # bubble = rounded rect + tail, with a soft shadow
        b = min(rrect(x, y, 512, 470, 320, 250, 150),
                tri(x, y, (300, 640), (250, 820), (470, 690)) - 6)
        sb = min(rrect(x, y - 18, 512, 470, 320, 250, 150), tri(x, y - 18, (300, 640), (250, 820), (470, 690)) - 6)
        col = mix(col, (40, 10, 60), 0.28 * max(0.0, min(1.0, (40 - sb) / 40)) * (1 - cov(b)))
        col = mix(col, WHITE, cov(b))
        # play triangle
        p = tri(x, y, (455, 360), (455, 580), (640, 470)) - 14
        col = mix(col, INK, cov(p))
        row += bytes(int(round(c)) for c in col)
    rows.append(bytes(row))


def chunk(tag, data):
    return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag + data) & 0xFFFFFFFF)


png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', N, N, 8, 2, 0, 0, 0)) \
    + chunk(b'IDAT', zlib.compress(b''.join(rows), 9)) + chunk(b'IEND', b'')
open(sys.argv[1] if len(sys.argv) > 1 else 'Resources/AppIcon.png', 'wb').write(png)
