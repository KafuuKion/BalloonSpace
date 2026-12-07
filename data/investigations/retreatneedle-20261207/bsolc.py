import struct, sys
# bsolc.py <file.bsol> <f0> <f1>: per frame, the hole-loop contact vertices inside the window rect (distances to faces, mm)
path, f0, f1 = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
d = open(path, 'rb').read(); o = 8
def rd(fmt, n):
    global o; v = struct.unpack_from(fmt, d, o)[0]; o += n; return v
i32 = lambda: rd('<i', 4); f64 = lambda: rd('<d', 8); f32 = lambda: rd('<f', 4)
exact = i32(); nz = [i32() for _ in range(i32())]
while o + 4 <= len(d):
    o += 4; n = i32(); t = f64(); pl = i32(); o += pl; fill = f32()
    ws = [(f64(), f64(), f64(), f64(), f64()) for _ in range(i32())]
    cs = [(i32(), i32()) for _ in range(i32())]
    ls = [i32() for _ in range(i32())]
    pts = [(f32(), f32()) for _ in range(sum(ls))]
    rs = [i32() for _ in range(i32())]
    o += 8 * sum(rs)
    if n < f0 or n > f1: continue
    out = []
    for v, wid in cs:
        if v < ls[0] or not ws: continue
        x, y, w, h, rc = ws[0]; px, py = pts[v]
        if x < px < x + w and y < py < y + h:
            dl, dr, db, dt = px - x, x + w - px, py - y, y + h - py
            m = min(dl, dr, db, dt)
            out.append('v%d L%.0f T%.0f%s' % (v, dl * 1000, dt * 1000, '' if m in (dl, dt) else ' other'))
    print('f%d hole contacts inside window: %d  %s' % (n, len(out), ' '.join(out)))
