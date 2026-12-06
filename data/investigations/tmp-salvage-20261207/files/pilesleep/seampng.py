import sys, zlib, struct, collections
# seampng.py <outlines> <frame> <png> [pad_mm] [px_per_mm]: zoomed outline raster around the seam of one frame
outl, frame, png = sys.argv[1], int(sys.argv[2]), sys.argv[3]
pad = float(sys.argv[4]) if len(sys.argv) > 4 else 40; s = float(sys.argv[5]) if len(sys.argv) > 5 else 6
ls = {}
for line in open(outl):
    n, k, li, pts = line.rstrip('\n').split(',', 3)
    if int(n) == frame and li == '0': ls[int(k)] = [tuple(float(v)*1000 for v in p.split()) for p in pts.split(';')]
# seam centre: closest vertex pair
best = min(((a[0]-b[0])**2+(a[1]-b[1])**2, a, b) for a in ls[0] for b in ls[1])
cx, cy = (best[1][0]+best[2][0])/2, (best[1][1]+best[2][1])/2
W = H = int(2*pad*s)
img = [[(255, 255, 255)]*W for _ in range(H)]
def px(p): return int((p[0]-cx+pad)*s), int(H-1-(p[1]-cy+pad)*s)
def put(x, y, c):
    if 0 <= x < W and 0 <= y < H: img[y][x] = c
def line(a, b, c):
    (x0, y0), (x1, y1) = px(a), px(b); n = max(abs(x1-x0), abs(y1-y0), 1)
    for i in range(n+1): put(round(x0+(x1-x0)*i/n), round(y0+(y1-y0)*i/n), c)
cols = {0: (200, 40, 40), 1: (40, 60, 200)}
for k, l in ls.items():
    for i in range(len(l)): line(l[i], l[(i+1) % len(l)], cols[k])
    for i, p in enumerate(l):
        x, y = px(p)
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1): put(x+dx, y+dy, (0, 0, 0) if i % 10 else (0, 160, 0))
raw = b''.join(b'\x00' + bytes(v for p in row for v in p) for row in img)
def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t+d) & 0xffffffff)
open(png, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', W, H, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw, 6)) + chunk(b'IEND', b''))
print('centre mm', round(cx, 1), round(cy, 1), 'size', W)
