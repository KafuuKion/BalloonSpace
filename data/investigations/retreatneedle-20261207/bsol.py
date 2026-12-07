import struct, sys, math
# bsol.py <file.bsol> <frame> <x_mm> <y_mm> <r_mm>: physics and render points near a spot in one frame
path, fn, cx, cy, r = sys.argv[1], int(sys.argv[2]), float(sys.argv[3]) / 1000, float(sys.argv[4]) / 1000, float(sys.argv[5]) / 1000
d = open(path, 'rb').read()
o = 8
def i32():
    global o; v = struct.unpack_from('<i', d, o)[0]; o += 4; return v
def f64():
    global o; v = struct.unpack_from('<d', d, o)[0]; o += 8; return v
def f32():
    global o; v = struct.unpack_from('<f', d, o)[0]; o += 4; return v
exact = i32(); nz = [i32() for _ in range(i32())]
while o + 4 <= len(d):
    assert d[o:o+4] == b'FRM1'; o += 4
    n = i32(); t = f64(); pl = i32(); phase = d[o:o+pl].decode(); o += pl
    fill = f32()
    ws = [(f64(), f64(), f64(), f64(), f64()) for _ in range(i32())]
    cs = [(i32(), i32()) for _ in range(i32())]
    ls = [i32() for _ in range(i32())]
    pts = [(f32(), f32()) for _ in range(sum(ls))]
    rs = [i32() for _ in range(i32())]
    rp = [(f32(), f32()) for _ in range(sum(rs))]
    if n != fn: continue
    print('frame', n, 'phys loops', ls, 'render loops', rs, 'exact', exact, 'windows', [tuple(round(v, 4) for v in w) for w in ws])
    contacts = set(c[0] for c in cs)
    for i, p in enumerate(pts):
        dd = math.hypot(p[0] - cx, p[1] - cy)
        if dd < r: print('  phys v%d (%.2f, %.2f) mm dist %.1f%s' % (i, p[0]*1000, p[1]*1000, dd*1000, ' contact' if i in contacts else ''))
    k = 0
    for li, m in enumerate(rs):
        for j in range(m):
            p = rp[k + j]; dd = math.hypot(p[0] - cx, p[1] - cy)
            if dd < r * 0.5: print('  render L%d #%d (%.2f, %.2f) mm' % (li, k + j, p[0]*1000, p[1]*1000))
        k += m
    break
