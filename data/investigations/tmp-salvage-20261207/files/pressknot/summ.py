#!/usr/bin/env python3
# summ.py <dir>...: summarize reqjtrace-*.csv (held phase = press/pull rows)
import csv, glob, os, sys
for d in sys.argv[1:]:
    for p in sorted(glob.glob(os.path.join(d, '**', 'reqjtrace-*.csv'), recursive=True)):
        rows = list(csv.DictReader(open(p)))
        held = [r for r in rows if r['phase'] in ('press', 'pull')]
        rel = [r for r in rows if r['phase'] == 'released']
        if not held:
            continue
        f = lambda r, k: float(r[k])
        mx = max(held, key=lambda r: f(r, 'fold_mm'))
        late = held[len(held) // 2:]
        acc = sum(f(r, 'hold_acc_x') for r in late) / len(late)
        kdx = sum(f(r, 'knot_dx_mm') for r in late) / len(late)
        kdy = sum(f(r, 'knot_dy_mm') for r in late) / len(late)
        relmax = max((f(r, 'fold_mm') for r in rel), default=0)
        name = os.path.basename(p)[len('reqjtrace-'):-4]
        print(f"{d.rstrip('/').split('/')[-1]:>10} {name:>20}: fold max {f(mx,'fold_mm'):6.2f} mm @f{mx['frame']:>3} v{int(f(mx,'fold_v')):>4} "
              f"({f(mx,'fold_to_knot_mm'):6.1f} mm from knot) end {f(held[-1],'fold_mm'):5.2f} | released max {relmax:5.2f} | "
              f"dent end {f(held[-1],'dent_mm'):6.2f} mm | knot d (x,y) {kdx:6.1f},{kdy:6.1f} mm | hold acc {acc:8.1f} m/s2")
