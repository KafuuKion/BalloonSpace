#!/usr/bin/env python3
"""Aggregate visible-spike events (<dir>/<family>-<scen>.events.csv from `visible-spike scan`)
into episodes; print ranked outward (needle) and inward (notch) catalogues, places, and
visible-frame counts per family x scenario.

An episode: events of one family/scenario and sign whose peak vertex stays within `--vgap`
outline indices of the previous frame's, in frames at most `--fgap` apart. Visible events
exclude thin walls/bridges (see `visible-spike`). Inward notches at a vertex the authored
outline already turns concave by >= 30 deg (birth frame, 3 mm arms) are squeezed authored
clefts (heart top, notes/treble junctions), listed apart from new notches.

usage: catalogue.py <csvdir> [--top 15] [--fgap 3] [--vgap 6]
"""
import csv, glob, os, sys

args = sys.argv[1:]
def opt(name, default):
    if name in args:
        i = args.index(name); v = args[i + 1]; del args[i:i + 2]; return type(default)(v)
    return default
top = opt('--top', 15); fgap = opt('--fgap', 3); vgap = opt('--vgap', 6)
root = args[0]

FAMS = ['round', 'heart', 'donut', 'bunny', 'notes', 'rabbit-cookie', 'treble']
def fnum(x):
    try: return float(x)
    except ValueError: return float('nan')

episodes, nframes = [], {}
vis_frames = {}   # (fam, scen, kind) -> set of frames; kind: out, inn_new, inn_authored
for path in sorted(glob.glob(os.path.join(root, '*.events.csv'))):
    name = os.path.basename(path)[:-len('.events.csv')]
    fam = next(f for f in sorted(FAMS, key=len, reverse=True) if name.startswith(f + '-'))
    scen = name[len(fam) + 1:]
    with open(os.path.join(root, name + '.vsp.csv')) as fh:
        nframes[(fam, scen)] = sum(1 for _ in fh) - 1
    with open(path) as fh:
        evs = list(csv.DictReader(fh))
    open_eps = []
    for e in evs:
        f, v, sgn = int(e['frame']), int(e['v']), e['sign']
        st, area, vis = float(e['standoff_px']), float(e['area_px2']), e['visible'] == '1'
        authored = fnum(e['authored_deg'])
        kind = 'out' if sgn == '+' else ('inn_authored' if authored <= -30 else 'inn_new')
        if vis: vis_frames.setdefault((fam, scen, kind), set()).add(f)
        match = None
        for ep in open_eps:
            if ep['sign'] == sgn and f - ep['last'] <= fgap and abs(v - ep['v']) <= vgap:
                match = ep; break
        if match is None:
            match = {'fam': fam, 'scen': scen, 'sign': sgn, 'first': f, 'last': f, 'v': v, 'peak': 0, 'peak_f': f,
                     'peak_v': v, 'area': 0, 'phase': e['phase'], 'nvis': 0, 'n': 0, 'contact': 0, 'walls': 0,
                     'phases': set(), 'knot': float('nan'), 'authored': authored, 'kind': kind}
            open_eps.append(match); episodes.append(match)
        match['last'] = f; match['v'] = v; match['n'] += 1; match['nvis'] += vis; match['phases'].add(e['phase'])
        match['contact'] += int(e['contact']); match['walls'] += int(e['wall'])
        if vis and st > match['peak']:
            match.update(peak=st, peak_f=f, peak_v=v, area=area, phase=e['phase'], knot=fnum(e['knot_mm']),
                         authored=authored, kind=kind)
        open_eps = [ep for ep in open_eps if f - ep['last'] <= fgap]

def table(eps, title):
    print(title)
    print(f'{"rank":>4} {"family":14} {"scen":11} {"frames":>11} {"vis":>4} {"peak px":>7} {"mm":>5} {"area":>5} {"v":>5} '
          f'{"contact":>8} {"knot_mm":>7} {"auth":>5}  peak frame, phases')
    for i, e in enumerate(eps[:top]):
        print(f'{i + 1:>4} {e["fam"]:14} {e["scen"]:11} {e["first"]:>5}-{e["last"]:<5} {e["nvis"]:>4} {e["peak"]:7.2f} '
              f'{e["peak"] / 0.9:5.1f} {e["area"]:5.1f} {e["peak_v"]:>5} {e["contact"]:>4}/{e["n"]:<3} {e["knot"]:7.1f} {e["authored"]:5.0f}  '
              f'f{e["peak_f"]} {e["phase"]} ({"+".join(sorted(e["phases"]))})')
    print()

vis_eps = sorted([e for e in episodes if e['nvis'] > 0], key=lambda e: -e['peak'])
out_eps = [e for e in vis_eps if e['kind'] == 'out']
new_eps = [e for e in vis_eps if e['kind'] == 'inn_new']
auth_eps = [e for e in vis_eps if e['kind'] == 'inn_authored']
print(f'episodes with a visible frame: {len(out_eps)} outward needles, {len(new_eps)} new inward notches, '
      f'{len(auth_eps)} squeezed authored clefts\n')
table(out_eps, 'OUTWARD (needles, slivers, teeth)')
table(new_eps, 'INWARD, NEW (notches where the authored outline is not concave)')
table(auth_eps, 'INWARD, AUTHORED CLEFTS SQUEEZED NARROW (shape, listed for completeness)')

def place(e):
    k = e['knot']
    where = 'knot (<=15 mm)' if k == k and k <= 15 else ('neck (<=40 mm)' if k == k and k <= 40 else 'body')
    return where + (', on a face' if e['contact'] * 2 >= e['n'] else ', free')
print('outward visible episodes by place (arc distance of the peak vertex from the nearest nozzle vertex; '
      '"on a face": peak vertex in window/wall contact in most frames)')
by = {}
for e in out_eps: by.setdefault(place(e), []).append(e)
for c, es in sorted(by.items(), key=lambda kv: -sum(e['nvis'] for e in kv[1])):
    print(f'  {c:26} {len(es):4} episodes, {sum(e["nvis"] for e in es):5} visible frames, peak {max(e["peak"] for e in es):.1f} px')
print()

scens = ['cycle', 'hsqz', 'hsqz0', 'hsqz100', 'neck0', 'neck100', 'soft0', 'soft100', 'inject', 'injectn',
         'injecthold', 'injectsave', 'untie', 'wrest', 'wrestn']
scens = [s for s in scens if any(k[1] == s for k in nframes)]
for kind, title in [('out', 'outward needles'), ('inn_new', 'new inward notches')]:
    print(f'visible frames per family x scenario: {title}')
    print(f'{"":14}' + ''.join(f'{s[:9]:>10}' for s in scens) + f'{"total":>8}')
    tot_all = 0
    for fam in FAMS:
        if not any(k[0] == fam for k in nframes): continue
        cells = [len(vis_frames.get((fam, s, kind), ())) for s in scens]
        tot_all += sum(cells)
        print(f'{fam:14}' + ''.join(f'{c:>10}' for c in cells) + f'{sum(cells):>8}')
    print(f'{"total":14}' + ''.join(f'{sum(len(vis_frames.get((f, s, kind), ())) for f in FAMS):>10}' for s in scens) + f'{tot_all:>8}')
    print('(frames per run: ' + ', '.join(f'{s} {nframes[("round", s)]}' for s in scens if ("round", s) in nframes) + ')\n')
