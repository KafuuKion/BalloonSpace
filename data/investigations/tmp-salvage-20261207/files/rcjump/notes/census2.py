import csv,glob,sys,os
# usage: census2.py <slow dir> <tag>... : per tag, outward/new-inward visible frames, split into knot (knot_mm < 5) and other,
# and for the 8 recovered cases: frames from the recovered frame on (rec+window 21 / later) vs the same frames of base-off.
root=sys.argv[1]
for t in sys.argv[2:]:
    ko=oo=ki=oi=0
    for f in glob.glob(f'{root}/vsp-{t}/*.events.csv'):
        s={'ko':set(),'oo':set(),'ki':set(),'oi':set()}
        for r in csv.DictReader(open(f)):
            if r['visible']!='1': continue
            try: km=float(r['knot_mm'])
            except: km=float('nan')
            knot = km==km and km<5
            if r['sign']=='+': s['ko' if knot else 'oo'].add(r['frame'])
            elif float(r['authored_deg'])>-30: s['ki' if knot else 'oi'].add(r['frame'])
        ko+=len(s['ko']);oo+=len(s['oo']);ki+=len(s['ki']);oi+=len(s['oi'])
    print(f"{t:9s} outward {ko+oo:4d} (knot {ko:4d}, other {oo:4d})  inward-new {ki+oi:4d} (knot {ki:3d}, other {oi:4d})")
