#!/usr/bin/env python3
"""Per case of a wsweep run: recovered-frame jump and moves after it, from the .bsol outlines and the CSV.

usage: jump.py <run.csv> <outline dir> [vsp dir]
Prints per recovered case: refused frame k, centroid move of the recovered frame (mm), largest move in the
next 30 frames, popMax/pushMax from the CSV, area before/after, and visible spike frames (from vsp csv:
out/in counts and peaks) from the recovered frame on, split into the speed-limit window (21 frames) and later.
"""
import csv, struct, sys, os, math


def read_bsol(path):
    data = open(path, 'rb').read()
    o = 0
    def i32():
        nonlocal o
        v = struct.unpack_from('<i', data, o)[0]; o += 4; return v
    def f64():
        nonlocal o
        v = struct.unpack_from('<d', data, o)[0]; o += 8; return v
    def f32():
        nonlocal o
        v = struct.unpack_from('<f', data, o)[0]; o += 4; return v
    assert data[:5] == b'BSOL1'
    o = 8
    i32(); nn = i32(); o += 4 * nn
    frames = {}
    while o < len(data):
        assert data[o:o + 4] == b'FRM1', (path, o)
        o += 4
        n = i32(); t = f64(); pl = i32(); phase = data[o:o + pl].decode(); o += pl; f32()
        nw = i32(); o += 40 * nw
        nc = i32(); o += 8 * nc
        nl = i32(); sizes = [i32() for _ in range(nl)]
        pts = [(f32(), f32()) for _ in range(sum(sizes))]
        nr = i32()
        if nr > 0:
            rs = [i32() for _ in range(nr)]
            o += 8 * sum(rs)
        loops, k = [], 0
        for s in sizes:
            loops.append(pts[k:k + s]); k += s
        a2 = 0.0; cx = 0.0; cy = 0.0
        for l in loops:
            for i in range(len(l)):
                p, q = l[i], l[(i + 1) % len(l)]
                c = p[0] * q[1] - q[0] * p[1]
                a2 += c; cx += (p[0] + q[0]) * c; cy += (p[1] + q[1]) * c
        frames[n] = (phase, (cx / (3 * a2), cy / (3 * a2)) if abs(a2) > 1e-18 else (0, 0), 0.5 * a2, pts)
    return frames


def main():
    run, oldir = sys.argv[1], sys.argv[2]
    vdir = sys.argv[3] if len(sys.argv) > 3 else None
    rows = list(csv.reader(open(run)))
    hdr = rows[1]
    out = []
    for r in rows[2:]:
        if len(r) != len(hdr):
            continue
        d = dict(zip(hdr, r))
        if d['recovered'] == '0':
            continue
        label = f"{d['family']}-{d['motion']}-{d['dir']}-{d['height']}-g{d['g']}-d{d['D']}"
        k = int(d['firstErr'].split(':')[0][1:])
        fr = read_bsol(os.path.join(oldir, label + '.bsol'))
        n = k + 1
        a0 = fr[1][2]
        def mv(m):
            if m in fr and m - 1 in fr:
                (x0, y0), (x1, y1) = fr[m - 1][1], fr[m][1]
                return math.hypot(x1 - x0, y1 - y0) * 1000
            return float('nan')
        def vmv(m):
            if m in fr and m - 1 in fr and len(fr[m][3]) == len(fr[m - 1][3]):
                return max(math.hypot(p[0] - q[0], p[1] - q[1]) for p, q in zip(fr[m][3], fr[m - 1][3])) * 1000
            return float('nan')
        jump = mv(n)
        vjump = vmv(n)
        vafter = max((vmv(m) for m in range(n + 1, n + 31) if m in fr), default=float('nan'))
        rel = max((mv(m) for m in range(n + 19, n + 31) if m in fr), default=float('nan'))
        after = max((mv(m) for m in range(n + 1, n + 31) if m in fr), default=float('nan'))
        line = (f"{label:32s} k{k:<3d} jump {jump:6.1f} (v {vjump:5.1f}) next30 {after:6.1f} (v {vafter:5.1f}) rel {rel:5.1f} pop {float(d['popMax_mm']):6.1f} push {float(d['pushMax_mm']):6.1f}"
                f" area {fr[n - 1][2] / a0:.3f}->{fr[n][2] / a0:.3f}->{fr.get(n + 1, ('', 0, float('nan')))[2] / a0:.3f} layerEnd {d['layerEnd']}")
        if vdir:
            evs = [e for e in csv.DictReader(open(os.path.join(vdir, label + '.events.csv'))) if e['visible'] == '1']
            def cnt(lo, hi):
                o_ = {e['frame'] for e in evs if e['sign'] == '+' and lo <= int(e['frame']) < hi}
                i_ = {e['frame'] for e in evs if e['sign'] == '-' and float(e['authored_deg']) > -30 and lo <= int(e['frame']) < hi}
                po = max((float(e['standoff_px']) for e in evs if e['sign'] == '+' and lo <= int(e['frame']) < hi), default=0)
                pi = max((float(e['standoff_px']) for e in evs if e['sign'] == '-' and float(e['authored_deg']) > -30 and lo <= int(e['frame']) < hi), default=0)
                return f"{len(o_):2d}/{len(i_):2d} pk {po:4.1f}/{pi:4.1f}"
            line += f" | rec {cnt(n, n + 1)} | win21 {cnt(n + 1, n + 21)} | later {cnt(n + 21, 10**6)} | all {cnt(0, 10**6)}"
        out.append(line)
    print('\n'.join(out))


main()
