# bsol.py: read probe BS_OUTLINES dumps (.bsol) -- physical points, windows, contacts per frame.
# usage as a module: from bsol import read; d = read(path); d['frames'][k]['pts'] (metres, physical)
# cli: python3 bsol.py <file> <frame> <v,v,...|a-b>   -> positions in mm, windows, nozzle
import struct, sys

def read(path):
    b = open(path, 'rb').read()
    assert b[:5] == b'BSOL1'
    o = 8
    def i32():
        nonlocal o; v = struct.unpack_from('<i', b, o)[0]; o += 4; return v
    def f64():
        nonlocal o; v = struct.unpack_from('<d', b, o)[0]; o += 8; return v
    def f32():
        nonlocal o; v = struct.unpack_from('<f', b, o)[0]; o += 4; return v
    exact = i32() != 0
    nz = [i32() for _ in range(i32())]
    frames = []
    while o + 4 <= len(b):
        assert b[o:o + 4] == b'FRM1'; o += 4
        n = i32(); t = f64()
        pl = i32(); phase = b[o:o + pl].decode(); o += pl
        fill = f32()
        ws = [(f64(), f64(), f64(), f64(), f64()) for _ in range(i32())]
        cs = [(i32(), i32()) for _ in range(i32())]
        ls = [i32() for _ in range(i32())]
        pts = [(f32(), f32()) for _ in range(sum(ls))]
        rs = [i32() for _ in range(i32())]
        o += 8 * sum(rs)
        frames.append(dict(n=n, t=t, phase=phase, fill=fill, windows=ws, contacts=cs, loops=ls, pts=pts))
    return dict(exact=exact, nozzle=nz, frames=frames)

if __name__ == '__main__':
    d = read(sys.argv[1]); f = int(sys.argv[2])
    fr = next(x for x in d['frames'] if x['n'] == f)
    spec = sys.argv[3]
    vs = list(range(int(spec.split('-')[0]), int(spec.split('-')[1]) + 1)) if '-' in spec else [int(v) for v in spec.split(',')]
    print('frame', f, fr['phase'], 'nozzle', d['nozzle'], 'windows', [tuple(round(v * 1000, 2) for v in w) for w in fr['windows']])
    cv = set(c[0] for c in fr['contacts'])
    print(' '.join('v%d:%.2f,%.2f%s' % (v, fr['pts'][v][0] * 1000, fr['pts'][v][1] * 1000, '*' if v in cv else '') for v in vs))
