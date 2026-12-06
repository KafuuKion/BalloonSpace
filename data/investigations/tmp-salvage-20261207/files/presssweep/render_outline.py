#!/usr/bin/env python3
"""Render outline dumps (TmpOutlineDump) to PNG: rest in grey, worst-fold frame in red.

usage: render_outline.py <dump.txt> <out.png> [mm_per_px] [zoom_mm]
Left panel: whole body at mm_per_px (default 1.1, about one Retina pixel on the App's board).
Right panel: 10x zoom around the worst vertex, zoom_mm wide (default 30).
Also prints fold heights: distance of each sharply turned vertex from the chord of its 3 mm arms.
"""
import math, struct, sys, zlib

def parse(path):
    d = {}
    for line in open(path):
        key, _, rest = line.partition(' ')
        if key in ('rest', 'worst', 'final') and not rest.startswith('turn'):
            loops = []
            for part in rest.strip().split(' | '):
                loops.append([tuple(map(float, p.split(','))) for p in part.split()])
            d[key] = loops
        else:
            d.setdefault('meta', []).append(line.strip())
    return d

def arm_point(loop, k, arm, step):
    n = len(loop); acc = 0.0; j = k
    while acc < arm and abs(j - k) < n // 4:
        a = loop[j % n]; b = loop[(j + step) % n]
        acc += math.dist(a, b); j += step
    return loop[j % n]

def turns(loop, arm=0.003):
    out = []
    n = len(loop)
    for k in range(n):
        b = arm_point(loop, k, arm, -1); f = arm_point(loop, k, arm, 1); p = loop[k]
        a = (p[0] - b[0], p[1] - b[1]); c = (f[0] - p[0], f[1] - p[1])
        la = math.hypot(*a) or 1; lc = math.hypot(*c) or 1
        cosv = max(-1, min(1, (a[0] * c[0] + a[1] * c[1]) / (la * lc)))
        mid = ((b[0] + f[0]) / 2, (b[1] + f[1]) / 2)
        out.append((math.degrees(math.acos(cosv)), math.dist(p, mid)))
    return out

class Canvas:
    def __init__(self, w, h):
        self.w, self.h = w, h
        self.px = bytearray([255] * (w * h * 3))
    def dot(self, x, y, col):
        x = int(round(x)); y = int(round(y))
        if 0 <= x < self.w and 0 <= y < self.h:
            i = (y * self.w + x) * 3; self.px[i:i + 3] = bytes(col)
    def line(self, a, b, col, xmin=-1e9, xmax=1e9):
        steps = int(min(max(abs(b[0] - a[0]), abs(b[1] - a[1]), 1) * 2, 20000))
        for s in range(steps + 1):
            t = s / steps
            x = a[0] + (b[0] - a[0]) * t
            if xmin <= x <= xmax: self.dot(x, a[1] + (b[1] - a[1]) * t, col)
    def save(self, path):
        raw = b''.join(b'\x00' + bytes(self.px[y * self.w * 3:(y + 1) * self.w * 3]) for y in range(self.h))
        def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
        open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', self.w, self.h, 8, 2, 0, 0, 0))
                               + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b''))

def main():
    path, out = sys.argv[1], sys.argv[2]
    mm_px = float(sys.argv[3]) if len(sys.argv) > 3 else 1.1
    zoom_mm = float(sys.argv[4]) if len(sys.argv) > 4 else 30.0
    d = parse(path)
    rest, worst = d['rest'], d['worst']
    # worst vertex: largest turn rise on the outer loop
    tr = turns(rest[0]); tw = turns(worst[0])
    rise = [(tw[i][0] - tr[i][0], i) for i in range(len(tw))]
    rise.sort(reverse=True)
    wi = rise[0][1]
    print('\n'.join(d.get('meta', [])))
    sharp = [(tw[i][1] * 1000, tw[i][0], i) for _, i in rise[:12] if tw[i][0] - tr[i][0] > 60]
    print('sharp vertices (fold height mm, turn deg, index):', ', '.join('%.2f/%.0f/%d' % s for s in sharp) or 'none')
    pts = [p for loop in rest + worst for p in loop]
    x0 = min(p[0] for p in pts); x1 = max(p[0] for p in pts)
    y0 = min(p[1] for p in pts); y1 = max(p[1] for p in pts)
    s = 1000.0 / mm_px
    W1 = int((x1 - x0) * s) + 20; H = int((y1 - y0) * s) + 20
    zs = 1000.0 / (zoom_mm / 300.0)  # zoom panel 300 px wide
    W2 = 300; H = max(H, 300)
    c = Canvas(W1 + W2 + 10, H)
    def tx(p): return (10 + (p[0] - x0) * s, H - 10 - (p[1] - y0) * s)
    cx, cy = worst[0][wi]
    def tz(p): return (W1 + 10 + 150 + (p[0] - cx) * zs, H / 2 - (p[1] - cy) * zs)
    for loops, col in ((rest, (170, 170, 170)), (worst, (220, 30, 30))):
        for loop in loops:
            for k in range(len(loop)):
                a, b = loop[k], loop[(k + 1) % len(loop)]
                c.line(tx(a), tx(b), col, 0, W1)
                za, zb = tz(a), tz(b)
                if min(za[0], zb[0]) < W1 + W2 + 10 and max(za[0], zb[0]) > W1 + 6:
                    c.line(za, zb, col, W1 + 6, W1 + W2 + 10)
    for y in range(H): c.dot(W1 + 5, y, (0, 0, 0))
    for k in range(-2, 3): c.dot(tx(worst[0][wi])[0] + k, tx(worst[0][wi])[1], (0, 0, 255)); c.dot(tx(worst[0][wi])[0], tx(worst[0][wi])[1] + k, (0, 0, 255))
    c.save(out)
    print('wrote', out, 'worst vertex', wi)

main()
