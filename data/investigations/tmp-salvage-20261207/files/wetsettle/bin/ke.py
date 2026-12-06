#!/usr/bin/env python3
# ke.py <dir>: per CSV, KE window means, wet/dry split, decay per 100 frames, COM speed, sleep frame, dominant period
import csv, glob, math, os, sys

def load(p):
    with open(p) as f:
        r = list(csv.DictReader(f))
    return r

def period(xs):
    # mean spacing of upward zero crossings of the detrended series
    m = sum(xs) / len(xs)
    ys = [x - m for x in xs]
    c = [i for i in range(1, len(ys)) if ys[i - 1] < 0 <= ys[i]]
    if len(c) < 3:
        return float('nan')
    return (c[-1] - c[0]) / (len(c) - 1)

for d in sys.argv[1:]:
    for p in sorted(glob.glob(os.path.join(d, '*.csv'))):
        r = load(p)
        name = os.path.basename(p)[:-4]
        ke = [float(x['ke']) for x in r]
        kw = [float(x['ke_wet']) for x in r]
        kc = [float(x['ke_com']) for x in r]
        rms = [float(x['rms']) for x in r]
        def w(a, b, s=ke):
            s = s[a:b]
            return sum(s) / len(s)
        sl = next((int(x['frame']) for x in r if x['asleep'] == '1'), -1)
        wins = [(0, 60), (120, 180), (240, 300), (360, 420), (480, 540), (540, 600)]
        km = [w(a, b) for a, b in wins]
        # decay factor per 100 frames from 240-300 to 540-600
        dec = (km[-1] / km[2]) ** (100 / 300) if km[2] > 0 and km[-1] > 0 else float('nan')
        wet = w(540, 600, kw) / km[-1] if km[-1] > 0 else float('nan')
        com = w(540, 600, kc) / km[-1] if km[-1] > 0 else float('nan')
        per = period([float(x['comy']) for x in r[300:]])
        pera = period([float(x['angle']) for x in r[300:]])
        drift = float(r[-1]['comx']) - float(r[300]['comx'])
        ang = float(r[-1]['angle']) - float(r[300]['angle'])
        print(f"{name:22s} KE[mJ] " + " ".join(f"{k*1e3:8.3f}" for k in km) +
              f" | x/100f {dec:5.2f} wet {wet:4.2f} com {com:4.2f} rms_end {rms[-1]:.4f} | per y {per:5.1f} ang {pera:5.1f}"
              f" | dx300-600 {drift*1e3:7.2f} mm dang {ang:7.4f} | sleep {sl} ref {r[-1]['refused']}")
